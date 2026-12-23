#!/usr/bin/env bash
set -euo pipefail
umask 077
export CUDA_VISIBLE_DEVICES="" HF_ENDPOINT=https://huggingface.co
export HF_HUB_DISABLE_XET=1 HF_HUB_DOWNLOAD_TIMEOUT=120
unset HF_HUB_OFFLINE HF_DATASETS_OFFLINE
cd "$HOME/minimind"

sha256sum -c - <<'SUMS'
e0f26eaff2cb4774b3b97d0ff69315cc803fbdb3ac376f4d242a93d2622b7fc8  trainer/train_agent.py
7e6eb82f760d2e7db3cfbc60a74bed9a179b7d8667fd8b49e4a3c010391707ab  dataset/lm_dataset.py
SUMS

grep -n -B3 -A2 'import swanlab' trainer/train_agent.py || true

run=$(mktemp -d "$HOME/minimind-runs/agent_data_913a714_XXXXXXXX")
echo "P16v data: $run"
cd "$run"

"$HOME/.venv-minimind-train/bin/python" -IBu - <<'PY' 2>&1 | tee prepare.log
from collections import Counter
from hashlib import file_digest
from pathlib import Path
from huggingface_hub import hf_hub_download
import json

repo="jingyaogong/minimind_dataset"
rev="913a714cf00e7a36f6e71a807dadce034eafdf84"

files={
    "agent_rl.jsonl":(
        82036930,
        "cb96bcc8096aecc5eccaab858f75d5ace1dc22da2302c2230457e29744a761ab"
    ),
    "agent_rl_math.jsonl":(
        18372683,
        "5f2f6f8e90d8d5c698561b7540ec8b4bc8cb0a568e329cd4e7fc4d378ccd60cb"
    )
}

print("Dataset",repo,"Revision",rev)

report={"repo":repo,"revision":rev,"files":{}}

for name,(size,expected) in files.items():

    print("Downloading",name)

    p=Path(hf_hub_download(
        repo_id=repo,
        repo_type="dataset",
        filename=name,
        revision=rev,
        local_dir=str(Path.cwd()),
        token=False
    ))

    if p.resolve()!=Path(name).resolve() or p.stat().st_size!=size:
        raise SystemExit("Unexpected path or size: "+str(p))

    with p.open("rb") as f:
        actual=file_digest(f,"sha256").hexdigest()

    print("Bytes",size,"SHA256",actual)

    if actual!=expected:
        raise SystemExit("SHA256 mismatch: "+name)

    fields=Counter()
    gt=Counter()
    rows=blank=0

    with p.open(encoding="utf-8") as f:
        for i,line in enumerate(f,1):

            if not line.strip():
                blank+=1
                continue

            try:
                x=json.loads(line)
            except ValueError as e:
                raise SystemExit(f"{name} line {i}: {e}")

            if not isinstance(x,dict):
                raise SystemExit(f"{name} line {i}: expected object")

            rows+=1
            fields.update(x.keys())
            gt[type(x["gt"]).__name__ if "gt" in x else "missing"]+=1

    if not rows:
        raise SystemExit("Empty file: "+name)

    print("Records",rows,"Blank lines",blank)
    print("Fields",dict(fields),"GT types",dict(gt))

    report["files"][name]=dict(
        bytes=size,
        sha256=actual,
        rows=rows,
        blank=blank,
        fields=fields,
        gt_types=gt
    )

Path("manifest.json").write_text(
    json.dumps(report,indent=2)+"\n"
)
PY

sha256sum agent_rl.jsonl agent_rl_math.jsonl manifest.json > SHA256SUMS
sha256sum --strict -c SHA256SUMS

date -Is > DONE

echo "STEP 49 DOWNLOAD AND JSON CHECK PASS"
echo "P16v data: $run"
