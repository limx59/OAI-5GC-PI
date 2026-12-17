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

exec 9>>"$runs/train.lock"
flock -n 9 || { echo "Training lock busy"; exit 1; }
if tmux has-session -t '=mm-grpo-b1-01' 2>/dev/null; then exit 1; fi
test -s "$runs/dpo_b2_01/DONE"
sum=$(sha256sum "$repo/out/dpo_p16v_b2_01_768.pth")
grep -Fx -- "$sum" "$runs/dpo_b2_01/SHA256SUMS" >/dev/null

test -s "$runs/sft_b4_02/DONE"
sum=$(sha256sum "$repo/out/sft_p16v_b4_02_768.pth")
grep -Fx -- "$sum" "$runs/sft_b4_02/SHA256SUMS" >/dev/null

export DATA="${1:?Supply the split directory printed by 17}"
[[ "$DATA" == /* ]]

(cd "$DATA" && sha256sum -c SHA256SUMS)
"$py" -Bu - <<'PYCODE'

import torch

from model.model_minimind import MiniMindConfig,MiniMindForCausalLM
from transformers import AutoTokenizer

torch.manual_seed(42)

def load(name):
    m=MiniMindForCausalLM(
        MiniMindConfig(
            hidden_size=768,
            num_hidden_layers=8,
            use_moe=False
        )
    )

    m.load_state_dict(
        torch.load(
            "out/"+name+"_768.pth",
            map_location="cpu",
            weights_only=True
        ),
        strict=True
    )

    return m.eval()

tok=AutoTokenizer.from_pretrained(
    "./model",
    local_files_only=True
)

import os,random
from dataset.lm_dataset import DPODataset

ds=DPODataset(
    os.environ["DATA"]+"/validation.jsonl",
    tok,
    max_length=1024
)

import json
assert len(ds)>0 and len(ds)==json.load(open(os.environ["DATA"]+"/split.json"))["validation_pairs"]

ref=load("sft_p16v_b4_02").float().cuda()
pol=load("dpo_p16v_b2_01").float().cuda()

def gap(m,x,y,mask):
    lp=m(x).logits.float().log_softmax(-1)
    a,b=(lp.gather(-1,y.unsqueeze(-1)).squeeze(-1)*mask).sum(1)
    return a-b

z=[]
random.seed(42)

with torch.inference_mode():
    for i in range(len(ds)):
        row=ds[i]

        args=[
            torch.stack([
                row[f+"_"+s]
                for s in ("chosen","rejected")
            ]).cuda()
            for f in ("x","y","mask")
        ]

        assert args[2].any(1).all()

        z.append(.15*(gap(pol,*args)-gap(ref,*args)).item())

        if (i+1)%100==0:
            print(i+1,len(ds))

z=torch.tensor(z,dtype=torch.float64)

assert torch.isfinite(z).all()

print("DPO validation loss",torch.nn.functional.softplus(-z).mean().item())
print("Wins / ties / losses",int((z>0).sum()),int((z==0).sum()),int((z<0).sum()))
print("Relative win rate",float((z>0).double().mean()))
print("Mean margin",z.mean().item())
PYCODE
