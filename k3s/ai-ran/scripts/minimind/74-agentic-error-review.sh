#!/usr/bin/env bash
set -euo pipefail
umask 077
export CUDA_VISIBLE_DEVICES="" HF_HUB_OFFLINE=1 HF_DATASETS_OFFLINE=1
export PYTHONDONTWRITEBYTECODE=1 GIT_OPTIONAL_LOCKS=0 LC_ALL=C.UTF-8
unset PYTHONOPTIMIZE
cd "$HOME/minimind"
runs="$HOME/minimind-runs"
p="$runs/agent_pilot72_96CPF0Jc"
a="$runs/agent_paired73_9Vn41094"
rw="$runs/agent_reward63_j3AOEQZb"
for d in "$p" "$a"; do
  test -s "$d/DONE"
  test "$(cat "$d/exit.code")" = 0
done
sha256sum --strict -c - <<SUMS
d35958ccf336511c0b5c5f04dd481b81b84ba130f9469b0ebd2c6f60c4bbd588  $a/paired.jsonl
8d41bf986c9b12a40abc2efc3573796c09b130e3f96520ca8b327cf17e6c689f  $rw/reward63.py
e0f26eaff2cb4774b3b97d0ff69315cc803fbdb3ac376f4d242a93d2622b7fc8  trainer/train_agent.py
SUMS
(cd "$p" && grep -Fx "$(sha256sum rollouts.jsonl)" SHA256SUMS)
export PYTHONPATH="$rw:$runs/reward_test_cOhZVVVG/deps:$PWD:$PWD/trainer"
"$HOME/.venv-minimind-train/bin/python" -Bu - "$a/paired.jsonl" "$p/rollouts.jsonl" <<'PY'
import json,re,sys
from collections import Counter
from reward63 import M,num,reward
R,C,E="Replay1280","Agent32-ckpt","Agent32-export"
models=(R,C,E)
rows,train=[list(map(json.loads,open(f))) for f in sys.argv[1:]]
assert len(rows)==20 and len(train)==32
assert {e for z in rows for e in z["gold"]}.isdisjoint(e for z in train for e in z["gold"])

def audit(g,b):
    tr=b["trace"]
    v=reward(g,b["turns"],b["eos"],tr)
    assert len(g)==2 and v==b["reward"]
    seen=[]
    for t in tr:
        args=t["args"]
        e=args.get("expression")
        if t["name"]!=M or len(args)!=1 or not isinstance(e,str) or re.search(r"\d\s+\d",e): continue
        k="".join(e.split())
        try:
            if k in g and num(t["result"]["result"])==g[k]: seen.append(k)
        except (KeyError,ValueError): pass
    full=set(seen)==set(g)
    assert (full,len(seen)>len(set(seen)),len(tr)<2)==(b["covered"],b["repeat"],b["short"])
    if v==3:
        assert full
        return "strict"
    if not full: return "incomplete"
    if v==-1: return "rejected"
    assert v==0
    return "final"

def detail(g,b,stage):
    if stage=="final":
        try: vals=[num(x) for x in re.split(r"[,，\n]",b["turns"][-1].strip())]
        except ValueError: return "format"
        gt=list(g.values())
        if len(vals)!=2: return "count"
        if vals==gt[::-1]: return "reversed"
        if list(map(abs,vals))==list(map(abs,gt)): return "sign"
        return "value"
    if not all(b["eos"]) or b["unfinished"]: return "termination"
    if b["repeat"]: return "repeat"
    if b["short"]: return "short"
    if len(b["trace"])>2: return "extra"
    return "off_target" if stage=="incomplete" else "protocol"

tot={m:Counter() for m in models}
why={m:Counter() for m in models}
trans=Counter()
seeds=set()
print("=== Strict flips | failed side ===")
for z in rows:
    g=z["gold"]
    assert set(z["draws"])==set(models) and all(len(z["draws"][m])==4 for m in models)
    for bs in zip(*(z["draws"][m] for m in models),strict=True):
        seed=bs[0]["seed"]
        assert seed not in seeds and all(b["seed"]==seed for b in bs)
        seeds.add(seed)
        tags=[audit(g,b) for b in bs]
        for m,b,k in zip(models,bs,tags,strict=True):
            tot[m][k]+=1
            if k!="strict": why[m][k+"."+detail(g,b,k)]+=1
        x,y,w=tags
        assert (x=="strict")==(w=="strict")
        trans[x,y]+=1
        if (x=="strict")!=(y=="strict"):
            lost=x=="strict"
            bad,tag=(bs[1],y) if lost else (bs[0],x)
            print("LOST" if lost else "GAIN","line",z["line"],"seed",seed,tag,detail(g,bad,tag),
                  "GT",g,"calls",[(t["name"],t["args"]) for t in bad["trace"]][:4],
                  "EOS",bad["eos"],"final",repr(bad["turns"][-1][:80]))
assert len(seeds)==80 and trans["strict","strict"]==16
print("=== Exclusive outcomes /80 ===")
for m,n,c in zip(models,[23,19,23],[48,49,48]):
    assert tot[m]["strict"]==n and 80-tot[m]["incomplete"]==c
    print(m,dict(tot[m]),dict(why[m]))
print("Replay -> ckpt",dict(trans))
print("=== Step 72 training groups ===")
hist=Counter()
flat=Counter()
for z in train:
    tags=[audit(z["gold"],b) for b in z["draws"]]
    assert len(tags)==4
    hist[tags.count("strict")]+=1
    if "strict" not in tags: flat[tags.count("final")]+=1
assert hist=={0:18,1:7,2:4,3:1,4:2}
print("All-wrong groups by valid chains with wrong final",dict(sorted(flat.items())))
print("Groups with both valid and invalid chains",sum(flat[i] for i in (1,2,3)),"/18")
print("STEP 74 REVIEW PASS | 240 paired + 128 training | 0 updates")
PY
