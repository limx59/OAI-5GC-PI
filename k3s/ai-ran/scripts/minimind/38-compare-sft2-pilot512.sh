#!/usr/bin/env bash
set -euo pipefail
umask 077
: "${MINIMIND_REPLAY_ROOT:?Set MINIMIND_REPLAY_ROOT to an external replay directory}"
test -d "$MINIMIND_REPLAY_ROOT"
test ! -L "$MINIMIND_REPLAY_ROOT"
MM_REPLAY_STAGE_DIR="$(realpath "$MINIMIND_REPLAY_ROOT")/eval38_rnEgYItb"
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

echo 'fa9821b2a9ed406ba46ef6af5ae8defeae8981ddeafeb34f5bf133241bdf5250  ../ab33_7zB6X0OM/ab.log' |
  sha256sum -c -

dest=$(mktemp -d "$here/results_XXXXXXXX")

echo "Pi results: $dest"

qs=$(python3 -IB -c 'import sys,json
a=[json.loads(s) for s in sys.stdin]
print(json.dumps([[x["id"],x["prompt"]] for x in a],ensure_ascii=False))' < regression.jsonl | base64 -w0)

bash -c \
  "bash -s -- $qs" <<'P16V' 2>&1 | tee "$dest/inference.log" | sed -u '/^ROW /d'
set -euo pipefail

export LC_ALL=C.UTF-8
export HF_HUB_OFFLINE=1
export TOKENIZERS_PARALLELISM=false
export PYTHONDONTWRITEBYTECODE=1

cd "$HOME/minimind"

runs="$HOME/minimind-runs"

pilot="$runs/sft_extra_pilot512_3qhL5Cpx"

exec 9<"$runs/train.lock"

flock -n 9 || {
  echo "GPU job lock busy"
  exit 1
}

echo "=========================================="
echo "    MiniMind SFT2 vs Pilot512 Evaluation"
echo "=========================================="

echo "Start Time: $(date)"

echo "=== Verify MiniMind Source ==="

test "$(git rev-parse HEAD)" = 96de8920ad12d888fb5c1c8ab4a42065f4c2ed98

git diff --quiet HEAD -- model

echo "=== Verify Pilot Training Results ==="

test -s "$pilot/DONE"

test "$(cat "$pilot/exit.code")" = 0

(
  cd "$pilot"
  sha256sum -c SHA256SUMS
)

echo "=== Verify Model Integrity ==="

base=out/sft_p16v_b4_02_768.pth

new="$pilot/out/sft_extra_pilot512_768.pth"

echo "cef5adbaec120d042599058fc309945f6d23c8cf3626b60fe13268e359b5eb36  $base" |
  sha256sum -c -

sha256sum "$new"

"$HOME/.venv-minimind-train/bin/python" -Bu - "$1" "$base" "$new" <<'GEN'
import base64,json,sys,torch

from transformers import AutoTokenizer
from model.model_minimind import MiniMindConfig,MiniMindForCausalLM

qs=json.loads(base64.b64decode(sys.argv[1],validate=True))

assert sorted(i for i,q in qs)==list(range(1,41))

torch.manual_seed(42)

tok=AutoTokenizer.from_pretrained(
    "./model",
    local_files_only=True
)

print("=== Evaluation Configuration ===")
print("GPU:",torch.cuda.get_device_name(0))
print("Precision: FP16")
print("Decoding: Greedy")
print("Prompt Prefix: A")
print("Maximum New Tokens: 64")
print("Regression Prompts:",len(qs))
print("Expected Responses:",len(qs)*2)

models={}

for name,path in zip(("SFT2","Pilot512"),sys.argv[2:]):

    print("Loading:",name)

    m=MiniMindForCausalLM(
        MiniMindConfig(
            hidden_size=768,
            num_hidden_layers=8,
            use_moe=False
        )
    )

    w=torch.load(
        path,
        map_location="cpu",
        weights_only=True,
        mmap=True
    )

    m.load_state_dict(w,strict=True)

    models[name]=m.eval().half().cuda()

print("=== Start Paired Inference ===")

with torch.inference_mode():

    for n,(i,q) in enumerate(qs,1):

        p=tok.apply_chat_template(
            [dict(role="user",content=q)],
            tokenize=False,
            add_generation_prompt=True,
            open_thinking=False
        )

        assert p.endswith("<think>\n\n</think>\n\n")

        x=tok(
            p,
            add_special_tokens=False,
            return_tensors="pt"
        ).input_ids.cuda()

        for name,m in models.items():

            y=m.generate(
                input_ids=x.clone(),
                attention_mask=torch.ones_like(x),
                do_sample=False,
                max_new_tokens=64,
                repetition_penalty=1.0,
                eos_token_id=tok.eos_token_id,
                pad_token_id=tok.pad_token_id
            )

            a=y[0,x.size(1):].tolist()

            eos=tok.eos_token_id in a

            if eos:
                a=a[:a.index(tok.eos_token_id)]

            text=tok.decode(
                a,
                skip_special_tokens=False
            ).strip()

            print("ROW",json.dumps(
                [i,name,eos,text],
                ensure_ascii=False
            ))

        if n%5==0:
            print("Progress",n,"/ 40")

print("Paired inference complete")
GEN
P16V

echo "=== Evaluate Model Responses ==="

python3 -IBu - "$dest" <<'SCORE' 2>&1 | tee "$dest/summary.log"
import sys,json,re

from pathlib import Path
from collections import Counter

d=Path(sys.argv[1])

qs=[
    json.loads(s)
    for s in Path("regression.jsonl").read_text().splitlines()
]

def read(p):
    for line in Path(p).read_text().splitlines():
        if line.startswith("ROW "):
            yield json.loads(line[4:])

old={
    i:(e,a.strip())
    for i,g,t,k,b,q,v,e,a in read("../ab33_7zB6X0OM/ab.log")
    if k=="SFT2" and b=="A"
}

names=("SFT2","Pilot512")

rows={}

for i,k,e,a in read(d/"inference.log"):
    assert (i,k) not in rows
    assert type(e)==bool
    rows[i,k]=(e,a)

assert len(qs)==len(old)==40

assert set(rows)=={
    (i,k)
    for i in range(1,41)
    for k in names
}

diff=[
    i for i in old
    if rows[i,"SFT2"]!=old[i]
]

print("=== Baseline Reproducibility ===")
print("SFT2 baseline reproduced:",40-len(diff),"/ 40")
print("Changed IDs:",diff)

stats={k:Counter() for k in names}

with (d/"answers.jsonl").open("x") as out:

    for x in qs:

        i,q,key=x["id"],x["prompt"],x["expected"]

        math=x["group"]=="Math"
        short=x["mode"]=="Short"

        if q.startswith("请计算9乘以6等于多少"):

            assert key=="54"

            print()
            print("=== Protected Arithmetic Test ===")
            print("Question:",q)
            print("Expected:",key)

            for k in names:
                print(k,repr(rows[i,k][1]),"EOS",rows[i,k][0])

        for k in names:

            eos,raw=rows[i,k]

            a=raw

            if a.startswith("<think>"):
                a=a.partition("</think>")[2].strip()

            ok=(
                eos and bool(a)
                and "<think>" not in a
                and "</think>" not in a
            )

            c=stats[k]

            c["EOS"]+=eos

            c["ShortExact"]+=int(
                short and ok and a==key
            )

            c["MathDigits"]+=int(
                math and short and ok
                and a.isascii() and a.isdigit()
            )

            result=None

            if math:

                expr=q.split("等于多少")[0].removeprefix("请计算")

                hit=re.fullmatch(
                    r"(?:"+re.escape(expr)+r"等于)?([0-9]+)[。.]?",
                    a
                )

                result=(
                    "Unscored" if not ok or not hit
                    else "Right" if hit[1]==key
                    else "Wrong"
                )

                c[result]+=1

            print(
                json.dumps(
                    dict(
                        **x,
                        model=k,
                        eos=eos,
                        raw=raw,
                        math_result=result
                    ),
                    ensure_ascii=False
                ),
                file=out
            )

print()
print("==========================================")
print("       Paired Regression Results")
print("==========================================")

for k,c in stats.items():

    assert c["Right"]+c["Wrong"]+c["Unscored"]==24

    print()
    print("Model:",k)
    print("EOS:",c["EOS"],"/ 40")
    print("ShortExact:",c["ShortExact"],"/ 20")
    print("MathDigits:",c["MathDigits"],"/ 12")
    print("Math Right:",c["Right"],"/ 24")
    print("Math Wrong:",c["Wrong"],"/ 24")
    print("Math Unscored:",c["Unscored"],"/ 24")

print()

print(
    "Changed outputs:",
    sum(rows[i,"SFT2"]!=rows[i,"Pilot512"] for i in old),
    "/ 40"
)

print("Total Responses:",len(rows))
SCORE

cd "$dest"

echo "=== Generate Checksums ==="

sha256sum inference.log answers.jsonl summary.log > SHA256SUMS

sha256sum -c SHA256SUMS

echo "=== Evaluation Files ==="

ls -lh

echo "=========================================="
echo "SFT PILOT COMPARISON COMPLETE"
echo "=========================================="

echo "Results: $dest"
