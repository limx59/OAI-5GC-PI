#!/usr/bin/env bash
set -euo pipefail

export CUDA_VISIBLE_DEVICES="" HF_HUB_OFFLINE=1 HF_DATASETS_OFFLINE=1
export PYTHONDONTWRITEBYTECODE=1 LC_ALL=C.UTF-8 GIT_OPTIONAL_LOCKS=0
unset PYTHONOPTIMIZE

cd "$HOME/minimind"

runs="$HOME/minimind-runs"
a="$runs/tool_eval61_4277439982064862_2ac01f073d8a/answers.jsonl"
m="$runs/tool_sft_data_01_Hgc4M6KY/dev.meta.jsonl"

test "$(git rev-parse HEAD)" = 96de8920ad12d888fb5c1c8ab4a42065f4c2ed98

git diff --quiet HEAD -- trainer model dataset/lm_dataset.py

sha256sum --strict -c - <<SUMS
e0f26eaff2cb4774b3b97d0ff69315cc803fbdb3ac376f4d242a93d2622b7fc8  trainer/train_agent.py
2557b3bb1b7ebc30013bf0b4ea4888159200653145b10eb18c5e7f4b88fd8cd3  $a
2a0bf030de77f306617aa1bc19c8b71faa2a55264f22a1bd44a74b901ec010cc  $m
SUMS

export PYTHONPATH="$runs/reward_test_cOhZVVVG/deps:$PWD:$PWD/trainer"

"$HOME/.venv-minimind-train/bin/python" -Bu - "$a" "$m" <<'PY'
import json,sys,math
from collections import Counter
import trainer.train_agent as A

rows=[(c,a["Full3072"]) for c,a in map(json.loads,open(sys.argv[1]))]
meta=list(map(json.loads,open(sys.argv[2])))

assert len(rows)==384 and len(meta)==320

assert [i for i,(c,b) in enumerate(rows[:64],1) if b["chain"]]==[30,50,51,52,54,55,56]

def score(x,turns):
    end=len(turns)==3 and bool(A.parse_tool_calls(turns[-1]))
    v=A.calculate_rewards([""],[turns[-1]],[x["gt"]],[x["tools"]],1,
        reward_model=None,device="cpu",turn_outputs_batch=[turns],unfinished_batch=[end])
    r=float(v[0])
    assert math.isfinite(r)
    return round(r,4)

print("=== CPU rules only | no RM | no tool execution ===")

x=rows[54][0][3]

assert x["gt"]==["15840"]

assert {t["function"]["name"] for t in x["tools"]}=={"calculate_math","translate_text"}

def tag(name,**args):
    return "<tool_call>\n"+json.dumps(dict(name=name,arguments=args))+"\n</tool_call>"

good=tag("calculate_math",expression="(204+456)*24")
part=tag("calculate_math",expression="204+456")
other=tag("translate_text",text="Good morning",target_language="chinese")

cases={
    "correct":[good,"15840"],
    "wrong_final":[good,"660"],
    "partial_call_right_final":[part,"15840"],
    "wrong_tool_right_final":[other,"15840"],
    "contradiction":[good,"15840 or 660"],
    "no_call_right_final":["15840"],
    "no_call_wrong_final":["15841"]
}

scores={k:score(x,t) for k,t in cases.items()}

print("Case 55 probes",scores)

bad_calls=("partial_call_right_final","wrong_tool_right_final","contradiction")

print("Tied or above correct",[k for k in bad_calls if scores[k]>=scores["correct"]])

y=dict(x,gt=["15840","32"])

second=tag("calculate_math",expression="800/25")

for name,t in [("both",good+"\n"+second),("duplicate",good+"\n"+good),("one",good)]:
    print("Two targets",name,score(y,[t,"15840\n32"]))

for text in ("15840\n32","15840,32","15840, 32"):
    print("GT parser",repr(text),sorted(A.validate_gt_in_text(text,y["gt"])))

print("=== Frozen multi-target cases ===")

for cat in ("mainN","mathN"):
    counts=Counter()
    for i,(c,b) in enumerate(rows[:64],1):
        if c[0]!=cat: continue
        x=c[3]
        tr=b["trace"]
        n=len(x["gt"])
        counts["none" if not tr else "invalid" if not b["ok"] else
               "short" if len(tr)<n else "extra" if len(tr)>n else "equal"]+=1
        if cat=="mathN":
            hits=set()
            for t in tr:
                if t["name"]=="calculate_math" and not t["fallback"] and "result" in t["result"]:
                    hits.update(A.validate_gt_in_text(str(t["result"]["result"]),x["gt"]))
            print(i,"GT",x["gt"],"calc_hits",sorted(hits),"calls",len(tr),
                  "ok",b["ok"],"EOS",b["eos"],"rule",score(x,b["turns"]))
            print(repr(x["messages"][-1]["content"])[:170],repr(tr)[:400],
                  "final",repr(b["turns"][-1])[:90])
    print(cat,dict(counts))

print("=== Dev strict misses ===")

bad=Counter()
ids=set()

for (c,b),m in zip(rows[64:],meta,strict=True):
    assert c[:3]==["dev",m["id"],m["group"]]
    z=b["score"]
    if not m["call"] or z["strict"]: continue
    stage="args" if not z["args"] else "result" if not z["result"] else "final"
    bad[stage]+=1
    ids.add(m["id"])
    print(stage,m["prompt"],"target",m["answer"],"pos",m["order"].index("unit_converter")+1,
          "got",repr(b["trace"])[:220],"final",repr(b["turns"][-1])[:70])

assert bad=={"args":8,"final":1} and len(ids)==5

print("Misses",dict(bad),"distinct questions",len(ids))
print("STEP 62 REWARD AUDIT COMPLETE")
PY
