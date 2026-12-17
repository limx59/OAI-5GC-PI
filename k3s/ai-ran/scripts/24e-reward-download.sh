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
if [[ ! -e "$reward" && ! -L "$reward" ]]; then
    export HF_HUB_OFFLINE=0 HF_HUB_DISABLE_XET=1
    tmp=$(mktemp -d "$HOME/reward_XXXXXXXX")
    export tmp
"$py" -Bu - <<'PYCODE'

import hashlib,os

from pathlib import Path
from huggingface_hub import snapshot_download

p=Path(os.environ["tmp"])

rev="25f3593492ab4625ce00fce8c5e67802d6e702ca"

names=[
    "config.json",
    "configuration_internlm2.py",
    "modeling_internlm2.py",
    "tokenization_internlm2.py",
    "tokenization_internlm2_fast.py",
    "tokenizer_config.json",
    "special_tokens_map.json",
    "tokenizer.model",
    "model.safetensors.index.json",
    "model-00001-of-00002.safetensors",
    "model-00002-of-00002.safetensors"
]

snapshot_download(
    "internlm/internlm2-1_8b-reward",
    revision=rev,
    allow_patterns=names,
    local_dir=p,
    max_workers=2
)

with (p/"SHA256SUMS").open("x") as out:
    for name in names:
        with (p/name).open("rb") as f:
            print(
                hashlib.file_digest(f,"sha256").hexdigest(),
                name,
                sep="  ",
                file=out
            )

(p/"REVISION").write_text(rev+"\n")
PYCODE
dest=$reward
reward=$tmp

(cd "$reward"
test "$(cat REVISION)" = 25f3593492ab4625ce00fce8c5e67802d6e702ca
echo "ef23756eefdd5adafec225cdc3a920191f41e59a6458da54f0904229875c59ac  SHA256SUMS" | sha256sum -c -
sha256sum -c SHA256SUMS)

    mv -nT "$tmp" "$dest"
    reward=$dest
fi

(cd "$reward"
test "$(cat REVISION)" = 25f3593492ab4625ce00fce8c5e67802d6e702ca
echo "ef23756eefdd5adafec225cdc3a920191f41e59a6458da54f0904229875c59ac  SHA256SUMS" | sha256sum -c -
sha256sum -c SHA256SUMS)
