import hashlib
import json
import re
import sys
import tarfile
import time
from pathlib import Path
from collections import Counter

M = 1024 * 1024

PUBLIC = "docker.io/limx59/oai-ai-minimind-public"

PINS = {
    "model-weightless-v1":
        "sha256:9debc02a582c818f1f89e5e341ae1bf6dd920d4963e97dd7b0b25c4997fd63d3",
    "agent-weightless-v1":
        "sha256:7be6e7a8751137183196a0043a52dea51f3b2d462026e1b11a90caa4abbc9dda",
    "inference-gpu-nvidia-cu132-weightless-v1":
        "sha256:9980c6827ddce39e8963c3471b4519478849a2426d4aaa073ae1b211defdb28b",
}

FORBIDDEN = {
    "919751082a953870732928c1614d5313dd79c26c65febe9c4b15b6f69b3c37f2": "private_weight",
    "6dd6716c84ab36897bdbfc7f88e04f4441c48c1ab7ecee88ce0b0e7d4685560c": "pretrain",
    "abb1e76b2056e14728beb78db96b7b3c491a0bef1ed3e34a9b381b28f29fa518": "sft",
    "1e8a3bff9606a07466437ed107ccff48195717b33ce4dc7964fbf85d1f746c63": "tool52",
    "ac8cb331221d2e09f6c3e52b60fff18f4388dd07929144eb1e76f206f0b0b4e3": "multi64",
    "19a93b5d4ee18f0b989abb900a69dd33b9d19fc521c5e46485a640ad613cab91": "math",
    "b14fdf06b585dcd863e88d7f22a7952bf6142ade7f4adea9ec7438fbe4e99263": "online90",
    "b3f271b8b589b444728efbb6b32adca65674e8e0c2880497e252fac743296f47": "aux90",
    "b4aa281ef7eb94f00cdb8ea24d00d3ac3c1a483c4aca8628580f5087a76d74ee": "plan93",
    "ef3f5e24da9dc8cf48d78a1c183e3175f42f34e405f387ffc3538f1186ac9576": "tape76a",
    "07086e4f7ed72be7514c4b275eeb085ed50901605cd08cd0557be7841d006dbc": "rl87",
    "13f6d20f5d9fa0de2abc8b00ea7a923dd46938d446bdef59f13c43dbee6fb2ab": "rl91",
    "d9419f35d8bf191d1401a6da00572b53dd157e01c4b0b0ae39befe13139267c6": "rl93",
}

PATTERNS = {
    "token_prefix": re.compile(
        rb"(?:gh[pousr]_|github_pat_|glpat-|dckr_pat_|hf_|sk-|xox[baprs]-)"
        rb"[a-z0-9_-]{20,200}", re.I
    ),
    "private_key": re.compile(
        rb"-----BEGIN [A-Z0-9 ]{0,35}PRIVATE KEY-----", re.I
    ),
    "aws_key": re.compile(
        rb"\b(?:AKIA|ASIA)[A-Z0-9]{16}\b"
    ),
    "url_auth": re.compile(
        rb"://[^:/\s@]{1,80}:[^/\s@]{1,120}@"
    ),
    "bearer": re.compile(
        rb"bearer\s+[a-z0-9_.+/=-]{16,200}", re.I
    ),
    "credential_assignment": re.compile(
        rb"(?:api[_ -]?key|password|passwd|secret|access_token|auth_token)"
        rb"['\" :=]{1,10}[a-z0-9_+/!@.-]{8,200}", re.I
    ),
    "email": re.compile(
        rb"[a-z0-9._%+-]{1,64}@[a-z0-9.-]{1,120}\.[a-z]{2,24}", re.I
    ),
    "private_ipv4": re.compile(
        rb"\b(?:10\.\d{1,3}|192\.168|172\.(?:1[6-9]|2\d|3[01]))"
        rb"(?:\.\d{1,3}){2}\b"
    ),
    "local_path": re.compile(
        rb"/(?:home|Users)/[^/\s]{1,80}/", re.I
    ),
    "local_identifier": re.compile(
        rb"limx59|thinkpadp16|p16v-wsl|t14p-wsl|raspberrypi|"
        rb"minimind-runs|oai-5gc-pi-review", re.I
    ),
    "internal_domain": re.compile(
        rb"\.(?:internal|corp|local|lan)\b", re.I
    ),
    "identity_number": re.compile(
        rb"\b\d{3}-\d{2}-\d{4}\b"
    ),
}

WEIGHT_SUFFIXES = (
    ".safetensors", ".pth", ".pt", ".ckpt",
    ".gguf", ".ggml", ".onnx", ".h5",
    ".tflite", ".npz",
)

ARCHIVE_SUFFIXES = (
    ".zip", ".whl", ".tar", ".gz", ".xz",
    ".bz2", ".zst", ".jar", ".7z", ".deb",
)

RISK_PATH = re.compile(
    r"(^|/)(\.ssh|\.kube|\.docker|\.aws|\.gnupg|"
    r"\.git|\.env[^/]*|\.netrc|\.npmrc|"
    r"\.git-credentials|id_rsa|id_ed25519|"
    r"kubeconfig|credentials[^/]*|run/secrets)(/|$)",
    re.I
)

def require(ok, msg):
    if not ok:
        raise SystemExit("STOP | " + msg)

def scan(data):
    return {
        name for name, rx in PATTERNS.items()
        if rx.search(data)
    }

def sha(data):
    return hashlib.sha256(data).hexdigest()

def audit(tag, pin, source, findings):
    archive = source / (tag + ".tar")

    require(archive.is_file() and not archive.is_symlink(),
            "Invalid archive")

    stats = Counter()
    counts = Counter()
    visited = set()

    def note(layer, entry, flags, path_id):
        if not flags:
            return

        counts.update(flags)

        findings.write(json.dumps({
            "image": tag,
            "layer": layer,
            "entry": entry,
            "path_sha256": path_id,
            "flags": sorted(flags),
        }) + "\n")

    with tarfile.open(archive, "r:") as outer:
        table = {}

        for member in outer:
            if member.isdir():
                continue

            name = member.name.removeprefix("./")

            require(member.isfile() and name not in table,
                    "Invalid outer archive entry")

            table[name] = member

        def read(name):
            require(name in table, "Missing object")
            require(table[name].size <= 64 * M,
                    "Oversized metadata")

            with outer.extractfile(table[name]) as f:
                return f.read()

        def scan_layer(name, dg):
            stats["layers"] += 1
            layer = stats["layers"]

            print(tag, "layer", layer, dg, flush=True)

            with outer.extractfile(table[name]) as stream:
                with tarfile.open(
                    fileobj=stream,
                    mode="r|*",
                    stream=True
                ) as inner:

                    for entry, member in enumerate(inner, 1):
                        stats["entries"] += 1

                        path = member.name.removeprefix("./")
                        low = path.lower()

                        metadata = json.dumps([
                            path,
                            member.linkname,
                            member.uname,
                            member.gname,
                            member.pax_headers,
                        ], ensure_ascii=False).encode()

                        flags = scan(metadata)

                        if RISK_PATH.search(low):
                            flags.add("sensitive_path")

                        if "/.wh." in "/" + path:
                            stats["whiteouts"] += 1

                        if low.endswith(WEIGHT_SUFFIXES):
                            flags.add("weight_filename")

                        if low.endswith((".jsonl", ".parquet", ".arrow")):
                            flags.add("dataset_filename")

                        if member.isfile():
                            stats["files"] += 1
                            stats["bytes"] += member.size

                            if low.endswith(ARCHIVE_SUFFIXES):
                                flags.add("nested_archive")
                                stats["nested_archives"] += 1

                            h = hashlib.sha256()
                            carry = b""
                            size = 0

                            with inner.extractfile(member) as f:
                                while chunk := f.read(4 * M):
                                    h.update(chunk)
                                    size += len(chunk)

                                    flags.update(scan(carry + chunk))
                                    carry = chunk[-4096:]

                            require(size == member.size,
                                    "Incomplete member read")

                            digest = h.hexdigest()

                            if digest in FORBIDDEN:
                                flags.add(
                                    "forbidden_hash:" + FORBIDDEN[digest]
                                )
                                stats["forbidden_hashes"] += 1

                            if stats["files"] % 10000 == 0:
                                print(
                                    tag,
                                    "files", stats["files"],
                                    "bytes", stats["bytes"],
                                    flush=True
                                )

                        note(
                            layer,
                            entry,
                            flags,
                            sha(path.encode(
                                "utf-8", errors="surrogateescape"
                            ))
                        )

        def walk(desc):
            dg = desc["digest"]
            typ = desc["mediaType"]

            require(re.fullmatch(r"sha256:[0-9a-f]{64}", dg),
                    "Invalid digest")

            if dg in visited:
                return

            name = "blobs/sha256/" + dg[7:]

            require(name in table, "Missing blob")
            require(table[name].size == desc["size"],
                    "Blob size mismatch")

            with outer.extractfile(table[name]) as f:
                require(
                    hashlib.file_digest(f, "sha256").hexdigest()
                    == dg[7:],
                    "Blob digest mismatch"
                )

            visited.add(dg)

            if (
                typ.startswith("application/vnd.oci.image.layer.v1.tar")
                or typ.startswith("application/vnd.docker.image.rootfs.diff.tar")
            ):
                scan_layer(name, dg)
                return

            raw = read(name)
            obj = json.loads(raw)

            stats["metadata_objects"] += 1

            flags = scan(raw)

            flags.update(scan(
                json.dumps(obj, ensure_ascii=False).encode()
            ))

            if isinstance(obj, dict):
                for env in obj.get("config", {}).get("Env") or []:
                    key, _, value = env.partition("=")

                    if value and re.search(
                        r"API_KEY|SECRET|TOKEN$|PASSW|CREDENTIAL|PRIVATE_KEY",
                        key, re.I
                    ):
                        flags.add("secret_env")

            note("metadata", stats["metadata_objects"],
                 flags, sha(name.encode()))

            if isinstance(obj, dict):
                if "config" in obj and "layers" in obj:
                    walk(obj["config"])

                for child in obj.get("manifests", []):
                    walk(child)

                for child in obj.get("layers", []):
                    walk(child)

        index = json.loads(read("index.json"))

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

        for name in (
            "index.json", "manifest.json",
            "oci-layout", "repositories"
        ):
            if name in table:
                stats["metadata_objects"] += 1
                note(
                    "outer_metadata",
                    stats["metadata_objects"],
                    scan(read(name)),
                    sha(name.encode())
                )

    result = {
        "image": tag,
        "digest": pin,
        "statistics": dict(stats),
        "findings": dict(counts),
        "nested_archive_review": "PENDING",
        "release": False,
    }

    print(json.dumps(result, indent=2), flush=True)

    return result

def main():
    require(len(sys.argv) == 3, "Invalid arguments")

    source = Path(sys.argv[1])
    work = Path(sys.argv[2])

    require(source.is_dir() and not source.is_symlink(),
            "Invalid source directory")

    require(work.is_dir() and not work.is_symlink(),
            "Invalid work directory")

    require((source / "exit.code").read_text().strip() == "0",
            "Previous OCI audit failed")

    previous = json.loads(
        (source / "oci-audit.json").read_text()
    )

    require(previous["oci_integrity"] == "PASS",
            "Missing OCI integrity result")

    require(previous["repository"] == PUBLIC,
            "Repository mismatch")

    start = time.monotonic()
    results = []

    with (work / "findings.jsonl").open("x") as findings:
        for tag, pin in PINS.items():
            results.append(audit(tag, pin, source, findings))
            findings.flush()

    layers = sum(
        r["statistics"].get("layers", 0)
        for r in results
    )

    forbidden = sum(
        r["statistics"].get("forbidden_hashes", 0)
        for r in results
    )

    require(layers == 32, "Unexpected layer count")

    with (work / "content-audit.json").open("x") as f:
        json.dump({
            "repository": PUBLIC,
            "images": results,
            "layers": layers,
            "forbidden_hash_matches": forbidden,
            "elapsed_seconds": int(time.monotonic() - start),
            "raw_layer_scan": "COMPLETE",
            "nested_archive_review": "PENDING",
            "release": False,
        }, f, indent=2)

        f.write("\n")

    print("Historical layers scanned:", layers)
    print("Forbidden hash matches:", forbidden)

    if forbidden:
        raise SystemExit("STOP | FORBIDDEN CONTENT | HOLD")

    print("STEP 119e.4 RAW SCAN COMPLETE | REVIEW REQUIRED | HOLD")

if __name__ == "__main__":
    main()
