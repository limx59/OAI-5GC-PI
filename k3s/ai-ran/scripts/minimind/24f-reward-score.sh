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
(cd "$reward"
test "$(cat REVISION)" = 25f3593492ab4625ce00fce8c5e67802d6e702ca
echo "ef23756eefdd5adafec225cdc3a920191f41e59a6458da54f0904229875c59ac  SHA256SUMS" | sha256sum -c -
sha256sum -c SHA256SUMS)

if [[ ! -d "$deps" ]]; then
    mkdir -p "$runs/reward_replay"

    uv pip install --python "$py" --target "$deps" --no-deps --only-binary :all: einops==0.8.1 protobuf==6.33.6 sentencepiece==0.2.1

    echo "$deps"
fi
"$py" -Bu - <<'PYCODE'

import torch,math

from pathlib import Path
from trainer.trainer_utils import LMForRewardModel

m=LMForRewardModel(
    str(Path.home()/"internlm2-1_8b-reward"),
    device="cuda:0",
    dtype=torch.float16
)

tests=[
    ("中国的首都是哪里？","中国的首都是北京。","中国的首都是上海。"),
    ("15加27等于多少？","15加27等于42。","15加27等于43。"),
    ("翻译成英文：今天天气很好。","The weather is very nice today.","Today is Sunday."),
    ("只输出数字7。","7","好的，您需要的数字是7。")
]

with torch.inference_mode():
    for q,a,b in tests:
        x,y=[
            float(m.get_score(
                [dict(role="user",content=q)],
                s
            ))
            for s in (a,b)
        ]

        assert math.isfinite(x) and math.isfinite(y)

        print(q,x,y,"Margin",x-y)
PYCODE
