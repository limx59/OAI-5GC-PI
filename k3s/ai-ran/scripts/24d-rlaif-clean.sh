#!/usr/bin/env bash
set -euo pipefail
umask 077
export PATH="$HOME/.local/bin:$PATH"
unset PYTHONOPTIMIZE
export LC_ALL=C.UTF-8 HF_HUB_OFFLINE=1 HF_DATASETS_OFFLINE=1
export PYTHONDONTWRITEBYTECODE=1 TOKENIZERS_PARALLELISM=false
repo="$HOME/minimind"
runs="$HOME/minimind-runs"
py="$HOME/.venv-minimind-train/bin/python"
reward="$HOME/internlm2-1_8b-reward"
deps="$runs/reward_replay/deps"
export PYTHONPATH="$deps:$repo:$repo/trainer"
cd "$repo"
export SRC="$runs/rlaif_raw/rlaif.jsonl"
echo "8c6634db971fa34b0217f7db4f7c30684f57d20bbb771eb717f1b5aeacb089ba  $SRC" | sha256sum -c -
"$py" -Bu - <<'PYCODE'

import json,os,hashlib,tempfile
from pathlib import Path

rows=[
    r for r in Path(os.environ["SRC"]).read_bytes().splitlines()
    if r.strip()
]

bad={}

for i,r in enumerate(rows):
    c=json.loads(r)["conversations"]

    assert len(c)>=2 and c[-1]["role"]=="assistant"

    if c[-2]["role"]=="assistant":
        bad[i]="assistant_tail"
    elif c[-2]["role"]!="user":
        raise ValueError(i)
    elif not c[-2]["content"].strip():
        bad[i]="empty_user"

print("Records",len(rows))
print("Unexpected records",bad)

assert len(rows)==19502

assert any(
    [i+k for i in bad]==[3332,3987,5013,5534,12338,14344]
    for k in (0,1)
)

good=[r for i,r in enumerate(rows) if i not in bad]

target="a334179453be457be5c967f22e67268e5763243c20decdce8d6952ff55f2e469"

def candidates():
    yield good
    for a in (False,True):
        for sep in (None,(",",":")):
            yield [
                json.dumps(
                    json.loads(r),
                    ensure_ascii=a,
                    separators=sep
                ).encode()
                for r in good
            ]

out=Path.home()/"minimind-runs/rlaif_clean"
out.mkdir()

for group in candidates():
    for end in (b"\n",b""):
        blob=b"\n".join(group)+end

        if hashlib.sha256(blob).hexdigest()==target:
            (out/"train.jsonl").write_bytes(blob)

            (out/"manifest.json").write_text(
                json.dumps(dict(
                    rows=len(good),
                    excluded_zero_based=bad,
                    sha256=target
                ))
            )

            print(out,len(good),target)

            from transformers import AutoTokenizer
            from dataset.lm_dataset import RLAIFDataset

            tok=AutoTokenizer.from_pretrained(
                "./model",
                local_files_only=True
            )

            ds=RLAIFDataset(
                str(out/"train.jsonl"),
                tok,
                max_length=1024,
                thinking_ratio=0.0
            )

            sizes=[
                len(tok(
                    ds[i]["prompt"],
                    add_special_tokens=False
                )["input_ids"])
                for i in range(len(ds))
            ]

            assert len(sizes)==19496 and min(sizes)>0

            print("Min/mean/max",min(sizes),sum(sizes)/len(sizes),max(sizes))


            import random
            ids=[8025,3359,820,3649]
            pool=[n for n in range(1,len(good)+1) if n not in ids]
            for name,nums in [("smoke",ids),("pilot",random.Random(43).sample(pool,64))]:
                (out/(name+".jsonl")).write_bytes(b"".join(good[n-1]+b"\n" for n in nums))
            raise SystemExit(0)

raise SystemExit("Clean data hash mismatch")
PYCODE
