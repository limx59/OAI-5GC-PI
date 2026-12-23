#!/usr/bin/env bash
set -euo pipefail
umask 077
: "${MINIMIND_REPLAY_ROOT:?Set MINIMIND_REPLAY_ROOT to an external replay directory}"
test -d "$MINIMIND_REPLAY_ROOT"
test ! -L "$MINIMIND_REPLAY_ROOT"
MM_REPLAY_STAGE_DIR="$(realpath "$MINIMIND_REPLAY_ROOT")/full39_ny5ncAh7"
test -d "$MM_REPLAY_STAGE_DIR"
test ! -L "$MM_REPLAY_STAGE_DIR"
export MM_REPLAY_STAGE_DIR
cd "$MM_REPLAY_STAGE_DIR"
echo "Historical replay: inputs and checkpoints must be prepared separately"
set -euo pipefail
umask 077

here=$MM_REPLAY_STAGE_DIR

cd "$here/../baseline34_0iLf8vK0"

echo "=== Verify Frozen Regression Dataset ==="

sha256sum -c SHA256SUMS

ref=$(sha256sum regression.jsonl | cut -c1-64)

bash -c \
  "bash -s -- $ref" <<'P16V' 2>&1 | tee -a "$here/full.log"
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
pilot="$runs/sft_extra_pilot512_3qhL5Cpx"
py="$HOME/.venv-minimind-train/bin/python"

base="$repo/out/sft_p16v_b4_02_768.pth"

sha=cef5adbaec120d042599058fc309945f6d23c8cf3626b60fe13268e359b5eb36

exec 9>>"$runs/train.lock"

flock -n 9 || {
  echo "GPU job lock busy"
  exit 1
}

cd "$repo"

echo "=========================================="
echo "    MiniMind Full Supplementary SFT"
echo "=========================================="

echo "Start Time: $(date)"

echo "=== Verify MiniMind Source ==="

test "$(git rev-parse HEAD)" = 96de8920ad12d888fb5c1c8ab4a42065f4c2ed98

git diff --quiet HEAD -- model trainer dataset/lm_dataset.py

git log -1 --oneline

echo "=== Verify Original SFT Model ==="

echo "$sha  $base" | sha256sum -c -

echo "=== Verify Supplementary Dataset ==="

test -s "$data/DONE"

cmp "$data/SHA256SUMS" "$pilot/input.sha256"

(
  cd "$data"
  sha256sum -c SHA256SUMS
)

run=$(mktemp -d "$runs/sft_extra_full_01_XXXXXXXX")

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

git rev-parse HEAD > "$run/source.commit"

git archive HEAD trainer | tar -x -C "$run"

mkdir "$run/out" "$run/checkpoints"

ln -s "$repo/model" "$run/model"

cp --reflink=auto "$base" "$run/out/"

cp "$data/SHA256SUMS" "$run/input.sha256"

cp "$data/train.jsonl" "$run/"

cd "$run"

cmp train.jsonl "$data/train.jsonl"

echo "$sha  out/sft_p16v_b4_02_768.pth" |
  sha256sum -c -

export PYTHONPATH="$run:$repo:$run/trainer"
export HF_DATASETS_CACHE="$run/cache"

echo "=== Validate Full Training Dataset ==="

"$py" -Bu - "$data" "$1" <<'CHECK'
import sys,json,torch

from pathlib import Path
from collections import Counter

assert torch.cuda.is_available() and torch.cuda.is_bf16_supported(), "CUDA BF16 required"

print("GPU:",torch.cuda.get_device_name(0))
print("PyTorch:",torch.__version__)
print("CUDA:",torch.version.cuda)
print("BF16:",torch.cuda.is_bf16_supported())

m=json.loads(
    (Path(sys.argv[1])/"manifest.json").read_text()
)

assert m["baseline_sha256"]==sys.argv[2]
assert m["max_length"]==256

train=m["index"]["train"]
val=m["index"]["validation"]

rows=Path("train.jsonl").read_bytes().splitlines()

assert len(rows)==len(set(rows))==len(train)==2816
assert len(val)==352

a={tuple(g) for _,g in train}
b={tuple(g) for _,g in val}

blocked=set(map(tuple,m["blocked"]))

assert len(a)==416
assert len(b)==52
assert len(blocked)==15

assert ("mul",6,9) in blocked
assert not a & b
assert not (a|b) & blocked

counts=Counter(t for t,g in train)

assert counts==dict(
    math_plain=1024,
    math_short=1024,
    format=512,
    reading=128,
    capital=64,
    word=64
)

print("Training Records:",len(train))
print("Validation Records:",len(val))
print("Training Groups:",len(a))
print("Validation Groups:",len(b))

for k,v in sorted(counts.items()):
    print(k,v)

print("Cross-split overlap: 0")
print("Protected family overlap: 0")
print("Protected 9 x 6: PASS")
print("Dataset Validation: PASS")
CHECK

echo "=== Start GPU Monitoring ==="

nvidia-smi \
  --query-gpu=timestamp,memory.used,utilization.gpu,temperature.gpu \
  --format=csv -l 1 >gpu.csv 2>gpu.err 9>&- &

gpu=$!

cd trainer

start=$SECONDS

echo "=========================================="
echo "       Start Full Supplementary SFT"
echo "=========================================="

echo "Input Model: sft_p16v_b4_02"
echo "Output Model: sft_extra_b4_01"
echo "Training Samples: 2816"
echo "Batch Size: 4"
echo "Gradient Accumulation: 4"
echo "Effective Batch Size: 16"
echo "Sequence Length: 256"
echo "Learning Rate: 5e-6"
echo "Epochs: 1"
echo "Seed: 44"
echo "Precision: BF16"
echo "Expected Microbatches: 704"
echo "Expected Optimizer Updates: 176"

"$py" -Bu train_full_sft.py \
  --from_weight sft_p16v_b4_02 \
  --from_resume 0 \
  --save_dir ../out \
  --save_weight sft_extra_b4_01 \
  --data_path "$run/train.jsonl" \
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
  --save_interval 704 \
  2>&1 | tee "$run/train.log" |
  awk '!/^Epoch:/ || ++n%64==0 {print; fflush()}'

echo "Trainer Seconds: $((SECONDS-start))"

cd "$run"

echo "=== Verify Training Results ==="

out=out/sft_extra_b4_01_768.pth
ck=checkpoints/sft_extra_b4_01_768_resume.pth

CUDA_VISIBLE_DEVICES="" "$py" -IBu - "$base" "$out" "$ck" <<'VERIFY'
import math,re,sys,torch

from pathlib import Path

torch.set_num_threads(4)

pairs=re.findall(
    r"\((\d+)/704\),\s*loss:\s*([^,\s]+)",
    Path("train.log").read_text()
)

assert [int(i) for i,v in pairs]==list(range(1,705)), "Incomplete training log"

loss=[float(v) for i,v in pairs]

assert all(map(math.isfinite,loss)), "Nonfinite loss"

print("=== Training Loss Statistics ===")

for i in range(0,704,176):
    print(f"Steps {i+1}-{i+176}: {sum(loss[i:i+176])/176:.6f}")

print(f"Average Loss: {sum(loss)/704:.6f}")
print(f"Minimum Loss: {min(loss):.6f}")
print(f"Maximum Loss: {max(loss):.6f}")

b,w,c=[
    torch.load(
        p,
        map_location="cpu",
        weights_only=True,
        mmap=True
    )
    for p in sys.argv[1:]
]

assert (c["epoch"],c["step"])==(0,704)

states=c["optimizer"]["state"].values()

assert {float(s["step"]) for s in states}=={176}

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

print("=== Model and Checkpoint Validation ===")

print("Checkpoint Epoch:",c["epoch"])
print("Checkpoint Step:",c["step"])
print("Optimizer Updates:",176)
print("Weight Tensors:",len(w))
print("Updated Weight Tensors:",changed)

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

cmp train.jsonl "$data/train.jsonl"

echo "=== Generate SHA256 Checksums ==="

sha256sum \
  "$out" \
  "$ck" \
  train.jsonl \
  input.sha256 \
  source.commit \
  train.log |
  tee SHA256SUMS

sha256sum -c SHA256SUMS

echo "=== GPU Monitoring Summary ==="

awk -F, '$2+0>p{p=$2+0} END{if(p) print "Sampled peak MiB",p}' gpu.csv

tail -n 10 gpu.csv

echo "=== Training Files ==="

ls -lh out/ checkpoints/

echo "=== Available Disk Space ==="

df -h "$HOME"

date -Is > DONE

echo "=========================================="
echo "SFT EXTRA FULL TRAINING PASS"
echo "=========================================="

echo "Run directory: $run"
echo "End Time: $(date)"
P16V
