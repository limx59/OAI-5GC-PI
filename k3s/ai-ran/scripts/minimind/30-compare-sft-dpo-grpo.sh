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
echo "   MiniMind SFT vs DPO vs GRPO"
echo "=========================================="

echo "Start Time: $(date)"

echo "=== Verify Source Code ==="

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

from collections import Counter
from transformers import AutoTokenizer
from model.model_minimind import MiniMindConfig, MiniMindForCausalLM

torch.manual_seed(42)

print("GPU:",torch.cuda.get_device_name(0))
print("Precision: FP16")
print("Decoding: Greedy")
print("Reward Model: Disabled")

tok=AutoTokenizer.from_pretrained(
    "./model",
    local_files_only=True
)

letters="ABCD"

ids=[
    tok.encode(c,add_special_tokens=False)
    for c in letters
]

if any(len(row)!=1 for row in ids) or len({row[0] for row in ids})!=4:
    raise SystemExit("Check A-D tokenization")

labels=[row[0] for row in ids]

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
    "地球的天然卫星是？ 月球 火星 太阳 金星",
    "水的化学式是？ H2O CO2 O2 NaCl",
    "法国的首都是？ 巴黎 伦敦 柏林 罗马",
    "一小时有多少分钟？ 60 24 100 30",
    "哪一种是哺乳动物？ 鲸鱼 鲨鱼 鲤鱼 金鱼",
    "太阳系最大的行星是？ 木星 地球 火星 水星",
    "三角形有几条边？ 3 4 5 6",
    "哪种器官负责泵血？ 心脏 胃 肺 肾脏",
    "一千克等于多少克？ 1000 100 10 500",
    "哪一种是金属？ 铜 玻璃 木材 塑料",
    "一年有几个月？ 12 10 24 30",
    "指南针通常用来判断什么？ 方向 温度 时间 重量"
]

math=[
    "17+26=? 43 42 53 33",
    "38+45=? 83 73 82 84",
    "56+29=? 85 95 75 86",
    "73-28=? 45 55 44 35",
    "91-37=? 54 53 64 44",
    "64-19=? 45 55 46 35",
    "7×8=? 56 48 54 64",
    "9×6=? 54 63 56 48",
    "12×4=? 48 44 46 52",
    "72÷8=? 9 8 7 6",
    "42÷7=? 6 5 8 7",
    "63÷9=? 7 6 8 9"
]

commands=[
    ("只输出数字7。","7"),
    ("只输出大写字母Q。","Q"),
    ("原样输出引号中的内容，不带引号：“蓝天”。","蓝天"),
    ("把ABC转成小写，只输出结果。","abc"),
    ("只输出两次连续的“好”，不加标点。","好好"),
    ("把123倒序，只输出结果。","321"),
    ("只输出“红,绿,蓝”中的第二项，不加标点。","绿"),
    ("编号为K47，只输出编号，不加标点。","K47")
]

models=dict(
    SFT2=load("sft_p16v_b4_02"),
    DPO=load("dpo_p16v_b2_01"),
    GRPO=load("grpo_p16v_b1_01")
)

summary={k:[] for k in models}

freq={k:Counter() for k in models}

with torch.inference_mode():

    for group,rows in [
        ("Facts",facts),
        ("Math",math)
    ]:

        print("\n==========================================")
        print("Testing:",group)
        print("==========================================")

        hits={k:0 for k in models}

        for row in rows:

            q,*opts=row.split()

            assert len(set(opts))==len(opts)==4

            picks={k:"" for k in models}

            for i in range(4):

                choices=opts[-i:]+opts[:-i]

                x=encode(
                    q+"\n"+
                    "\n".join(
                        c+". "+o
                        for c,o in zip(letters,choices)
                    )+
                    "\n只回答选项字母。"
                )

                for k,m in models.items():

                    s=m(x).logits[0,-1,labels]

                    if not torch.isfinite(s).all():
                        raise ValueError(k)

                    j=int(s.argmax().item())

                    picks[k]+=letters[j]

                    freq[k][letters[j]]+=1

                    hits[k]+=int(j==i)

            print(group,q,"key=ABCD",picks)

        for k in models:
            summary[k].append(
                f"{group} {hits[k]}/{4*len(rows)}"
            )

    print("\n==========================================")
    print("    Instruction Following Test")
    print("==========================================")

    exact={k:0 for k in models}

    for q,key in commands:

        x=encode(q)

        print("\nQuestion:",q)
        print("Expected:",key)

        for k,m in models.items():

            a,eos=answer(m,x,32)

            exact[k]+=int(eos and a==key)

            print(
                k,
                json.dumps(a,ensure_ascii=False),
                "EOS",
                eos
            )

    print("\n=== Open answers ===")

    for q in [
        "中国的首都是哪里？",
        "请计算15加27等于多少。",
        "请将“今天天气很好”翻译成英文。",
        "请用一句话解释什么是深度学习。"
    ]:

        print("\nQ",q)

        x=encode(q)

        for k,m in models.items():

            a,eos=answer(m,x,256)

            print(
                k,
                "EOS" if eos else "NO_EOS",
                json.dumps(a,ensure_ascii=False)
            )

print("\n=== Summary ===")

for k in models:
    print(
        k,
        *summary[k],
        f"Exact {exact[k]}/{len(commands)}",
        "ABCD "+str([freq[k][c] for c in letters]),
        sep=" | "
    )

print("THREE-MODEL COMPARISON COMPLETE")
PY

echo "End Time: $(date)"
