#!/usr/bin/env bash
set -euo pipefail
umask 077
export CUDA_VISIBLE_DEVICES="" HF_HUB_OFFLINE=1 HF_DATASETS_OFFLINE=1
export PYTHONDONTWRITEBYTECODE=1 LC_ALL=C.UTF-8
unset PYTHONOPTIMIZE
cd "$HOME/minimind"
runs="$HOME/minimind-runs"
d="$runs/agent_lf81_Sbnwmb00"
rw="$runs/agent_reward63_j3AOEQZb"
test -s "$d/DONE"
test "$(cat "$d/exit.code")" = 0
sha256sum --strict -c - <<SUMS
284d985ef096a5d6a3d609bd8a17b473082e874074e5cb61db5fea9068613435  $d/answers.jsonl
8d41bf986c9b12a40abc2efc3573796c09b130e3f96520ca8b327cf17e6c689f  $rw/reward63.py
e0f26eaff2cb4774b3b97d0ff69315cc803fbdb3ac376f4d242a93d2622b7fc8  trainer/train_agent.py
SUMS
export PYTHONPATH="$rw:$runs/reward_test_cOhZVVVG/deps:$PWD:$PWD/trainer"
"$HOME/.venv-minimind-train/bin/python" -Bu - "$d/answers.jsonl" <<'PY'
import json,sys,re
from collections import Counter
from reward63 import num,reward
R="Replay1280"
arms=(R,"B","U","LF")
D={a:{} for a in arms}
gold={}
def number(s):
    try: return num(s)
    except ValueError: return None

for z in map(json.loads,open(sys.argv[1])):
    a,i,g=z["arm"],z["line"],z["gold"]
    assert len(g)==len(z["draws"])==2
    assert gold.setdefault(i,list(g.items()))==list(g.items())
    for b in z["draws"]:
        k=i,b["seed"]
        u,e,tr=b["turns"],b["eos"],b["trace"]
        def ok(t): return reward(g,u[:-1]+[t],e,tr)==3
        t=u[-1]
        assert k not in D[a] and not b["decode_changed"] and b["prefix_ids"]
        assert (b["last_ids"][-1:]==[2])==e[-1]
        assert reward(g,u,e,tr)==b["reward"]
        gt=list(g.values())
        label="strict" if ok(t) else "chain_or_eos" if not ok("\n".join(map(str,gt))) else (
            "early" if number(t)==gt[0] else "other_final")
        assert label==b["outcome"]
        D[a][k]=b
        if label!="other_final": continue
        lines=t.strip().split("\n")
        clean=[v for v in lines if v.strip()]
        trials=[clean,lines[:2],clean[:2]]
        b["flags"]=[ok("\n".join(v)) for v in trials]
        vals=[number(v) for v in re.split(r"[,，\n]",t.strip()) if v.strip()]
        if vals[:2]==gt and len(vals)>2:
            why="repeat1" if vals[2]==gt[0] else "repeat2" if vals[2]==gt[1] else "other_suffix"
        elif b["flags"][0]: why="blank_only"
        elif vals==gt[::-1]: why="reversed"
        elif None in vals: why="format"
        elif len(vals)<2: why="missing_value"
        elif vals[0]!=gt[0]: why="wrong_first"
        elif vals[1]!=gt[1]: why="wrong_second"
        else: why="other_format"
        b["why"]=why

keys=set(D[R])
assert len(keys)==80 and {s for i,s in keys}==set(range(790000,790080))
assert len(gold)==40 and Counter(i for i,s in keys)=={i:2 for i in gold}
def win(b): return b["reward"]==3
common=set(keys)
for a,d in D.items():
    assert set(d)==keys
    common&={k for k,b in d.items() if b["outcome"]!="chain_or_eos" and b["prefix_ids"]==D[R][k]["prefix_ids"]}
    bad=[b for b in d.values() if "flags" in b]
    print(a,"strict",sum(map(win,d.values())),"other_final",len(bad),dict(Counter(b["why"] for b in bad)))
    print("Diagnostic only | remove blank lines / first two lines / first two nonempty",
          [sum(b["flags"][j] for b in bad) for j in range(3)])
print("Common valid same prefix",len(common),{a:sum(win(d[k]) for k in common) for a,d in D.items()})
assert len(common)==38
print("=== LF other_final | R B U outcomes | first two physical lines pass ===")
for k,b in sorted(D["LF"].items()):
    if "why" in b:
        print(k,[D[a][k]["outcome"] for a in arms[:3]],b["why"],b["flags"][1],
              [v for _,v in gold[k[0]]],repr(b["turns"][-1][:100]))
for a in arms[:3]:
    diff=Counter()
    for k,x in D[a].items():
        y=D["LF"][k]
        if win(x)==win(y): continue
        p,q=x["last_ids"],y["last_ids"]
        if x["prefix_ids"]!=y["prefix_ids"]: mode="different_input"
        elif p[-1:]==[2] and q[:len(p)]==p[:-1]+[234]: mode="EOS_to_LF"
        elif q[-1:]==[2] and p[:len(q)]==q[:-1]+[234]: mode="LF_to_EOS"
        else: mode="other"
        diff["gain" if win(y) else "loss",mode]+=1
    print(a,"-> LF",dict(diff))
print("STEP 82 AUDIT PASS | 320 draws | 0 updates")
PY
