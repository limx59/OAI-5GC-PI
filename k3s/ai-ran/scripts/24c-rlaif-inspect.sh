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
export SRC="$runs/rlaif_raw/rlaif.jsonl"
echo "8c6634db971fa34b0217f7db4f7c30684f57d20bbb771eb717f1b5aeacb089ba  $SRC" | sha256sum -c -
"$py" -Bu - <<'PYCODE'

import json,os,hashlib,tempfile
from pathlib import Path

rows=[
    r for r in Path(os.environ["SRC"]).read_bytes().splitlines()
    if r.strip()
]

bad={}

for i,r in enumerate(rows):
    c=json.loads(r)["conversations"]

    assert len(c)>=2 and c[-1]["role"]=="assistant"

    if c[-2]["role"]=="assistant":
        bad[i]="assistant_tail"
    elif c[-2]["role"]!="user":
        raise ValueError(i)
    elif not c[-2]["content"].strip():
        bad[i]="empty_user"

print("Records",len(rows))
print("Unexpected records",bad)

assert len(rows)==19502

assert any(
    [i+k for i in bad]==[3332,3987,5013,5534,12338,14344]
    for k in (0,1)
)
PYCODE
