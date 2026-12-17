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

with torch.inference_mode():
    z=load("pretrain_p16v_b4_01")(
        torch.tensor([[1968,294]])
    ).logits

    print(z.shape)

    assert tuple(z.shape)==(1,2,6400)
    assert torch.isfinite(z).all()

print("PRETRAIN FORWARD PASS")
PYCODE
