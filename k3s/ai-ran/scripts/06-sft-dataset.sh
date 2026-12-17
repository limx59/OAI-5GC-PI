#!/usr/bin/env bash
set -euo pipefail
umask 077
export PATH="$HOME/.local/bin:$PATH"
unset PYTHONOPTIMIZE
exec "$HOME/.venv-minimind-train/bin/python" -u - "$@" <<'PY'

from pathlib import Path
import hashlib,json,os,sys,subprocess as sp,random,tempfile,fcntl,math,shutil

root = Path.home()/"minimind"
runs = Path.home()/"minimind-runs"

runs.mkdir(exist_ok=True)

os.chdir(root/"trainer")
sys.path.insert(0,str(root))

os.environ.update(
    HF_HUB_OFFLINE="1",
    TOKENIZERS_PARALLELISM="false",
    PYTHONDONTWRITEBYTECODE="1"
)

def check(ok,msg):
    if not ok:
        raise SystemExit(str(msg))

def sha(p):
    with p.open("rb") as f:
        return hashlib.file_digest(f,"sha256").hexdigest()

def lock_gpu():
    global lock
    lock = (runs/"train.lock").open("a")
    fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
filename='sft_t2t_mini.jsonl'
digest='abb1e76b2056e14728beb78db96b7b3c491a0bef1ed3e34a9b381b28f29fa518'

src = root/"dataset"/filename

if not os.path.lexists(src):
    url = "https://huggingface.co/datasets/jingyaogong/minimind_dataset/resolve/main/"

    with tempfile.NamedTemporaryFile(dir=src.parent) as tmp:
        sp.run(
            ["curl","-fL","--retry","5","-o",tmp.name,url+filename],
            check=True
        )

        check(sha(Path(tmp.name))==digest,"Download checksum failed")

        os.link(tmp.name,src)

check(sha(src)==digest,"Dataset SHA256 failed")

with src.open("rb") as f:
    print("Verified",src,"Rows",sum(1 for _ in f))

PY
