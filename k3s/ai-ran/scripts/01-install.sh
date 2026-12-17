#!/usr/bin/env bash
set -euo pipefail
umask 077
export PATH="$HOME/.local/bin:$PATH"
unset PYTHONOPTIMIZE
repo="$HOME/minimind"
runs="$HOME/minimind-runs"
py="$HOME/.venv-minimind-train/bin/python"

for t in git uv curl tmux flock nvidia-smi; do
    command -v "$t"
done

rev=96de8920ad12d888fb5c1c8ab4a42065f4c2ed98

if [[ ! -e "$repo" && ! -L "$repo" ]]; then
    git clone --no-checkout https://github.com/jingyaogong/minimind.git "$repo"
    git -C "$repo" checkout --detach "$rev"
fi

test "$(git -C "$repo" rev-parse HEAD)" = "$rev"

test -f "$repo/trainer/train_grpo.py"

mkdir -p "$runs" "$repo/out" "$repo/checkpoints"

v="$HOME/.venv-minimind-train"

if [[ ! -e "$v" && ! -L "$v" ]]; then
    uv venv --python 3.11 "$v"
    touch "$v/.linux-minimind"
fi

if [[ -f "$v/.linux-minimind" ]]; then
    uv pip install \
        --python "$py" \
        --torch-backend=cu126 \
        torch==2.6.0+cu126 \
        numpy==1.26.4 \
        datasets==3.6.0 \
        pyarrow==20.0.0 \
        transformers==4.57.6 \
        jinja2==3.1.6
else
    echo "Existing environment preserved"
fi

uv pip check --python "$py"

"$py" -c 'import torch,datasets,transformers; print(torch.__version__,torch.cuda.get_device_name(0)); assert torch.cuda.is_bf16_supported()'
