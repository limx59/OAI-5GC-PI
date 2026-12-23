#!/usr/bin/env bash
set -euo pipefail
umask 077
: "${MINIMIND_REPLAY_ROOT:?Set MINIMIND_REPLAY_ROOT to an external replay directory}"
test -d "$MINIMIND_REPLAY_ROOT"
test ! -L "$MINIMIND_REPLAY_ROOT"
MM_REPLAY_STAGE_DIR="$(realpath "$MINIMIND_REPLAY_ROOT")/agent51c_m8Iy2WW6"
test -d "$MM_REPLAY_STAGE_DIR"
test ! -L "$MM_REPLAY_STAGE_DIR"
export MM_REPLAY_STAGE_DIR
cd "$MM_REPLAY_STAGE_DIR"
echo "Historical replay: inputs and checkpoints must be prepared separately"
set -euo pipefail
umask 077

cd "$(dirname "$0")/.."

echo "=== Pi SFT launch settings ==="

for p in 09-sft-b4-01.sh 10-resume-sft-b4-01.sh 11-sft-b4-02.sh 12-resume-sft-b4-02.sh; do
  printf '%s ' "$p"
  grep -Eo 'max_seq_len[^0-9]{1,12}[0-9]+' "$p" | sort -u || echo "not recorded"
done

bash -c 'bash -s' <<'P16V'
set -euo pipefail
umask 077

export CUDA_VISIBLE_DEVICES="" HF_HUB_OFFLINE=1 HF_DATASETS_OFFLINE=1
export TOKENIZERS_PARALLELISM=false LC_ALL=C.UTF-8 GIT_OPTIONAL_LOCKS=0

unset PYTHONOPTIMIZE

cd "$HOME/minimind"

runs="$HOME/minimind-runs"
d="$runs/agent_split_01_6Ira12KJ"
a="$runs/agent_eval51_f381a43eb87dc895_d87af6d316d6/answers.jsonl"

test "$(git rev-parse HEAD)" = 96de8920ad12d888fb5c1c8ab4a42065f4c2ed98

git diff --quiet HEAD -- model dataset/lm_dataset.py trainer

sha256sum -c - <<SUMS
abb1e76b2056e14728beb78db96b7b3c491a0bef1ed3e34a9b381b28f29fa518  dataset/sft_t2t_mini.jsonl
7e6eb82f760d2e7db3cfbc60a74bed9a179b7d8667fd8b49e4a3c010391707ab  dataset/lm_dataset.py
95f883eb461d057a0ab5b77a56c0a523ca48ed1b5d3da74c0c9174804a5fda43  $a
SUMS

(
  cd "$d"
  test -s DONE
  grep -Fx "$(sha256sum index.jsonl)" SHA256SUMS
)

run=$(mktemp -d "$runs/agent_coverage_XXXXXXXX")

echo "P16v report: $run"

export PYTHONPATH="$runs/reward_test_cOhZVVVG/deps:$PWD:$PWD/trainer"

"$HOME/.venv-minimind-train/bin/python" -Bu - "$d" "$a" "$run" <<'PY' | tee "$run/audit.log"
import json,re,sys,hashlib,unicodedata
from pathlib import Path
from collections import Counter,defaultdict
from transformers import AutoTokenizer
from dataset.lm_dataset import SFTDataset,post_processing_chat
from trainer.train_agent import TOOLS

d,a,out=map(Path,sys.argv[1:])

caps={512,768,1024}

print("=== P16v recorded max_seq_len ===")

for job in ("sft_b4_01","sft_b4_02"):
    for name in ("settings.json","train.log"):
        p=d.parent/job/name
        if not p.is_file():
            continue

        vals=set(map(int,re.findall(
            r"max_seq_len['\" ,:=\t]+(\d+)",
            p.read_text(errors="replace")
        )))

        print(job,name,sorted(vals) or "not recorded")
        caps.update(vals)

def norm(s):
    return " ".join(unicodedata.normalize("NFKC",s or "").split())

def digest(h):
    return hashlib.sha256(
        json.dumps(h,sort_keys=True).encode()
    ).hexdigest()

groups=defaultdict(set)

for line in (d/"index.jsonl").open():
    f,_,_,_,k,_,_=json.loads(line)
    groups[f].add(k)

targets=set().union(*groups.values())

assert len(targets)==56268

rows=list(map(json.loads,a.read_bytes().splitlines()))

ids={}
last=defaultdict(set)
pos=defaultdict(Counter)

for j,((cat,k,i,x),answers) in enumerate(rows,1):

    assert k in groups[
        ("math" if cat.startswith("math") else "main")+"-dev.jsonl"
    ]

    ids[k]=j

    last[norm(x["messages"][-1]["content"])].add(j)

    if not cat.startswith("math"):
        continue

    tools=[t["function"]["name"] for t in x["tools"]]

    assert len(tools)==2 and "calculate_math" in tools

    for m,b in answers.items():
        t=b["trace"][0]["name"] if b["trace"] else None

        pos[m,tools.index("calculate_math")+1][
            "none" if t is None else
            "math" if t=="calculate_math" else "other"
        ]+=1

assert len(ids)==64

tok=AutoTokenizer.from_pretrained("./model",local_files_only=True)

ds=SFTDataset.__new__(SFTDataset)

ds.tokenizer=tok

ds.bos_id=tok(
    tok.bos_token+"assistant\n",
    add_special_tokens=False
).input_ids

ds.eos_id=tok(
    tok.eos_token+"\n",
    add_special_tokens=False
).input_ids

known={t["function"]["name"] for t in TOOLS}

def names(v):
    if not v:
        return []

    if isinstance(v,str):
        try:
            v=json.loads(v)
        except ValueError:
            return []

    if isinstance(v,dict):
        v=[v]

    if not isinstance(v,list):
        return []

    fns=[t.get("function",t) for t in v if isinstance(t,dict)]

    return [
        fn["name"] for fn in fns
        if isinstance(fn,dict)
        and isinstance(fn.get("name"),str)
        and fn["name"].strip()
    ]

stats=Counter()
counts=defaultdict(Counter)
seen=set()
single=set()

for line in open("dataset/sft_t2t_mini.jsonl","rb"):

    if not line.strip():
        continue

    stats["rows"]+=1

    if stats["rows"]%100000==0:
        print("Scanned",stats["rows"])

    c=json.loads(line)["conversations"]

    hist=[]
    declared=[]
    pending=[]
    got=False
    ai=-1
    pairs=[]

    for m in c:
        role=m["role"]

        if role=="system":
            declared=names(m.get("tools"))

        if role=="user":
            u=norm(m["content"])
            hist.append(u)
            k=digest(hist)

            if k in targets:
                seen.add(k)

            if u in last:
                single.update(last[u])

        if role in ("user","system"):
            pending=[]
            got=False

        if role=="tool" and str(m.get("content") or "").strip():
            got=bool(pending)

        if role!="assistant":
            continue

        ai+=1

        calls=names(m.get("tool_calls"))

        if not calls and got and str(m.get("content") or "").strip() and "<tool_call>" not in m["content"]:

            if set(pending)<=set(declared) and set(pending)<=known:

                pairs.append((ai-1,ai,"calculate_math" in pending))

                if "calculate_math" in pending:
                    stats["math_turns"]+=1

                    stats["math_with_other_tools"]+=int(
                        len(declared)>1
                    )

                    stats["math_with_time"]+=int(
                        "get_current_time" in declared
                    )

                    stats["math_first_option"]+=int(
                        declared[0]=="calculate_math"
                    )

                    stats["math_multi_call"]+=int(
                        len(pending)>1
                    )

        pending=calls
        got=False

    if not pairs:
        continue

    stats["six_tool_rows"]+=1

    msgs=[
        {k:m.get(k) for k in (
            "role","content","reasoning_content",
            "tools","tool_calls"
        )} for m in c
    ]

    try:
        raw=ds.create_chat_prompt(msgs)
    except (TypeError,ValueError,KeyError) as e:
        stats["render_errors"]+=1

        if stats["render_errors"]==1:
            print("Render error at",stats["rows"],type(e).__name__)

        continue

    for drop in (False,True):

        seq=tok(post_processing_chat(
            raw,remove_empty_think=drop
        )).input_ids

        ds.max_length=len(seq)

        labels=ds.generate_labels(seq)

        ends=[
            i+1 for i,y in enumerate(labels)
            if y==tok.eos_token_id
        ]

        if len(ends)!=ai+1:
            stats["ambiguous_drop_"+str(drop)]+=1
            continue

        for part in ("all","math"):

            z=[
                (ends[u],ends[v])
                for u,v,math in pairs
                if part=="all" or math
            ]

            if not z:
                continue

            call,final=min(z)

            for cap in caps:

                t=counts[part,drop,cap]

                t["rows"]+=1
                t["call_eos"]+=int(call<=cap)
                t["final_eos"]+=int(final<=cap)
                t["full_row"]+=int(len(seq)<=cap)

print("=== Original SFT ===")

print(dict(stats))

assert stats["rows"]==905718

if stats["six_tool_rows"]!=42927:
    print("REVIEW coverage differs from 51b")

for k,v in sorted(counts.items()):
    print(
        k[0],
        "drop_think",k[1],
        "cap",k[2],
        dict(v),
        "final %.2f%%"%(100*v["final_eos"]/v["rows"])
    )

print("=== User history matches with original SFT ===")

for f,g in sorted(groups.items()):
    print(f,len(g&seen),"/",len(g),"groups")

print("Step51 history IDs",sorted(ids[k] for k in seen if k in ids))

print("Step51 final question IDs",sorted(single))

print("=== Math dev first parsed call by calculator position ===")

for (m,p),v in sorted(pos.items()):
    print(m,"position",p,dict(v))

(out/"sft_overlap.json").write_text(json.dumps(
    dict(
        groups=sorted(seen),
        step51_last_ids=sorted(single),
        stats=stats
    ),
    indent=2
))
PY

cd "$run"

sha256sum audit.log sft_overlap.json > SHA256SUMS

sha256sum -c SHA256SUMS

date -Is > DONE

echo "STEP 51c AUDIT COMPLETE: $run"
P16V
