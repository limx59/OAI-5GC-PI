#!/usr/bin/env bash
set -euo pipefail

export PATH="$HOME/.local/bin:/usr/lib/wsl/lib:$PATH"

cd "$HOME/minimind"

py="$HOME/.venv-minimind-train/bin/python"

runs="$HOME/minimind-runs"

mkdir -p "$runs/logs"

exec 9>>"$runs/train.lock"

flock -n 9 || {
  echo "Another training process is active"
  exit 1
}

if tmux has-session -t '=mm-b4-01' 2>/dev/null; then
  echo "Original training session is active"
  exit 1
fi

if [ -f "$runs/full_b4_01/lock" ]; then
  exec 8>>"$runs/full_b4_01/lock"
  flock -n 8 || exit 1
fi


echo "=== Download Pretraining Dataset ==="

cd "$HOME/minimind/dataset"

file="pretrain_t2t_mini.jsonl"

url="https://huggingface.co/datasets/jingyaogong/minimind_dataset/resolve/main"

hash="6dd6716c84ab36897bdbfc7f88e04f4441c48c1ab7ecee88ce0b0e7d4685560c"

if [ ! -e "$file" ]; then
  if [ ! -f "$file.part" ] ||
     [ "$(stat -c %s "$file.part")" -lt 1241043656 ]; then
    curl -fL --retry 5 \
      --connect-timeout 30 \
      --continue-at - \
      "$url/$file" \
      -o "$file.part"
  fi

  printf "%s  %s\n" "$hash" "$file.part" |
    sha256sum -c - &&
    mv -n "$file.part" "$file"
fi

echo "=== Verify Dataset Integrity ==="

printf "%s  %s\n" "$hash" "$file" |
  sha256sum -c -

ls -lh "$file"

stat -c "%n %s bytes" "$file"

wc -l "$file"

echo "=== Validate Dataset Format ==="

"$py" - <<'PY'
import json
from itertools import islice

path = "pretrain_t2t_mini.jsonl"

with open(path, encoding="utf-8") as f:
    for i, line in enumerate(islice(f, 1000), 1):
        data = json.loads(line)

        assert "text" in data
        assert isinstance(data["text"], str)

assert i == 1000

print("Validated Records:", i)
print("DATASET VALIDATION: PASS")
PY

echo "DATASET PREPARATION: PASS"
