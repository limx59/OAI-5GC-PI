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


test ! -e "$HOME/.venv-minimind-train"

echo "=== Create Python Environment ==="

export PATH="$HOME/.local/bin:$PATH"

venv="$HOME/.venv-minimind-train"

uv venv --no-project --python 3.11 "$venv"

printf "p16v-train-v1\n" > "$venv/.p16v-train"

"$venv/bin/python" --version

cat "$venv/pyvenv.cfg"

mkdir -p "$HOME/minimind-runs/logs"

echo "=== Install PyTorch ==="

export PATH="$HOME/.local/bin:/usr/lib/wsl/lib:$PATH"

py="$HOME/.venv-minimind-train/bin/python"

log="$HOME/minimind-runs/logs/pytorch-install.log"

uv pip install \
  --python "$py" \
  --torch-backend=cu126 \
  "torch==2.6.0+cu126" \
  "numpy==1.26.4" \
  2>&1 | tee -a "$log"

uv pip check --python "$py"

echo "=== CUDA Training Test ==="

"$py" - <<'PY'
import torch
import numpy as np

print("PyTorch:", torch.__version__)
print("NumPy:", np.__version__)
print("CUDA Runtime:", torch.version.cuda)
print("CUDA Available:", torch.cuda.is_available())

assert torch.cuda.is_available()

print("GPU:", torch.cuda.get_device_name(0))
print("GPU Count:", torch.cuda.device_count())
print("Compute Capability:", torch.cuda.get_device_capability(0))
print("BF16 Supported:", torch.cuda.is_bf16_supported())

dtype = (
    torch.bfloat16
    if torch.cuda.is_bf16_supported()
    else torch.float16
)

x = torch.randn(
    1024,
    1024,
    device="cuda",
    requires_grad=True
)

with torch.autocast(device_type="cuda", dtype=dtype):
    y = x @ x.T / 32

loss = y.float().square().mean()

loss.backward()

torch.cuda.synchronize()

assert torch.isfinite(loss)
assert torch.isfinite(x.grad).all()

print("Loss:", loss.item())
print("CUDA TRAINING TEST: PASS")
PY

echo "=== Install MiniMind Dependencies ==="

export PATH="$HOME/.local/bin:/usr/lib/wsl/lib:$PATH"

cd "$HOME/minimind"

py="$HOME/.venv-minimind-train/bin/python"

log="$HOME/minimind-runs/logs/minimind-dependencies.log"

uv pip install \
  --python "$py" \
  "numpy==1.26.4" \
  "transformers==4.57.6" \
  "datasets==3.6.0" \
  "pyarrow==20.0.0" \
  "jinja2==3.1.6" \
  2>&1 | tee -a "$log"

uv pip check --python "$py"

echo "=== Model Initialization ==="

"$py" - <<'PY'
from transformers import AutoTokenizer

tokenizer = AutoTokenizer.from_pretrained(
    "./model",
    local_files_only=True
)

print("Vocabulary Size:", len(tokenizer))

text = "你好，欢迎使用MiniMind训练平台。"

tokens = tokenizer.encode(
    text,
    add_special_tokens=False
)

print("Input:", text)
print("Tokens:", tokens)
print("Decoded:", tokenizer.decode(tokens))
import torch

from model.model_minimind import (
    MiniMindConfig,
    MiniMindForCausalLM
)

config = MiniMindConfig(
    hidden_size=768,
    num_hidden_layers=8,
    use_moe=False
)

model = MiniMindForCausalLM(config)

model = model.to("cuda:0")

total = sum(
    p.numel()
    for p in model.parameters()
)

trainable = sum(
    p.numel()
    for p in model.parameters()
    if p.requires_grad
)

print("Total Parameters:", total)
print("Trainable Parameters:", trainable)
print("Model Device:", next(model.parameters()).device)
PY

echo "INSTALLATION: PASS"
