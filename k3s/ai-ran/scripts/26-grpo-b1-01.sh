#!/usr/bin/env bash
set -euo pipefail
umask 077
export PATH="$HOME/.local/bin:$PATH"
unset PYTHONOPTIMIZE
session=mm-grpo-b1-01
run="$HOME/minimind-runs/grpo_b1_01"
name=grpo_p16v_b1_01

if tmux has-session -t "=$session" 2>/dev/null; then
  echo "Session already exists: $session"
  exit 1
fi

flock -n "$HOME/minimind-runs/train.lock" true || {
  echo "Training lock busy"
  exit 1
}

job=$(cat <<'TRAIN'
set -euo pipefail
umask 077

run=$1
name=$2

exec >>"$run/train.log" 2>&1

gpu=

finish() {
  rc=$?
  trap - EXIT

  if [[ -n "$gpu" ]]; then
    kill "$gpu" 2>/dev/null || true
    wait "$gpu" 2>/dev/null || true
  fi

  echo "Exit code: $rc"
  echo "$rc" > "$run/exit.code"
  exit "$rc"
}

trap finish EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

export LC_ALL=C.UTF-8 PATH="$HOME/.local/bin:$PATH"
export HF_HUB_OFFLINE=1 HF_DATASETS_OFFLINE=1 TOKENIZERS_PARALLELISM=false
export PYTHONDONTWRITEBYTECODE=1

runs="$HOME/minimind-runs"
repo="$HOME/minimind"
py="$HOME/.venv-minimind-train/bin/python"

data="$runs/grpo_split_linux"
deps="$runs/reward_replay/deps"
reward="$HOME/internlm2-1_8b-reward"

base="$repo/out/dpo_p16v_b2_01_768.pth"
out="$repo/out/${name}_768.pth"
ck="$repo/checkpoints/${name}_768_resume.pth"

export PYTHONPATH="$deps:$repo"
export HF_DATASETS_CACHE="$run/cache" HF_MODULES_CACHE="$run/modules"

exec 9>>"$runs/train.lock"

flock -n 9 || {
  echo "Training lock busy"
  exit 1
}

for p in "$out" "$ck" "$repo/checkpoints/${name}_768.pth"; do
  if [[ -e "$p" || -L "$p" ]]; then
    echo "Already exists: $p"
    exit 1
  fi
done

date -Is

cd "$repo/trainer"

git rev-parse HEAD | tee "$run/source.commit"

test "$(cat "$run/source.commit")" = 96de8920ad12d888fb5c1c8ab4a42065f4c2ed98

test -d "$deps"
test -x "$py"

test -s "$runs/dpo_b2_01/DONE"
sum=$(sha256sum "$repo/out/dpo_p16v_b2_01_768.pth")
grep -Fx -- "$sum" "$runs/dpo_b2_01/SHA256SUMS" >/dev/null
sha256sum "$base" > "$run/base.sha256"

sha256sum -c "$run/base.sha256"

(
  cd "$data"

  test -s DONE

  sha256sum -c SHA256SUMS

  test "$(wc -l < train.jsonl)" -eq 18521
  test "$(wc -l < validation.jsonl)" -eq 975

  cp SHA256SUMS "$run/data.sha256"
)

(
  cd "$reward"

  test "$(cat REVISION)" = 25f3593492ab4625ce00fce8c5e67802d6e702ca

  echo "ef23756eefdd5adafec225cdc3a920191f41e59a6458da54f0904229875c59ac  SHA256SUMS" |
    sha256sum -c -

  sha256sum -c SHA256SUMS
)

nvidia-smi --query-gpu=name,memory.free,temperature.gpu --format=csv

nvidia-smi --query-gpu=timestamp,memory.used,utilization.gpu,temperature.gpu,power.draw \
  --format=csv -l 10 > "$run/gpu.csv" 2> "$run/gpu.err" 9>&- &

gpu=$!

args=(
  --reward_model_path "$reward" --data_path "$data/train.jsonl"
  --from_weight dpo_p16v_b2_01 --save_dir ../out --save_weight "$name"
  --from_resume 0 --loss_type grpo --rollout_engine torch --device cuda:0
  --hidden_size 768 --num_hidden_layers 8 --use_moe 0
  --batch_size 1 --num_generations 2 --accumulation_steps 1
  --max_seq_len 768 --max_gen_len 256 --thinking_ratio 0
  --learning_rate 3e-7 --beta 0.1 --dtype bfloat16 --epochs 1
  --num_workers 0 --log_interval 10 --save_interval 256 --use_compile 0
)

printf '%s\n' "${args[@]}" > "$run/args.txt"

echo "Starting GRPO G256 | 18521 steps | 37042 responses"

"$py" -u train_grpo.py "${args[@]}"

CUDA_VISIBLE_DEVICES="" "$py" -IB - "$base" "$out" "$ck" <<'VERIFY'
import sys, torch

torch.set_num_threads(4)

base, out, ck = [
    torch.load(p, map_location="cpu", weights_only=True, mmap=True)
    for p in sys.argv[1:]
]

assert ck["epoch"] == 0 and ck["step"] == 18521
assert ck["scheduler"]["last_epoch"] == 18521
assert {float(s["step"]) for s in ck["optimizer"]["state"].values()} == {18521}
assert len(out) == 91 and base.keys() == out.keys() == ck["model"].keys()

for k, v in out.items():
    assert torch.isfinite(v).all() and torch.equal(v, ck["model"][k].to(v.dtype)), k

assert any(not torch.equal(out[k], base[k]) for k in out)

print("GRPO model and checkpoint: PASS")
VERIFY

sha256sum -c "$run/base.sha256"

(cd "$data" && sha256sum -c "$run/data.sha256")

sha256sum "$out" "$ck" | tee "$run/SHA256SUMS"

date -Is > "$run/DONE"

echo "FULL GRPO TRAINING PASS"
TRAIN
)

bash -n <<< "$job"

mkdir "$run"

tmux new-session -d -s "$session" bash -c "$job" worker "$run" "$name"

echo "Session: $session"
echo "Log: $run/train.log"

for i in $(seq 1 120); do
  if [[ -e "$run/exit.code" ]] || grep -q '/18521)' "$run/train.log" 2>/dev/null; then
    break
  fi

  tmux has-session -t "=$session" 2>/dev/null || break

  sleep 1
done

tail -n 25 "$run/train.log"

if [[ -f "$run/exit.code" ]]; then
  exit "$(cat "$run/exit.code")"
fi

tmux has-session -t "=$session"

if grep -q '/18521)' "$run/train.log"; then
  echo "GRPO TRAINING RUNNING"
else
  echo "Session active, waiting for first progress"
fi
