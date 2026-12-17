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

check(
    len(sys.argv)==2 and Path(sys.argv[1]).is_absolute(),
    "Supply absolute DPO split directory"
)

folder=Path(sys.argv[1])

sp.run(
    ["sha256sum","-c","SHA256SUMS"],
    cwd=folder,
    check=True
)

data=folder/"train.jsonl"

count=json.loads(
    (folder/"split.json").read_text()
)["train_pairs"]

with data.open("rb") as f:
    check(
        sum(1 for _ in f)==count and count>0,
        "Bad train count"
    )
prefix="dpo_p16v_b2_01"
total=(count+1)//2
acc=2
lock_gpu()

import torch

torch.set_num_threads(4)

weight=root/"out"/(prefix+"_768.pth")
ck=root/"checkpoints"/(prefix+"_768_resume.pth")

def load(p):
    return torch.load(
        p,
        map_location="cpu",
        weights_only=True,
        mmap=True
    )

def verify(partial=False):
    c=load(ck)

    step=int(c["step"])

    check(
        c["epoch"]==0 and c.get("world_size",1)==1,
        "Unexpected checkpoint"
    )

    check(
        (0<step<total and step%acc==0)
        if partial else step==total,
        "Unexpected step"
    )

    updates={
        int(v["step"])
        for v in c["optimizer"]["state"].values()
    }

    check(
        updates=={math.ceil(step/acc)},
        "Optimizer mismatch"
    )

    m=c["model"]

    check(
        len(m)==91 and all(
            torch.isfinite(v).all() for v in m.values()
        ),
        "Invalid checkpoint"
    )

    if not partial:
        w=load(weight)

        check(
            w.keys()==m.keys() and all(
                torch.isfinite(v).all()
                and torch.equal(v,m[k].half())
                for k,v in w.items()
            ),
            "Weight mismatch"
        )

    print("Step",step,"Updates",updates,"PASS")
verify()

PY
