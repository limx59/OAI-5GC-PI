#!/usr/bin/env bash
set -euo pipefail
umask 077
ulimit -c 0

cd "$(dirname "$(realpath "$0")")/.."

unset DOCKER_CONTEXT DOCKER_TLS_VERIFY DOCKER_CERT_PATH
export DOCKER_HOST=unix:///var/run/docker.sock
export LC_ALL=C.UTF-8

j=$(mktemp -d "$HOME/minimind-runs/public119finalaudit_XXXXXXXX")

finish() {
    rc=$?
    printf '%s\n' "$rc" > "$j/exit.code"
    (
        cd "$j"
        files=()
        for name in audit.log final-audit.json findings.jsonl exit.code; do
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

echo "Final audit directory: $j"

python3 -IBu - "$j" <<'PY' 2>&1 | tee "$j/audit.log"
import bz2
import gzip
import hashlib
import http.client
import io
import json
import lzma
import re
import runpy
import subprocess
import sys
import tarfile
import zipfile

from pathlib import Path
from collections import Counter
from compression import zstd

J = Path(sys.argv[1])
R = Path.home() / "minimind-runs"

O = R / "public119e3b2_yeYeI1uX"
C = R / "public119e4_uAMKHJI4"
L = R / "public119e5b_sXJ50J3l"

REPO = "docker.io/limx59/oai-ai-minimind-public"
LOCAL = "minimind-public-local:"

PINS = {
    "model-weightless-v1":
        "sha256:9debc02a582c818f1f89e5e341ae1bf6dd920d4963e97dd7b0b25c4997fd63d3",
    "agent-weightless-v1":
        "sha256:7be6e7a8751137183196a0043a52dea51f3b2d462026e1b11a90caa4abbc9dda",
    "inference-gpu-nvidia-cu132-weightless-v1":
        "sha256:9980c6827ddce39e8963c3471b4519478849a2426d4aaa073ae1b211defdb28b"
}

BASE_PINS = {
    "model-weightless-v1": (
        "library/busybox",
        "sha256:5b0da975d434fb4475a57a353c505122dffbe8b066b7414a3a4391e20bc41028"
    ),
    "agent-weightless-v1": (
        "library/python",
        "sha256:d348349087e79cfc52b4a3eda389c62ff9cee8f71f01cafb9e0f4e3e7eb70c14"
    ),
    "inference-gpu-nvidia-cu132-weightless-v1": (
        "library/python",
        "sha256:2ca02f32b4d9d893863367ce07ec1972819f476dd38d8612f2a9cb6a41cbb727"
    )
}

LAYERS = {
    "model-weightless-v1": 11,
    "agent-weightless-v1": 9,
    "inference-gpu-nvidia-cu132-weightless-v1": 12
}

M = 1024 ** 2
LIMIT = 64 * M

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

def checked(path, expected):
    require(
        path.is_file()
        and not path.is_symlink()
        and fhash(path) == expected,
        "Checksum mismatch: " + str(path)
    )

def load_records(path):
    return [
        json.loads(line)
        for line in path.read_text().splitlines()
        if line.strip()
    ]

def verify_previous(root, expected):
    require(
        root.is_dir() and not root.is_symlink(),
        "Invalid previous audit directory"
    )
    require(
        (root / "exit.code").read_text().strip() == "0",
        "Previous audit failed"
    )

    seen = set()

    for line in (root / "SHA256SUMS").read_text().splitlines():
        h, name = line.split("  ", 1)
        require(
            name in expected and name not in seen,
            "Invalid previous manifest"
        )
        checked(root / name, h)
        seen.add(name)

    require(seen == set(expected), "Incomplete previous manifest")

def record_key(record):
    return (
        record["image"],
        record["layer"],
        record["entry"]
    )

def verify_images():
    for tag, pin in PINS.items():
        actual = subprocess.check_output(
            [
                "docker", "image", "inspect",
                "--format", "{{.Id}}",
                LOCAL + tag
            ],
            text=True
        ).strip()

        require(actual == pin, "Image identity mismatch: " + tag)

sys.excepthook = lambda t, e, b: print(
    "STOP |", t.__name__, "line", b.tb_lineno
)

require(
    sys.version_info[:3] == (3, 14, 4),
    "Python 3.14.4 required"
)

print("\n========== STEP 119 FINAL AUDIT ==========")
print("Repository:", REPO)
print("Python:", sys.version.split()[0])

checked(
    Path("scripts/119e4a-content-audit.py"),
    "e4584874ea288ba32c8e6e0379a693fe7659711ce06b1419120a842a1e6b5cdb"
)

checked(
    Path("docs/build-context-v2.SHA256SUMS"),
    "7ee490bea961b2603f7aebc19c75d56a7f78759a8af747b3bd830dceb6d27afa"
)

for line in Path("docs/build-context-v2.SHA256SUMS").read_text().splitlines():
    h, name = line.split("  ", 1)
    checked(Path(name), h)

S = runpy.run_path("scripts/119e4a-content-audit.py")

verify_previous(O, {
    "oci-audit.json",
    "audit.log"
})

verify_previous(C, {
    "content-audit.json",
    "findings.jsonl",
    "audit.log"
})

verify_previous(L, {
    "located-findings.jsonl",
    "audit.log"
})

oci = json.loads((O / "oci-audit.json").read_text())
content = json.loads((C / "content-audit.json").read_text())

require(
    oci["oci_integrity"] == "PASS"
    and content["raw_layer_scan"] == "COMPLETE"
    and content["layers"] == 32
    and content["forbidden_hash_matches"] == 0,
    "Previous audit status mismatch"
)

require(
    oci["repository"] == content["repository"] == REPO,
    "Repository mismatch"
)

require(
    {
        r["local_ref"].split(":", 1)[1]: r["image_id"]
        for r in oci["images"]
    } == PINS,
    "OCI image pins mismatch"
)

require(
    {
        r["image"]: r["digest"]
        for r in content["images"]
    } == PINS,
    "Content image pins mismatch"
)

raw = load_records(C / "findings.jsonl")
located = load_records(L / "located-findings.jsonl")

old = {record_key(r): r for r in raw}
loc = {record_key(r): r for r in located}

priority = {
    "private_key",
    "local_identifier",
    "weight_filename",
    "sensitive_path",
    "nested_archive"
}

require(
    len(raw) == len(old) == 4382,
    "Raw record count mismatch"
)

require(
    len(located) == len(loc) == 51,
    "Located record count mismatch"
)

require(
    set(loc) == {
        record_key(r)
        for r in raw
        if priority.intersection(r["flags"])
    },
    "Priority record coverage mismatch"
)

require(
    sum(len(r["flags"]) for r in raw) == 4666,
    "Category match count mismatch"
)

verify_images()

print("Previous audit records PASS")
print("Fixed image identities PASS")
print("Raw findings:", len(raw))
print("Priority findings:", len(located))
print("Category matches: 4666")

def get_public(host, path, headers=None):
    conn = http.client.HTTPSConnection(host, timeout=30)

    try:
        conn.request("GET", path, headers=headers or {})
        r = conn.getresponse()
        require(r.status == 200, "Public upstream lookup failed")
        data = r.read(LIMIT + 1)
        require(len(data) <= LIMIT, "Upstream response too large")
        return data
    finally:
        conn.close()

def upstream_layers(repository, pin):
    token = json.loads(get_public(
        "auth.docker.io",
        "/token?service=registry.docker.io&scope=repository:"
        + repository + ":pull"
    ))

    headers = {
        "Authorization": "Bearer " + (
            token.get("token") or token["access_token"]
        ),
        "Accept": (
            "application/vnd.oci.image.index.v1+json,"
            "application/vnd.oci.image.manifest.v1+json,"
            "application/vnd.docker.distribution.manifest.list.v2+json,"
            "application/vnd.docker.distribution.manifest.v2+json"
        )
    }

    def manifest(digest):
        b = get_public(
            "registry-1.docker.io",
            "/v2/" + repository + "/manifests/" + digest,
            headers
        )
        require(
            "sha256:" + sha(b) == digest,
            "Upstream digest mismatch"
        )
        return json.loads(b)

    obj = manifest(pin)

    if "manifests" in obj:
        matches = [
            d["digest"]
            for d in obj["manifests"]
            if d.get("platform", {}).get("os") == "linux"
            and d.get("platform", {}).get("architecture") == "amd64"
        ]
        require(len(matches) == 1, "Ambiguous upstream architecture")
        obj = manifest(matches[0])

    require(bool(obj.get("layers")), "Missing upstream layers")

    return {d["digest"] for d in obj["layers"]}

print("\n========== PUBLIC BASE VERIFICATION ==========")

public_layers = {}

for tag, (repo, pin) in BASE_PINS.items():
    try:
        public_layers[tag] = upstream_layers(repo, pin)
        print(tag, "Verified upstream layers:", len(public_layers[tag]))
    except (Exception, SystemExit):
        public_layers[tag] = set()
        print(tag, "Public provenance unavailable; retain findings")

review = {}
resolved = {}
hard = []
matched = set()
stats = Counter()

def flags(data):
    return set(S["scan"](data))

def pathflags(path):
    f = flags(path.encode("utf-8", "surrogateescape"))

    if S["RISK_PATH"].search(path.lower()):
        f.add("sensitive_path")

    if path.lower().endswith(S["WEIGHT_SUFFIXES"]):
        f.add("weight_filename")

    if path.lower().endswith((".jsonl", ".parquet", ".arrow")):
        f.add("dataset_filename")

    return f

def hardcheck(data, digest, where):
    if digest in S["FORBIDDEN"]:
        hard.append([where, "forbidden_hash"])

    if re.search(
        rb"-----BEGIN [A-Z0-9 ]{0,35}PRIVATE KEY-----\s+"
        rb"[A-Za-z0-9+/=\r\n]{64,}\s*"
        rb"-----END [A-Z0-9 ]{0,35}PRIVATE KEY-----",
        data
    ):
        hard.append([where, "private_key_block"])

def issue(tag, layer, entry, path, fs, digest, detail="", base_layer=None):
    if not fs:
        return

    row = {
        "image": tag,
        "image_digest": PINS[tag],
        "layer": layer,
        "entry": entry,
        "path": path,
        "sha256": digest,
        "flags": sorted(fs),
        "detail": detail
    }

    rid = sha(
        json.dumps(row, sort_keys=True, ensure_ascii=True).encode()
    )

    if (
        base_layer in public_layers[tag]
        and set(fs) <= {
            "email",
            "private_ipv4",
            "internal_domain",
            "local_path"
        }
    ):
        row["public_base_digest"] = BASE_PINS[tag][1]
        row["public_layer_digest"] = base_layer
        resolved[rid] = row
    else:
        review[rid] = row

def archive_format(b):
    signatures = [
        (b"PK\x03\x04", "zip"),
        (b"PK\x05\x06", "zip"),
        (b"\x1f\x8b", "gzip"),
        (b"\xfd7zXZ\0", "xz"),
        (b"BZh", "bz2"),
        (b"\x28\xb5\x2f\xfd", "zstd"),
        (b"!<arch>\n", "ar"),
        (b"7z\xbc\xaf\x27\x1c", "7z"),
        (b"Rar!", "rar")
    ]

    for sig, kind in signatures:
        if b.startswith(sig):
            return kind

    if b[257:262] == b"ustar":
        return "tar"

    return ""

def nested(data, path, emit, depth=0, budget=None, expected=False):
    if budget is None:
        budget = [256 * M, 20000]

    require(depth <= 5, "Nested depth exceeded")

    budget[0] -= len(data)
    budget[1] -= 1

    require(
        min(budget) >= 0 and len(data) <= LIMIT,
        "Nested scan resource limit"
    )

    digest = sha(data)
    fs = flags(data) | pathflags(path)

    hardcheck(data, digest, pathhash(path))

    kind = archive_format(data)

    if fs:
        emit(path, fs, digest, "Nested content")

    stats["nested_members"] += 1

    def bounded(stream):
        b = stream.read(LIMIT + 1)
        require(len(b) <= LIMIT, "Nested file too large")
        return b

    def child(name, data):
        nested(
            data,
            path + "!/" + name,
            emit,
            depth + 1,
            budget
        )

    if kind == "zip":
        with zipfile.ZipFile(io.BytesIO(data)) as z:
            if flags(z.comment):
                emit(path, flags(z.comment), sha(z.comment), "ZIP comment")

            require(len(z.infolist()) <= 20000, "ZIP entry limit")

            for m in z.infolist():
                extra = m.extra + m.comment

                if flags(extra):
                    emit(
                        path + "!/" + m.filename,
                        flags(extra),
                        sha(extra),
                        "ZIP extra metadata"
                    )

                if m.is_dir():
                    fs = pathflags(m.filename)
                    if fs:
                        emit(
                            path + "!/" + m.filename,
                            fs,
                            sha(b""),
                            "ZIP directory"
                        )
                    continue

                require(not (m.flag_bits & 1), "Encrypted ZIP")
                require(m.file_size <= LIMIT, "ZIP file too large")

                with z.open(m) as q:
                    child(m.filename, bounded(q))

    elif kind == "tar":
        with tarfile.open(fileobj=io.BytesIO(data), mode="r:") as z:
            for m in z:
                meta = json.dumps([
                    m.name,
                    m.linkname,
                    m.uname,
                    m.gname,
                    m.pax_headers
                ], ensure_ascii=True).encode()

                fs = flags(meta) | pathflags(m.name)

                if fs:
                    emit(
                        path + "!/" + m.name,
                        fs,
                        sha(meta),
                        "Nested TAR metadata"
                    )

                if m.isfile():
                    require(m.size <= LIMIT, "TAR file too large")
                    with z.extractfile(m) as q:
                        child(m.name, bounded(q))

    elif kind in ("gzip", "xz", "bz2", "zstd"):
        opener = {
            "gzip": gzip.GzipFile,
            "xz": lzma.LZMAFile,
            "bz2": bz2.BZ2File,
            "zstd": zstd.ZstdFile
        }[kind]

        stream = (
            gzip.GzipFile(
                fileobj=io.BytesIO(data),
                mode="rb"
            )
            if kind == "gzip"
            else opener(io.BytesIO(data), "rb")
        )

        with stream as q:
            child("decompressed", bounded(q))

    elif kind or expected:
        try:
            data.decode("utf-8")
            text = bool(data) and b"\0" not in data
        except UnicodeError:
            text = False

        if kind or not text:
            raise ValueError("Unsupported nested format")

        emit(
            path,
            {"archive_suffix_text"},
            digest,
            "Archive suffix with plain text content"
        )

print("\n========== CONSOLIDATED IMAGE AUDIT ==========")

for tag, pin in PINS.items():
    archive = O / (tag + ".tar")

    require(
        archive.is_file() and not archive.is_symlink(),
        "Missing OCI archive"
    )

    with tarfile.open(archive, "r:") as outer:
        table = {}

        for m in outer:
            if m.isdir():
                continue

            name = m.name.removeprefix("./")

            require(
                m.isfile()
                and name not in table
                and not name.startswith("/")
                and ".." not in name.split("/"),
                "Invalid outer archive entry"
            )

            table[name] = m

        seen = set()
        layer_no = 0
        meta_no = 0

        def read(name):
            require(
                name in table and table[name].size <= LIMIT,
                "Metadata missing or oversized"
            )
            with outer.extractfile(table[name]) as f:
                return f.read()

        def observe(layer, entry, path, fs, digest, detail):
            k = (tag, layer, entry)

            if k in old:
                require(
                    pathhash(path) == old[k]["path_sha256"],
                    "Historical finding path mismatch"
                )

                fs |= set(old[k]["flags"])
                matched.add(k)

            issue(
                tag, layer, entry,
                path, fs, digest, detail
            )

        def metadata(name):
            b = read(name)
            obj = json.loads(b)

            fs = flags(b) | flags(
                json.dumps(obj, ensure_ascii=False).encode()
            )

            if isinstance(obj, dict):
                config = obj.get("config") or {}

                for line in config.get("Env") or []:
                    k, _, value = line.partition("=")

                    if value and re.search(
                        r"API_KEY|SECRET|TOKEN$|PASSW|CREDENTIAL|PRIVATE_KEY",
                        k,
                        re.I
                    ):
                        hard.append([tag, name, "secret_env"])

            hardcheck(b, sha(b), name)

            observe(
                "metadata",
                meta_no,
                name,
                fs,
                sha(b),
                "OCI metadata"
            )

            stats["metadata_objects"] += 1
            return obj

        def walk(d):
            global layer_no, meta_no

            dg = d["digest"]
            typ = d["mediaType"]

            require(
                re.fullmatch(r"sha256:[a-f0-9]{64}", dg),
                "Invalid descriptor"
            )

            name = "blobs/sha256/" + dg[7:]

            require(
                name in table and table[name].size == d["size"],
                "OCI descriptor mismatch"
            )

            if dg in seen:
                return

            with outer.extractfile(table[name]) as f:
                require(
                    hashlib.file_digest(f, "sha256").hexdigest() == dg[7:],
                    "OCI blob hash mismatch"
                )

            seen.add(dg)
            stats["blobs"] += 1

            if typ.startswith((
                "application/vnd.oci.image.layer.v1.tar",
                "application/vnd.docker.image.rootfs.diff.tar"
            )):
                layer_no += 1
                stats["layers"] += 1

                print(tag, "Layer", layer_no, dg, flush=True)

                with outer.extractfile(table[name]) as stream:
                    with tarfile.open(
                        fileobj=stream,
                        mode="r|*",
                        stream=True
                    ) as inner:

                        for entry, m in enumerate(inner, 1):
                            stats["entries"] += 1

                            path = m.name.removeprefix("./")
                            k = (tag, layer_no, entry)

                            meta = json.dumps([
                                path,
                                m.linkname,
                                m.uname,
                                m.gname,
                                m.pax_headers
                            ], ensure_ascii=False).encode()

                            fs = flags(meta) | pathflags(path)
                            digest = sha(meta)
                            nested_ok = False

                            if m.isfile():
                                stats["files"] += 1

                                with inner.extractfile(m) as q:
                                    head = q.read(4096)

                                    isarc = (
                                        bool(archive_format(head))
                                        or path.lower().endswith(
                                            S["ARCHIVE_SUFFIXES"]
                                        )
                                    )

                                    if k in old or fs or isarc:
                                        h = hashlib.sha256(head)
                                        carry = head
                                        total = len(head)

                                        parts = (
                                            [head]
                                            if isarc and m.size <= LIMIT
                                            else None
                                        )

                                        fs |= flags(head)
                                        hardcheck(head, "", pathhash(path))

                                        while b := q.read(4 * M):
                                            h.update(b)
                                            total += len(b)

                                            fs |= flags(carry + b)

                                            hardcheck(
                                                carry + b,
                                                "",
                                                pathhash(path)
                                            )

                                            carry = b[-4096:]

                                            if parts is not None:
                                                parts.append(b)

                                        require(
                                            total == m.size,
                                            "File read incomplete"
                                        )

                                        digest = h.hexdigest()

                                        if digest in S["FORBIDDEN"]:
                                            hard.append([
                                                pathhash(path),
                                                "forbidden_hash"
                                            ])

                                        if isarc:
                                            stats["nested_archives"] += 1

                                            if parts is None:
                                                hard.append([
                                                    pathhash(path),
                                                    "archive_size_limit"
                                                ])
                                                fs.add("nested_archive")
                                            else:
                                                try:
                                                    nested(
                                                        b"".join(parts),
                                                        path,
                                                        lambda p, f, h, d: issue(
                                                            tag,
                                                            layer_no,
                                                            entry,
                                                            p, f, h, d
                                                        ),
                                                        expected=True
                                                    )
                                                    nested_ok = True
                                                    stats["nested_completed"] += 1

                                                except (Exception, SystemExit) as e:
                                                    fs.add("nested_archive")
                                                    hard.append([
                                                        pathhash(path),
                                                        "nested_scan_incomplete",
                                                        type(e).__name__
                                                    ])

                            if k in loc:
                                a = loc[k]

                                require(
                                    a["layer_digest"] == dg
                                    and a["path"] == path
                                    and a["size"] == m.size
                                    and set(a["flags"]) == set(old[k]["flags"]),
                                    "Priority record identity mismatch"
                                )

                                if m.isfile():
                                    require(
                                        a["file_sha256"] == digest,
                                        "Priority file digest mismatch"
                                    )

                            if k in old:
                                require(
                                    pathhash(path) == old[k]["path_sha256"],
                                    "Historical finding mismatch"
                                )

                                previous = set(old[k]["flags"])

                                if nested_ok:
                                    previous.discard("nested_archive")

                                fs |= previous
                                matched.add(k)

                            if nested_ok and not fs:
                                rid = sha(json.dumps([
                                    tag,
                                    layer_no,
                                    entry,
                                    digest
                                ], ensure_ascii=True).encode())

                                resolved[rid] = {
                                    "image": tag,
                                    "layer": layer_no,
                                    "entry": entry,
                                    "path": path,
                                    "sha256": digest,
                                    "detail": "Nested scan completed"
                                }

                            issue(
                                tag,
                                layer_no,
                                entry,
                                path,
                                fs,
                                digest,
                                "Historical layer",
                                base_layer=dg
                            )
                return

            require(
                typ in (
                    "application/vnd.oci.image.index.v1+json",
                    "application/vnd.docker.distribution.manifest.list.v2+json",
                    "application/vnd.oci.image.manifest.v1+json",
                    "application/vnd.docker.distribution.manifest.v2+json",
                    "application/vnd.oci.image.config.v1+json",
                    "application/vnd.docker.container.image.v1+json",
                    "application/vnd.oci.empty.v1+json"
                )
                or typ.startswith("application/vnd.in-toto+json"),
                "Unsupported OCI metadata type"
            )

            meta_no += 1
            obj = metadata(name)

            if typ == "application/vnd.oci.empty.v1+json":
                require(obj == {}, "Invalid OCI empty config")

            if isinstance(obj, dict):
                if "config" in obj and "layers" in obj:
                    walk(obj["config"])

                for child in obj.get("manifests", []):
                    walk(child)

                for child in obj.get("layers", []):
                    walk(child)

        idx = json.loads(read("index.json"))

        require(
            [d["digest"] for d in idx["manifests"]] == [pin],
            "OCI root identity mismatch"
        )

        for d in idx["manifests"]:
            walk(d)

        require(
            {"blobs/sha256/" + d[7:] for d in seen}
            == {n for n in table if n.startswith("blobs/")},
            "Incomplete OCI blob coverage"
        )

        require(
            set(table) - {"blobs/sha256/" + d[7:] for d in seen}
            <= {"index.json", "manifest.json", "oci-layout", "repositories"},
            "Unexpected outer archive metadata"
        )

        for name in (
            "index.json",
            "manifest.json",
            "oci-layout",
            "repositories"
        ):
            if name in table:
                meta_no += 1
                b = read(name)

                hardcheck(b, sha(b), name)

                observe(
                    "outer_metadata",
                    meta_no,
                    name,
                    flags(b),
                    sha(b),
                    "Outer metadata"
                )

                stats["metadata_objects"] += 1

        require(
            layer_no == LAYERS[tag],
            "Unexpected image layer count"
        )

        print(tag, "OCI and historical layer review COMPLETE")

require(
    matched == set(old),
    "Incomplete reconciliation of historical findings"
)

require(stats["layers"] == 32, "Layer audit coverage mismatch")

verify_images()

print("\n========== FINAL AUDIT SUMMARY ==========")

category_counts = Counter(
    flag
    for record in review.values()
    for flag in record["flags"]
)

status = "PASS" if not hard and not review else "HOLD"

report = {
    "repository": REPO,
    "images": PINS,
    "statistics": dict(stats),
    "previous_findings": len(raw),
    "verified_priority_records": len(located),
    "historical_records_reconciled": len(matched),
    "automatically_resolved": len(resolved),
    "unresolved_findings": len(review),
    "hard_block_count": len(hard),
    "unresolved_categories": dict(category_counts),
    "hard_blocks": hard,
    "automatically_resolved_records": resolved,
    "audit_status": status,
    "release_authorized": False,
    "pushed": False
}

with (J / "findings.jsonl").open("x") as f:
    for rid, record in sorted(review.items()):
        f.write(json.dumps({
            "id": rid,
            **record
        }, ensure_ascii=True) + "\n")

with (J / "final-audit.json").open("x") as f:
    json.dump(report, f, indent=2, ensure_ascii=True)
    f.write("\n")

for name, value in sorted(stats.items()):
    print(name + ":", value)

print("Historical findings reconciled:", len(matched))
print("Priority records verified:", len(located))
print("Automatically resolved:", len(resolved))
print("Unresolved findings:", len(review))
print("Hard blocks:", len(hard))

for name, value in sorted(category_counts.items()):
    print("Unresolved", name + ":", value)

print("Report:", J / "final-audit.json")
print("Detailed findings:", J / "findings.jsonl")
print("Release authorized: FALSE")
print("Images pushed: 0")

print(
    "STEP 119 FINAL AUDIT",
    status,
    "| NO TAG | NO PUSH"
)

if status != "PASS":
    sys.exit(2)

PY

