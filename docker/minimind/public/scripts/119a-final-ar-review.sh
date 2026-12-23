#!/usr/bin/env bash
set -euo pipefail
umask 077
ulimit -c 0

cd "$(dirname "$(realpath "$0")")/.."

unset DOCKER_CONTEXT DOCKER_TLS_VERIFY DOCKER_CERT_PATH
export DOCKER_HOST=unix:///var/run/docker.sock
export LC_ALL=C.UTF-8

j=$(mktemp -d "$HOME/minimind-runs/public119a_XXXXXXXX")

finish() {
    rc=$?
    printf '%s\n' "$rc" > "$j/exit.code"
    (
        cd "$j"
        files=()
        for name in audit.log ar-review.json final-audit.json findings.jsonl exit.code; do
            if [[ -f "$name" ]]; then
                files+=("$name")
            fi
        done
        sha256sum "${files[@]}" > SHA256SUMS
    ) || true
    echo "Worker exit: $rc | $j"
}

trap finish EXIT

exec 9>>"$HOME/minimind-runs/.public119e.lock"

flock -n 9 || {
    echo "STOP | Audit already running"
    exit 1
}

echo "Audit directory: $j"

python3 -IBu - "$j" <<'PY' 2>&1 | tee "$j/audit.log"
import ast
import hashlib
import json
import re
import runpy
import subprocess
import sys
import tarfile

from pathlib import Path
from collections import Counter

J = Path(sys.argv[1])
R = Path.home() / "minimind-runs"

PREVIOUS = R / "public119finalaudit_oLA6XnBf"
OCI = R / "public119e3b2_yeYeI1uX"

TAG = "inference-gpu-nvidia-cu132-weightless-v1"

PINS = {
    "model-weightless-v1":
        "sha256:9debc02a582c818f1f89e5e341ae1bf6dd920d4963e97dd7b0b25c4997fd63d3",
    "agent-weightless-v1":
        "sha256:7be6e7a8751137183196a0043a52dea51f3b2d462026e1b11a90caa4abbc9dda",
    TAG:
        "sha256:9980c6827ddce39e8963c3471b4519478849a2426d4aaa073ae1b211defdb28b"
}

LIMIT = 64 * 1024 ** 2

def require(ok, msg):
    if not ok:
        raise SystemExit("STOP | " + msg)

def sha(data):
    return hashlib.sha256(data).hexdigest()

def pathhash(path):
    return sha(path.encode("utf-8", "surrogateescape"))

def fhash(path):
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()

def verify_images():
    for tag, expected in PINS.items():
        actual = subprocess.check_output(
            [
                "docker", "image", "inspect",
                "--format", "{{.Id}}",
                "minimind-public-local:" + tag
            ],
            text=True
        ).strip()

        require(
            actual == expected,
            "Image identity mismatch: " + tag
        )

def write(name, obj):
    with (J / name).open("x") as out:
        json.dump(obj, out, indent=2, ensure_ascii=True)
        out.write("\n")

require(
    sys.version_info[:3] == (3, 14, 4),
    "Python 3.14.4 required"
)

require(
    (PREVIOUS / "exit.code").read_text().strip() == "2",
    "Unexpected previous audit exit status"
)

expected_files = {
    "audit.log",
    "final-audit.json",
    "findings.jsonl",
    "exit.code"
}

verified_files = set()

for line in (PREVIOUS / "SHA256SUMS").read_text().splitlines():
    h, name = line.split("  ", 1)

    require(
        name in expected_files
        and name not in verified_files,
        "Unexpected previous audit manifest entry"
    )

    p = PREVIOUS / name

    require(
        p.is_file()
        and not p.is_symlink()
        and fhash(p) == h,
        "Previous audit checksum mismatch"
    )

    verified_files.add(name)

require(
    verified_files == expected_files,
    "Incomplete previous manifest verification"
)

scanner = Path("scripts/119e4a-content-audit.py")

require(
    scanner.is_file()
    and not scanner.is_symlink()
    and fhash(scanner) ==
        "e4584874ea288ba32c8e6e0379a693fe7659711ce06b1419120a842a1e6b5cdb",
    "Original scanner checksum mismatch"
)

S = runpy.run_path(str(scanner))

report = json.loads(
    (PREVIOUS / "final-audit.json").read_text()
)

records = [
    json.loads(line)
    for line in (PREVIOUS / "findings.jsonl").read_text().splitlines()
    if line.strip()
]

require(report["images"] == PINS, "Image pins mismatch")
require(report["audit_status"] == "HOLD", "Unexpected audit status")
require(report["hard_block_count"] == 43, "Hard block count mismatch")
require(len(records) == 3590, "Finding count mismatch")
require(report["release_authorized"] is False, "Unexpected release authorization")
require(report["pushed"] is False, "Unexpected publication status")

targets = {
    (r["layer"], r["entry"]): r
    for r in records
    if "nested_archive" in r["flags"]
}

require(len(targets) == 43, "AR target count mismatch")

for record in targets.values():
    require(
        record["image"] == TAG
        and record["path"].lower().endswith(".a"),
        "Unexpected archive target"
    )

require(
    all(
        len(r) == 3
        and r[1:] == ["nested_scan_incomplete", "ValueError"]
        for r in report["hard_blocks"]
    ),
    "Unexpected hard block reason"
)

require(
    Counter(r[0] for r in report["hard_blocks"])
    ==
    Counter(pathhash(r["path"]) for r in targets.values()),
    "AR hard block identity mismatch"
)

verify_images()

print("Previous audit integrity PASS")
print("Fixed image identities PASS")
print("AR targets verified: 43")

new_findings = []
new_hard = []
results = []
stats = Counter()

def scan(data):
    return set(S["scan"](data))

def flags_for_path(path):
    fs = scan(path.encode("utf-8", "surrogateescape"))

    if S["RISK_PATH"].search(path.lower()):
        fs.add("sensitive_path")

    if path.lower().endswith(S["WEIGHT_SUFFIXES"]):
        fs.add("weight_filename")

    if path.lower().endswith((".jsonl", ".parquet", ".arrow")):
        fs.add("dataset_filename")

    return fs

def nested_magic(data):
    return (
        data.startswith((
            b"!<arch>\n",
            b"!<thin>\n",
            b"PK\x03\x04",
            b"PK\x05\x06",
            b"\x1f\x8b",
            b"\xfd7zXZ\0",
            b"BZh",
            b"\x28\xb5\x2f\xfd",
            b"7z\xbc\xaf\x27\x1c",
            b"Rar!"
        ))
        or data[257:262] == b"ustar"
    )

def emit(record, member, data, meta):
    digest = sha(data)

    fs = (
        scan(data)
        | scan(meta)
        | flags_for_path(member)
    )

    if digest in S["FORBIDDEN"]:
        new_hard.append([
            pathhash(record["path"] + "!/" + member),
            "forbidden_hash"
        ])

    if re.search(
        rb"-----BEGIN [A-Z0-9 ]{0,35}PRIVATE KEY-----\s+"
        rb"[A-Za-z0-9+/=\r\n]{64,}\s*"
        rb"-----END [A-Z0-9 ]{0,35}PRIVATE KEY-----",
        data
    ):
        new_hard.append([
            pathhash(record["path"] + "!/" + member),
            "private_key_block"
        ])

    if nested_magic(data):
        fs.add("nested_archive")
        new_hard.append([
            pathhash(record["path"] + "!/" + member),
            "nested_member_requires_decoder"
        ])

    if fs:
        item = {
            "image": TAG,
            "image_digest": PINS[TAG],
            "layer": record["layer"],
            "entry": record["entry"],
            "path": record["path"] + "!/" + member,
            "sha256": digest,
            "flags": sorted(fs),
            "detail": "AR member review"
        }

        item["id"] = sha(
            json.dumps(
                item,
                sort_keys=True,
                ensure_ascii=True
            ).encode()
        )

        new_findings.append(item)

def parse_ar(data, record):
    require(
        len(data) <= LIMIT,
        "AR exceeds configured size limit"
    )

    if data.startswith(b"!<thin>\n"):
        raise ValueError("Thin archive requires external member verification")

    if not data.startswith(b"!<arch>\n"):
        raise ValueError("Invalid AR signature")

    offset = 8
    descriptors = []
    long_table = None

    while offset < len(data):
        if offset + 60 > len(data):
            raise ValueError("Incomplete AR header")

        header = data[offset:offset + 60]

        if header[58:60] != b"`\n":
            raise ValueError("Invalid AR header terminator")

        raw_name = header[:16].rstrip(b" ")
        raw_size = header[48:58].strip()

        if not raw_size or not raw_size.isdigit():
            raise ValueError("Invalid AR member size")

        size = int(raw_size)

        start = offset + 60
        end = start + size

        if end > len(data):
            raise ValueError("AR member exceeds archive boundary")

        body = data[start:end]

        if raw_name == b"//":
            if long_table is not None:
                raise ValueError("Duplicate GNU long-name table")
            long_table = body

        descriptors.append((raw_name, body, header))

        offset = end

        if size % 2:
            if data[offset:offset + 1] != b"\n":
                raise ValueError("Invalid AR padding")
            offset += 1

        if len(descriptors) > 100000:
            raise ValueError("AR member count limit")

    if offset != len(data):
        raise ValueError("Incomplete AR coverage")

    members = 0
    elf_members = 0
    metadata_members = 0
    bytes_scanned = 0

    for raw_name, body, header in descriptors:
        if raw_name in (b"/", b"/SYM64/", b"//"):
            name = raw_name.decode("ascii")
            metadata_members += 1

        elif raw_name.startswith(b"#1/"):
            length = raw_name[3:]

            if not length.isdigit():
                raise ValueError("Invalid BSD extended name")

            n = int(length)

            if n > len(body):
                raise ValueError("BSD name exceeds member size")

            name = body[:n].rstrip(b"\0").decode(
                "utf-8",
                errors="surrogateescape"
            )

            body = body[n:]
            members += 1

        elif raw_name.startswith(b"/") and raw_name[1:].isdigit():
            if long_table is None:
                raise ValueError("Missing GNU long-name table")

            n = int(raw_name[1:])

            if n >= len(long_table):
                raise ValueError("Invalid GNU long-name offset")

            e = long_table.find(b"\n", n)

            if e < 0:
                raise ValueError("Unterminated GNU long name")

            name = long_table[n:e].removesuffix(b"/").decode(
                "utf-8",
                errors="surrogateescape"
            )

            members += 1

        else:
            name = raw_name.removesuffix(b"/").decode(
                "utf-8",
                errors="surrogateescape"
            )

            members += 1

        if body.startswith(b"\x7fELF"):
            elf_members += 1

        bytes_scanned += len(body)

        emit(
            record,
            name,
            body,
            header
        )

    stats["members"] += members
    stats["elf_members"] += elf_members
    stats["metadata_members"] += metadata_members
    stats["member_bytes"] += bytes_scanned

    return {
        "members": members,
        "elf_members": elf_members,
        "metadata_members": metadata_members,
        "member_bytes": bytes_scanned
    }

archive = OCI / (TAG + ".tar")

require(
    archive.is_file()
    and not archive.is_symlink(),
    "Missing OCI archive"
)

done = set()
cleared = set()

with tarfile.open(archive, "r:") as outer:
    table = {}

    for member in outer:
        if member.isdir():
            continue

        name = member.name.removeprefix("./")

        require(
            member.isfile()
            and name not in table
            and not name.startswith("/")
            and ".." not in name.split("/"),
            "Invalid outer OCI entry"
        )

        table[name] = member

    def read_json(name):
        require(
            name in table
            and table[name].size <= LIMIT,
            "Invalid OCI metadata"
        )

        with outer.extractfile(table[name]) as f:
            return json.load(f)

    layers = []
    seen = set()

    def walk(desc):
        dg = desc["digest"]
        typ = desc["mediaType"]

        require(
            re.fullmatch(r"sha256:[0-9a-f]{64}", dg),
            "Invalid OCI digest"
        )

        name = "blobs/sha256/" + dg[7:]

        require(
            name in table
            and table[name].size == desc["size"],
            "OCI descriptor mismatch"
        )

        if dg in seen:
            return

        seen.add(dg)

        if typ.startswith((
            "application/vnd.oci.image.layer.v1.tar",
            "application/vnd.docker.image.rootfs.diff.tar"
        )):
            layers.append((dg, name))
            return

        with outer.extractfile(table[name]) as f:
            require(
                hashlib.file_digest(f, "sha256").hexdigest() == dg[7:],
                "OCI metadata digest mismatch"
            )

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
        [d["digest"] for d in index["manifests"]]
        == [PINS[TAG]],
        "OCI root digest mismatch"
    )

    for desc in index["manifests"]:
        walk(desc)

    require(len(layers) == 12, "Unexpected OCI layer count")

    require(
        {"blobs/sha256/" + d[7:] for d in seen}
        == {name for name in table if name.startswith("blobs/")},
        "Incomplete OCI descriptor coverage"
    )

    for layer_no, (dg, name) in enumerate(layers, 1):
        wanted = {
            entry: record
            for (layer, entry), record in targets.items()
            if layer == layer_no
        }

        if not wanted:
            continue

        print(
            "Scanning AR targets in layer",
            layer_no,
            "count",
            len(wanted),
            flush=True
        )

        with outer.extractfile(table[name]) as f:
            require(
                hashlib.file_digest(f, "sha256").hexdigest() == dg[7:],
                "Target layer checksum mismatch"
            )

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
                        path == record["path"]
                        and member.isfile()
                        and member.size <= LIMIT,
                        "AR target identity mismatch"
                    )

                    with inner.extractfile(member) as f:
                        data = f.read(LIMIT + 1)

                    require(
                        len(data) == member.size
                        and sha(data) == record["sha256"],
                        "AR file checksum mismatch"
                    )

                    key = (layer_no, entry)

                    require(key not in done, "Duplicate AR target")

                    done.add(key)
                    hard_before = len(new_hard)

                    result = {
                        "layer": layer_no,
                        "entry": entry,
                        "path_sha256": pathhash(path),
                        "file_sha256": sha(data),
                        "size": len(data)
                    }

                    try:
                        result.update(parse_ar(data, record))

                        if len(new_hard) == hard_before:
                            result["status"] = "PASS"
                            cleared.add(key)
                        else:
                            result["status"] = "REVIEW_REQUIRED"

                    except (ValueError, SystemExit) as e:
                        result["status"] = "INCOMPLETE"

                        new_hard.append([
                            pathhash(path),
                            "ar_scan_incomplete",
                            type(e).__name__
                        ])

                    results.append(result)

                    print(
                        "AR",
                        len(done),
                        "/43",
                        result["status"],
                        "SHA256",
                        result["file_sha256"],
                        flush=True
                    )

require(
    done == set(targets),
    "AR target coverage incomplete"
)

verify_images()

retained = []

for record in records:
    key = (record["layer"], record["entry"])

    if (
        record["image"] == TAG
        and key in cleared
        and "nested_archive" in record["flags"]
    ):
        record = dict(record)

        record["flags"] = sorted(
            set(record["flags"]) - {"nested_archive"}
        )

        if not record["flags"]:
            continue

        record["detail"] = (
            record.get("detail", "")
            + "; AR structure and member scan completed"
        ).strip("; ")

        record.pop("id", None)

        record["id"] = sha(
            json.dumps(
                record,
                sort_keys=True,
                ensure_ascii=True
            ).encode()
        )

    retained.append(record)

combined = retained + new_findings

unique = {
    r["id"]: r
    for r in combined
}

combined = list(unique.values())

remaining_hard = [
    r for r in report["hard_blocks"]
    if r[0] not in {
        pathhash(targets[key]["path"])
        for key in cleared
    }
]

remaining_hard.extend(new_hard)

categories = Counter(
    flag
    for record in combined
    for flag in record["flags"]
)

status = (
    "PASS"
    if not remaining_hard and not combined
    else "HOLD"
)

write("ar-review.json", {
    "image": TAG,
    "image_digest": PINS[TAG],
    "previous_audit_sha256": fhash(PREVIOUS / "final-audit.json"),
    "targets": len(targets),
    "scanned": len(done),
    "completed": len(cleared),
    "statistics": dict(stats),
    "results": results,
    "new_findings": len(new_findings),
    "new_hard_blocks": new_hard
})

with (J / "findings.jsonl").open("x") as out:
    for record in combined:
        out.write(
            json.dumps(record, ensure_ascii=True) + "\n"
        )

write("final-audit.json", {
    "repository": report["repository"],
    "images": PINS,
    "previous_audit_directory": str(PREVIOUS),
    "previous_audit_sha256": fhash(PREVIOUS / "final-audit.json"),
    "previous_unresolved_findings": len(records),
    "ar_targets": len(targets),
    "ar_completed": len(cleared),
    "ar_statistics": dict(stats),
    "unresolved_findings": len(combined),
    "unresolved_categories": dict(categories),
    "hard_block_count": len(remaining_hard),
    "hard_blocks": remaining_hard,
    "audit_status": status,
    "release_authorized": False,
    "pushed": False
})

print("\n========== FINAL AR REVIEW SUMMARY ==========")

print("AR targets:", len(targets))
print("AR scanned:", len(done))
print("AR completed:", len(cleared))
print("AR members:", stats["members"])
print("ELF members:", stats["elf_members"])
print("Metadata members:", stats["metadata_members"])
print("Member bytes scanned:", stats["member_bytes"])
print("New member findings:", len(new_findings))
print("Previous unresolved findings:", len(records))
print("Current unresolved findings:", len(combined))
print("Remaining hard blocks:", len(remaining_hard))

print("\n========== Remaining Finding Categories ==========")

for flag, count in sorted(categories.items()):
    print(flag + ":", count)

print("\n========== Final Status ==========")

print("Audit:", status)
print("Release authorized: FALSE")
print("Images pushed: 0")
print("Report:", J / "final-audit.json")
print("AR report:", J / "ar-review.json")

print(
    "STEP 119a AR REVIEW COMPLETE",
    "| AUDIT", status,
    "| NO TAG | NO PUSH"
)

if status != "PASS":
    sys.exit(2)

PY

