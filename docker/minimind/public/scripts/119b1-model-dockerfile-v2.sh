#!/usr/bin/env bash
set -euo pipefail
umask 077

cd "$(dirname "$(realpath "$0")")/.."

python3 -IBu - <<'PY'
import hashlib
from pathlib import Path

root = Path("model")
src = root / "Dockerfile"
dst = root / "Dockerfile.v2"
ignore = root / ".dockerignore"
new_ignore = root / "Dockerfile.v2.dockerignore"

def require(ok, msg):
    if not ok:
        raise SystemExit("STOP | " + msg)

def digest(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()

require(root.is_dir() and not root.is_symlink(), "Invalid context")

require(src.is_file() and not src.is_symlink(), "Invalid Dockerfile")
require(ignore.is_file() and not ignore.is_symlink(), "Invalid dockerignore")

require(
    digest(src) ==
    "46ad5171142e8022cb3f89a8d570d0c234e3fb399246b29450bbefadcd67cfdf",
    "Original Dockerfile checksum mismatch"
)

require(
    digest(ignore) ==
    "0ea30e93121841f1a8fae82e00383d88725dd9e9d3169d7142e1334b2be0c22a",
    "Original dockerignore checksum mismatch"
)

for p in (dst, new_ignore):
    require(not p.exists() and not p.is_symlink(),
            "Existing file preserved " + str(p))

text = src.read_text()

require(text.count("FROM ${BUSYBOX_BASE}") == 1,
        "Unexpected FROM instruction")

require(text.count("USER 2000:0") == 1,
        "Unexpected USER instruction")

text = text.replace(
    "FROM ${BUSYBOX_BASE}",
    "FROM ${BUSYBOX_BASE}\n\nRUN mkdir -p /payload && chmod 0755 /payload",
    1
)

text = text.replace(
    "USER 2000:0",
    "RUN chown 2000:0 /payload && chmod 0550 /payload && ls -ldn /payload\n\nUSER 2000:0",
    1
)

text = text.replace(
    "RUN cd /payload && sha256sum -c SHA256SUMS",
    "RUN test -r /payload && test -x /payload && cd /payload && sha256sum -c SHA256SUMS",
    1
)

old = "if [ -e /model/$f ] || [ -L /model/$f ]; then"

new = "if [ -L /model/$f ]; then exit 1; fi; if [ -e /model/$f ]; then test -f /model/$f;"

require(text.count(old) == 1, "Unexpected entrypoint")

text = text.replace(old, new, 1)

text = text.replace(
    "then cp /payload/$f /model/$f; fi;",
    "then cp -n /payload/$f /model/$f; fi; test ! -L /model/$f; test -f /model/$f; cmp -s /payload/$f /model/$f;",
    1
)

copies = [
    line for line in text.splitlines()
    if line.startswith(("COPY ", "ADD "))
]

original_copies = [
    line for line in src.read_text().splitlines()
    if line.startswith(("COPY ", "ADD "))
]

require(copies == original_copies, "COPY allowlist changed")
require(len(copies) == 7, "Unexpected COPY count")
require("model.safetensors" not in text, "Weight reference found")

ignore_text = ignore.read_text().replace(
    "!Dockerfile\n!.dockerignore\n",
    "!Dockerfile.v2\n!Dockerfile.v2.dockerignore\n",
    1
)

require("!Dockerfile.v2\n" in ignore_text,
        "Invalid new dockerignore")

with dst.open("x") as out:
    out.write(text)

with new_ignore.open("x") as out:
    out.write(ignore_text)

print("Original Dockerfile SHA256:", digest(src))
print("Original dockerignore SHA256:", digest(ignore))
print("New Dockerfile SHA256:", digest(dst))
print("New dockerignore SHA256:", digest(new_ignore))
print("COPY allowlist unchanged PASS")
print("STEP 119b.1 PASS | new Model Dockerfile v2 created")
PY
