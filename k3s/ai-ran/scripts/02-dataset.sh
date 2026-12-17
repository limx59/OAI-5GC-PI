#!/usr/bin/env bash
set -euo pipefail
umask 077
export PATH="$HOME/.local/bin:$PATH"
unset PYTHONOPTIMIZE
repo="$HOME/minimind"
runs="$HOME/minimind-runs"
py="$HOME/.venv-minimind-train/bin/python"

cd "$repo/dataset"

f=pretrain_t2t_mini.jsonl

h=6dd6716c84ab36897bdbfc7f88e04f4441c48c1ab7ecee88ce0b0e7d4685560c

if [[ ! -e "$f" && ! -L "$f" ]]; then
    t=$(mktemp .pretrain.XXXXXXXX)

    trap 'rm -f "$t"' EXIT

    curl -fL --retry 4 \
        "https://huggingface.co/datasets/jingyaogong/minimind_dataset/resolve/312afb4f76391145c6902f765bb51691c09a12f5/$f" \
        -o "$t"

    echo "$h  $t" | sha256sum -c -

    ln -T "$t" "$f"
fi

echo "$h  $f" | sha256sum -c -
