#!/usr/bin/env bash
set -euo pipefail
umask 077
export PATH="$HOME/.local/bin:$PATH"
unset PYTHONOPTIMIZE
session=mm-dpo-b2-01

if [[ "${1:-}" != --worker ]]; then
  mkdir -p "$HOME/minimind-runs"

  log=$(mktemp "$HOME/minimind-runs/${session}_launch_XXXXXXXX.log")

  echo "Launcher log: $log"

  tmux new-session -d -s "$session" \
    bash "$(realpath "$0")" --worker "$log" "$@"

  echo "Session: $session"

  exit 0
fi

exec >>"$2" 2>&1

shift 2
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
job='dpo_b2_01'
prefix='dpo_p16v_b2_01'
opts={'from_weight': 'sft_p16v_b4_02', 'save_weight': 'dpo_p16v_b2_01', 'save_dir': '../out', 'from_resume': 1, 'device': 'cuda:0', 'dtype': 'bfloat16', 'epochs': 1, 'hidden_size': 768, 'num_hidden_layers': 8, 'use_moe': 0, 'batch_size': 2, 'accumulation_steps': 2, 'max_seq_len': 1024, 'learning_rate': '4e-8', 'num_workers': 0, 'log_interval': 20, 'save_interval': 512, 'beta': 0.15}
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

check(
    len(sys.argv)==2 and Path(sys.argv[1]).is_absolute(),
    "Supply absolute DPO split directory"
)

folder=Path(sys.argv[1])

sp.run(
    ["sha256sum","-c","SHA256SUMS"],
    cwd=folder,
    check=True
)

data=folder/"train.jsonl"

count=json.loads(
    (folder/"split.json").read_text()
)["train_pairs"]

with data.open("rb") as f:
    check(
        sum(1 for _ in f)==count and count>0,
        "Bad train count"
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

total=math.ceil(count/opts["batch_size"])

opts["data_path"]=str(data)

settings=dict(
    args=dict(opts,from_resume=0),
    base=base_hash,
    data=sha(data),
    trainer=sha(Path(trainer))
)

check(
    not (run/"DONE").exists() and cfg.is_file(),
    "Completed or unmanaged run"
)

check(
    json.loads(cfg.read_text())==settings,
    "Resume settings changed"
)

verify(True)

backup=Path(
    tempfile.mkdtemp(dir=run,prefix="resume_")
)

for f in (ck,weight,cfg,run/"train.log",run/"exit.code"):
    if f.is_file():
        check(
            sha(Path(shutil.copy2(f,backup)))==sha(f),
            "Backup failed"
        )

(run/"exit.code").unlink(missing_ok=True)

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
