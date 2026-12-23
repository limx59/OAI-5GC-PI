import hashlib
import json
import sys
import tarfile
from pathlib import Path
from collections import Counter

source = Path(sys.argv[1])
previous = Path(sys.argv[2])
work = Path(sys.argv[3])

priority = {
    "private_key",
    "local_identifier",
    "weight_filename",
    "sensitive_path",
    "nested_archive",
}

pins = {
    "model-weightless-v1":
        "sha256:9debc02a582c818f1f89e5e341ae1bf6dd920d4963e97dd7b0b25c4997fd63d3",
    "agent-weightless-v1":
        "sha256:7be6e7a8751137183196a0043a52dea51f3b2d462026e1b11a90caa4abbc9dda",
    "inference-gpu-nvidia-cu132-weightless-v1":
        "sha256:9980c6827ddce39e8963c3471b4519478849a2426d4aaa073ae1b211defdb28b",
}

def require(ok, msg):
    if not ok:
        raise SystemExit("STOP | " + msg)

def digest(data):
    return hashlib.sha256(data).hexdigest()

def classify(head):
    if head.startswith(b"\x7fELF"):
        return "ELF"
    if head.startswith(b"PK\x03\x04"):
        return "ZIP"
    if head.startswith(b"\x1f\x8b"):
        return "GZIP"
    if head.startswith(b"\xfd7zXZ\x00"):
        return "XZ"
    if head.startswith(b"BZh"):
        return "BZIP2"
    if head.startswith(b"\x28\xb5\x2f\xfd"):
        return "ZSTD"
    if head.startswith(b"!<arch>\n"):
        return "AR"
    if head.startswith(b"7z\xbc\xaf\x27\x1c"):
        return "7ZIP"
    if head.startswith(b"GGUF"):
        return "GGUF"
    if head.startswith(b"\x93NUMPY"):
        return "NUMPY"
    if head.startswith(b"\x89HDF\r\n\x1a\n"):
        return "HDF5"
    if len(head) > 262 and head[257:262] == b"ustar":
        return "TAR"
    if not head:
        return "EMPTY"
    if b"\x00" not in head:
        try:
            head.decode("utf-8")
            return "TEXT_CANDIDATE"
        except UnicodeDecodeError:
            pass
    return "BINARY_OR_UNKNOWN"

records = [
    json.loads(line)
    for line in (previous / "findings.jsonl").read_text().splitlines()
    if line.strip()
]

selected = [
    r for r in records
    if set(r["flags"]) & priority
]

require(len(selected) == 51, "Unexpected priority record count")

expected_counts = {
    "private_key": 2,
    "local_identifier": 6,
    "weight_filename": 5,
    "sensitive_path": 15,
    "nested_archive": 23,
}

counts = Counter(
    flag
    for r in selected
    for flag in r["flags"]
    if flag in priority
)

require(dict(counts) == expected_counts,
        "Priority count mismatch")

results = []

for tag, pin in pins.items():
    targets = {
        (r["layer"], r["entry"]): r
        for r in selected
        if r["image"] == tag
    }

    if not targets:
        print(tag, "No priority findings", flush=True)
        continue

    archive = source / (tag + ".tar")

    require(archive.is_file() and not archive.is_symlink(),
            "Invalid archive")

    with tarfile.open(archive, "r:") as outer:
        table = {}

        for member in outer:
            if member.isdir():
                continue

            name = member.name.removeprefix("./")

            require(member.isfile() and name not in table,
                    "Invalid outer entry")

            table[name] = member

        visited = set()
        layers = []

        def read_json(name):
            require(name in table, "Missing metadata")
            require(table[name].size <= 64 * 1024**2,
                    "Oversized metadata")

            with outer.extractfile(table[name]) as f:
                return json.load(f)

        def walk(desc):
            dg = desc["digest"]
            typ = desc["mediaType"]

            if dg in visited:
                return

            name = "blobs/sha256/" + dg[7:]

            require(name in table, "Missing blob")
            require(table[name].size == desc["size"],
                    "Blob size mismatch")

            with outer.extractfile(table[name]) as f:
                require(
                    hashlib.file_digest(f, "sha256").hexdigest() == dg[7:],
                    "Blob digest mismatch"
                )

            visited.add(dg)

            if (
                typ.startswith("application/vnd.oci.image.layer.v1.tar")
                or typ.startswith("application/vnd.docker.image.rootfs.diff.tar")
            ):
                layers.append((dg, name))
                return

            obj = read_json(name)

            if isinstance(obj, dict):
                if "config" in obj and "layers" in obj:
                    walk(obj["config"])

                for child in obj.get("manifests", []):
                    walk(child)

                for child in obj.get("layers", []):
                    walk(child)

        index = read_json("index.json")

        require(
            [d["digest"] for d in index["manifests"]] == [pin],
            "Image index mismatch"
        )

        for desc in index["manifests"]:
            walk(desc)

        require(
            {"blobs/sha256/" + dg[7:] for dg in visited}
            == {n for n in table if n.startswith("blobs/")},
            "Incomplete blob coverage"
        )

        found = set()

        for layer_no, (dg, name) in enumerate(layers, 1):
            wanted = {
                entry: r
                for (layer, entry), r in targets.items()
                if layer == layer_no
            }

            if not wanted:
                continue

            print(tag, "Locating layer", layer_no,
                  "targets", len(wanted), flush=True)

            with outer.extractfile(table[name]) as stream:
                with tarfile.open(
                    fileobj=stream,
                    mode="r|*",
                    stream=True
                ) as inner:

                    for entry, member in enumerate(inner, 1):
                        if entry not in wanted:
                            continue

                        record = wanted[entry]
                        path = member.name.removeprefix("./")

                        require(
                            digest(path.encode(
                                "utf-8",
                                errors="surrogateescape"
                            )) == record["path_sha256"],
                            "Path identity mismatch"
                        )

                        result = {
                            "image": tag,
                            "layer": layer_no,
                            "layer_digest": dg,
                            "entry": entry,
                            "path": path,
                            "path_sha256": record["path_sha256"],
                            "flags": record["flags"],
                            "size": member.size,
                            "uid": member.uid,
                            "gid": member.gid,
                            "mode": oct(member.mode),
                        }

                        if member.isfile():
                            h = hashlib.sha256()
                            total = 0
                            head = b""

                            with inner.extractfile(member) as f:
                                while chunk := f.read(4 * 1024**2):
                                    if total == 0:
                                        head = chunk[:4096]

                                    h.update(chunk)
                                    total += len(chunk)

                            require(total == member.size,
                                    "Incomplete file read")

                            result["type"] = "regular"
                            result["file_sha256"] = h.hexdigest()
                            result["format"] = classify(head)

                        elif member.isdir():
                            result["type"] = "directory"

                        elif member.issym():
                            result["type"] = "symlink"

                        elif member.islnk():
                            result["type"] = "hardlink"

                        else:
                            result["type"] = "special"

                        results.append(result)
                        found.add((layer_no, entry))

                        safe = {
                            k: v for k, v in result.items()
                            if k != "path"
                        }

                        print(json.dumps(safe, sort_keys=True),
                              flush=True)

                        if all(
                            (layer_no, e) in found
                            for e in wanted
                        ):
                            break

        require(found == set(targets),
                "Unresolved priority records")

require(len(results) == 51,
        "Incomplete priority finding resolution")

with (work / "located-findings.jsonl").open("x") as f:
    for result in results:
        f.write(json.dumps(result, ensure_ascii=True) + "\n")

print("\n========== Located Finding Summary ==========")

print("Located records:", len(results))

for flag in sorted(priority):
    subset = [
        r for r in results
        if flag in r["flags"]
    ]

    print(flag, len(subset))

    for r in subset:
        print(
            "  Layer", r["layer"],
            "Entry", r["entry"],
            "Type", r["type"],
            "Format", r.get("format", "-"),
            "Size", r["size"]
        )

print("STEP 119e.5b LOCATE COMPLETE | 51/51 | REVIEW REQUIRED | HOLD")
