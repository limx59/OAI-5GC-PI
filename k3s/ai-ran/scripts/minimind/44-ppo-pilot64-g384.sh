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
echo "       MiniMind PPO Pilot 64 G384"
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

run=$(mktemp -d "$runs/ppo_g384_pilot64_XXXXXXXX")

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

echo "=== Select 64 Training Samples ==="


old="$runs/ppo_g256_pilot64_disgcgBJ"

echo "Previous pilot: $old"

(
  cd "$old"

  sha256sum --strict -c SHA256SUMS

  grep -Eq '  pilot\.jsonl$' SHA256SUMS
  grep -Eq '  indices\.json$' SHA256SUMS
)

cp "$old"/{pilot.jsonl,indices.json} .

cmp "$old/pilot.jsonl" pilot.jsonl
cmp "$old/indices.json" indices.json

test "$(wc -l < pilot.jsonl)" -eq 64

echo "Same 64 samples and order as G256: PASS"

nvidia-smi --query-gpu=name,memory.free,utilization.gpu --format=csv

echo "=========================================="
echo "       Start PPO Pilot Training"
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
--save_weight ppo_g384_pilot64
--save_dir ../out
--data_path ../pilot.jsonl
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
--max_gen_len 384
--thinking_ratio 0
--learning_rate 3e-7
--critic_learning_rate 5e-7
--log_interval 1
--save_interval 64
--debug_log_ratio
""".split()

print("Arguments:", *sys.argv)

t = time.monotonic()

from pathlib import Path
import json
import statistics

p = Path("train_ppo.py")

lines = p.read_text().splitlines(True)

matches = [
    i for i,x in enumerate(lines)
    if "Logger(" in x and "Epoch:[" in x
]

if len(matches) != 1:
    raise SystemExit("Review PPO logger")

for k in (
    "has_eos",
    "resp_lengths",
    "stop_ppo",
    "log_count",
    "reward_val",
    "approx_kl_val",
    "clipfrac_val",
    "critic_loss_val"
):
    assert k in p.read_text(), "Review PPO metric: "+k

i = matches[0]

indent = lines[i][:len(lines[i])-len(lines[i].lstrip())]

lines.insert(
    i,
    indent+"_observe(resp_labels[0].tolist(), step, has_eos.item(), resp_lengths.item(), stop_ppo, log_count, reward_val, approx_kl_val, clipfrac_val, critic_loss_val)\n"
)

code = compile("".join(lines),str(p),"exec")

fields = (
    "step","eos","length","stop","updates",
    "reward","kl","clip","critic"
)

rows = []

def observe(tokens, *values):
    torch.cuda.synchronize()
    row = dict(zip(fields,values))
    row["time"] = time.monotonic()-t
    assert 0 < row["length"] <= len(tokens)

    n = int(row["length"]) - int(row["eos"])

    seen = set()
    dup = total = 0

    for end in range(4,n+1):

        gram = tuple(tokens[end-4:end])

        if end > 256:
            total += 1
            dup += int(gram in seen)

        seen.add(gram)

    row.update(tail_dup=dup,tail_total=total)

    rows.append(row)

torch.cuda.reset_peak_memory_stats()

try:
    exec(code,dict(__name__="__main__",__file__=str(p.resolve()),_observe=observe))

    assert [r["step"] for r in rows] == list(range(1,65))

    Path("../metrics.json").write_text(
        json.dumps(rows,allow_nan=False,indent=2)
    )

    sec = (rows[-1]["time"]-rows[7]["time"])/56

    print("==========================================")
    print("       PPO G384 Performance")
    print("==========================================")

    print("Training prompts:",len(rows))
    print("Seconds/prompt (9-64):",round(sec,3))
    print("18521 prompts compute hours:",round(sec*18521/3600,2))

    print("=== Training Statistics ===")

    for k in ("reward","kl","clip","critic","length"):
        a = [r[k] for r in rows]
        print(k,"mean / max:",
              round(statistics.mean(a),5),
              round(max(a),5))

    print("=== Response Length Statistics ===")

    early = sum(
        bool(x["eos"]) and x["length"]<=256
        for x in rows
    )

    late = sum(
        bool(x["eos"]) and x["length"]>256
        for x in rows
    )

    cap = sum(
        not x["eos"] and x["length"]==384
        for x in rows
    )

    print("Completed with EOS:",early+late)
    print("EOS by 256:",early,"EOS 257-384:",late)
    print("384 without EOS:",cap,"/64",format(cap/64,".2%"))
    print("Short without EOS:",64-early-late-cap)

    dup = sum(x["tail_dup"] for x in rows)
    total = sum(x["tail_total"] for x in rows)

    print("Repeat4 ending at 257-384:",dup,"/",total,
          format(dup/total,".2%") if total else "N/A")

    print("=== PPO Update Statistics ===")

    print("KL stop steps:",
          [r["step"] for r in rows if r["stop"]])

    print("PPO minibatches:",
          sum(r["updates"] for r in rows))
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

out=out/ppo_g384_pilot64_768.pth
ck=checkpoints/ppo_g384_pilot64_768_resume.pth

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

assert (ck["epoch"], ck["step"]) == (0, 64)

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

    assert steps == {128} and epoch == 128, \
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

import json

rows = json.loads(Path("metrics.json").read_text())

assert len(rows)==64

assert all(
    0<r["length"]<=384
    for r in rows
)

assert not any(
    r["stop"] for r in rows
), "Review KL stop steps"

assert all(
    r["updates"]==2 for r in rows
), "Review PPO iterations"

print("Actor and Critic checks PASS")
VERIFY

echo "=== Verify Original DPO Model ==="

echo "$sha  $repo/$base" | sha256sum -c -

echo "=== Generate SHA256 Checksums ==="

sha256sum \
  pilot.jsonl \
  trainer/train_ppo.py \
  source.commit \
  train.log \
  "$out" \
  "$ck" indices.json metrics.json > SHA256SUMS

sha256sum -c SHA256SUMS

echo "=== Training Files ==="

ls -lh out/ checkpoints/

echo "=== Available Disk Space ==="

df -h "$HOME"

date -Is > DONE

echo "=========================================="
echo "PPO PILOT 64 G384 PASS"
echo "=========================================="

echo "P16v run: $run"
echo "End Time: $(date)"
