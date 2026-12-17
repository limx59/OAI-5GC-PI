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
export SRC="$runs/rlaif_raw/rlaif.jsonl"

if [[ ! -e "$SRC" ]]; then
    dest=$SRC
    mkdir -p "$(dirname "$dest")"

    SRC=$(mktemp "$runs/raw_XXXXXXXX")

    curl -fsSL --retry 4 --max-time 300 https://huggingface.co/datasets/jingyaogong/minimind_dataset/resolve/f66c92ca277fe7a71a217a1d1e8d43a84684f934/rlaif.jsonl -o "$SRC"
echo "8c6634db971fa34b0217f7db4f7c30684f57d20bbb771eb717f1b5aeacb089ba  $SRC" | sha256sum -c -

    ln -T "$SRC" "$dest"
fi
echo "8c6634db971fa34b0217f7db4f7c30684f57d20bbb771eb717f1b5aeacb089ba  $SRC" | sha256sum -c -
