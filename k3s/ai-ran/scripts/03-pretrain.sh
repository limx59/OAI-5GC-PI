#!/usr/bin/env bash
set -euo pipefail

export PATH="$HOME/.local/bin:/usr/lib/wsl/lib:$PATH"

cd "$HOME/minimind"

py="$HOME/.venv-minimind-train/bin/python"

runs="$HOME/minimind-runs"

mkdir -p "$runs/logs"

exec 9>>"$runs/train.lock"

flock -n 9 || {
  echo "Another training process is active"
  exit 1
}

if tmux has-session -t '=mm-b4-01' 2>/dev/null; then
  echo "Original training session is active"
  exit 1
fi

if [ -f "$runs/full_b4_01/lock" ]; then
  exec 8>>"$runs/full_b4_01/lock"
  flock -n 8 || exit 1
fi



cd "$HOME/minimind/trainer"

data="../dataset/pretrain_t2t_mini.jsonl"

mode=${1:-}

case "$mode" in
  smoke)
    rows=32
    batch=2
    acc=4
    seq=256
    log=1
    save=16
    ;;

  pilot|b4|b8)
    rows=512
    seq=768

    case "$mode" in
      pilot) batch=2 ;;
      b4) batch=4 ;;
      b8) batch=8 ;;
    esac

    acc=$((16/batch))
    log=$((32/batch))
    save=$((512/batch))
    ;;

  full)
    rows=0
    batch=4
    acc=4
    seq=768
    log=100
    save=4096
    ;;

  *)
    echo "Usage: $0 smoke|pilot|b4|b8|full"
    exit 2
    ;;
esac

test -s "$data"

run=$(mktemp -d "$runs/${mode}_XXXXXXXX")

name="pretrain_${run##*/}"

echo "=========================================="
echo "       MiniMind Pretraining"
echo "=========================================="
echo "Start Time: $(date)"
echo "Run Directory: $run"
echo "Training Mode: $mode"
echo "Batch Size: $batch"
echo "Gradient Accumulation: $acc"
echo "Sequence Length: $seq"
echo "Epochs: 1"
echo "Precision: BF16"

if (( rows )); then
  head -n "$rows" "$data" > "$run/data.jsonl"

  data="$run/data.jsonl"

  test "$(wc -l < "$data")" -eq "$rows"
fi

echo "=== GPU Status ==="

nvidia-smi

echo "=== Start GPU Monitoring ==="

nvidia-smi \
  --query-gpu=timestamp,memory.used,utilization.gpu,temperature.gpu,power.draw,clocks.sm \
  --format=csv \
  -l 10 > "$run/gpu.csv" &

mon=$!

trap 'kill "$mon" 2>/dev/null || true' EXIT

echo "=== Start Training ==="

"$py" -u train_pretrain.py \
  --data_path "$data" \
  --save_dir "$run" \
  --save_weight "$name" \
  --from_weight none \
  --from_resume 0 \
  --device cuda:0 \
  --dtype bfloat16 \
  --hidden_size 768 \
  --num_hidden_layers 8 \
  --use_moe 0 \
  --epochs 1 \
  --batch_size "$batch" \
  --accumulation_steps "$acc" \
  --max_seq_len "$seq" \
  --learning_rate 5e-4 \
  --num_workers 0 \
  --use_compile 0 \
  --log_interval "$log" \
  --save_interval "$save" \
  2>&1 | tee -a "$run/train.log"

echo "=== Training Process Finished ==="

date

ls -lh "$run"
