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
test -s "$runs/dpo_b2_01/DONE"
sum=$(sha256sum "$repo/out/dpo_p16v_b2_01_768.pth")
grep -Fx -- "$sum" "$runs/dpo_b2_01/SHA256SUMS" >/dev/null

df -h "$HOME"
nvidia-smi
grep -nE 'RLAIFDataset|LMForRewardModel|add_argument' trainer/{train_grpo,trainer_utils}.py dataset/lm_dataset.py
