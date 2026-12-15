#!/usr/bin/env bash
set -eu

export PATH="/usr/lib/wsl/lib:$PATH"

run="$HOME/minimind-runs/full_b4_01"

echo "=== Current Time ==="

date

echo "=== Training Progress ==="

tail -n 10 "$run/train.log"

echo "=== GPU Monitoring History ==="

tail -n 10 "$run/gpu.csv"

echo "=== Current GPU Status ==="

nvidia-smi

echo "=== GPU Performance Metrics ==="

nvidia-smi \
  --query-gpu=temperature.gpu,power.draw,power.limit,utilization.gpu,memory.used,memory.total,pstate,clocks.sm \
  --format=csv

echo "=== Latest Checkpoint ==="

ls -lh \
  "$HOME/minimind/checkpoints/pretrain_p16v_b4_01_768_resume.pth" \
  || true

echo "=== Model Weights ==="

ls -lh \
  "$HOME/minimind/out/pretrain_p16v_b4_01_768.pth" \
  || true

echo "=== Disk Space ==="

df -h "$HOME"

echo "=== Training Sessions ==="

tmux ls || true
