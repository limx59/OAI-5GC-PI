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
echo "    MiniMind Prompt Prefix A/B Test"
echo "=========================================="

echo "Start Time: $(date)"

test "$(git rev-parse HEAD)" = 96de8920ad12d888fb5c1c8ab4a42065f4c2ed98

git diff --quiet HEAD -- model dataset/lm_dataset.py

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

from collections import Counter, defaultdict
from dataset.lm_dataset import SFTDataset, post_processing_chat
from types import SimpleNamespace
from transformers import AutoTokenizer
from model.model_minimind import MiniMindConfig, MiniMindForCausalLM

torch.manual_seed(42)

print("GPU:",torch.cuda.get_device_name(0))
print("Precision: FP16")
print("Decoding: Greedy")
print("Reward Model: Disabled")
print("Test Prompts: 40")
print("Expected Responses: 240")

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

tail="<think>\n\n</think>\n\n"

probe=SimpleNamespace(
    max_length=768,
    bos_id=tok(
        tok.bos_token+"assistant\n",
        add_special_tokens=False
    ).input_ids,
    eos_id=tok(
        tok.eos_token+"\n",
        add_special_tokens=False
    ).input_ids
)

stats=defaultdict(Counter)
checks=Counter()
n=0

with torch.inference_mode():

    for group,items in [
        ("Facts",facts),
        ("Math",math)
    ]:

        for mode in ("Plain","Short"):

            for q,key,*refs in items:

                hint=(
                    "只写阿拉伯数字，不加单位、标点或解释。"
                    if key.isdigit()
                    else "只写答案，不加标点或解释。"
                )

                question=q if mode=="Plain" else q+hint

                h=[dict(role="user",content=question)]

                p=tok.apply_chat_template(
                    h,
                    tokenize=False,
                    add_generation_prompt=True,
                    open_thinking=False
                )

                t=tok.apply_chat_template(
                    h+[dict(role="assistant",content=key)],
                    tokenize=False,
                    add_generation_prompt=False
                )

                if not p.endswith(tail) or p.count(tail)!=1:
                    raise SystemExit("Unexpected inference prefix")

                valid={norm(s) for s in [key,*refs]}

                for arm in ("A","B"):

                    prefix=p if arm=="A" else p[:-len(tail)]

                    x=tok(
                        prefix,
                        add_special_tokens=False,
                        return_tensors="pt"
                    ).input_ids.cuda()

                    full=post_processing_chat(
                        t,
                        remove_empty_think=(arm=="B")
                    )

                    suffix=tok(
                        key+tok.eos_token+"\n",
                        add_special_tokens=False
                    ).input_ids

                    ids=tok(full).input_ids[:768]

                    checks[arm]+=int(
                        ids==x[0].tolist()+suffix
                    )

                    lab=SFTDataset.generate_labels(
                        probe,
                        ids+[tok.pad_token_id]*(768-len(ids))
                    )

                    checks[arm+"L"]+=int(
                        lab[len(ids)-len(suffix):len(ids)]==suffix
                        and all(z==-100 for z in lab[len(ids):])
                    )

                    if n==0:
                        print(arm,repr(prefix))

                    for k,m in models.items():

                        raw,eos=answer(m,x,64)

                        text=re.sub(
                            r"^<think>\s*</think>\s*",
                            "",
                            raw,
                            count=1
                        )

                        s=stats[group,mode,k,arm]

                        s["N"]+=1
                        s["EOS"]+=int(eos)
                        s["Think"]+=int(raw.startswith("<think>"))
                        s["Match"]+=int(eos and norm(text) in valid)
                        s["Raw"]+=int(eos and raw==key)
                        s["Exact"]+=int(eos and text==key)
                        s["Digits"]+=int(
                            eos and text.isascii() and text.isdigit()
                        )

                        print(
                            "ROW",
                            json.dumps(
                                [
                                    n+1,group,mode,k,arm,
                                    question,key,eos,raw
                                ],
                                ensure_ascii=False
                            )
                        )

                n+=1

                if n%5==0:
                    print("Progress",n,"/ 40")

if n!=40 or sum(s["N"] for s in stats.values())!=240:
    raise SystemExit("Incomplete evaluation")

print("==========================================")
print("      Prefix A/B Evaluation Summary")
print("==========================================")

for arm in ("A","B"):

    print(
        arm,
        "Token alignment",
        checks[arm],"/",n,
        "Target+EOS labels",
        checks[arm+"L"],"/",n
    )

for (g,mode,k,arm),s in stats.items():

    fields=["N","EOS","Think","Match"]

    if mode=="Short":
        fields+=["Raw","Exact"]

        if g=="Math":
            fields+=["Digits"]

    print(
        g,mode,k,arm,
        *(f"{f}={s[f]}" for f in fields)
    )

print("==========================================")
print("PREFIX AB COMPLETE")
print("==========================================")
PY

echo "End Time: $(date)"
