#!/usr/bin/env bash
set -euo pipefail
umask 077
export CUDA_VISIBLE_DEVICES="" HF_HUB_OFFLINE=1 HF_DATASETS_OFFLINE=1
export PYTHONDONTWRITEBYTECODE=1 LC_ALL=C.UTF-8
unset PYTHONOPTIMIZE
cd "$HOME/minimind"
runs="$HOME/minimind-runs"
d="$runs/agent_eos76a_33Efj26D"
q="$runs/agent_final75_XOfzUcbO/boundary.jsonl"
rw="$runs/agent_reward63_j3AOEQZb"
test -s "$d/DONE"
test "$(cat "$d/exit.code")" = 0
sha256sum --strict -c - <<SUMS
ef3f5e24da9dc8cf48d78a1c183e3175f42f34e405f387ffc3538f1186ac9576  $d/tape.jsonl
af463650ad88cd3dd6b44ee4ff2da1c1870f4a2962456d5cb94c545b8d552109  $d/effects.jsonl
de3349c7efa170f858bd952f78c4b5afdb3ff8a2232a619c2c3047c413c953a7  $q
8d41bf986c9b12a40abc2efc3573796c09b130e3f96520ca8b327cf17e6c689f  $rw/reward63.py
e0f26eaff2cb4774b3b97d0ff69315cc803fbdb3ac376f4d242a93d2622b7fc8  trainer/train_agent.py
SUMS
export PYTHONPATH="$rw:$runs/reward_test_cOhZVVVG/deps:$PWD:$PWD/trainer"
"$HOME/.venv-minimind-train/bin/python" -Bu - "$d/tape.jsonl" "$d/effects.jsonl" "$q" <<'PY'
import sys,json,math,re
from collections import Counter,defaultdict
from statistics import mean,pstdev
from reward63 import reward,num
rows,steps,probe=[list(map(json.loads,open(p))) for p in sys.argv[1:]]
ix=[i for i,z in enumerate(probe) if z["split"]=="multi2"]
assert len(rows)==32 and len(steps)==6 and len(probe)==100 and len(ix)==40
EOS,LF=2,234
counts=defaultdict(Counter)
batches=defaultdict(list)
matched=Counter()
lines=set()

def classify(g,b,eligible):
    turns,eos,tr=b["turns"],b["eos"],b["trace"]
    r=reward(g,turns,eos,tr)
    assert r==b["reward"]
    if r==3: return "strict"
    if not eligible: return "no_terminal"
    good="\n".join(map(str,g.values()))
    if reward(g,turns[:-1]+[good],eos,tr)!=3:
        return "invalid" if b["covered"] else "incomplete"
    text=turns[-1].strip(" \t")
    try:
        if num(text)==next(iter(g.values())):
            return "early" if "\n" not in text else "first_with_LF"
    except ValueError: pass
    if re.search(r"\n[ \t]*\n",text): return "blank"
    return "other_final"

for i,z in enumerate(rows,1):
    g=z["gold"]
    draws=z["draws"]
    assert len(g)==2 and len(draws)==4
    wins=[int(b["reward"]==3) for b in draws]
    assert z["adv"]==[(w-mean(wins))/(pstdev(wins)+1e-4) for w in wins]
    kind="mixed" if 0<sum(wins)<4 else "perfect" if sum(wins)==4 else "wrong"
    assert z["kind"]==("mixed" if kind=="mixed" else "flat")
    stats=counts[kind]
    stats["groups"]+=1
    tags=[]
    for b,rec,ok in zip(draws,z["tape"],z["eligible"],strict=True):
        p,ids,mask,lp=rec
        assert len(ids)==len(mask)==len(lp) and sum(mask)==b["active"]>0
        assert len(p)+len(ids)==b["length"] and not b["decode_changed"]
        assert b["seed"]==720000+4*i+len(tags)
        if ok: assert ids[-1]==EOS and mask[-1]==0 and math.isfinite(lp[-1])
        tag=classify(g,b,ok)
        stats[tag]+=1
        tags.append(tag)
    if kind!="mixed": continue
    j=z["policy_step"]+1
    batches[j].append((z,tags))
    for n,tag in enumerate(tags):
        if tag!="early": continue
        p,ids,mask,lp=z["tape"][n]
        k=len(ids)-1
        good=[]
        for h,t in enumerate(tags):
            if t!="strict": continue
            a,seq,m,_=z["tape"][h]
            if a==p and seq[:k]==ids[:-1] and len(seq)>k and seq[k]==LF and m[k]:
                good.append(draws[h]["seed"])
        if good:
            matched["pairs"]+=len(good)
            matched["unique_early"]+=1
            lines.add(z["line"])
            print("EOS vs LF",j,z["line"],draws[n]["seed"],good)

assert set(batches)==set(range(1,7)) and counts["mixed"]["groups"]==12
assert sum(c["strict"] for c in counts.values())==26
for k,c in counts.items(): print(k,dict(c))
print("Direct EOS vs LF | groups",len(lines),"/12 | early draws",matched["unique_early"],
      "/",counts["mixed"]["early"],"| pairs",matched["pairs"])

print("=== Local B-A effects in percentage points ===")
flips=[]
for j,s in enumerate(steps,1):
    group=batches[j]
    assert s["step"]==j and s["lines"]==[z["line"] for z,t in group]
    assert len(group)==2 and len(s["eos_delta"])==8
    assert all(all(z["eligible"]) for z,t in group)
    tags=Counter(k for z,t in group for k in t)
    def delta(key):
        return 100*mean(s["B"][i][key]-s["A"][i][key] for i in ix)
    early,stop=delta("early_p"),delta("stop_p")
    print(j,dict(tags),"early",round(early,5),"stop",round(stop,5),
          "stop minus early",round(stop-early,5))
    for i in ix:
        a,b=s["A"][i]["exact_path"],s["B"][i]["exact_path"]
        if a!=b: flips.append((j,probe[i]["line"],a,b))
print("Fixed multi2 exact_path flips",flips)
assert len(flips)==1 and flips[0][2:]==(False,True)
print("STEP 77 AUDIT PASS | 128 draws | 48 updated trajectories | 0 new updates")
PY
