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

"$py" -u eval_llm.py --load_from model --save_dir out --weight sft_p16v_b4_01 --hidden_size 768 --num_hidden_layers 8 --use_moe 0 --device cuda:0 --max_new_tokens 128 --temperature 0.85 --top_p 0.95 --open_thinking 0 --historys 0 <<'QUESTIONS'
1
你好，请介绍一下你自己。
中国的首都是哪里？
请计算15加27等于多少。
什么是人工智能？
请用一句话解释什么是深度学习。
什么是5G移动通信技术？
什么是Kubernetes？
请解释一下什么是云计算。
请将“今天天气很好”翻译成英文。
请写一首关于春天的五言绝句。

QUESTIONS
