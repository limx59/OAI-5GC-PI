#!/usr/bin/env bash
set -euo pipefail
umask 077
export PATH="$HOME/.local/bin:$PATH"
unset PYTHONOPTIMIZE
mkdir -p "$HOME/minimind-runs"
exec > >(tee -a "$HOME/minimind-runs/sft-comparison.log") 2>&1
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
prefixes=['sft_p16v_b4_01', 'sft_p16v_b4_02']

lock_gpu()

import torch

from transformers import AutoTokenizer
from model.model_minimind import MiniMindConfig,MiniMindForCausalLM

tok=AutoTokenizer.from_pretrained(
    "../model",
    local_files_only=True
)

questions=[
    "你好，请介绍一下你自己。",
    "中国的首都是哪里？",
    "请计算15加27等于多少。",
    "请将“今天天气很好”翻译成英文。",
    "什么是人工智能？",
    "请用一句话解释什么是深度学习。",
    "什么是5G移动通信技术？",
    "什么是Kubernetes？",
    "什么是云计算？",
    "太阳为什么会发光？",
    "如果一个苹果3元，买5个苹果需要多少钱？",
    "小明比小红高，小红比小刚高，谁最高？",
    "请列出四个季节的名称，不要解释。",
    "请用两句话介绍一下水的循环过程。",
    "请写一首关于春天的四句短诗。"
]

with torch.inference_mode():
    for prefix in prefixes:
        net=MiniMindForCausalLM(
            MiniMindConfig(
                hidden_size=768,
                num_hidden_layers=8,
                use_moe=False
            )
        )

        path=root/"out"/(prefix+"_768.pth")

        net.load_state_dict(
            torch.load(
                path,
                map_location="cpu",
                weights_only=True
            ),
            strict=True
        )

        net.half().eval().cuda()

        print(prefix,sha(path))

        for q in questions:
            prompt=tok.apply_chat_template(
                [dict(role="user",content=q)],
                tokenize=False,
                add_generation_prompt=True,
                open_thinking=False
            )

            x=tok(
                prompt,
                return_tensors="pt",
                add_special_tokens=False
            ).input_ids.cuda()

            answer=[]

            for _ in range(128):
                t=net(x).logits[:,-1,:].argmax(
                    -1,
                    keepdim=True
                )

                if t.item()==tok.eos_token_id:
                    break

                answer.append(t.item())

                x=torch.cat([x,t],dim=1)

            print(
                q,
                tok.decode(answer,skip_special_tokens=True),
                len(answer),
                sep="\n",
                flush=True
            )

        del net

PY
