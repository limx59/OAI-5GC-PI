#!/usr/bin/env bash
set -euo pipefail
umask 077

cd "$(dirname "$(realpath "$0")")/.."

python3 -IBu - <<'PY'
import hashlib
import ast
import runpy
import os
import tempfile
from pathlib import Path
from unittest.mock import patch

src = Path("../inference/serve.py")
dst = Path("inference/serve.py")

def require(ok, msg):
    if not ok:
        raise SystemExit("STOP | " + msg)

require(src.is_file() and not src.is_symlink(), "Invalid source")
require(dst.parent.is_dir() and not dst.parent.is_symlink(), "Invalid destination")
require(not dst.exists() and not dst.is_symlink(), "Existing destination preserved")

raw = src.read_bytes()

require(
    hashlib.sha256(raw).hexdigest() ==
    "142e88c8dcc0fc12a3faa5ff9ff9f4c1f9ea1b419e2afdb87fe5c6b56997de2c",
    "Original serve.py checksum mismatch"
)

original = raw.decode("utf-8")
marker = 'if __name__=="__main__":'

require(original.count(marker) == 1, "Unexpected source structure")

startup = original[original.index(marker):]

header = '''import os,hashlib,shutil,subprocess,re
from pathlib import Path

FILES="chat_template.jinja config.json generation_config.json model.safetensors special_tokens_map.json tokenizer.json tokenizer_config.json".split()

def digest(p):
    with p.open("rb") as f:
        return hashlib.file_digest(f,"sha256").hexdigest()

def expected_sha(name):
    value=os.environ.get(name,"")
    if not re.fullmatch(r"[0-9a-f]{64}",value):
        raise ValueError("Invalid "+name)
    return value

def verify(root):
    manifest_sha=expected_sha("MODEL_MANIFEST_SHA256")
    weight_sha=expected_sha("MODEL_WEIGHT_SHA256")

    if root.is_symlink() or not root.is_dir():
        raise ValueError("Invalid model directory")

    mf=root/"SHA256SUMS"

    if mf.is_symlink() or not mf.is_file():
        raise ValueError("Invalid manifest")

    if digest(mf)!=manifest_sha:
        raise ValueError("Manifest mismatch")

    if {p.name for p in root.iterdir()}!=set(FILES+["SHA256SUMS"]):
        raise ValueError("Unexpected model contents")

    entries={}

    for line in mf.read_text().splitlines():
        match=re.fullmatch(r"([0-9a-f]{64})  ([A-Za-z0-9_.-]+)",line)
        if not match:
            raise ValueError("Invalid manifest entry")

        h,name=match.groups()

        if name not in FILES or name in entries:
            raise ValueError("Unexpected or duplicate manifest entry")

        entries[name]=h

    if set(entries)!=set(FILES):
        raise ValueError("Incomplete manifest")

    for name in FILES:
        p=root/name

        if p.is_symlink() or not p.is_file():
            raise ValueError("Invalid model file "+name)

        h=digest(p)

        if h!=entries[name]:
            raise ValueError("Checksum mismatch "+name)

        if name=="model.safetensors" and h!=weight_sha:
            raise ValueError("Weight checksum mismatch")

    print("MODEL_INTEGRITY_VERIFIED",flush=True)

'''

data = header + startup

ast.parse(data)
compile(data, str(dst), "exec")

require("919751082a953870732928c1614d5313dd79c26c65febe9c4b15b6f69b3c37f2" not in data,
        "Original weight checksum retained")

ns = {"__name__": "offline"}
exec(compile(data, str(dst), "exec"), ns)

verify = ns["verify"]
digest = ns["digest"]
names = ns["FILES"]

def rejected(label, root):
    try:
        verify(root)
    except ValueError:
        print("Negative test PASS", label)
    else:
        raise SystemExit("STOP | Negative test failed: " + label)

with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)

    for name in names:
        (root / name).write_bytes(("test:" + name).encode())

    mf = root / "SHA256SUMS"

    manifest = "".join(
        digest(root / name) + "  " + name + "\n"
        for name in names
    )

    mf.write_text(manifest)

    env = {
        "MODEL_MANIFEST_SHA256": digest(mf),
        "MODEL_WEIGHT_SHA256": digest(root / "model.safetensors"),
    }

    with patch.dict(os.environ, env):
        verify(root)
        print("Positive test PASS")

        with patch.dict(os.environ, {"MODEL_WEIGHT_SHA256": "0" * 64}):
            rejected("wrong weight checksum", root)

        with patch.dict(os.environ, {"MODEL_MANIFEST_SHA256": "invalid"}):
            rejected("invalid manifest checksum", root)

        extra = root / "unexpected.txt"
        extra.write_text("test")
        rejected("unexpected file", root)
        extra.unlink()

        p = root / "config.json"
        saved = p.read_bytes()
        p.write_bytes(b"modified")
        rejected("modified file", root)
        p.write_bytes(saved)

        p.unlink()
        rejected("missing file", root)
        p.write_bytes(saved)

        p.unlink()
        p.symlink_to(root / "tokenizer.json")
        rejected("symbolic link", root)
        p.unlink()
        p.write_bytes(saved)

        mf.write_text(manifest + manifest.splitlines()[0] + "\n")

        with patch.dict(os.environ, {"MODEL_MANIFEST_SHA256": digest(mf)}):
            rejected("duplicate manifest entry", root)

        mf.write_text(manifest)
        verify(root)
        print("Final positive test PASS")

with dst.open("x") as f:
    f.write(data)

require(dst.read_text() == data, "Source write mismatch")

print("Original SHA256:", hashlib.sha256(src.read_bytes()).hexdigest())
print("Public SHA256:", hashlib.sha256(dst.read_bytes()).hexdigest())
print("STEP 118b.5 PASS | weight-independent inference source")
PY
