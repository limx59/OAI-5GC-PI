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
test -s "$runs/sft_b4_01/DONE"
sum=$(sha256sum "$repo/out/sft_p16v_b4_01_768.pth")
grep -Fx -- "$sum" "$runs/sft_b4_01/SHA256SUMS" >/dev/null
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

m=load("sft_p16v_b4_01").half().cuda()

with torch.inference_mode():
    for q in ['中国的首都是哪里？', '请计算15加27等于多少。', '请将“今天天气很好”翻译成英文。', '请用一句话解释什么是深度学习。', '什么是5G移动通信技术？', '什么是Kubernetes？', '请解释一下什么是云计算。']:
        p=tok.apply_chat_template(
            [dict(role="user",content=q)],
            tokenize=False,
            add_generation_prompt=True,
            open_thinking=False
        )

        x=tok(
            p,
            add_special_tokens=False,
            return_tensors="pt"
        ).input_ids.cuda()

        for t,r in [(0, 1), (0, 1.05), (0, 1.1), (0, 1.15)]:
            y=m.generate(
                x,
                max_new_tokens=128,
                do_sample=t>0,
                temperature=t or 1,
                top_p=.95,
                repetition_penalty=r,
                eos_token_id=tok.eos_token_id,
                pad_token_id=tok.pad_token_id
            )

            print(q,t,r,tok.decode(
                y[0,x.shape[1]:],
                skip_special_tokens=True
            ))
PYCODE
