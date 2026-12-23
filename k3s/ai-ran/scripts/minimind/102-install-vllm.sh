#!/usr/bin/env bash
set -eu
umask 077
if tmux has-session -t '=step102' 2>/dev/null; then
  exec tmux attach-session -t '=step102'
fi
cd "$HOME/minimind-runs"
j=$(mktemp -d "$PWD/vllm102_XXXXXXXX")
cd "$j"
cat > install.sh <<'WORK'
set -euo pipefail
umask 077
echo "P16v run: $PWD"
unset PYTHONPATH PYTHONHOME VIRTUAL_ENV UV_TARGET UV_PREFIX UV_SYSTEM_PYTHON UV_PYTHON
export PATH="$HOME/.local/bin:/usr/lib/wsl/lib:$PATH" LC_ALL=C.UTF-8
export UV_HTTP_TIMEOUT=300 UV_PYTHON_DOWNLOADS=never
export VLLM_NO_USAGE_STATS=1 DO_NOT_TRACK=1 HF_HUB_OFFLINE=1 TOKENIZERS_PARALLELISM=false
runs="$HOME/minimind-runs"
ex="$runs/agent_export96_7IhQZwzL"
a="$runs/agent_hf97_e6d06908bc08f458/answers.jsonl"
v="$HOME/.venv-minimind-vllm"
py="$v/bin/python"
train="$HOME/.venv-minimind-train/bin/python"
[[ -x "$py" && -f "$v/pyvenv.cfg" && ! -L "$v" ]]
"$py" -IB -c 'import sys,pathlib as p; v=p.Path(sys.prefix); assert v.samefile(sys.argv[1]) and sys.prefix!=sys.base_prefix and not v.samefile(p.Path.home()/".venv-minimind-train"); print("Inference",v,sys.version)' "$v"
(cd "$ex" && sha256sum --strict --quiet -c SHA256SUMS)
sha256sum --strict -c - <<SUMS
919751082a953870732928c1614d5313dd79c26c65febe9c4b15b6f69b3c37f2  $ex/hf/model.safetensors
4da8736ef2e831d374fb24eb3e8eb01af894457a424d6abbbee29e1d7d32a33a  $a
SUMS
cat > pins.txt <<'PINS'
vllm==0.35.0
torch==2.14.0+cu132
transformers==5.25.1
triton==3.8.0
safetensors==0.8.0
nvidia-cuda-runtime==13.2.75
PINS
uv --version
uv pip freeze --python "$train" > train.before
uv pip freeze --python "$py" > infer.before
uv pip install --python "$py" --only-binary :all: --torch-backend=auto \
  --color never --no-progress -r pins.txt
uv pip check --python "$py"
uv pip freeze --python "$py" > infer.freeze
uv pip freeze --python "$train" > train.after
cmp train.before train.after
echo "Training package list unchanged"
exec 9<"$runs/train.lock"
flock -n 9 || { echo "GPU busy | rerun after release"; exit 1; }
export CUDA_VISIBLE_DEVICES=0
"$py" -IBu - "$ex" "$a" <<'PY'
import sys,json,hashlib,importlib.metadata as md
from pathlib import Path
for line in Path("pins.txt").read_text().splitlines():
    name,want=line.split("==")
    got=md.version(name)
    print(name,got)
    assert got==want,(name,want,got)
import torch,vllm
from vllm.platforms import current_platform
assert torch.cuda.is_available() and torch.cuda.is_bf16_supported()
print("CUDA",torch.version.cuda,torch.cuda.get_device_name(0),current_platform.device_type)
assert current_platform.is_cuda()
x=torch.ones((128,128),device="cuda",dtype=torch.bfloat16)
assert (x@x).eq(128).all().item()
print("CUDA BF16 matmul PASS")
from transformers import AutoTokenizer,AutoConfig
ex,a=map(Path,sys.argv[1:])
kw=dict(local_files_only=True,trust_remote_code=False)
cfg=AutoConfig.from_pretrained(ex/"hf",**kw)
tok=AutoTokenizer.from_pretrained(ex/"hf",**kw)
assert (cfg.model_type,cfg.head_dim,len(tok),tok.eos_token_id)==("qwen3",96,6400,2)
ref=json.loads((ex/"reload.json").read_text())
ids={}
for i,(c,_) in enumerate(map(json.loads,a.open()),1):
    z=c[3]
    text=tok.apply_chat_template(z["messages"],tools=z["tools"],tokenize=False,
        add_generation_prompt=True,open_thinking=False)
    ids[i]=tok(text,add_special_tokens=False).input_ids
assert len(ids)==584
for k,data in (("vocab",tok.get_vocab()),("prompts",ids)):
    h=hashlib.sha256(json.dumps(data,sort_keys=True).encode()).hexdigest()
    print(k,h,"match",h==ref[k])
    assert h==ref[k],("Step 96 mismatch",k)
print("HF config, vocabulary and prompt tokens PASS 584/584")
PY
WORK
cat > start.sh <<'START'
set -o pipefail
umask 077
bash install.sh 2>&1 | tee install.log
rc=$?
if [[ $rc == 0 ]]; then
  (set -e
   sha256sum install.sh start.sh pins.txt train.before train.after infer.before infer.freeze install.log > SHA256SUMS
   sha256sum --strict -c SHA256SUMS
   echo "STEP 102 INSTALL PASS | no server | 0 model updates" | tee DONE
  )
  rc=$?
fi
echo "$rc" > exit.code
echo "Worker exit: $rc | $PWD"
read -r -p "Press Enter to close this pane. " reply
exit "$rc"
START
bash -n install.sh
bash -n start.sh
exec tmux new-session -s step102 -c "$j" 'exec bash ./start.sh'
