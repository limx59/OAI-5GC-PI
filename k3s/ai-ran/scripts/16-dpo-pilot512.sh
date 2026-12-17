#!/usr/bin/env bash
set -euo pipefail
umask 077
export PATH="$HOME/.local/bin:$PATH"
unset PYTHONOPTIMIZE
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
job='dpo_pilot512'
prefix='dpo_pilot512'
opts={'from_weight': 'sft_p16v_b4_02', 'save_weight': 'dpo_pilot512', 'save_dir': '../out', 'from_resume': 0, 'device': 'cuda:0', 'dtype': 'bfloat16', 'epochs': 1, 'hidden_size': 768, 'num_hidden_layers': 8, 'use_moe': 0, 'batch_size': 2, 'accumulation_steps': 2, 'max_seq_len': 1024, 'learning_rate': '4e-8', 'num_workers': 0, 'log_interval': 1, 'save_interval': 512, 'beta': 0.15}
trainer='train_dpo.py'
acc=2

lock_gpu()

run=runs/job
cfg=run/"settings.json"

base=root/"out"/(opts["from_weight"]+"_768.pth")

import torch

torch.set_num_threads(4)

weight=root/"out"/(prefix+"_768.pth")
ck=root/"checkpoints"/(prefix+"_768_resume.pth")

def load(p):
    return torch.load(
        p,
        map_location="cpu",
        weights_only=True,
        mmap=True
    )

def verify(partial=False):
    c=load(ck)

    step=int(c["step"])

    check(
        c["epoch"]==0 and c.get("world_size",1)==1,
        "Unexpected checkpoint"
    )

    check(
        (0<step<total and step%acc==0)
        if partial else step==total,
        "Unexpected step"
    )

    updates={
        int(v["step"])
        for v in c["optimizer"]["state"].values()
    }

    check(
        updates=={math.ceil(step/acc)},
        "Optimizer mismatch"
    )

    m=c["model"]

    check(
        len(m)==91 and all(
            torch.isfinite(v).all() for v in m.values()
        ),
        "Invalid checkpoint"
    )

    if not partial:
        w=load(weight)

        check(
            w.keys()==m.keys() and all(
                torch.isfinite(v).all()
                and torch.equal(v,m[k].half())
                for k,v in w.items()
            ),
            "Weight mismatch"
        )

    print("Step",step,"Updates",updates,"PASS")

for p in (run,weight,ck,ck.parent/weight.name):
    check(not os.path.lexists(p),f"Existing path: {p}")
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

check(
    torch.cuda.is_available() and torch.cuda.is_bf16_supported(),
    "CUDA BF16 required"
)

base_hash=sha(base)

parents={
    "pretrain_p16v_b4_01":(
        "full_b4_01",
        "b6f966d06d3d03e5c4291ca521f2bef76e5facf4d3f063e1d49e1d5b7d000851"
    ),
    "sft_p16v_b4_01":(
        "sft_b4_01",
        "c5c6854e4e56080620bf0d0beabb4e115e2434fa11eb39e130e67199304ddec0"
    ),
    "sft_p16v_b4_02":(
        "sft_b4_02",
        "cef5adbaec120d042599058fc309945f6d23c8cf3626b60fe13268e359b5eb36"
    )
}

prev,expected=parents[opts["from_weight"]]

if base_hash!=expected:
    sums=runs/prev/"SHA256SUMS"

    check(
        (runs/prev/"DONE").is_file()
        and sums.is_file()
        and f"{base_hash}  {base}" in sums.read_text().splitlines(),
        "Unverified input model"
    )
run.mkdir()
count=512

order=list(range(len(ds)))

random.Random(42 if count==32 else 43).shuffle(order)

ids=[]

for i in order:
    if valid(ds.samples[i]):
        ids.append(i)

        if len(ids)==count:
            break

check(len(ids)==count,"Insufficient pairs")

data=run/"data.jsonl"

save(data,ids)

total=math.ceil(count/opts["batch_size"])

opts["data_path"]=str(data)

settings=dict(
    args=dict(opts,from_resume=0),
    base=base_hash,
    data=sha(data),
    trainer=sha(Path(trainer))
)
cfg.write_text(json.dumps(settings,indent=2))

import datetime

cmd=[sys.executable,"-u",trainer]

for k,v in opts.items():
    cmd.extend(["--"+k,str(v)])

os.environ["HF_DATASETS_CACHE"]=str(run/"cache")

rc=1
mon=None

with (run/"train.log").open("a",buffering=1) as log, \
     (run/"gpu.csv").open("a") as gpu:
    try:
        print(datetime.datetime.now(),cmd,file=log)

        mon=sp.Popen(
            [
                "nvidia-smi",
                "--format=csv",
                "-l","10",
                "--query-gpu=timestamp,memory.used,utilization.gpu,temperature.gpu,power.draw,clocks.sm"
            ],
            stdout=gpu,
            stderr=log
        )

        sp.run(
            cmd,
            stdout=log,
            stderr=sp.STDOUT,
            check=True,
            pass_fds=(lock.fileno(),)
        )

        verify()

        check(
            sha(base)==base_hash,
            "Input model changed"
        )

        (run/"SHA256SUMS").write_text(
            "".join(
                f"{sha(f)}  {f}\n"
                for f in [weight,ck]
            )
        )

        (run/"DONE").write_text(
            datetime.datetime.now().astimezone().isoformat()+"\n"
        )

        print("TRAINING PASS",file=log)

        rc=0

    finally:
        (run/"exit.code").write_text(str(rc)+"\n")

        if mon and mon.poll() is None:
            mon.terminate()

PY
