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

exec 9>>"$runs/train.lock"
flock -n 9 || { echo "Training lock busy"; exit 1; }
if tmux has-session -t '=mm-grpo-b1-01' 2>/dev/null; then exit 1; fi
nvidia-smi
uv --version
"$py" -Bu - <<'PYCODE'

import torch,transformers

print(torch.__version__)
print(transformers.__version__)
print(torch.cuda.get_device_name())

assert torch.cuda.is_bf16_supported()

x=torch.randn(128,128,device="cuda",requires_grad=True)

with torch.autocast("cuda",dtype=torch.bfloat16):
    y=x@x

y.float().mean().backward()

assert torch.isfinite(x.grad).all()

print("BF16 PASS")
PYCODE
