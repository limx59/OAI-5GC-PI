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
uptime
tmux ls || true
tail -n 10 "$runs/full_b4_01/train.log"
tail -n 3 "$runs/full_b4_01/gpu.csv" || true
export CK="$repo/checkpoints/pretrain_p16v_b4_01_768_resume.pth"
"$py" -Bu - <<'PYCODE'

import torch,os

c=torch.load(
    os.environ["CK"],
    map_location="cpu",
    weights_only=True,
    mmap=True
)

print("Epoch",c["epoch"])
print("Step",c["step"])
print("Tensors",len(c["model"]))
print("Updates",{
    int(v["step"])
    for v in c["optimizer"]["state"].values()
    if "step" in v
})
PYCODE
