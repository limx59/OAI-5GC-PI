#!/usr/bin/env bash
set -euo pipefail
umask 077
export CUDA_VISIBLE_DEVICES="" HF_HUB_OFFLINE=1 HF_DATASETS_OFFLINE=1
cd "$HOME/minimind"
echo "e0f26eaff2cb4774b3b97d0ff69315cc803fbdb3ac376f4d242a93d2622b7fc8  trainer/train_agent.py" | sha256sum -c -
echo "=== Tool definitions and rollout (source only) ==="
sed -n '26,70p; /^def rollout_single(/,/^def rollout_batch(/p' trainer/train_agent.py
runs="$HOME/minimind-runs"
cd "$runs/agent_data_913a714_Rc4R6sXG"
test -s DONE
sha256sum --strict -c SHA256SUMS
sha256sum -c - <<'DATA'
cb96bcc8096aecc5eccaab858f75d5ace1dc22da2302c2230457e29744a761ab  agent_rl.jsonl
5f2f6f8e90d8d5c698561b7540ec8b4bc8cb0a568e329cd4e7fc4d378ccd60cb  agent_rl_math.jsonl
DATA
run=$(mktemp -d "$runs/agent_split_01_XXXXXXXX")
echo "P16v split: $run"
cp SHA256SUMS "$run/source.sha256"

"$HOME/.venv-minimind-train/bin/python" -IBu - "$run" <<'PY' | tee "$run/split.log"
import sys,json,unicodedata,hashlib
from pathlib import Path
from collections import Counter,defaultdict
from contextlib import ExitStack

out=Path(sys.argv[1])
files={"main":"agent_rl.jsonl","math":"agent_rl_math.jsonl"}

def key(x):
    return hashlib.sha256(json.dumps(x,sort_keys=True).encode()).hexdigest()

def norm(s):
    return " ".join(unicodedata.normalize("NFKC",s).split())

groups=defaultdict(list)
seen={}
bad=defaultdict(set)
labels=defaultdict(set)
cross=Counter()
dups=Counter()

for src,file in files.items():
    for i,line in enumerate(open(file,"rb"),1):
        x=json.loads(line)
        c,g=x["conversations"],x["gt"]
        users=[norm(m["content"]) for m in c if m["role"]=="user"]
        k=key(users)
        tools=None

        for m in c:
            if m["role"]=="system" and m.get("tools"):
                t=m["tools"]
                tools=json.loads(t) if isinstance(t,str) else t

        cross[src,bool(tools),bool(g)]+=1

        if not users or not all(users) or [m["role"] for m in c[-2:]]!=["user","assistant"]:
            bad[k].add("roles_or_user")

        if bool(tools)!=bool(g) or (src=="math" and not tools):
            bad[k].add("tools_gt")

        if tools and (not isinstance(tools,list) or not all(
            isinstance(t,dict) and isinstance(t.get("function"),dict)
            and t["function"].get("name") for t in tools)):
            bad[k].add("tool_schema")

        if any(not a.strip() for a in g): bad[k].add("blank_gt")
        if len(set(g))!=len(g): bad[k].add("repeated_gt")

        labels[k].add(key(g))
        h=key(x)

        if h in seen:
            dups[src]+=1
            continue

        seen[h]=src
        groups[k].append((src,i,len(g),line.rstrip(b"\r\n")+b"\n"))

print("Raw (source, tools, GT)",dict(cross))
print("Duplicate extras",dict(dups),"Unique",len(seen),"Groups",len(groups))

assert sum(cross.values())==59988 and dups=={"main":1248,"math":118}
assert len(seen)==58622 and len(groups)==56268

for k,v in labels.items():
    if len(v)>1: bad[k].add("multiple_gt")

print("Review groups by reason",Counter(a for v in bad.values() for a in v))

assert sum("multiple_gt" in v for v in bad.values())==14

buckets=defaultdict(list)
parts=dict.fromkeys(bad,"review")

for k,rows in groups.items():
    src,_,n,_=rows[0]
    assert all(row[0]==src for row in rows)
    if k not in bad: buckets[src,n].append(k)

for keys in buckets.values():
    keys.sort(key=lambda k:key(["agent-v1",k]))
    n=round(len(keys)*0.05)
    for j,k in enumerate(keys):
        parts[k]="test" if j<n else "dev" if j<2*n else "train"

counts=Counter()
sets=defaultdict(set)

with ExitStack() as stack:
    def create(name):
        return stack.enter_context((out/name).open("xb"))

    idx=create("index.jsonl")
    streams={}

    for k,rows in groups.items():
        p=parts[k]
        for src,i,n,line in rows:
            name=src+"-"+p+".jsonl"
            if name not in streams: streams[name]=create(name)
            streams[name].write(line)
            counts[name]+=1
            info=[name,counts[name],src,i,k,n,sorted(bad.get(k,()))]
            idx.write((json.dumps(info)+"\n").encode())

used=set()

for name in sorted(counts):
    src,p=name[:-6].split("-")
    hist=Counter()

    for line in (out/name).open("rb"):
        x=json.loads(line)
        h=key(x)
        k=key([norm(m["content"]) for m in x["conversations"] if m["role"]=="user"])

        assert h not in used and seen[h]==src and parts[k]==p

        used.add(h)
        sets[p].add(k)
        hist[len(x["gt"])]+=1

    assert sum(hist.values())==counts[name]
    print(name,counts[name],"GT lengths",dict(sorted(hist.items())))

    if p!="review": assert sum(hist.values())>hist[0] and (src=="math" or hist[0])

assert used==seen.keys()
assert all(counts[s+"-"+p+".jsonl"] for s in files for p in ("train","dev","test"))
assert sum(map(len,sets.values()))==len(groups)

print("Groups by partition",{p:len(v) for p,v in sets.items()})
print("Group overlap 0 | Unique records accounted for 58622")

meta=dict(source=str(Path.cwd()),files=files,rows=counts,duplicates=dups,
          grouping="NFKC whitespace normalized ordered user messages",
          split="agent-v1 by source and GT length, 5% test, 5% dev by group",
          index=["file","line","source","source_line","group","gt_length","review"])

(out/"manifest.json").write_text(json.dumps(meta,indent=2)+"\n")
PY

sha256sum --quiet --strict -c "$run/source.sha256"

cd "$run"

sha256sum *.jsonl manifest.json source.sha256 split.log > SHA256SUMS
sha256sum --strict -c SHA256SUMS

date -Is > DONE

echo "STEP 50a SPLIT PASS: $run"
