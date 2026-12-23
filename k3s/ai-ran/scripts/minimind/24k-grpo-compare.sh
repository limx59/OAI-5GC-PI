#!/usr/bin/env bash
set -euo pipefail
umask 077
export PATH="$HOME/.local/bin:$PATH"
unset PYTHONOPTIMIZE
repo="$HOME/minimind"
runs="$HOME/minimind-runs"
py="$HOME/.venv-minimind-train/bin/python"

for cap in 128 256 512; do
    d="$runs/grpo_g$cap"

    cmp "$runs/grpo_g128/pilot.jsonl" "$d/pilot.jsonl"

    echo "G$cap"

    grep 'Avg Response Len' "$d/train.log" | tail -3
done
