#!/usr/bin/env bash
set -euo pipefail
umask 077
: "${MINIMIND_REPLAY_ROOT:?Set MINIMIND_REPLAY_ROOT to an external replay directory}"
test -d "$MINIMIND_REPLAY_ROOT"
test ! -L "$MINIMIND_REPLAY_ROOT"
MM_REPLAY_STAGE_DIR="$(realpath "$MINIMIND_REPLAY_ROOT")/grpo_eval_0RVQiRQT"
test -d "$MM_REPLAY_STAGE_DIR"
test ! -L "$MM_REPLAY_STAGE_DIR"
export MM_REPLAY_STAGE_DIR
cd "$MM_REPLAY_STAGE_DIR"
echo "Historical replay: inputs and checkpoints must be prepared separately"
set -euo pipefail
umask 077

here=$MM_REPLAY_STAGE_DIR

id=$(sha256sum "$0" | cut -c1-16)

bash -c \
  "bash -s -- $id" <<'P16V' 2>&1 | tee -a "$here/eval.log"

set -euo pipefail
umask 077

export LC_ALL=C.UTF-8
export HF_HUB_OFFLINE=1
export HF_DATASETS_OFFLINE=1
export TOKENIZERS_PARALLELISM=false

cd "$HOME/minimind"

runs="$HOME/minimind-runs"
data="$runs/grpo_split_01_m1yXFOWW"
deps="$runs/reward_test_cOhZVVVG/deps"
reward="$HOME/internlm2-1_8b-reward"

exec 9<"$runs/train.lock"

flock -n 9 || {
  echo "GPU job lock busy"
  exit 1
}

echo "=========================================="
echo "    MiniMind DPO vs GRPO Evaluation"
echo "=========================================="

echo "Start Time: $(date)"

test -d "$deps"

test "$(git rev-parse HEAD)" = \
  96de8920ad12d888fb5c1c8ab4a42065f4c2ed98

git diff --quiet HEAD -- model trainer/trainer_utils.py

echo "=== Verify Model Weights ==="

sha256sum -c - <<'SUMS'
33bd21c127388d32bc20c2071c9055d0d64a68b1bebfcc2e2d4a5dbb87249cc8  out/dpo_p16v_b2_01_768.pth
ec256d02f6a2ff746216f0b702ed041d8b6d0c1531e878591c52636d849911c7  out/grpo_p16v_b1_01_768.pth
SUMS

echo "=== Verify Dataset ==="

(
  cd "$data"
  sha256sum -c "$runs/grpo_b1_01/data.sha256"
)

echo "=== Verify Reward Model ==="

(
  cd "$reward"

  echo "ef23756eefdd5adafec225cdc3a920191f41e59a6458da54f0904229875c59ac  SHA256SUMS" |
    sha256sum -c -

  sha256sum --quiet -c SHA256SUMS
)

val="$data/validation.jsonl"

run="$runs/grpo_eval_$1_$(sha256sum "$val" | cut -c1-12)"

mkdir -p "$run"

echo "Evaluation: $run"

export PYTHONPATH="$deps:$PWD:$PWD/trainer"
export HF_MODULES_CACHE="$run/modules"

"$HOME/.venv-minimind-train/bin/python" -Bu - "$val" "$run" "$reward" <<'PY' 2>&1 | tee -a "$run/eval.log"
import json,sys,time,math,unicodedata
from pathlib import Path
from collections import defaultdict
import torch,numpy as np
from transformers import AutoTokenizer
from model.model_minimind import MiniMindConfig,MiniMindForCausalLM
from trainer.trainer_utils import LMForRewardModel

val,run,reward=map(Path,sys.argv[1:])

rows=[
    json.loads(x)["conversations"][:-1]
    for x in val.read_text().splitlines() if x.strip()
]

if len(rows)!=975 or not all(h and h[-1]["role"]=="user" for h in rows):
    raise SystemExit("Invalid validation split")

torch.manual_seed(42)

print("=== Evaluation Configuration ===")
print("GPU:",torch.cuda.get_device_name(0))
print("Validation prompts:",len(rows))
print("Total responses:",len(rows)*2)
print("Decoding: Greedy")
print("Maximum input tokens: 768")
print("Maximum output tokens: 256")

tok=AutoTokenizer.from_pretrained(
    "./model",
    local_files_only=True
)

def load(name):
    print("Loading:",name)

    m=MiniMindForCausalLM(
        MiniMindConfig(
            hidden_size=768,
            num_hidden_layers=8,
            use_moe=False
        )
    )

    w=torch.load(
        "out/"+name+"_768.pth",
        map_location="cpu",
        weights_only=True,
        mmap=True
    )

    m.load_state_dict(w,strict=True)

    return m.eval().half().cuda()

models=[
    load("dpo_p16v_b2_01"),
    load("grpo_p16v_b1_01")
]

print("=== Load Reward Model ===")

judge=LMForRewardModel(
    str(reward),
    device="cuda:0",
    dtype=torch.float16
)

@torch.inference_mode()
def answer(m,x,h):

    y=m.generate(
        input_ids=x.clone(),
        attention_mask=torch.ones_like(x),
        do_sample=False,
        max_new_tokens=256,
        repetition_penalty=1.0,
        eos_token_id=tok.eos_token_id,
        pad_token_id=tok.pad_token_id
    )

    ids=y[0,x.size(1):].tolist()

    eos=tok.eos_token_id in ids

    if eos:
        ids=ids[:ids.index(tok.eos_token_id)]

    text=tok.decode(
        ids,
        skip_special_tokens=True
    ).split("</think>",1)[-1].strip()

    score=float(judge.get_score(h,text))

    if not math.isfinite(score):
        raise ValueError("Nonfinite reward")

    grams=list(zip(ids,ids[1:],ids[2:],ids[3:]))

    rep=1-len(set(grams))/len(grams) if grams else 0

    return dict(
        text=text,
        score=score,
        tokens=len(ids),
        cut=not eos and len(ids)==256,
        rep=rep
    )

pairs=[]
groups=defaultdict(list)

start=time.monotonic()
fresh=0

print("=== Start Paired Evaluation ===")

for i,h in enumerate(rows,1):

    p=run/f"{i:04d}.json"

    if p.exists():
        row=json.loads(p.read_text())
    else:
        prompt=tok.apply_chat_template(
            h,
            tokenize=False,
            add_generation_prompt=True,
            open_thinking=False
        )

        x=tok(
            prompt,
            add_special_tokens=False,
            return_tensors="pt"
        ).input_ids[:,-768:].cuda()

        a,b=[answer(m,x,h) for m in models]

        row=dict(index=i,DPO=a,GRPO=b)

        tmp=p.with_suffix(".tmp")

        tmp.write_text(json.dumps(row,ensure_ascii=False))

        tmp.replace(p)

        fresh+=1

    a,b=row["DPO"],row["GRPO"]

    pairs.append((a,b))

    key=tuple(
        " ".join(
            unicodedata.normalize(
                "NFKC",m["content"]
            ).casefold().split()
        )
        for m in h if m["role"]=="user"
    )

    groups[key].append(b["score"]-a["score"])

    if fresh and (fresh==1 or i%25==0):
        eta=(time.monotonic()-start)*(975-i)/fresh/60
        print(f"Progress {i}/975 | ETA {eta:.1f} min")

print("==========================================")
print("       DPO vs GRPO Evaluation Results")
print("==========================================")

for name,items in zip(("DPO","GRPO"),zip(*pairs)):

    print(
        name,
        "reward %.5f | tokens %.1f | cap %.2f%% | repeat4 %.2f%% | empty %d" % (
            np.mean([a["score"] for a in items]),
            np.mean([a["tokens"] for a in items]),
            100*np.mean([a["cut"] for a in items]),
            100*np.mean([a["rep"] for a in items]),
            sum(not a["text"] for a in items)
        )
    )

d=np.array([
    b["score"]-a["score"]
    for a,b in pairs
])

print(
    "GRPO wins / ties / losses",
    int((d>0).sum()),
    int((d==0).sum()),
    int((d<0).sum())
)

print(
    "Identical answers",
    sum(a["text"]==b["text"] for a,b in pairs)
)

z=np.array([
    (sum(g),len(g))
    for g in groups.values()
])

rng=np.random.default_rng(42)

boot=[]

for _ in range(2000):
    total,n=z[rng.integers(len(z),size=len(z))].sum(axis=0)
    boot.append(total/n)

print("Groups",len(z))
print("GRPO - DPO",round(float(d.mean()),6))
print("Paired bootstrap 95% CI",np.quantile(boot,[.025,.975]))

print("==========================================")
print("GRPO HELD-OUT EVALUATION COMPLETE")
print("==========================================")
PY
P16V
