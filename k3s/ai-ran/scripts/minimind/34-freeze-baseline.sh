#!/usr/bin/env bash
set -euo pipefail
umask 077

cd "$(dirname "$0")"

src=../ab33_7zB6X0OM/ab.log

[[ -s "$src" && ! -L "$src" ]]

[[ ! -e regression.jsonl && ! -e review.log ]]

python3 -IBu - "$src" <<'PY' 2>&1 | tee review.log
import sys
import json
import re
import hashlib

from pathlib import Path
from collections import Counter,defaultdict

print("==========================================")
print("    MiniMind Baseline Verification")
print("==========================================")

raw=Path(sys.argv[1]).read_bytes()

lines=raw.decode().splitlines()

if lines.count("PREFIX AB COMPLETE")!=1:
    raise SystemExit("Expected one complete run")

rows={}
questions={}

models=("SFT2","DPO","GRPO")

for line in lines:

    if not line.startswith("ROW "):
        continue

    i,g,m,k,arm,q,key,eos,a=json.loads(line[4:])

    if (i,k,arm) in rows or type(eos)!=bool:
        raise SystemExit("Invalid or repeated row")

    item=[g,m,q,key]

    if questions.setdefault(i,item)!=item:
        raise SystemExit("Paired prompt or answer key mismatch")

    rows[i,k,arm]=(eos,a.strip())

expected={
    (i,k,b)
    for i in range(1,41)
    for k in models
    for b in "AB"
}

if set(rows)!=expected:
    raise SystemExit("Expected 40 prompts x 3 models x 2 prefixes")

groups=Counter(
    (g,m)
    for g,m,q,key in questions.values()
)

expected_groups={
    (g,m):n
    for g,n in [("Facts",8),("Math",12)]
    for m in ("Plain","Short")
}

if groups!=expected_groups:
    raise SystemExit("Unexpected groups")

print("Source SHA256:",hashlib.sha256(raw).hexdigest())
print("Total Responses:",len(rows))
print("Total Prompts:",len(questions))
print("Response Integrity: PASS")

stats=defaultdict(Counter)

review=[]

for (i,k,arm),(eos,a) in sorted(rows.items()):

    g,m,q,key=questions[i]

    c=stats[k,arm]

    c["EOS"]+=int(eos)

    if a.startswith("<think>"):

        c["Think"]+=1

        body,end,a=a[7:].partition("</think>")

        if not end:
            c["Open"]+=1
            continue

        c["Nonempty" if body.strip() else "Empty"]+=1

    a=a.strip()

    if "<think>" in a or "</think>" in a:
        c["Malformed"]+=1
        continue

    if not a:
        c["Blank"]+=1
        continue

    c["Visible"]+=1

    if not eos:
        c["Cut"]+=1
        continue

    if m=="Short":

        c["Exact"]+=int(a==key)

        c["Digits"]+=int(
            g=="Math"
            and a.isascii()
            and a.isdigit()
        )

    if g=="Math":

        expr=q.split("等于多少")[0].removeprefix("请计算")

        hit=re.fullmatch(
            r"(?:"+re.escape(expr)+r"等于)?([0-9]+)[。.]?",
            a
        )

        if hit:
            c["Right" if hit[1]==key else "Wrong"]+=1
        else:
            review.append([i,k,arm,expr,key,a])

print("=== Save Regression Dataset ===")

with open(
    "regression.jsonl",
    "x",
    encoding="utf-8"
) as f:

    for i,(g,m,q,key) in sorted(questions.items()):

        print(
            json.dumps(
                dict(
                    id=i,
                    group=g,
                    mode=m,
                    prompt=q,
                    expected=key
                ),
                ensure_ascii=False
            ),
            file=f
        )

print("Regression Prompts:",len(questions))

print("\n==========================================")
print("       Baseline Evaluation Summary")
print("==========================================")

for k in models:

    for arm in "AB":

        c=stats[k,arm]

        fields=(
            "EOS Think Open Nonempty Empty "
            "Malformed Blank Visible Cut"
        ).split()

        print(
            k,
            arm,
            *(f"{x}={c[x]}" for x in fields)
        )

        print(
            "  ShortExact",c["Exact"],"/20",
            "MathDigits",c["Digits"],"/12",
            "Math24 Right",c["Right"],
            "Wrong",c["Wrong"],
            "Unscored",24-c["Right"]-c["Wrong"]
        )

print("\n=== Completed math needing review ===")

for row in review:
    print(json.dumps(row,ensure_ascii=False))

print("=== Regression Dataset Saved ===")
PY

echo "=== Generate Checksums ==="

sha256sum "$src" regression.jsonl > SHA256SUMS

sha256sum -c SHA256SUMS

echo "=== Baseline Files ==="

ls -lh

echo "=========================================="
echo "BASELINE READY"
echo "=========================================="
