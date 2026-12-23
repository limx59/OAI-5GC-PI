#!/usr/bin/env bash
set -euo pipefail
umask 077
export PATH="$HOME/.local/bin:$PATH"
unset PYTHONOPTIMIZE
export LC_ALL=C.UTF-8 HF_HUB_OFFLINE=1 HF_DATASETS_OFFLINE=1
export PYTHONDONTWRITEBYTECODE=1 TOKENIZERS_PARALLELISM=false
repo="$HOME/minimind"
runs="$HOME/minimind-runs"
py="$HOME/.venv-minimind-train/bin/python"
reward="$HOME/internlm2-1_8b-reward"
deps="$runs/reward_replay/deps"
export PYTHONPATH="$deps:$repo:$repo/trainer"
cd "$repo"
"$py" -Bu - <<'PYCODE'

import time,re,pathlib

p=pathlib.Path.home()/"minimind-runs/full_b4_01/train.log"

def read():
    return map(int,re.findall(r"Epoch:\[1/1\]\((\d+)/(\d+)\)",p.read_text())[-1])

a,n=read()
print(a,n)

if a<n:
    t=time.monotonic()
    time.sleep(180)
    z,m=read()
    assert m==n and z>a
    print("Samples/s",4*(z-a)/(time.monotonic()-t))
PYCODE
