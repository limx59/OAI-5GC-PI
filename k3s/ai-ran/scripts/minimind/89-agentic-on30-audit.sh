#!/usr/bin/env bash
set -euo pipefail
export CUDA_VISIBLE_DEVICES="" HF_HUB_OFFLINE=1 HF_DATASETS_OFFLINE=1
export PYTHONDONTWRITEBYTECODE=1 LC_ALL=C.UTF-8
unset PYTHONOPTIMIZE
cd "$HOME/minimind"
runs="$HOME/minimind-runs"
d="$runs/agent_eval88_fd521921e8368f3a"
m="$runs/tool_sft_data_01_Hgc4M6KY/dev.meta.jsonl"
rw="$runs/agent_reward63_j3AOEQZb"
test -s "$d/DONE"
test "$(cat "$d/exit.code")" = 0
sha256sum --strict -c - <<SUMS
3192f005c9fa51c446823a5d7c937feb438a00b08a05b360c437803a502b2313  $d/answers.jsonl
2a0bf030de77f306617aa1bc19c8b71faa2a55264f22a1bd44a74b901ec010cc  $m
8d41bf986c9b12a40abc2efc3573796c09b130e3f96520ca8b327cf17e6c689f  $rw/reward63.py
e0f26eaff2cb4774b3b97d0ff69315cc803fbdb3ac376f4d242a93d2622b7fc8  trainer/train_agent.py
SUMS
export PYTHONPATH="$rw:$runs/reward_test_cOhZVVVG/deps:$PWD:$PWD/trainer"
"$HOME/.venv-minimind-train/bin/python" -Bu - "$d/answers.jsonl" "$m" <<'PY'
import json,sys,re
from collections import Counter,defaultdict
from reward63 import num,reward
rows,meta=[list(map(json.loads,open(f))) for f in sys.argv[1:]]
R,N="Replay1280","on30"
arms=(R,"HE","on6","on12","on24",N)
assert len(rows)==584 and len(meta)==320 and all(set(a)==set(arms) for c,a in rows)
groups=defaultdict(list)
status={}
def get(i,k): return rows[i-1][1][k]
def final(b): return b["turns"][-1].strip()[:60]
def same(a,b):
    return a["trace"]==b["trace"] and all(a[k][:-1]==b[k][:-1] for k in ("turns","eos"))

for i,(c,a) in enumerate(rows,1):
    if not (49<=i<=64 or i>=385): continue
    groups[c[0]].append(i)
    x=c[3]
    expr=re.findall(r"[0-9()+*/-]+",x["messages"][-1]["content"])
    g=dict(zip(expr,map(num,x["gt"]),strict=True))
    assert len(g)==len(expr)
    for k,b in a.items():
        u,e,t=b["turns"],b["eos"],b["trace"]
        v=reward(g,u,e,t)
        assert v==b["math63"]["reward"] and (v==3)==b["math63"]["strict"]
        valid=reward(g,u[:-1]+["\n".join(map(str,g.values()))],e,t)==3
        status[i,k]="pass" if v==3 else "final" if valid else "coverage" if not all(b["math63"]["observed"]) else "chain/EOS"

dual=groups["multi2"]+groups["dual84"]
tri=groups["multi3"]
assert len(status)==1296 and len(dual)==120 and len(tri)==40
print("=== Dual transitions to on30 ===")
for k in arms[:-1]:
    flips=Counter((status[i,k],status[i,N]) for i in dual if (status[i,k]=="pass")!=(status[i,N]=="pass"))
    common=[i for i in dual if all(status[i,h] in ("pass","final") for h in (k,N)) and same(get(i,k),get(i,N))]
    print(k,dict(flips))
    print("Same valid context",len(common),"strict before/after",*[sum(status[i,h]=="pass" for i in common) for h in (k,N)])
print("on30 dual",dict(Counter(status[i,N] for i in dual)))
for i in dual+groups["multi1"]:
    lost=status[i,R]=="pass" and status[i,N]!="pass"
    if lost or (i in dual and status[i,N]=="final"):
        a,b=get(i,R),get(i,N)
        print(i,"lost" if lost else "miss",status[i,N],"same",same(a,b),"GT",rows[i-1][0][3]["gt"],repr(final(a)),"->",repr(final(b)))

print("=== Call histograms | multi1 | dual | multi3 ===")
for k in arms:
    print(k,*[dict(sorted(Counter(len(get(i,k)["trace"]) for i in ids).items())) for ids in (groups["multi1"],dual,tri)])
two=[get(i,N) for i in tri if len(get(i,N)["trace"])==2]
short=[(get(i,R)["trace"],get(i,N)["trace"]) for i in tri if len(get(i,R)["trace"])>=3>len(get(i,N)["trace"])]
print("Triple on30 exactly two",len(two),"both executed and closed",sum(b["ok"] and b["closed"] for b in two))
print("New short",len(short),"same first two",sum(len(b)==2 and a[:2]==b for a,b in short))
print("Triple valid targets delta",dict(Counter(sum(get(i,N)["math63"]["observed"])-sum(get(i,R)["math63"]["observed"]) for i in tri)))

print("=== Old dev losses vs Replay1280 ===")
lost=Counter()
ids=Counter()
for i,m in enumerate(meta,65):
    assert rows[i-1][0][1]==m["id"]
    a,b=get(i,R),get(i,N)
    key="strict" if m["call"] else "copy_pass"
    if not a["score"][key] or b["score"][key]: continue
    name=(m["call"] or {}).get("name","copy")
    s=b["score"]
    if not m["call"]: why="copy"
    elif not s["pick"]: why="pick"
    elif not s["args"]: why="args/count/format"
    elif not s["result"]: why="result"
    elif not b["closed"] or len(b["turns"])!=2: why="turns/EOS"
    else: why="final"
    lost[name,why]+=1
    ids[m["id"]]+=1
    print(i,why,m["order"],repr(m["prompt"]),repr(m["answer"]),"->",repr(final(b)),"same",same(a,b))
    if why!="final": print("Trace",repr(b["trace"])[:260])
print("Lost",dict(lost),"distinct prompts",len(ids),"both orders lost",sum(v==2 for v in ids.values()))
print("STEP 89 AUDIT PASS | 1296 math trajectories rescored | 0 updates")
PY
