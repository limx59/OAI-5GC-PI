#!/usr/bin/env bash
set -euo pipefail
umask 077
: "${MINIMIND_REPLAY_ROOT:?Set MINIMIND_REPLAY_ROOT to an external replay directory}"
test -d "$MINIMIND_REPLAY_ROOT"
test ! -L "$MINIMIND_REPLAY_ROOT"
MM_REPLAY_STAGE_DIR="$(realpath "$MINIMIND_REPLAY_ROOT")/agent55a_kHifv6D3"
test -d "$MM_REPLAY_STAGE_DIR"
test ! -L "$MM_REPLAY_STAGE_DIR"
export MM_REPLAY_STAGE_DIR
cd "$MM_REPLAY_STAGE_DIR"
echo "Historical replay: inputs and checkpoints must be prepared separately"
set -euo pipefail
umask 077

cd "$MM_REPLAY_STAGE_DIR"

if [[ ! -s answers.jsonl || ! -s dev.meta.jsonl ]]; then
  bash -c '
    cd "$HOME/minimind-runs" &&
    cat tool_eval55_5822c33d81b640d6_2ac01f073d8a/answers.jsonl tool_sft_data_01_Hgc4M6KY/dev.meta.jsonl
  ' > batch.tmp

  head -n 384 batch.tmp > answers.jsonl
  tail -n +385 batch.tmp > dev.meta.jsonl

  rm -f batch.tmp
fi

sha256sum --strict -c - <<'SUMS'
abec0850ecb2b3ced110a8a99f262bcf52490974291cd63a559b592f111a8f7a  answers.jsonl
2a0bf030de77f306617aa1bc19c8b71faa2a55264f22a1bd44a74b901ec010cc  dev.meta.jsonl
SUMS

python3 -IBu - <<'PY'
import json
from collections import Counter,defaultdict
from pathlib import Path

def read(p):
    return list(map(json.loads,Path(p).read_bytes().splitlines()))

rows=read("answers.jsonl")
meta=read("dev.meta.jsonl")

assert len(rows)==384 and len(meta)==320

M,U="calculate_math","unit_converter"
models=("SFT2","Pilot640")

def first(b):
    if b["trace"]:
        return b["trace"][0]["name"]
    return "tag_only" if b["attempt"] else "no_tag"

print("=== Frozen math first call, 16 prompts ===")

for model in models:
    print(model,dict(Counter(
        first(a[model]) for c,a in rows[:64]
        if c[0].startswith("math")
    )))

for i,(c,a) in enumerate(rows[:64],1):
    b=a["Pilot640"]

    if b["chain"]:
        print("Chain",i,repr(c[3]["messages"][-1]["content"])[:180],"GT",c[3]["gt"])
        print("Trace",repr(b["trace"])[:460],"Final",repr(b["turns"][-1])[:200])

def stage(b):
    z=b["score"]

    if not b["trace"]: return first(b)
    if not z["pick"]: return "wrong_tool"
    if len(b["trace"])!=1: return "multi"
    if b["malformed"]: return "schema_or_format"
    if not z["args"]: return "arguments"
    if not z["result"]: return "result"

    return "pass" if z["strict"] else "final"

pairs=defaultdict(dict)
controls=defaultdict(dict)
tasks={}
stats=defaultdict(Counter)
examples={}

for m,(c,a) in zip(meta,rows[64:],strict=True):

    x=c[3]

    assert c[:3]==["dev",m["id"],m["group"]]
    assert x["messages"][-1]["content"]==m["prompt"]
    assert x["gt"]==[m["answer"]]
    assert [t["function"]["name"] for t in x["tools"]]==m["order"]

    order=tuple(m["order"])
    b=a["Pilot640"]
    lang="EN" if m["prompt"].isascii() else "ZH"
    call=m["call"]

    if not call:
        text=m["answer"]
        kind="unit" if "meters" in text else "math"

        controls[m["id"]][order]=(m["group"],text,a)

        reason=first(b) if b["attempt"] else (
            "pass" if b["score"]["copy_pass"] else "no_tag_failed"
        )

        stats["copy "+kind+" "+lang][reason]+=1
        continue

    name=call["name"]
    args=call["arguments"]
    pos=order.index(name)+1

    payload=args["expression"] if name==M else str(args["value"])+" "+args["from_unit"]

    key=(m["group"],payload,order)

    assert key not in tasks

    tasks[key]=a
    pairs[name,m["id"]][pos]=b["score"]["strict"]

    state=stage(b)
    label=name if name==M else "from_"+args["from_unit"]

    for k in (name+" pos"+str(pos),label+" "+lang):
        stats[k][state]+=1

    if name==U and state=="arguments":
        got=b["trace"][0]["args"]
        bad=[k for k in args if args[k]!=got.get(k)]
        stats["unit argument mismatch"]["+".join(bad) or "extra_key"]+=1

    if state in ("wrong_tool","arguments","schema_or_format","final"):
        examples.setdefault((name,state),(m["prompt"],args,b))

assert len(pairs)==128
assert len(controls)==32
assert len(tasks)==256

print("=== Pilot640 outcomes by tool position and by language ===")

for k,v in sorted(stats.items()):
    print(k,sum(v.values()),dict(v))

for name in (M,U):
    v=Counter(
        (int(t[1]),int(t[2]))
        for (n,h),t in pairs.items() if n==name
    )

    print(name,"both, first only, second only, neither",
          v[1,1],v[1,0],v[0,1],v[0,0])

print("=== Same payload, use tool vs copy ===")

for model in models:

    counts=Counter()

    for ctrl in controls.values():

        assert len(ctrl)==2

        both=[]

        for order,(g,text,a) in ctrl.items():

            b=a[model]
            t=tasks[g,text,order][model]

            same=bool(t["trace"] and b["trace"]) and all(
                t["trace"][0][k]==b["trace"][0][k]
                for k in ("name","args")
            )

            joint=t["score"]["strict"] and b["score"]["copy_pass"]

            counts["copy_tag"]+=int(b["attempt"])
            counts["copy_parsed"]+=int(bool(b["trace"]))
            counts["same_first_call"]+=int(same)
            counts["tool_pass"]+=int(t["score"]["strict"])
            counts["copy_pass"]+=int(b["score"]["copy_pass"])
            counts["joint"]+=int(joint)

            both.append(joint)

        counts["joint_both_orders"]+=int(all(both))

    print(model,"64 comparisons | joint_both_orders out of 32",dict(counts))

print("=== Examples ===")

for k,(q,g,b) in sorted(examples.items()):
    print(k,repr(q),"expected",g,
          "got",repr(b["trace"][:1])[:210],
          "final",repr(b["turns"][-1])[:70])

print("STEP 55a REVIEW PASS")
PY
