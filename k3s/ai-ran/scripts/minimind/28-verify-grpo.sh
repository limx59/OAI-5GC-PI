#!/usr/bin/env bash
set -euo pipefail

export LC_ALL=C.UTF-8
export CUDA_VISIBLE_DEVICES=""
export HF_HUB_OFFLINE=1

runs="$HOME/minimind-runs"
run="$runs/grpo_b1_01"
data="$runs/grpo_split_01_m1yXFOWW"

cd "$HOME/minimind"

out="$PWD/out/grpo_p16v_b1_01_768.pth"
ck="$PWD/checkpoints/grpo_p16v_b1_01_768_resume.pth"

exec 9<"$runs/train.lock"

flock -sn 9 || {
  echo "Training lock busy"
  exit 1
}

echo "=========================================="
echo "       MiniMind GRPO Verification"
echo "=========================================="

echo "=== Training completion ==="

test -s "$run/DONE"

cat "$run/DONE"

test "$(cat "$run/exit.code")" = 0

grep -Fx 'GRPO model and checkpoint: PASS' "$run/train.log"

grep -Fx 'FULL GRPO TRAINING PASS' "$run/train.log"

echo "=== Model and checkpoint SHA256 ==="

sha256sum "$out" "$ck" | cmp - "$run/SHA256SUMS"

grep -Fxq "e7d96f7f65cf223403ee7fc833f238b6fe2663563cc5375ddf586cc06ef02d17  $ck" "$run/SHA256SUMS"

cat "$run/SHA256SUMS"

echo "=== Original DPO model ==="

sha256sum -c "$run/base.sha256"

echo "=== Original GRPO split ==="

(
  cd "$data"

  sha256sum -c "$run/data.sha256"

  wc -l train.jsonl validation.jsonl

  test "$(wc -l < train.jsonl)" -eq 18521

  test "$(wc -l < validation.jsonl)" -eq 975
)

echo "=== CPU inference smoke test ==="

test "$(git rev-parse HEAD)" = "$(cat "$run/source.commit")"

"$HOME/.venv-minimind-train/bin/python" -IBu - "$out" <<'PY'
import sys, torch
from pathlib import Path

sys.path.insert(0, str(Path.cwd()))

from model.model_minimind import MiniMindConfig, MiniMindForCausalLM

torch.set_num_threads(4)

cfg = MiniMindConfig(
    hidden_size=768,
    num_hidden_layers=8,
    use_moe=False
)

model = MiniMindForCausalLM(cfg).eval()

weights = torch.load(
    sys.argv[1],
    map_location="cpu",
    weights_only=True,
    mmap=True
)

model.load_state_dict(weights, strict=True)

print("Tensors:", len(weights))
print("Parameters:", sum(p.numel() for p in model.parameters()))

with torch.inference_mode():
    z = model(torch.tensor([[1968, 294]])).logits

print("Logits:", tuple(z.shape))

if len(weights) != 91 or tuple(z.shape) != (1, 2, 6400) or not torch.isfinite(z).all():
    raise SystemExit("Model check failed")

print("==========================================")
print("GRPO ARTIFACT VERIFICATION PASS")
print("==========================================")
PY
