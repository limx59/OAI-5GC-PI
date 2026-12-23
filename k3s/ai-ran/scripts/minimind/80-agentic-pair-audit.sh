#!/usr/bin/env bash
set -euo pipefail
umask 077
export CUDA_VISIBLE_DEVICES="" HF_HUB_OFFLINE=1 HF_DATASETS_OFFLINE=1
export PYTHONDONTWRITEBYTECODE=1 LC_ALL=C.UTF-8
unset PYTHONOPTIMIZE
cd "$HOME/minimind"
runs="$HOME/minimind-runs"
d="$runs/agent_ce79_hqWqiCZS"
q="$runs/agent_final75_XOfzUcbO/boundary.jsonl"
rw="$runs/agent_reward63_j3AOEQZb"
test -s "$d/DONE"
test "$(cat "$d/exit.code")" = 0
sha256sum --strict -c - <<SUMS
59fb372859a7c420dfcb7726c4274b692ba448a99b28897c8537add1d25229fe  $d/answers.jsonl
13bb2c5da69efd83d4faa73af27857a4e3d6beb043a419e25dcf6af4c802b681  $d/steps.jsonl
de3349c7efa170f858bd952f78c4b5afdb3ff8a2232a619c2c3047c413c953a7  $q
8d41bf986c9b12a40abc2efc3573796c09b130e3f96520ca8b327cf17e6c689f  $rw/reward63.py
e0f26eaff2cb4774b3b97d0ff69315cc803fbdb3ac376f4d242a93d2622b7fc8  trainer/train_agent.py
SUMS
export PYTHONPATH="$rw:$runs/reward_test_cOhZVVVG/deps:$PWD:$PWD/trainer"
"$HOME/.venv-minimind-train/bin/python" -Bu - "$d/answers.jsonl" "$d/steps.jsonl" "$q" <<'PY'
import json,sys
from collections import Counter
from statistics import mean
from reward63 import num,reward
rows,steps,base=[list(map(json.loads,open(p))) for p in sys.argv[1:]]
R,A,T,B=arms=("Replay1280","A","twin","B")
assert (len(rows),len(steps),len(base))==(160,18,100)
idx={z["line"]:i for i,z in enumerate(base) if z["split"]=="multi2"}
assert len(idx)==40
fixed={(R,0):[z[R] for z in base]}
for z in steps:
    k=z["arm"],z["step"]
    assert k not in fixed and len(z["fixed"])==100
    fixed[k]=z["fixed"]

def classify(g,b):
    u,e,t=b["turns"],b["eos"],b["trace"]
    r=reward(g,u,e,t)
    assert r==b["reward"] and not b["decode_changed"]
    if r==3: return "strict"
    if reward(g,u[:-1]+["\n".join(map(str,g.values()))],e,t)!=3: return "chain_or_eos"
    try:
        if num(u[-1])==next(iter(g.values())): return "early"
    except ValueError: pass
    return "other_final"

def context(b):
    return b["turns"][:-1],b["eos"][:-1],b["trace"]

D={a:{} for a in arms}
gold={}
for z in rows:
    a,i,g=z["arm"],z["line"],z["gold"]
    assert i in idx and len(g)==2 and len(z["draws"])==2
    assert gold.setdefault(i,list(g.items()))==list(g.items())
    for b in z["draws"]:
        k=i,b["seed"]
        assert k not in D[a] and classify(g,b)==b["outcome"]
        D[a][k]=b
keys=set(D[R])
assert {s for i,s in keys}==set(range(790000,790080))
assert Counter(i for i,s in keys)=={i:2 for i in idx}
wins={}
common=set(keys)
for a in arms:
    assert D[a].keys()==keys
    valid={k for k,b in D[a].items() if b["outcome"]!="chain_or_eos"}
    wins[a]={k for k,b in D[a].items() if b["outcome"]=="strict"}
    print(a,"strict / valid",len(wins[a]),"/",len(valid))
    common &= valid
same={k for k in common if all(context(D[a][k])==context(D[R][k]) for a in arms)}
for title,ks in [("Common valid",common),("Same pre-final text and trace",same)]:
    print(title,len(ks),"strict",{a:len(wins[a]&ks) for a in arms})
lost=wins[R]-wins[B]
assert len(lost)==7 and lost==wins[R]-wins[A]==wins[R]-wins[T]
assert wins[A]==wins[T] and wins[A]<=wins[B] and len(wins[B]-wins[A])==2
print("=== Fixed multi2 exact_path changes vs Replay ===")
for a in (A,T,B):
    print(a,[(i,fixed[R,0][j]["exact_path"],fixed[a,6][j]["exact_path"])
             for i,j in idx.items() if fixed[R,0][j]["exact_path"]!=fixed[a,6][j]["exact_path"]])
print("=== Replay -> B losses ===")
for a in (A,T,B):
    flags=Counter()
    for k in sorted(lost):
        x,y=D[R][k],D[a][k]
        assert y["outcome"]=="early" and y["eos"][-1]
        p,q=x["turns"][-1],y["turns"][-1]
        eq=context(x)==context(y)
        lf=p.startswith(q+"\n")
        flags["same_context"]+=eq
        flags["same_context_and_LF"]+=eq and lf
        if a==B: print(k,"same",eq,"LF",lf,repr(p[:70]),"->",repr(q[:70]))
    print(a,dict(flags))
for k in sorted(wins[B]-wins[A]):
    x,y=D[A][k],D[B][k]
    print("B gain vs A",k,x["outcome"],"same",context(x)==context(y),
          repr(x["turns"][-1][:70]),"->",repr(y["turns"][-1][:70]))
print("=== Fixed inputs | pp vs Replay | early, LF, stop ===")
for label,lines in [("all",set(idx)),("lost",{i for i,s in lost})]:
    print(label,len(lines),"distinct prompts")
    for a in (A,T,B):
        seq=[]
        for j in range(1,7):
            seq.append(tuple(round(100*mean(fixed[a,j][idx[i]][m]-fixed[R,0][idx[i]][m]
                for i in lines),4) for m in ("early_p","lf_p","stop_p")))
        print(a,seq)
    for a in (R,A,T):
        print("B lower early_p than",a,sum(fixed[B,6][idx[i]]["early_p"]<
              fixed[a,0 if a==R else 6][idx[i]]["early_p"] for i in lines),"/",len(lines))
print("STEP 80 AUDIT PASS | 320 draws | 18 updates reviewed | 0 new updates")
PY
