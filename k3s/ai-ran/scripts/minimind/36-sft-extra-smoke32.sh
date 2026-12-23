#!/usr/bin/env bash
set -euo pipefail
umask 077
: "${MINIMIND_REPLAY_ROOT:?Set MINIMIND_REPLAY_ROOT to an external replay directory}"
test -d "$MINIMIND_REPLAY_ROOT"
test ! -L "$MINIMIND_REPLAY_ROOT"
MM_REPLAY_STAGE_DIR="$(realpath "$MINIMIND_REPLAY_ROOT")/smoke36_WvIFGOKg"
test -d "$MM_REPLAY_STAGE_DIR"
test ! -L "$MM_REPLAY_STAGE_DIR"
export MM_REPLAY_STAGE_DIR
cd "$MM_REPLAY_STAGE_DIR"
echo "Historical replay: inputs and checkpoints must be prepared separately"
set -euo pipefail
umask 077

here=$MM_REPLAY_STAGE_DIR

cd "$here/../baseline34_0iLf8vK0"

echo "=== Verify Frozen Baseline ==="

sha256sum -c SHA256SUMS

ref=$(sha256sum regression.jsonl | cut -c1-64)

bash -c \
  "bash -s -- $ref" <<'P16V'
set -euo pipefail
umask 077

export LC_ALL=C.UTF-8
export PATH="$HOME/.local/bin:/usr/lib/wsl/lib:$PATH"
export HF_HUB_OFFLINE=1
export HF_DATASETS_OFFLINE=1
export TOKENIZERS_PARALLELISM=false
export PYTHONDONTWRITEBYTECODE=1

unset RANK LOCAL_RANK WORLD_SIZE PYTHONOPTIMIZE

repo="$HOME/minimind"
runs="$HOME/minimind-runs"
data="$runs/sft_extra_data_01_JQMWniBW"
py="$HOME/.venv-minimind-train/bin/python"

base="$repo/out/sft_p16v_b4_02_768.pth"

sha=cef5adbaec120d042599058fc309945f6d23c8cf3626b60fe13268e359b5eb36

exec 9>>"$runs/train.lock"

flock -n 9 || {
  echo "GPU job lock busy"
  exit 1
}

echo "=========================================="
echo "   MiniMind Supplementary SFT Smoke 32"
echo "=========================================="

echo "Start Time: $(date)"

cd "$repo"

echo "=== Verify MiniMind Source ==="

test "$(git rev-parse HEAD)" = 96de8920ad12d888fb5c1c8ab4a42065f4c2ed98

git diff --quiet HEAD -- model trainer dataset/lm_dataset.py

git log -1 --oneline

echo "=== Verify Original SFT Model ==="

echo "$sha  $base" | sha256sum -c -

echo "=== Verify Supplementary Dataset ==="

test -s "$data/DONE"

(
  cd "$data"
  sha256sum -c SHA256SUMS
)

run=$(mktemp -d "$runs/sft_extra_smoke32_XXXXXXXX")

echo "Run directory: $run"

gpu=

finish() {
  rc=$?

  if [[ -n "$gpu" ]]; then
    kill "$gpu" 2>/dev/null || true
    wait "$gpu" 2>/dev/null || true
  fi

  echo "$rc" > "$run/exit.code"
}

trap finish EXIT

echo "=== Prepare Isolated Training Directory ==="

git archive HEAD trainer | tar -x -C "$run"

mkdir "$run/out" "$run/checkpoints"

ln -s "$repo/model" "$run/model"

cp --reflink=auto "$base" "$run/out/"

cp "$data/SHA256SUMS" "$run/input.sha256"

cd "$run"

echo "$sha  out/sft_p16v_b4_02_768.pth" | sha256sum -c -

export PYTHONPATH="$run:$repo:$run/trainer"
export HF_DATASETS_CACHE="$run/cache"

echo "=== Select 32 Training Samples ==="

"$py" -Bu - "$data" "$1" <<'SAMPLE'
import sys,json,random,re,torch

from pathlib import Path
from collections import Counter

assert torch.cuda.is_available() and torch.cuda.is_bf16_supported(), "CUDA BF16 required"

print("GPU:",torch.cuda.get_device_name(0))
print("PyTorch:",torch.__version__)
print("CUDA:",torch.version.cuda)

d=Path(sys.argv[1])

m=json.loads((d/"manifest.json").read_text())

assert m["baseline_sha256"]==sys.argv[2]
assert m["max_length"]==256

rows=(d/"train.jsonl").read_bytes().splitlines()

idx=m["index"]["train"]
val=m["index"]["validation"]

assert len(rows)==len(idx)==2816
assert len(val)==352

exclude={tuple(g) for _,g in val} | set(map(tuple,m["blocked"]))

assert ("mul",6,9) in exclude

assert not exclude.intersection(tuple(g) for _,g in idx)

need={
    "format":8,
    "reading":4,
    "capital":2,
    "word":2
}

for t in ("math_plain","math_short"):
    for op in ("加","减","乘以","除以"):
        need[t+op]=2

ids=[]
seen=set()

order=list(range(len(rows)))

random.Random(3601).shuffle(order)

for i in order:
    t,g=idx[i]

    if t.startswith("math_"):
        q=json.loads(rows[i])["conversations"][0]["content"]
        t+=re.match(r"请计算\d+(加|减|乘以|除以)",q)[1]

    if need[t] and tuple(g) not in seen:
        ids.append(i)
        seen.add(tuple(g))
        need[t]-=1

    if len(ids)==32:
        break

assert len(ids)==len(seen)==32
assert not any(need.values())

Path("indices.json").write_text(json.dumps(ids))

Path("smoke.jsonl").write_bytes(
    b"".join(rows[i]+b"\n" for i in ids)
)

print("Training samples:",len(ids))
print("Sample counts:",dict(Counter(idx[i][0] for i in ids)))
print("Distinct groups:",len(seen))
print("Protected 9 x 6: PASS")
print("Dataset selection: PASS")
SAMPLE

echo "=== Start GPU Monitoring ==="

nvidia-smi \
  --query-gpu=timestamp,memory.used,utilization.gpu,temperature.gpu \
  --format=csv -l 1 > gpu.csv 2>gpu.err 9>&- &

gpu=$!

echo "=== Start Supplementary SFT ==="

cd trainer

"$py" -Bu train_full_sft.py \
  --from_weight sft_p16v_b4_02 \
  --from_resume 0 \
  --save_dir ../out \
  --save_weight sft_extra_smoke32 \
  --data_path "$run/smoke.jsonl" \
  --device cuda:0 \
  --dtype bfloat16 \
  --hidden_size 768 \
  --num_hidden_layers 8 \
  --use_moe 0 \
  --batch_size 4 \
  --accumulation_steps 4 \
  --max_seq_len 256 \
  --epochs 1 \
  --learning_rate 5e-6 \
  --seed 44 \
  --num_workers 0 \
  --log_interval 1 \
  --save_interval 8 \
  2>&1 | tee "$run/train.log"

cd "$run"

echo "=== Verify Training Results ==="

out=out/sft_extra_smoke32_768.pth
ck=checkpoints/sft_extra_smoke32_768_resume.pth

CUDA_VISIBLE_DEVICES="" "$py" -IBu - "$base" "$out" "$ck" <<'VERIFY'
import math,re,sys,torch

from pathlib import Path

torch.set_num_threads(4)

losses=re.findall(
    r"\((\d+)/8\),\s*loss:\s*([^,\s]+)",
    Path("train.log").read_text()
)

assert [int(i) for i,v in losses]==list(range(1,9)), losses

assert all(math.isfinite(float(v)) for i,v in losses), losses

b,w,c=[
    torch.load(p,map_location="cpu",weights_only=True,mmap=True)
    for p in sys.argv[1:]
]

assert (c["epoch"],c["step"])==(0,8)

states=c["optimizer"]["state"].values()

assert {float(s["step"]) for s in states}=={2}

assert all(
    torch.isfinite(v).all()
    for s in states
    for v in s.values()
    if torch.is_tensor(v)
)

assert len(w)==91
assert b.keys()==w.keys()==c["model"].keys()

for k,v in w.items():
    z=c["model"][k]

    assert v.shape==b[k].shape, k
    assert torch.isfinite(v).all(), k
    assert torch.isfinite(z).all(), k
    assert torch.equal(v,z.to(v.dtype)), k

changed=sum(
    not torch.equal(v,b[k])
    for k,v in w.items()
)

assert changed>0, "No exported weight changed"

print("Microbatches:",c["step"])
print("Optimizer Updates:",2)
print("Weight Tensors:",len(w))
print("Updated Weight Tensors:",changed)
print("Average Loss:",round(sum(float(v) for _,v in losses)/8,6))
print("Training Loss Validation: PASS")
print("Model Validation: PASS")
print("Checkpoint Validation: PASS")
VERIFY

echo "=== Verify Original SFT Model ==="

echo "$sha  $base" | sha256sum -c -

echo "=== Verify Original Dataset ==="

(
  cd "$data"
  sha256sum -c "$run/input.sha256"
)

echo "=== Generate Checksums ==="

sha256sum smoke.jsonl indices.json "$out" "$ck" > SHA256SUMS

sha256sum -c SHA256SUMS

echo "=== GPU Monitoring ==="

tail -n 10 gpu.csv

echo "=== Training Files ==="

ls -lh out/ checkpoints/

echo "=== Available Disk Space ==="

df -h "$HOME"

date -Is > DONE

echo "=========================================="
echo "SFT EXTRA SMOKE 32 PASS"
echo "=========================================="
echo "Run directory: $run"
echo "End Time: $(date)"
P16V
