#!/usr/bin/env bash
set -euo pipefail
umask 077

export LC_ALL=C.UTF-8
export HF_HUB_OFFLINE=1
export HF_DATASETS_OFFLINE=1
export TOKENIZERS_PARALLELISM=false
export PYTHONDONTWRITEBYTECODE=1
export PATH="$HOME/.local/bin:/usr/lib/wsl/lib:$PATH"
export CUDA_VISIBLE_DEVICES=0

unset RANK LOCAL_RANK WORLD_SIZE PYTHONOPTIMIZE

repo="$HOME/minimind"
runs="$HOME/minimind-runs"
data="$runs/grpo_split_01_m1yXFOWW"
deps="$runs/reward_test_cOhZVVVG/deps"
reward="$HOME/internlm2-1_8b-reward"
py="$HOME/.venv-minimind-train/bin/python"

base=out/dpo_p16v_b2_01_768.pth
sha=33bd21c127388d32bc20c2071c9055d0d64a68b1bebfcc2e2d4a5dbb87249cc8

exec 9<"$runs/train.lock"

flock -n 9 || {
  echo "Training lock busy"
  exit 1
}

echo "=========================================="
echo "       MiniMind PPO Smoke Test 4"
echo "=========================================="

echo "Start Time: $(date)"

cd "$repo"

test -x "$py"
test -d "$deps"

echo "=== Verify MiniMind Source ==="

test "$(git rev-parse HEAD)" = \
  96de8920ad12d888fb5c1c8ab4a42065f4c2ed98

git diff --exit-code --name-only HEAD -- \
  model trainer dataset/lm_dataset.py

echo 'd7d361e8e23921efdf7004bf9366cb56e100fab14708bccd16897fbeee64f72f  trainer/train_ppo.py' |
  sha256sum -c -

echo "=== Verify DPO Model ==="

echo "$sha  $base" | sha256sum -c -

echo "=== Verify Training Dataset ==="

(
  cd "$data"
  sha256sum -c "$runs/grpo_b1_01/data.sha256"
)

echo "=== Verify Reward Model ==="

(
  cd "$reward"

  test "$(cat REVISION)" = \
    25f3593492ab4625ce00fce8c5e67802d6e702ca

  echo 'ef23756eefdd5adafec225cdc3a920191f41e59a6458da54f0904229875c59ac  SHA256SUMS' |
    sha256sum -c -

  sha256sum --quiet -c SHA256SUMS

  echo "Reward model verification: PASS"
)

echo "=== Prepare Isolated Training Directory ==="

run=$(mktemp -d "$runs/ppo_smoke4_XXXXXXXX")

echo "P16v run: $run"

git rev-parse HEAD > "$run/source.commit"

mkdir "$run"/{trainer,out,checkpoints}

cp trainer/train_ppo.py "$run/trainer/"

cp --reflink=auto "$base" "$run/out/"

ln -s "$repo/model" "$run/model"

export PYTHONPATH="$deps:$repo"
export HF_DATASETS_CACHE="$run/cache"
export HF_MODULES_CACHE="$run/modules"

cd "$run"

echo "$sha  $base" | sha256sum -c -

echo "=== Select Four Training Samples ==="

sed -n '1p;1001p;5001p;15001p;15001q' \
  "$data/train.jsonl" > smoke.jsonl

test "$(wc -l < smoke.jsonl)" -eq 4

wc -l smoke.jsonl

echo "=== Initial GPU Status ==="

nvidia-smi --query-gpu=name,memory.free,utilization.gpu --format=csv

echo "=========================================="
echo "       Start PPO Smoke Training"
echo "=========================================="

cd trainer

"$py" -Bu - "$reward" <<'TRAIN' 2>&1 | tee ../train.log
import runpy
import sys
import time
import torch

if not torch.cuda.is_available() or not torch.cuda.is_bf16_supported():
    raise SystemExit("CUDA BF16 required")

print("GPU:", torch.cuda.get_device_name(0))
print("PyTorch:", torch.__version__)
print("CUDA:", torch.version.cuda)

sys.argv = [
    "train_ppo.py",
    "--reward_model_path", sys.argv[1]
] + """
--from_weight dpo_p16v_b2_01
--from_resume 0
--save_weight ppo_smoke4
--save_dir ../out
--data_path ../smoke.jsonl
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
--max_gen_len 128
--thinking_ratio 0
--learning_rate 3e-7
--critic_learning_rate 5e-7
--log_interval 1
--save_interval 4
--debug_log_ratio
""".split()

print("Arguments:", *sys.argv)

t = time.monotonic()

torch.cuda.reset_peak_memory_stats()

try:
    runpy.run_path(sys.argv[0], run_name="__main__")
finally:
    print("=== PPO Training Performance ===")
    print("Seconds:", round(time.monotonic()-t, 2))
    print("Peak allocated MiB:",
          round(torch.cuda.max_memory_allocated()/2**20, 1))
    print("Peak reserved MiB:",
          round(torch.cuda.max_memory_reserved()/2**20, 1))
TRAIN

cd "$run"

echo "=== Verify PPO Model and Checkpoint ==="

out=out/ppo_smoke4_768.pth
ck=checkpoints/ppo_smoke4_768_resume.pth

CUDA_VISIBLE_DEVICES="" "$py" -IBu - "$base" "$out" "$ck" <<'VERIFY'
import re
import sys
import torch

from pathlib import Path

torch.set_num_threads(4)

base, out, ck = [
    torch.load(
        p,
        map_location="cpu",
        weights_only=True,
        mmap=True
    )
    for p in sys.argv[1:]
]

print("Checkpoint keys:", sorted(ck))
print("Checkpoint epoch:", ck["epoch"])
print("Checkpoint step:", ck["step"])
print("Actor tensors:", len(out))
print("Critic tensors:", len(ck["critic_model"]))

assert (ck["epoch"], ck["step"]) == (0, 4)

assert "value_head.weight" in ck["critic_model"], \
    "Missing Critic value head"

assert len(out) == 91
assert base.keys() == out.keys() == ck["model"].keys()

assert all(
    torch.isfinite(v).all()
    and torch.equal(v, ck["model"][k].half())
    for k, v in out.items()
), "Actor export mismatch"

print(
    "Changed FP16 export tensors:",
    sum(not torch.equal(out[k], base[k]) for k in out)
)

for prefix in ("", "critic_"):
    tag = "Critic" if prefix else "Actor"

    model = ck[prefix+"model"]

    states = list(
        ck[prefix+"optimizer"]["state"].values()
    )

    steps = {int(s["step"]) for s in states}

    epoch = ck[prefix+"scheduler"]["last_epoch"]

    changed = sum(
        not torch.equal(model[k].float(), base[k].float())
        for k in base.keys() & model.keys()
    )

    print(tag, "optimizer steps:", steps)
    print(tag, "scheduler:", epoch)
    print(tag, "changed tensors:", changed)

    assert steps == {8} and epoch == 8, \
        tag+" update count: review KL and logs"

    assert changed and all(
        torch.isfinite(v).all()
        for v in model.values()
    ), tag

    assert all(
        torch.isfinite(s[k]).all()
        for s in states
        for k in ("exp_avg","exp_avg_sq")
    ), tag+" optimizer"

    assert any(
        s["exp_avg"].count_nonzero().item()
        for s in states
    ), tag+" no gradient"

    print(tag, "validation: PASS")

log = Path("train.log").read_text()

assert not re.search(
    r"\b(?:nan|inf|infinity)\b", log, re.I
), "Non-finite training log"

print("Actor and Critic checks PASS")
VERIFY

echo "=== Verify Original DPO Model ==="

echo "$sha  $repo/$base" | sha256sum -c -

echo "=== Generate SHA256 Checksums ==="

sha256sum \
  smoke.jsonl \
  trainer/train_ppo.py \
  source.commit \
  train.log \
  "$out" \
  "$ck" > SHA256SUMS

sha256sum -c SHA256SUMS

echo "=== Training Files ==="

ls -lh out/ checkpoints/

echo "=== Available Disk Space ==="

df -h "$HOME"

date -Is > DONE

echo "=========================================="
echo "PPO SMOKE 4 PASS"
echo "=========================================="

echo "P16v run: $run"
echo "End Time: $(date)"
