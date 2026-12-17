#!/usr/bin/env bash
set -euo pipefail
export PATH="$HOME/.local/bin:/usr/lib/wsl/lib:$PATH"
exec "$HOME/.venv-minimind-train/bin/python" -u - "$@" <<'PY'

from pathlib import Path
import hashlib,json,os,sys,subprocess as sp,random,tempfile,fcntl,math,shutil

root = Path.home()/"minimind"
runs = Path.home()/"minimind-runs"

runs.mkdir(exist_ok=True)

os.chdir(root/"trainer")
sys.path.insert(0,str(root))

os.environ.update(
    HF_HUB_OFFLINE="1",
    TOKENIZERS_PARALLELISM="false",
    PYTHONDONTWRITEBYTECODE="1"
)

def check(ok,msg):
    if not ok:
        raise SystemExit(str(msg))

def sha(p):
    with p.open("rb") as f:
        return hashlib.file_digest(f,"sha256").hexdigest()

def lock_gpu():
    global lock
    lock = (runs/"train.lock").open("a")
    fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
expected='ee934a8a455ccc99d1334d63e1254dd1d64f497fd067cfcbb71e3043f5b46768'

src = root/"dataset/dpo.jsonl"

check(sha(src)==expected,"Invalid DPO source")

from transformers import AutoTokenizer
from dataset.lm_dataset import DPODataset,post_processing_chat

tok = AutoTokenizer.from_pretrained(
    "../model",
    local_files_only=True
)

ds = DPODataset(str(src),tok,max_length=1024)

def key(c):
    h=[
        (m["role"],m["content"].replace("\r\n","\n").strip())
        for m in c[:-1]
    ]

    return hashlib.sha256(
        json.dumps(h,ensure_ascii=False).encode()
    ).hexdigest()

def labels(prompt,remove):
    ids=tok(
        post_processing_chat(
            prompt,
            remove_empty_think=remove
        )
    ).input_ids

    if len(ids)>1024:
        return []

    return [
        t for t,m in zip(
            ids[1:],
            ds.generate_loss_mask(ids)[1:]
        ) if m
    ]

def valid(row):
    c,r=row["chosen"],row["rejected"]

    if len(c)<2 or c[:-1]!=r[:-1]:
        return False

    if any(x[-1]["role"]!="assistant" for x in (c,r)):
        return False

    a,b=[x[-1]["content"].strip() for x in (c,r)]

    if not a or not b or a==b:
        return False

    if "2265/877" in c[-2]["content"] and "2.570" in a:
        return False

    ps=[
        tok.apply_chat_template(
            x,
            tokenize=False,
            add_generation_prompt=False
        )
        for x in (c,r)
    ]

    for remove in (False,True):
        x,y=[labels(p,remove) for p in ps]

        if not x or not y or x==y:
            return False

    return True

def save(path,ids):
    with path.open("x") as f:
        for i in ids:
            print(
                json.dumps(ds.samples[i],ensure_ascii=False),
                file=f
            )

pilots=set()

for new,old,n in [
    ("dpo_smoke32","dpo_smoke32_gBIEJo4V",32),
    ("dpo_pilot512","dpo_pilot512_PHZHGwGy",512)
]:
    folder=runs/old if (runs/old/"data.jsonl").exists() else runs/new

    rows=(folder/"data.jsonl").read_text().splitlines()

    check(len(rows)==n,"Missing pilot data")

    pilots.update(
        key(json.loads(line)["chosen"]) for line in rows
    )

items=[]

for i,row in enumerate(ds.samples):
    if i%1000==0:
        print(i,"/",len(ds))

    if valid(row):
        items.append((key(row["chosen"]),i))

groups={g for g,i in items}

check(
    (len(items),len(groups))==(16677,16564),
    "Unexpected filtered count"
)

pool=sorted(groups-pilots)

random.Random(42).shuffle(pool)

hold=set(pool[:828])

train=[i for g,i in items if g not in hold]
val=[i for g,i in items if g in hold]

out=Path(
    tempfile.mkdtemp(dir=runs,prefix="dpo_data_01_")
)

save(out/"train.jsonl",train)
save(out/"validation.jsonl",val)

meta=dict(
    train_pairs=len(train),
    validation_pairs=len(val),
    train_indices=train,
    validation_indices=val,
    seed=42
)

(out/"split.json").write_text(json.dumps(meta))

with (out/"SHA256SUMS").open("x") as f:
    for name in ("train.jsonl","validation.jsonl","split.json"):
        print(sha(out/name),name,sep="  ",file=f)

print("Train",len(train),"Validation",len(val),"Directory",out)

PY
