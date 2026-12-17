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
test -s "$runs/sft_b4_01/DONE"
sum=$(sha256sum "$repo/out/sft_p16v_b4_01_768.pth")
grep -Fx -- "$sum" "$runs/sft_b4_01/SHA256SUMS" >/dev/null

echo "abb1e76b2056e14728beb78db96b7b3c491a0bef1ed3e34a9b381b28f29fa518  dataset/sft_t2t_mini.jsonl" | sha256sum -c -
df -h "$HOME"
nvidia-smi
