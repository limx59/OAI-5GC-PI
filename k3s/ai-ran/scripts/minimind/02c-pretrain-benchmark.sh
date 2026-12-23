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
data="$repo/dataset/pretrain_t2t_mini.jsonl"

echo "6dd6716c84ab36897bdbfc7f88e04f4441c48c1ab7ecee88ce0b0e7d4685560c  $data" | sha256sum -c -
for bs in 4 8 8 4 4 8; do

job=$(mktemp -d "$runs/replay_XXXXXXXX")
echo "Run: $job"
mkdir "$job"/{trainer,out,checkpoints}
ln -s "$repo/model" "$job/model"
export HF_DATASETS_CACHE="$job/cache"
export HF_MODULES_CACHE="$job/modules"
cd "$job/trainer"

head -n 512 "$data" > ../data.jsonl

echo "Batch $bs"

time "$py" -u "$repo/trainer/train_pretrain.py"  --save_dir ../out --save_weight trial --from_resume 0 --device cuda:0 --hidden_size 768 --num_hidden_layers 8 --use_moe 0 --dtype bfloat16 --epochs 1 --num_workers 0 --log_interval 1 --use_compile 0  --from_weight none --data_path ../data.jsonl --batch_size "$bs" --accumulation_steps $((16/bs)) --max_seq_len 768 --learning_rate 5e-4 --save_interval $((512/bs)) 2>&1 | tee ../train.log
done
