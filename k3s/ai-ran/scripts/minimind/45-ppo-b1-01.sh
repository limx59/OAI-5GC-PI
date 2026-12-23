#!/usr/bin/env bash
set -euo pipefail
umask 077

session=mm-ppo-b1-01
run="$HOME/minimind-runs/ppo_b1_01"

command -v tmux

if tmux has-session -t "=$session" 2>/dev/null || [[ -e "$run" || -L "$run" ]]; then
  echo "Existing session or run. Nothing overwritten: $run"
  exit 1
fi

flock -n "$HOME/minimind-runs/train.lock" true || {
  echo "GPU busy"
  exit 1
}

job=$(cat <<'JOB'
set -euo pipefail
umask 077

run=$1

cd "$run"

exec >>train.log 2>&1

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

runs="$HOME/minimind-runs"
repo="$HOME/minimind"
data="$runs/grpo_split_01_m1yXFOWW"
reward="$HOME/internlm2-1_8b-reward"
deps="$runs/reward_test_cOhZVVVG/deps"
py="$HOME/.venv-minimind-train/bin/python"

base=out/dpo_p16v_b2_01_768.pth
out=out/ppo_p16v_b1_01_768.pth
ck=checkpoints/ppo_p16v_b1_01_768_resume.pth

exec 9<"$runs/train.lock"

flock -n 9 || {
  echo "GPU lock busy"
  exit 1
}

export LC_ALL=C.UTF-8
export PATH="$HOME/.local/bin:/usr/lib/wsl/lib:$PATH"
export HF_HUB_OFFLINE=1
export HF_DATASETS_OFFLINE=1
export TOKENIZERS_PARALLELISM=false
export PYTHONDONTWRITEBYTECODE=1
export PYTHONPATH="$deps:$repo"
export CUDA_VISIBLE_DEVICES=0
export HF_DATASETS_CACHE="$run/cache"
export HF_MODULES_CACHE="$run/modules"

unset RANK LOCAL_RANK WORLD_SIZE PYTHONOPTIMIZE

echo "=========================================="
echo "       MiniMind Full PPO G256"
echo "=========================================="

date -Is

echo "=== Verify MiniMind Source ==="

test -d "$deps"
test -x "$py"

git -C "$repo" rev-parse HEAD | tee source.commit

test "$(cat source.commit)" = \
  96de8920ad12d888fb5c1c8ab4a42065f4c2ed98

git -C "$repo" diff --quiet HEAD -- \
  model trainer dataset/lm_dataset.py

echo "=== Prepare Isolated Training Directory ==="

mkdir trainer out checkpoints

ln -s "$repo/model" model

cp "$repo/trainer/train_ppo.py" trainer/
cp "$repo/$base" out/

echo "=== Verify DPO Model ==="

sha=33bd21c127388d32bc20c2071c9055d0d64a68b1bebfcc2e2d4a5dbb87249cc8

printf '%s  %s\n' \
  "$sha" "$repo/$base" \
  "$sha" "$base" > base.sha256

sha256sum -c base.sha256

echo 'd7d361e8e23921efdf7004bf9366cb56e100fab14708bccd16897fbeee64f72f  trainer/train_ppo.py' |
  sha256sum -c -

echo "=== Verify GRPO Training Dataset ==="

cp "$runs/grpo_b1_01/data.sha256" data.sha256

(
  cd "$data"

  sha256sum --strict -c "$run/data.sha256"

  test "$(wc -l < train.jsonl)" -eq 18521
  test "$(wc -l < validation.jsonl)" -eq 975
)

echo "=== Verify Reward Model ==="

(
  cd "$reward"

  test "$(cat REVISION)" = \
    25f3593492ab4625ce00fce8c5e67802d6e702ca

  echo 'ef23756eefdd5adafec225cdc3a920191f41e59a6458da54f0904229875c59ac  SHA256SUMS' |
    sha256sum -c -

  sha256sum --quiet --strict -c SHA256SUMS
)

echo "=== Disk Space ==="

df -h .

echo "=== GPU Status ==="

nvidia-smi \
  --query-gpu=name,memory.free,temperature.gpu \
  --format=csv

echo "=== Start GPU Monitoring ==="

nvidia-smi \
  --query-gpu=timestamp,memory.used,utilization.gpu,temperature.gpu,power.draw \
  --format=csv -l 10 >gpu.csv 2>gpu.err 9>&- &

gpu=$!

args=(
  --reward_model_path "$reward"
  --data_path "$data/train.jsonl"
  --from_weight dpo_p16v_b2_01
  --from_resume 0
  --save_weight ppo_p16v_b1_01
  --save_dir ../out
  --hidden_size 768
  --num_hidden_layers 8
  --use_moe 0
  --device cuda:0
  --dtype bfloat16
  --rollout_engine torch
  --batch_size 1
  --mini_batch_size 1
  --accumulation_steps 1
  --ppo_update_iters 2
  --epochs 1
  --num_workers 0
  --use_compile 0
  --max_seq_len 768
  --max_gen_len 256
  --thinking_ratio 0
  --learning_rate 3e-7
  --critic_learning_rate 5e-7
  --log_interval 1
  --save_interval 256
)

printf '%s\n' "${args[@]}" > args.txt

echo "=========================================="
echo "       Start Full PPO Training"
echo "=========================================="
echo "Training prompts: 18521"
echo "Validation prompts: 975"
echo "Maximum optimizer updates: 37042"
echo "Checkpoint interval: 256"
echo "Run directory: $run"

cd trainer

"$py" -Bu - "${args[@]}" <<'TRAIN'
import sys
import json
import time
import torch

from pathlib import Path

assert torch.cuda.is_available()
assert torch.cuda.is_bf16_supported()

print("GPU:",torch.cuda.get_device_name(0))
print("PyTorch:",torch.__version__)
print("CUDA:",torch.version.cuda)

p = Path("train_ppo.py")

sys.argv[0] = p.name

lines = p.read_text().splitlines(True)

i, = [
    i for i,x in enumerate(lines)
    if "Logger(" in x and "Epoch:[" in x
]

pad = lines[i][:len(lines[i])-len(lines[i].lstrip())]

lines.insert(
    i,
    pad+"_record(step,has_eos.item(),resp_lengths.item(),stop_ppo,log_count,reward_val,approx_kl_val,clipfrac_val,critic_loss_val)\n"
)

with open("../metrics.jsonl","x",buffering=1) as fp:

    def record(step,eos,length,stop,updates,reward,kl,clip,critic):

        row = dict(
            step=step,
            eos=eos,
            length=length,
            stop=stop,
            updates=updates,
            reward=reward,
            kl=kl,
            clip=clip,
            critic=critic,
            time=time.time()
        )

        fp.write(json.dumps(row,allow_nan=False)+"\n")

    exec(
        compile("".join(lines),str(p),"exec"),
        dict(
            __name__="__main__",
            __file__=str(p.resolve()),
            _record=record
        )
    )

print("Peak reserved MiB:",torch.cuda.max_memory_reserved()/2**20)
TRAIN

cd "$run"

echo "=== Verify PPO Model and Checkpoint ==="

CUDA_VISIBLE_DEVICES="" "$py" -IB - "$base" "$out" "$ck" <<'VERIFY'
import sys
import torch
import json

torch.set_num_threads(4)

rows = [json.loads(x) for x in open("metrics.jsonl")]

assert [r["step"] for r in rows] == list(range(1,18522))

assert all(
    0 < r["length"] <= 256 and
    (r["updates"] == 2 or (r["updates"] == 1 and r["stop"]))
    for r in rows
)

n = sum(r["updates"] for r in rows)

print("Training steps:",len(rows))
print("KL stops:",sum(r["stop"] for r in rows))
print("Optimizer steps:",n)

base,out,ck = [
    torch.load(
        p,
        map_location="cpu",
        weights_only=True,
        mmap=True
    )
    for p in sys.argv[1:]
]

assert (ck["epoch"],ck["step"]) == (0,18521)

assert len(out)==91
assert base.keys()==out.keys()==ck["model"].keys()
assert len(ck["critic_model"])==93

assert all(
    torch.isfinite(v).all() and
    torch.equal(v,ck["model"][k].half())
    for k,v in out.items()
)

assert any(
    not torch.equal(v,base[k])
    for k,v in out.items()
)

for prefix in ("","critic_"):

    states = ck[prefix+"optimizer"]["state"].values()

    assert {float(s["step"]) for s in states} == {n}

    assert ck[prefix+"scheduler"]["last_epoch"] == n

    assert all(
        torch.isfinite(v).all()
        for v in ck[prefix+"model"].values()
    )

    assert all(
        torch.isfinite(s[k]).all()
        for s in states
        for k in ("exp_avg","exp_avg_sq")
    )

print("Actor and Critic checks PASS")
VERIFY

echo "=== Verify Original Inputs ==="

sha256sum -c base.sha256

(
  cd "$data"
  sha256sum -c "$run/data.sha256"
)

echo "=== Generate SHA256 Checksums ==="

sha256sum \
  "$out" \
  "$ck" \
  args.txt \
  metrics.jsonl \
  trainer/train_ppo.py \
  source.commit \
  data.sha256 \
  base.sha256 |
  tee SHA256SUMS

date -Is > DONE

echo "=========================================="
echo "FULL PPO TRAINING PASS"
echo "=========================================="
JOB
)

bash -n <<< "$job"

mkdir "$run"

tmux new-session -d -s "$session" \
  bash -c "$job" worker "$run"

echo "Session: $session"
echo "Log: $run/train.log"

echo "=== Waiting for Initial Training Progress ==="

for i in {1..120}; do

  [[ -f "$run/exit.code" ]] && break

  grep -q '/18521)' "$run/train.log" 2>/dev/null && break

  tmux has-session -t "=$session" 2>/dev/null || break

  sleep 1
done

tail -n 30 "$run/train.log"

if [[ -s "$run/exit.code" ]]; then
  exit "$(cat "$run/exit.code")"
fi

tmux has-session -t "=$session"

if grep -q '/18521)' "$run/train.log"; then
  echo "=========================================="
  echo "PPO TRAINING RUNNING"
  echo "=========================================="
else
  echo "Session active, first step pending"
fi

