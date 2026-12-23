#!/usr/bin/env bash
set -euo pipefail

export LC_ALL=C.UTF-8
export HF_HUB_OFFLINE=1
export TOKENIZERS_PARALLELISM=false

cd "$HOME/minimind"

exec 9<"$HOME/minimind-runs/train.lock"

flock -n 9 || {
  echo "GPU job lock busy"
  exit 1
}

echo "=========================================="
echo "    MiniMind Direct QA Evaluation"
echo "=========================================="

echo "Start Time: $(date)"

test "$(git rev-parse HEAD)" = 96de8920ad12d888fb5c1c8ab4a42065f4c2ed98

git diff --quiet HEAD -- model

echo "=== Verify Model Integrity ==="

sha256sum -c - <<'SUMS'
cef5adbaec120d042599058fc309945f6d23c8cf3626b60fe13268e359b5eb36  out/sft_p16v_b4_02_768.pth
33bd21c127388d32bc20c2071c9055d0d64a68b1bebfcc2e2d4a5dbb87249cc8  out/dpo_p16v_b2_01_768.pth
ec256d02f6a2ff746216f0b702ed041d8b6d0c1531e878591c52636d849911c7  out/grpo_p16v_b1_01_768.pth
SUMS

"$HOME/.venv-minimind-train/bin/python" -Bu - <<'PY'
import json
import torch
import unicodedata
import re
import operator

from transformers import AutoTokenizer
from model.model_minimind import MiniMindConfig, MiniMindForCausalLM

torch.manual_seed(42)

print("GPU:",torch.cuda.get_device_name(0))
print("Precision: FP16")
print("Decoding: Greedy")
print("Reward Model: Disabled")
print("Maximum Output Tokens: 64")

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

def encode(q):
    p=tok.apply_chat_template(
        [dict(role="user",content=q)],
        tokenize=False,
        add_generation_prompt=True,
        open_thinking=False
    )

    return tok(
        p,
        add_special_tokens=False,
        return_tensors="pt"
    ).input_ids.cuda()

def answer(m,x,n):
    y=m.generate(
        input_ids=x.clone(),
        attention_mask=torch.ones_like(x),
        do_sample=False,
        max_new_tokens=n,
        repetition_penalty=1.0,
        eos_token_id=tok.eos_token_id,
        pad_token_id=tok.pad_token_id
    )

    a=y[0,x.size(1):].tolist()

    eos=tok.eos_token_id in a

    if eos:
        a=a[:a.index(tok.eos_token_id)]

    return tok.decode(
        a,
        skip_special_tokens=False
    ).strip(),eos

facts=[
    ("地球的天然卫星叫什么？","月球","地球的天然卫星是月球","月亮"),
    ("水的化学式是什么？","H2O","水的化学式是H2O"),
    ("法国的首都是哪里？","巴黎","法国的首都是巴黎"),
    ("一小时有多少分钟？","60","一小时有60分钟","60分钟"),
    ("太阳系中最大的行星是哪一颗？","木星","太阳系中最大的行星是木星"),
    ("三角形有几条边？","3","三角形有3条边","3条"),
    ("一千克等于多少克？","1000","一千克等于1000克","1000克"),
    ("一年有几个月？","12","一年有12个月","12个月")
]

math=[]

for op,symbol,fn,pairs in [
    ("加","+",operator.add,[(17,26),(38,45),(56,29)]),
    ("减","-",operator.sub,[(73,28),(91,37),(64,19)]),
    ("乘以","×",operator.mul,[(7,8),(9,6),(12,4)]),
    ("除以","÷",operator.floordiv,[(72,8),(42,7),(63,9)])
]:
    for a,b in pairs:

        if op=="除以" and a%b:
            raise ValueError("Non-integral division")

        t=f"{a}{op}{b}"

        key=str(fn(a,b))

        math.append((
            f"请计算{t}等于多少。",
            key,
            t+"等于"+key,
            f"{a}{symbol}{b}={key}"
        ))

def norm(s):
    return unicodedata.normalize(
        "NFKC",s
    ).strip().rstrip("。.").strip()

models=dict(
    SFT2=load("sft_p16v_b4_02"),
    DPO=load("dpo_p16v_b2_01"),
    GRPO=load("grpo_p16v_b1_01")
)

report=[]

with torch.inference_mode():

    for group,items in [
        ("Facts",facts),
        ("Math",math)
    ]:

        for mode in ("Plain","Short"):

            print("\n==========================================")
            print("Category:",group)
            print("Prompt Mode:",mode)
            print("==========================================")

            hits={k:0 for k in models}
            exact={k:0 for k in models}
            digits={k:0 for k in models}

            for q,key,*refs in items:

                hint=(
                    "只写阿拉伯数字，不加单位、标点或解释。"
                    if key.isdigit()
                    else "只写答案，不加标点或解释。"
                )

                prompt=q if mode=="Plain" else q+hint

                x=encode(prompt)

                valid={norm(v) for v in [key,*refs]}

                print("\nQuestion:",prompt)
                print("Expected:",key)

                for k,m in models.items():

                    a,eos=answer(m,x,64)

                    ok=eos and norm(a) in valid

                    hits[k]+=int(ok)

                    exact[k]+=int(eos and a==key)

                    digits[k]+=int(
                        eos and re.fullmatch(r"[0-9]+",a) is not None
                    )

                    tag=(
                        "MATCH"
                        if ok
                        else ("REVIEW" if eos else "NO_EOS")
                    )

                    print(
                        k,
                        tag,
                        json.dumps(a,ensure_ascii=False)
                    )

            for k in models:

                n=len(items)

                s=(
                    f"{group} {mode} {k}"
                    f" | Match {hits[k]}/{n}"
                    f" | Review {n-hits[k]}"
                )

                if mode=="Short":

                    s+=f" | Exact {exact[k]}/{n}"

                    if group=="Math":
                        s+=f" | DigitsOnly {digits[k]}/{n}"

                report.append(s)

print("\n==========================================")
print("        Direct QA Summary")
print("==========================================")

print(*report,sep="\n")

print("==========================================")
print("DIRECT QA COMPLETE")
print("==========================================")
PY

echo "End Time: $(date)"
