#!/usr/bin/env bash
set -euo pipefail
export CUDA_VISIBLE_DEVICES="" HF_HUB_OFFLINE=1 HF_DATASETS_OFFLINE=1
cd "$HOME/minimind"
d="$HOME/minimind-runs/agent_data_913a714_Rc4R6sXG"
test -s "$d/DONE"

sha256sum -c - <<'SRC'
e0f26eaff2cb4774b3b97d0ff69315cc803fbdb3ac376f4d242a93d2622b7fc8  trainer/train_agent.py
7e6eb82f760d2e7db3cfbc60a74bed9a179b7d8667fd8b49e4a3c010391707ab  dataset/lm_dataset.py
SRC

(
  cd "$d"
  sha256sum --strict -c SHA256SUMS
  sha256sum -c - <<'DATA'
cb96bcc8096aecc5eccaab858f75d5ace1dc22da2302c2230457e29744a761ab  agent_rl.jsonl
5f2f6f8e90d8d5c698561b7540ec8b4bc8cb0a568e329cd4e7fc4d378ccd60cb  agent_rl_math.jsonl
DATA
)

"$HOME/.venv-minimind-train/bin/python" -IBu - "$d" <<'PY'
import ast,sys,json,unicodedata,hashlib
from pathlib import Path
from collections import Counter,defaultdict

def key(x):
    return hashlib.sha256(json.dumps(x,sort_keys=True).encode()).digest()

def norm(x):
    return " ".join(unicodedata.normalize("NFKC",x).split()) if isinstance(x,str) else ""

def decode(x):
    if isinstance(x,str):
        try: return json.loads(x)
        except ValueError: return None
    return x

def audit(file,expected):
    print("\n===",file,"===")
    counts=defaultdict(Counter)
    flags=defaultdict(list)
    exact=Counter()
    groups=Counter()
    targets=defaultdict(set)
    tools_by_question=defaultdict(set)
    n=0

    with (Path(sys.argv[1])/file).open(encoding="utf-8") as f:
        for i,line in enumerate(f,1):
            if not line.strip(): continue

            n+=1
            x=json.loads(line)
            exact[key(x)]+=1
            c=x["conversations"]
            g=x["gt"]

            counts["GT length"][len(g)]+=1

            for v in g:
                counts["GT items"][type(v).__name__]+=1
                if isinstance(v,dict):
                    counts["GT fields"].update(v.keys())

            if not g or all(v is None or v==[] or v=={} or (isinstance(v,str) and not v.strip()) for v in g):
                flags["empty GT"].append(i)

            if not isinstance(c,list) or not c or not all(isinstance(m,dict) for m in c):
                flags["bad conversation"].append(i)
                continue

            roles=[str(m.get("role")) for m in c]
            counts["Role sequence"]["/".join(roles)]+=1
            counts["Role before tail"][roles[-2] if len(roles)>1 else "none"]+=1

            if roles[-1]!="assistant":
                flags["tail not assistant"].append(i)
            elif norm(c[-1].get("content")):
                flags["nonempty assistant tail"].append(i)

            users=[norm(m.get("content")) for m in c if m.get("role")=="user"]

            if not users or not all(users):
                flags["missing/blank user"].append(i)

            defs={}
            calls=[]

            for m in c:
                for field in ("tools","tool_calls"):
                    raw=m.get(field)
                    if not raw: continue

                    counts["Encoding"][field+" "+type(raw).__name__]+=1
                    data=decode(raw)

                    if isinstance(data,dict):
                        data=[data]

                    if not isinstance(data,list):
                        flags["bad "+field].append(i)
                        continue

                    for obj in data:
                        fn=obj.get("function",obj) if isinstance(obj,dict) else None
                        name=fn.get("name") if isinstance(fn,dict) else None

                        if not isinstance(name,str) or not name.strip():
                            flags["unnamed "+field].append(i)
                            continue

                        if field=="tools":
                            if name in defs:
                                flags["repeated tool name"].append(i)

                            defs[name]=fn

                            if m.get("role")!="system":
                                flags["non-system tools"].append(i)
                        else:
                            calls.append((name,decode(fn.get("arguments",{}))))

            counts["Tools per row"][len(defs)]+=1
            counts["Declared rows"].update(defs.keys())
            counts["Calls per row"][len(calls)]+=1

            for name,args in calls:
                counts["Recorded calls"][name]+=1

                if name not in defs:
                    flags["undeclared call"].append(i)

                if not isinstance(args,dict):
                    flags["non-object arguments"].append(i)
                    continue

                spec=defs.get(name,{}).get("parameters")
                req=spec.get("required",[]) if isinstance(spec,dict) else []

                if isinstance(req,list) and any(k not in args for k in req if isinstance(k,str)):
                    flags["missing required argument"].append(i)

            if users and all(users):
                k=key(users)
                groups[k]+=1
                targets[k].add(key(g))
                tools_by_question[k].add(key(defs))

    if n!=expected:
        raise SystemExit(f"Unexpected rows: {n}")

    print("Rows",n,"Exact duplicate extras",n-len(exact))
    print("User groups",len(groups),"Repeated groups",sum(v>1 for v in groups.values()))
    print("Groups with multiple GT lists",sum(len(v)>1 for v in targets.values()))
    print("Groups with different tools",sum(len(v)>1 for v in tools_by_question.values()))

    for label,v in counts.items():
        print(label,"distinct",len(v),"top",v.most_common(12))

    print("Review categories",len(flags),"Rows and first line numbers")

    for label,v in sorted(flags.items()):
        print(label,len(set(v)),sorted(set(v))[:5])

    return exact,groups,targets

a,b=[audit(*t) for t in (
    ("agent_rl.jsonl",39988),
    ("agent_rl_math.jsonl",20000)
)]

shared=a[1].keys() & b[1].keys()

print("\n=== Cross-file overlap ===")
print("Shared exact records",len(a[0].keys() & b[0].keys()))
print("Shared user groups",len(shared))
print("Affected main / math rows",sum(a[1][k] for k in shared),sum(b[1][k] for k in shared))
print("Shared groups with different GT sets",sum(a[2][k]!=b[2][k] for k in shared))

for file in ("dataset/lm_dataset.py","trainer/train_agent.py"):
    src=Path(file).read_text()
    print("\n===",file,"===")

    for node in ast.parse(src).body:
        if getattr(node,"name","") in (
            "AgentRLDataset",
            "parse_tool_calls",
            "execute_tool",
            "validate_gt_in_text",
            "calculate_rewards"
        ):
            print(ast.get_source_segment(src,node))
PY

echo "STEP 50 STATIC AUDIT COMPLETE"
