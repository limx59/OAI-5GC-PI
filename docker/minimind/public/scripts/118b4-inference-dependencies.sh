#!/usr/bin/env bash
set -euo pipefail
umask 077

cd "$(dirname "$(realpath "$0")")/.."

python3 -IBu - <<'PY'
import hashlib
import re
from pathlib import Path

src = Path.home() / "minimind-runs/vllm102_ePSo8OLa/infer.freeze"
dst = Path("inference/requirements.txt")

expected = "2f8415cd51cd20d161199f4e96e22d524fb2e83e4e4dfdafdd0aec8ece19e3d4"

def require(ok, msg):
    if not ok:
        raise SystemExit("STOP | " + msg)

require(src.is_file() and not src.is_symlink(), "Invalid source")
require(dst.parent.is_dir() and not dst.parent.is_symlink(), "Invalid destination")
require(not dst.exists() and not dst.is_symlink(), "Existing destination preserved")

data = src.read_bytes()
require(hashlib.sha256(data).hexdigest() == expected, "Source checksum mismatch")

lines = data.decode("utf-8").splitlines()

require(len(lines) == 200, "Unexpected dependency count")
require(len(set(lines)) == 200, "Duplicate dependency")
require(
    all(re.fullmatch(r"[a-zA-Z0-9_.-]+==[a-zA-Z0-9_.+!-]+", line) for line in lines),
    "Unexpected dependency format"
)

pins = (
    "torch==2.14.0+cu132",
    "vllm==0.35.0",
    "nvidia-cuda-runtime==13.2.75",
    "transformers==5.25.1",
    "triton==3.8.0",
)

for pin in pins:
    require(pin in lines, "Missing dependency " + pin)
    print("Dependency verified", pin)

with dst.open("xb") as f:
    f.write(data)

require(dst.read_bytes() == data, "Copy mismatch")

print("Dependencies:", len(lines))
print("SHA256:", hashlib.sha256(dst.read_bytes()).hexdigest())
print("STEP 118b.4 PASS | GPU dependencies ready")
PY
