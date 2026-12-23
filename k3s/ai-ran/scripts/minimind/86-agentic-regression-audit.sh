#!/usr/bin/env bash
set -euo pipefail
export CUDA_VISIBLE_DEVICES="" HF_HUB_OFFLINE=1 HF_DATASETS_OFFLINE=1
export PYTHONDONTWRITEBYTECODE=1 LC_ALL=C.UTF-8
unset PYTHONOPTIMIZE
cd "$HOME/minimind"
runs="$HOME/minimind-runs"
d="$runs/agent_reg85_219885e90dc206b2"
m="$runs/tool_sft_data_01_Hgc4M6KY/dev.meta.jsonl"
rw="$runs/agent_reward63_j3AOEQZb"
test -s "$d/DONE"
test "$(cat "$d/exit.code")" = 0
sha256sum --strict -c - <<SUMS
549884a85211150fa50f54f8f989183efe8215dcbcd80b902feb7aa3ec57320e  $d/answers.jsonl
2a0bf030de77f306617aa1bc19c8b71faa2a55264f22a1bd44a74b901ec010cc  $m
8d41bf986c9b12a40abc2efc3573796c09b130e3f96520ca8b327cf17e6c689f  $rw/reward63.py
e0f26eaff2cb4774b3b97d0ff69315cc803fbdb3ac376f4d242a93d2622b7fc8  trainer/train_agent.py
SUMS
export PYTHONPATH="$rw:$runs/reward_test_cOhZVVVG/deps:$PWD:$PWD/trainer"
"$HOME/.venv-minimind-train/bin/python" -Bu - "$d/answers.jsonl" "$m" <<'PY'
import sys,json,re
from collections import Counter,defaultdict
from reward63 import M,num,reward
rows,meta=[list(map(json.loads,open(p))) for p in sys.argv[1:]]
R,H="Replay1280","HE"
assert len(rows)==584 and len(meta)==320 and all(set(a)=={R,H} for c,a in rows)

def inspect(g,b):
    seq=[]
    seen=set()
    for t in b["trace"]:
        a=t["args"]
        e=a.get("expression")
        if t["name"]!=M:
            seq.append("T")
            continue
        if not isinstance(e,str) or re.search(r"\d\s+\d",e) or "".join(e.split()) not in g:
            seq.append("X")
            continue
        e="".join(e.split())
        seq.append(str(list(g).index(e)+1))
        try:
            if len(a)==1 and not t["fallback"] and "error" not in t["result"] and num(t["result"]["result"])==g[e]:
                seen.add(e)
        except (KeyError,ValueError): pass
    obs=[e in seen for e in g]
    u,eos,tr=b["turns"],b["eos"],b["trace"]
    v=reward(g,u,eos,tr)
    assert b["math63"]==dict(reward=v,strict=v==3,observed=obs)
    fixed=u[:-1]+["\n".join(map(str,g.values()))]
    if v==3: why="strict"
    elif not all(obs): why="coverage"
    elif not all(eos): why="eos"
    elif reward(g,fixed,eos,tr)==3: why="final"
    else: why="chain"
    nums=[s for s in seq if s.isdigit()]
    return "".join(seq),"".join(str(int(x)) for x in obs),len(nums)>len(set(nums)),why

groups=defaultdict(list)
for i,(c,a) in enumerate(rows,1):
    if "math63" not in a[R]: continue
    x=c[3]
    es=re.findall(r"[0-9()+*/-]+",x["messages"][-1]["content"])
    g=dict(zip(es,map(num,x["gt"]),strict=True))
    assert len(g)==len(es)
    groups[c[0]].append((i,inspect(g,a[R]),inspect(g,a[H])))
assert sum(map(len,groups.values()))==216
print("=== Replay1280 -> HE | calls by target index | X off-target | T other tool ===")
for cat,pairs in groups.items():
    print(cat,"strict flips",dict(Counter((a[3],b[3]) for i,a,b in pairs if (a[3]=="strict")!=(b[3]=="strict"))))
    if cat!="multi3":
        for i,a,b in pairs:
            if a[3]=="strict" and b[3]!="strict":
                z=rows[i-1][1]
                print("Lost",i,a[0],b[0],b[3],"GT",rows[i-1][0][3]["gt"],
                      "final",*[repr(z[k]["turns"][-1][:72]) for k in (R,H)])

p=groups["multi3"]
assert len(p)==40
for j,k in enumerate((R,H),1):
    side=[z[j] for z in p]
    hit=[sum(b[1][n]=="1" for b in side) for n in range(3)]
    print(k,"calls",dict(Counter(len(b[0]) for b in side)),"hits",hit,"total",sum(hit),"/120")
    print("Coverage masks",dict(Counter(b[1] for b in side)))
fixed={i for i,a,b in p if a[2] and not b[2]}
short={i for i,a,b in p if len(a[0])>=3>len(b[0])}
print("Repeat removed",len(fixed),"new short",len(short),"intersection",len(fixed&short),sorted(fixed&short))
for label,ids in [("all",{i for i,a,b in p}),("repeat removed",fixed),("new short",short)]:
    print(label,"delta distinct valid targets",dict(Counter(b[1].count("1")-a[1].count("1") for i,a,b in p if i in ids)))
for i,a,b in p:
    if i not in short: continue
    z=rows[i-1][1]
    u,v=z[R]["trace"],z[H]["trace"]
    print(i,a[0],"=>",b[0] or "-",a[1],"=>",b[1],"same trace prefix",bool(v) and u[:len(v)]==v,
          "HE EOS",z[H]["eos"],"malformed",z[H]["malformed"])

print("=== Unit losses and opposite tool order ===")
units=defaultdict(list)
lost=[]
for i,(m,(c,z)) in enumerate(zip(meta,rows[64:384],strict=True),65):
    assert c[1]==m["id"]
    if (m["call"] or {}).get("name")!="unit_converter": continue
    units[m["id"]].append(i)
    if z[R]["score"]["strict"] and not z[H]["score"]["strict"]: lost.append(i)
print("Lost",lost)
for i in lost:
    m=meta[i-65]
    pair=units[m["id"]]
    print(i,m["prompt"],"expected",m["call"]["arguments"],m["answer"])
    for j in pair:
        print("Case",j,"order",meta[j-65]["order"])
        for k in (R,H):
            b=rows[j-1][1][k]
            print(j,k,"args/result/strict",*[b["score"][q] for q in ("args","result","strict")],
                  "calls",len(b["trace"]),"malformed",b["malformed"],"EOS",b["eos"],
                  "trace",repr(b["trace"])[:260],"final",repr(b["turns"][-1][:72]))
print("STEP 86 AUDIT PASS | 432 math trajectories rechecked | 0 updates")
PY
