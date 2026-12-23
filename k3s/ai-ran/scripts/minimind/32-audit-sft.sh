#!/usr/bin/env bash
set -euo pipefail

export LC_ALL=C.UTF-8
export CUDA_VISIBLE_DEVICES=""
export HF_HUB_OFFLINE=1
export HF_DATASETS_OFFLINE=1
export TOKENIZERS_PARALLELISM=false

cd "$HOME/minimind"

echo "=========================================="
echo "       MiniMind SFT Dataset Audit"
echo "=========================================="

echo "Start Time: $(date)"

echo "=== Verify Source Code ==="

test "$(git rev-parse HEAD)" = 96de8920ad12d888fb5c1c8ab4a42065f4c2ed98

git diff --quiet HEAD -- model dataset/lm_dataset.py trainer/train_full_sft.py

git log -1 --oneline

echo "=== Verify Original SFT Dataset ==="

echo 'abb1e76b2056e14728beb78db96b7b3c491a0bef1ed3e34a9b381b28f29fa518  dataset/sft_t2t_mini.jsonl' |
  sha256sum -c -

"$HOME/.venv-minimind-train/bin/python" -Bu - <<'PY'
import json
import re
import unicodedata
import inspect

from collections import Counter
from transformers import AutoTokenizer
from dataset import lm_dataset as ds

tok=AutoTokenizer.from_pretrained(
    "./model",
    local_files_only=True
)

print("=== SFT loading and labels ===")

for name in (
    "pre_processing_chat",
    "post_processing_chat",
    "SFTDataset"
):
    if hasattr(ds,name):
        print(inspect.getsource(getattr(ds,name)))

print("=== Raw chat template probe ===")

u=[
    dict(
        role="user",
        content="请计算18加25等于多少。只写数字。"
    )
]

p=tok.apply_chat_template(
    u,
    tokenize=False,
    add_generation_prompt=True,
    open_thinking=False
)

t=tok.apply_chat_template(
    u+[dict(role="assistant",content="43")],
    tokenize=False,
    add_generation_prompt=False
)

print("Inference",repr(p))

print("Full chat",repr(t))

print("Prefix match",t.startswith(p))

print(
    "EOS",
    repr(tok.eos_token),
    tok.eos_token_id,
    "PAD",
    tok.pad_token_id
)

print(
    "EOS after answer",
    "43" in t and tok.eos_token_id in tok.encode(
        t.rsplit("43",1)[1],
        add_special_tokens=False
    )
)

short=re.compile(
    r"(?:只|仅)(?:需|要|能|用|允许)?(?:输出|写|返回|给出|回答)|(?:不要|无需|不加)解释"
)

expr=re.compile(
    r"(?:请)?(?:计算(?:一下)?)?[0-9]{1,3}(?:加上?|减去?|乘以?|除以|[+*/×÷-])[0-9]{1,3}(?:等于多少|等于几|是多少|是几|=)?[?。.!]*"
)

digits=re.compile(r"[0-9]+")

ends42=re.compile(r"(?<![\d.])42[.。]?$")

count=Counter()

print("=== Raw SFT coverage ===")

with open(
    "dataset/sft_t2t_mini.jsonl",
    encoding="utf-8"
) as f:

    for line in f:

        if not line.strip():
            continue

        row=json.loads(line)

        c=(
            row.get("conversations")
            or row.get("messages")
            or []
        )

        count["rows"]+=1

        if count["rows"]%200000==0:
            print("Processed",count["rows"])

        for x,y in zip(c,c[1:]):

            if x.get("role")!="user" or y.get("role")!="assistant":
                continue

            a,b=x.get("content"),y.get("content")

            if not isinstance(a,str) or not isinstance(b,str):
                count["nontext"]+=1
                continue

            q="".join(
                unicodedata.normalize("NFKC",a).split()
            )

            v=b.rsplit("</think>",1)[-1].strip()

            count["pairs"]+=1

            for k,flag in [
                ("all",True),
                ("short_hint",short.search(q)),
                ("arithmetic",expr.fullmatch(q))
            ]:

                if flag:

                    count[k]+=1

                    count[k+"_digits"]+=int(
                        bool(digits.fullmatch(v))
                    )

                    count[k+"_42"]+=int(
                        bool(ends42.search(v))
                    )

                    count[k+"_brief"]+=int(
                        0<len(v)<=8
                    )

if count["rows"]!=905718 or not count["pairs"]:
    raise SystemExit(f"Check dataset format: {count}")

print("\n==========================================")
print("       SFT Dataset Statistics")
print("==========================================")

print("Rows",count["rows"])
print("Text pairs",count["pairs"])
print("Nontext",count["nontext"])

for k in ("all","short_hint","arithmetic"):

    print(
        k,
        "pairs",count[k],
        "1-8 chars",count[k+"_brief"],
        "digits only",count[k+"_digits"],
        "ends in 42",count[k+"_42"]
    )

print("==========================================")
print("SFT AUDIT COMPLETE")
print("==========================================")
PY

echo "End Time: $(date)"
