#!/usr/bin/env bash
set -euo pipefail
umask 077
: "${MINIMIND_REPLAY_ROOT:?Set MINIMIND_REPLAY_ROOT to an external replay directory}"
test -d "$MINIMIND_REPLAY_ROOT"
test ! -L "$MINIMIND_REPLAY_ROOT"
MM_REPLAY_STAGE_DIR="$(realpath "$MINIMIND_REPLAY_ROOT")/data35_mtSgFQXo"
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

echo 'fa9821b2a9ed406ba46ef6af5ae8defeae8981ddeafeb34f5bf133241bdf5250  ../ab33_7zB6X0OM/ab.log' |
  sha256sum -c -

ref=$(base64 -w0 regression.jsonl)

{
printf 'export REF=%s\n' "$ref"

cat <<'P16V'
set -euo pipefail
umask 077

export LC_ALL=C.UTF-8
export CUDA_VISIBLE_DEVICES=""
export HF_HUB_OFFLINE=1
export HF_DATASETS_OFFLINE=1
export TOKENIZERS_PARALLELISM=false

cd "$HOME/minimind"

echo "=========================================="
echo "   MiniMind Supplementary SFT Dataset"
echo "=========================================="

echo "Start Time: $(date)"

echo "=== Verify MiniMind Source ==="

test "$(git rev-parse HEAD)" = 96de8920ad12d888fb5c1c8ab4a42065f4c2ed98

git diff --quiet HEAD -- model dataset/lm_dataset.py trainer/train_full_sft.py

git log -1 --oneline

run=$(mktemp -d "$HOME/minimind-runs/sft_extra_data_01_XXXXXXXX")

export HF_DATASETS_CACHE="$run/cache"

echo "Run directory: $run"

"$HOME/.venv-minimind-train/bin/python" -Bu - "$run" <<'PY' 2>&1 | tee "$run/prepare.log"
import os
import sys
import json
import random
import base64
import hashlib
import re
import unicodedata

from collections import Counter
from itertools import combinations
from pathlib import Path
from transformers import AutoTokenizer
from dataset.lm_dataset import SFTDataset

root=Path(sys.argv[1])

seed=3501

rng=random.Random(seed)

def check(ok,msg):
    if not ok:
        raise SystemExit(msg)

def norm(s):
    return "".join(
        unicodedata.normalize("NFKC",s).casefold().split()
    )

def family(op,a,b,c):

    if op in ("减","除以"):
        a,c=c,a

    kind="add" if op in ("加","减") else "mul"

    check(
        (a+b if kind=="add" else a*b)==c,
        "Bad arithmetic label"
    )

    return (kind,min(a,b),max(a,b))

print("=== Load Regression Dataset ===")

frozen=base64.b64decode(
    os.environ.pop("REF"),
    validate=True
)

ref=[
    json.loads(x)
    for x in frozen.splitlines()
]

seen={norm(x["prompt"]) for x in ref}

blocked=set()

for x in ref:

    if x["group"]=="Math":

        m=re.match(
            r"请计算(\d+)(加|减|乘以|除以)(\d+)等于多少",
            x["prompt"]
        )

        check(m,"Unexpected regression prompt")

        blocked.add(
            family(
                m[2],
                int(m[1]),
                int(m[3]),
                int(x["expected"])
            )
        )

check(
    len(ref)==len(seen)==40 and len(blocked)==12,
    "Check baseline"
)

check(
    ("mul",6,9) in blocked,
    "Missing protected 9 x 6"
)

blocked.update([
    ("add",15,27),
    ("add",18,25),
    ("mul",3,5)
])

print("Regression prompts:",len(seen))
print("Blocked arithmetic families:",len(blocked))
print("Protected 9 x 6: PASS")

parts={
    "train":[],
    "validation":[]
}

owners={}

def put(split,group,task,q,a):

    check(
        group not in blocked,
        "Protected family"
    )

    check(
        owners.setdefault(group,split)==split,
        "Group leak"
    )

    check(
        norm(q) not in seen and a.strip()==a and a,
        "Duplicate or invalid pair"
    )

    seen.add(norm(q))

    parts[split].append((task,group,q,a))

print("=== Generate Arithmetic Dataset ===")

for kind,limit in [
    ("add",100),
    ("mul",21)
]:

    pool=[
        (kind,a,b)
        for a,b in combinations(
            range(1 if kind=="add" else 2,limit),
            2
        )
        if (kind!="add" or a+b<100)
        and (kind,a,b) not in blocked
    ]

    for i,g in enumerate(rng.sample(pool,144)):

        split="train" if i<128 else "validation"

        _,a,b=g

        op,inv,c=(
            ("加","减",a+b)
            if kind=="add"
            else ("乘以","除以",a*b)
        )

        for x,o,y,z in [
            (a,op,b,c),
            (b,op,a,c),
            (c,inv,a,b),
            (c,inv,b,a)
        ]:

            check(
                family(o,x,y,z)==g,
                "Wrong inverse"
            )

            t=f"{x}{o}{y}"

            q=f"请计算{t}等于多少。"

            put(
                split,
                g,
                "math_plain",
                q,
                f"{t}等于{z}。"
            )

            hint=rng.choice([
                "只写阿拉伯数字，不加单位、标点或解释。",
                "只输出数字。",
                "只写结果，不要解释。"
            ])

            put(
                split,
                g,
                "math_short",
                q+hint,
                str(z)
            )

print("Arithmetic generation: PASS")

print("=== Generate Instruction Dataset ===")

codes=rng.sample(
    [
        t for t in combinations(
            "ABCDEFGHJKLMNPQRSTUVWXYZ",3
        )
        if t!=("A","B","C")
    ],
    144
)

for i,(letters,n) in enumerate(
    zip(codes,rng.sample(range(200,1000),144))
):

    split="train" if i<128 else "validation"

    w="".join(rng.sample(letters,3))

    g=("code",w,n)

    put(
        split,g,"format",
        f"只输出数字{n}。",
        str(n)
    )

    put(
        split,g,"format",
        f"把{w}转成小写，只输出结果。",
        w.lower()
    )

    put(
        split,g,"format",
        f"将{w}倒序，只写答案。",
        w[::-1]
    )

    put(
        split,g,"format",
        f"编号为{w}{n}，只输出编号，不加标点。",
        f"{w}{n}"
    )

    put(
        split,g,"reading",
        f"资料：货架{w}存有{n}本书。书在哪个货架？只写货架代码。",
        w
    )

print("Instruction generation: PASS")

print("=== Generate Basic Knowledge Dataset ===")

cities=(
    "日本/东京 韩国/首尔 泰国/曼谷 越南/河内 "
    "英国/伦敦 德国/柏林 意大利/罗马 西班牙/马德里 "
    "葡萄牙/里斯本 希腊/雅典 奥地利/维也纳 "
    "瑞典/斯德哥尔摩 挪威/奥斯陆 丹麦/哥本哈根 "
    "芬兰/赫尔辛基 加拿大/渥太华 "
    "澳大利亚/堪培拉 埃及/开罗"
)

words=(
    "apple/苹果 book/书 cat/猫 dog/狗 "
    "tree/树 red/红色 blue/蓝色 sun/太阳 "
    "rain/雨 snow/雪 fish/鱼 bird/鸟 "
    "milk/牛奶 chair/椅子 pencil/铅笔 "
    "flower/花 bread/面包 bus/公共汽车"
)

for kind,pairs in [
    ("capital",cities),
    ("word",words)
]:

    items=pairs.split()

    check(len(items)==18,"Fact count")

    rng.shuffle(items)

    for i,item in enumerate(items):

        split="train" if i<16 else "validation"

        u,v=item.split("/")

        if kind=="capital":

            qa=[
                (f"{u}的首都是哪里？",v),
                (f"{v}是哪个国家的首都？",u)
            ]

        else:

            qa=[
                (f"英文单词{u}的中文意思是什么？",v),
                (f"“{v}”用英语怎么说？",u)
            ]

        for q,a in qa:

            put(
                split,
                (kind,item),
                kind,
                q,
                a+"。"
            )

            put(
                split,
                (kind,item),
                kind,
                q+"只写答案，不加标点或解释。",
                a
            )

print("Knowledge generation: PASS")

print("=== Load MiniMind Tokenizer ===")

tok=AutoTokenizer.from_pretrained(
    "./model",
    local_files_only=True
)

meta=dict(
    seed=seed,
    max_length=256,
    baseline_sha256=hashlib.sha256(frozen).hexdigest(),
    blocked=sorted(blocked),
    index={}
)

for split,items in parts.items():

    rng.shuffle(items)

    check(
        len(items)==(2816 if split=="train" else 352),
        "Split size"
    )

    file=root/(split+".jsonl")

    with file.open("x",encoding="utf-8") as f:

        for task,g,q,a in items:

            chat=[
                dict(
                    role=r,
                    content=s,
                    reasoning_content=None,
                    tools=None,
                    tool_calls=None
                )
                for r,s in [
                    ("user",q),
                    ("assistant",a)
                ]
            ]

            print(
                json.dumps(
                    dict(conversations=chat),
                    ensure_ascii=False
                ),
                file=f
            )

    meta["index"][split]=[
        [task,g]
        for task,g,q,a in items
    ]

    print("\nDataset:",split)
    print("Records:",len(items))

    for k,v in sorted(
        Counter(x[0] for x in items).items()
    ):
        print(k,v)

    print("=== Sample Examples ===")

    for task,g,q,a in items[:5]:
        print("Task:",task)
        print("Question:",q)
        print("Answer:",a)
        print()

    random.seed(seed)

    ds=SFTDataset(
        str(file),
        tok,
        max_length=256
    )

    check(
        len(ds)==len(items),
        "Loader size"
    )

    print("=== Validate Training Labels ===")

    for i,(_,_,q,a) in enumerate(items):

        ids,labels=ds[i]

        active=labels[labels!=-100].tolist()

        check(
            tok.eos_token_id in active
            and tok.pad_token_id not in active,
            f"EOS/PAD {split} {i}"
        )

        target=tok.decode(
            active,
            skip_special_tokens=False,
            clean_up_tokenization_spaces=False
        )

        end=a+tok.eos_token+"\n"

        check(
            target in (
                end,
                "<think>\n\n</think>\n\n"+end
            ),
            f"Check {split} row {i}: {target!r}"
        )

    print(split,"Answer and EOS labels PASS",len(ds))

(root/"manifest.json").write_text(
    json.dumps(
        meta,
        ensure_ascii=False,
        indent=1
    )
)

print("\n==========================================")
print("       Dataset Validation Summary")
print("==========================================")

print("Training Records: 2816")
print("Validation Records: 352")
print("Duplicate Prompts: 0")
print("Cross-split Groups: 0")
print("Protected Families Used: 0")
print("Dataset Generation: PASS")
PY

cd "$run"

echo "=== Generate SHA256 Checksums ==="

sha256sum train.jsonl validation.jsonl manifest.json > SHA256SUMS

sha256sum -c SHA256SUMS

echo "=== Dataset Files ==="

ls -lh train.jsonl validation.jsonl manifest.json SHA256SUMS

echo "=== Available Disk Space ==="

df -h "$HOME"

date -Is > DONE

echo "=========================================="
echo "SFT EXTRA DATA PASS: $run"
echo "=========================================="

echo "End Time: $(date)"
P16V
} | bash -c 'bash -s' 2>&1 | tee "$here/prepare.log"
