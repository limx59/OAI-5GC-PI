#!/usr/bin/env bash
set -euo pipefail
umask 077
export PATH="$HOME/.local/bin:/usr/lib/wsl/lib:$PATH" LC_ALL=C.UTF-8
v="$HOME/.venv-minimind-vllm/bin/python"
cd "$HOME/minimind-runs/agent_export96_7IhQZwzL"
test -s DONE
test "$(cat exit.code)" = 0
sha256sum --strict --quiet -c SHA256SUMS
echo "919751082a953870732928c1614d5313dd79c26c65febe9c4b15b6f69b3c37f2  hf/model.safetensors" | sha256sum --strict -c -
test -s hf/chat_template.jinja
uname -mr
getconf GNU_LIBC_VERSION
df -h "$HOME" /dev/shm
nvidia-smi --query-gpu=name,driver_version,compute_cap,memory.total,memory.free --format=csv || nvidia-smi
if command -v ss >/dev/null; then ss -lnt 'sport = :8000'; fi
uv --version
[[ -x "$v" ]] || { echo "Missing $v"; exit 1; }
"$v" -IBu - <<'PY'
import json,sys,importlib.metadata as md
from pathlib import Path
p=Path.home()/".venv-minimind-vllm"
assert Path(sys.prefix).samefile(p) and sys.prefix!=sys.base_prefix
assert not p.samefile(Path.home()/".venv-minimind-train")
print("Inference",sys.version.split()[0],sys.prefix)
for k in ("vllm","torch","transformers","triton","safetensors"):
    try: print(k,md.version(k))
    except md.PackageNotFoundError: print(k,"missing")
c=json.loads(Path("hf/config.json").read_text())
print("HF",{k:c.get(k) for k in "architectures model_type hidden_size num_hidden_layers head_dim num_key_value_heads max_position_embeddings vocab_size eos_token_id".split()})
assert c["model_type"]=="qwen3" and "Qwen3ForCausalLM" in c["architectures"]
assert (c["hidden_size"],c["num_hidden_layers"],c["head_dim"],c["vocab_size"],c["eos_token_id"])==(768,8,96,6400,2)
PY
echo "=== vLLM dependency dry run ==="
cd "$HOME"
timeout 180s uv pip install --python "$v" --dry-run --no-cache --no-python-downloads \
  --only-binary :all: --torch-backend=auto --color never vllm 2>&1 |
  sed -E '/^ [+-] /{ / (vllm|torch|triton|transformers|safetensors|nvidia-cuda-runtime[^=]*)==/!d; }'
echo "STEP 101 PREFLIGHT COMPLETE | 0 installs | 0 updates"
