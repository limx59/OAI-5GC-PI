#!/usr/bin/env bash
set -euo pipefail
umask 077
export PATH="$HOME/.local/bin:$PATH"
unset PYTHONOPTIMIZE
cd "$HOME/minimind-runs"

run="$PWD/grpo_split_linux"
mkdir "$run"

echo "Run Directory: $run"

cd "$run"

"$HOME/.venv-minimind-train/bin/python" -I -B -u - <<'PY' 2>&1 | tee -a prepare.log
import json, hashlib, random, unicodedata
from pathlib import Path
from collections import defaultdict

root = Path.home() / "minimind-runs"
src = root / "rlaif_clean/train.jsonl"

digest = hashlib.sha256(src.read_bytes()).hexdigest()

if digest != "a334179453be457be5c967f22e67268e5763243c20decdce8d6952ff55f2e469":
    raise SystemExit("Source checksum mismatch")

def read(path):
    return [json.loads(x) for x in path.read_bytes().splitlines() if x.strip()]

def key(row):
    c = row["conversations"]
    assert c[-1]["role"] == "assistant" and c[-2]["role"] == "user"
    return tuple(" ".join(unicodedata.normalize("NFKC", m["content"]).casefold().split())
                 for m in c[:-1] if m["role"] == "user")

rows = read(src)

assert len(rows) == 19496

groups = defaultdict(list)

for i, row in enumerate(rows, 1):
    groups[key(row)].append(i)

smoke = read(root / "grpo_smoke4/smoke.jsonl")
pilot = read(root / "grpo_g512/pilot.jsonl")

assert len(smoke) == 4 and len(pilot) == 64

for p in ("grpo_g128", "grpo_g256"):
    assert read(root / p / "pilot.jsonl") == pilot, p

seen = set(map(key, smoke + pilot))

assert seen <= groups.keys()

pool = sorted(groups.keys() - seen)

random.Random(42).shuffle(pool)

val = set()

for k in pool:
    if len(val) + len(groups[k]) <= 975:
        val.update(groups[k])

    if len(val) == 975:
        break

assert len(val) == 975

for name, flag in [("train", False), ("validation", True)]:
    with open(name + ".jsonl", "x", encoding="utf-8") as f:
        for i, row in enumerate(rows, 1):
            if (i in val) == flag:
                print(json.dumps(row, ensure_ascii=False), file=f)

a, b = read(Path("train.jsonl")), read(Path("validation.jsonl"))

train, valid = set(map(key, a)), set(map(key, b))

assert (len(a), len(b)) == (18521, 975)
assert not train & valid and not seen & valid and seen <= train

meta = dict(seed=42, source_sha256=digest, validation_rows_1based=sorted(val),
            train_rows=len(a), validation_rows=len(b), prompt_groups=len(groups))

Path("split.json").write_text(json.dumps(meta, indent=2) + "\n")

print("Train:", len(a), "Validation:", len(b), "Groups:", len(groups))
print("Train/validation overlap:", len(train & valid))
print("Smoke and pilot/validation overlap:", len(seen & valid))
PY

sha256sum train.jsonl validation.jsonl split.json > SHA256SUMS

sha256sum -c SHA256SUMS

date -Is > DONE

echo "GRPO SPLIT PASS: $PWD"
