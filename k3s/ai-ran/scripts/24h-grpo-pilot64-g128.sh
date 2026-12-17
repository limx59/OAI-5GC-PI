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
test -s "$runs/dpo_b2_01/DONE"
sum=$(sha256sum "$repo/out/dpo_p16v_b2_01_768.pth")
grep -Fx -- "$sum" "$runs/dpo_b2_01/SHA256SUMS" >/dev/null

(cd "$reward"
test "$(cat REVISION)" = 25f3593492ab4625ce00fce8c5e67802d6e702ca
echo "ef23756eefdd5adafec225cdc3a920191f41e59a6458da54f0904229875c59ac  SHA256SUMS" | sha256sum -c -
sha256sum -c SHA256SUMS)

test -d "$deps"

sample="$runs/rlaif_clean/pilot.jsonl"

test "$(grep -c '[^[:space:]]' "$sample")" = 64

job="$runs/grpo_g128"
mkdir "$job"
cp "$sample" "$job/"
echo "Run: $job"
mkdir "$job"/{trainer,out,checkpoints}
ln -s "$repo/model" "$job/model"
export HF_DATASETS_CACHE="$job/cache"
export HF_MODULES_CACHE="$job/modules"
cd "$job/trainer"

cp --reflink=auto "$repo/out/dpo_p16v_b2_01_768.pth" ../out/

"$py" -u "$repo/trainer/train_grpo.py"  --save_dir ../out --save_weight trial --from_resume 0 --device cuda:0 --hidden_size 768 --num_hidden_layers 8 --use_moe 0 --dtype bfloat16 --epochs 1 --num_workers 0 --log_interval 1 --use_compile 0  --reward_model_path "$reward" --data_path "$sample" --from_weight dpo_p16v_b2_01 --loss_type grpo --rollout_engine torch --batch_size 1 --num_generations 2 --accumulation_steps 1 --max_seq_len 768 --max_gen_len 128 --thinking_ratio 0 --learning_rate 3e-7 --beta 0.1 --save_interval 64 2>&1 | tee ../train.log
