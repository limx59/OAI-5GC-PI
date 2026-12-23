#!/usr/bin/env bash
set -euo pipefail
export CUDA_VISIBLE_DEVICES="" HF_HUB_OFFLINE=1 HF_DATASETS_OFFLINE=1
export PYTHONDONTWRITEBYTECODE=1 LC_ALL=C.UTF-8
unset PYTHONOPTIMIZE
cd "$HOME/minimind"
runs="$HOME/minimind-runs"
d="$runs/agent_eval94_5c596b815168e8b1"
w="$runs/agent_full93_38d11894032dfc1d/out"
m="$runs/tool_sft_data_01_Hgc4M6KY/dev.meta.jsonl"
rw="$runs/agent_reward63_j3AOEQZb"
test -s "$d/DONE"
test "$(cat "$d/exit.code")" = 0
sha256sum --strict -c - <<SUMS
ae11f08e95f13568a086f0103f0dea9f161b62474a475b5159173abbf17459ef  $d/answers.jsonl
ad8bf0c94647adba3faa2f7d6e56a79090b6cc4b067759de3736af09e52c2af8  $d/summary.json
4f3a736c3be96a4c6e33a3f1f445cd7dd7a5b7ea878166c031b7fab78bbe15c9  $w/mix_1280_fp32.pth
76056e6925341fba043ed9bb78bb86447bdfc96d35b4c1d7cbec64f97a799828  $w/mix_1487_fp32.pth
2a0bf030de77f306617aa1bc19c8b71faa2a55264f22a1bd44a74b901ec010cc  $m
8d41bf986c9b12a40abc2efc3573796c09b130e3f96520ca8b327cf17e6c689f  $rw/reward63.py
e0f26eaff2cb4774b3b97d0ff69315cc803fbdb3ac376f4d242a93d2622b7fc8  trainer/train_agent.py
SUMS
export PYTHONPATH="$rw:$runs/reward_test_cOhZVVVG/deps:$PWD:$PWD/trainer"
"$HOME/.venv-minimind-train/bin/python" -Bu - "$d" "$m" <<'PY'
import sys,json,re,hashlib
from collections import Counter,defaultdict
from pathlib import Path
from reward63 import num,reward
d=Path(sys.argv[1])
raw=(d/"answers.jsonl").read_bytes()
s=json.loads((d/"summary.json").read_text())
assert hashlib.sha256(raw).hexdigest()==s["answers_sha256"]
rows=dict(enumerate(map(json.loads,raw.splitlines()),1))
meta=dict(enumerate(map(json.loads,open(sys.argv[2])),65))
assert len(rows)==584 and len(meta)==320 and len(s["results"])==11
M,A,B="mix96","full1280","full1487"
groups=defaultdict(list)
state={}
def get(i,k): return rows[i][1][k]
def win(i,k): return state[i,k]=="pass"
for i,(c,a) in rows.items():
    assert a.keys()==s["results"].keys()
    if i<=48: continue
    if i in meta:
        m=meta[i]
        assert c[1]==m["id"]
        for k,b in a.items():
            t=b["score"]
            if not m["call"]: why="pass" if t["copy_pass"] else "copy"
            else: why=next((p for p in ("pick","args","result","exact","strict") if not t[p]),"pass")
            state[i,k]=why
        continue
    groups[c[0]].append(i)
    x=c[3]
    es=re.findall(r"[0-9()+*/-]+",x["messages"][-1]["content"])
    g=dict(zip(es,map(num,x["gt"]),strict=True))
    assert len(g)==len(es)
    for k,b in a.items():
        u,e,t,h=b["turns"],b["eos"],b["trace"],b["math63"]
        v=reward(g,u,e,t)
        assert v==h["reward"] and (v==3)==h["strict"]
        valid=reward(g,u[:-1]+["\n".join(map(str,g.values()))],e,t)==3
        state[i,k]="pass" if v==3 else "final" if valid else "coverage" if not all(h["observed"]) else "chain/EOS"
        if c[0]=="multi3" and state[i,k]=="coverage":
            hits=[]
            for call in t:
                expr=call["args"].get("expression")
                if call["name"]=="calculate_math" and isinstance(expr,str) and not re.search(r"\d\s+\d",expr):
                    key="".join(expr.split())
                    if key in g: hits.append(key)
            state[i,k]="short" if len(t)<3 else "repeat" if len(set(hits))<len(hits) else "other_miss"

dual=groups["multi2"]+groups["dual84"]
tri=groups["multi3"]
sets=dict(single=groups["multi1"],dual=dual,triple=tri,old_dev=meta)
assert list(map(len,sets.values()))==[40,120,40,320]
for k,z in s["results"].items():
    v={n:sum(win(i,k) for i in ids) for n,ids in sets.items()}
    pairs=Counter(m["id"] for i,m in meta.items() if m["call"] and win(i,k))
    v.update(both_orders=sum(n==2 for n in pairs.values()),
             covered=sum(all(get(i,k)["math63"]["observed"]) for i in tri),
             short=sum(len(get(i,k)["trace"])<3 for i in tri))
    assert v==z,(k,v,z)
print("Step 94 summaries verified 11/11")
for n,ids in dict(sets,math1=groups["math1"],mathN=groups["mathN"]).items():
    gain=[i for i in ids if win(i,B) and not win(i,A)]
    loss=[i for i in ids if win(i,A) and not win(i,B)]
    print(n,A,"->",B,"gained",sorted(gain),"lost",sorted(loss))
    if n in ("dual","triple"):
        print("Transitions",dict(Counter((state[i,A],state[i,B]) for i in ids)))
for k in (A,B):
    print(k,"triple calls",dict(Counter(len(get(i,k)["trace"]) for i in tri)))
    for i in sorted(tri):
        if state[i,k] in ("pass","final"):
            print(i,state[i,k],rows[i][0][3]["gt"],repr(get(i,k)["turns"][-1][:80]))
    lost=[i for i in meta if win(i,M) and not win(i,k)]
    print(k,"old losses vs mix96",len(lost),"distinct prompts",len({meta[i]["id"] for i in lost}))
    for i in sorted(lost,key=lambda j:meta[j]["id"]):
        m,b=meta[i],get(i,k)
        print(i,state[i,k],m["order"],m["prompt"],"GT",m["answer"],"got",repr(b["turns"][-1][:60]),b["trace"][:1])
print("STEP 95 AUDIT PASS | 2376 math trajectories rescored | 0 updates")
PY
