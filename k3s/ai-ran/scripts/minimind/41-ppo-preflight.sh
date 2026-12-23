#!/usr/bin/env bash
set -euo pipefail

export LC_ALL=C.UTF-8
export GIT_OPTIONAL_LOCKS=0
export GIT_NO_LAZY_FETCH=1
export PATH="$HOME/.local/bin:/usr/lib/wsl/lib:$PATH"

cd "$HOME/minimind"

runs="$HOME/minimind-runs"
data="$runs/grpo_split_01_m1yXFOWW"
deps="$runs/reward_test_cOhZVVVG/deps"
py="$HOME/.venv-minimind-train/bin/python"
ppo=trainer/train_ppo.py

exec 9<"$runs/train.lock"

flock -sn 9 || {
  echo "Training lock busy"
  exit 1
}

echo "=========================================="
echo "       MiniMind PPO Preflight"
echo "=========================================="

date -Is

echo "=== Verify MiniMind Source ==="

git log -1 --oneline

test "$(git rev-parse HEAD)" = \
  96de8920ad12d888fb5c1c8ab4a42065f4c2ed98

git ls-files --error-unmatch -- "$ppo"

git diff --exit-code --name-only HEAD -- \
  model trainer dataset/lm_dataset.py

sha256sum "$ppo"

echo "=== Verify DPO Input Model ==="

echo '33bd21c127388d32bc20c2071c9055d0d64a68b1bebfcc2e2d4a5dbb87249cc8  out/dpo_p16v_b2_01_768.pth' |
  sha256sum -c -

echo "=== Verify GRPO Dataset Split ==="

(
  cd "$data"

  cmp SHA256SUMS "$runs/grpo_b1_01/data.sha256"

  sha256sum -c SHA256SUMS

  wc -l train.jsonl validation.jsonl

  test "$(wc -l < train.jsonl)" -eq 18521
  test "$(wc -l < validation.jsonl)" -eq 975
)

echo "=== Verify Reward Model ==="

(
  cd "$HOME/internlm2-1_8b-reward"

  test "$(cat REVISION)" = \
    25f3593492ab4625ce00fce8c5e67802d6e702ca

  echo 'ef23756eefdd5adafec225cdc3a920191f41e59a6458da54f0904229875c59ac  SHA256SUMS' |
    sha256sum -c -

  sha256sum -c SHA256SUMS --quiet

  echo "Reward files OK"
)

echo "=== Python Dependencies and PPO Syntax ==="

test -d "$deps"

"$py" -IB - "$deps" "$ppo" <<'PY'
import sys
from pathlib import Path
from importlib.metadata import version

sys.path.insert(0, sys.argv[1])

print("Python", sys.version.split()[0])

for name in (
    "torch",
    "transformers",
    "datasets",
    "einops",
    "sentencepiece",
    "protobuf"
):
    print(name, version(name))

p = Path(sys.argv[2])

compile(p.read_bytes(), str(p), "exec")

print("PPO syntax OK")
PY

echo "=== PPO Arguments and Model Initialization ==="

grep -nE '^(from |import )|add_argument|init_model|from_weight|load_state_dict|Critic|[Cc]heckpoint|torch.save|\.step\(' "$ppo"

echo "=== GPU Status ==="

nvidia-smi --query-gpu=name,driver_version,memory.total,memory.free,utilization.gpu --format=csv

echo "=== Disk Space ==="

df -h "$runs"

echo "=========================================="
echo "STEP 41 STATIC CHECK PASS"
echo "=========================================="
