#!/usr/bin/env bash
set -euo pipefail
export CUDA_VISIBLE_DEVICES="" LC_ALL=C.UTF-8
cd "$HOME/minimind-runs"
"$HOME/.venv-minimind-train/bin/python" -IBu - <<'PY'
import json,re,hashlib,unicodedata
from pathlib import Path
from collections import Counter

d=Path("agent_split_01_6Ira12KJ")
data=Path.home()/"minimind/dataset"
def read(p,sha):
    h=hashlib.sha256()
    with p.open("rb") as f:
        for i,line in enumerate(f,1):
            h.update(line)
            if line.strip(): yield i,line.rstrip(b"\r\n")
    assert h.hexdigest()==sha,(p,h.hexdigest())
    print("SHA256 OK",p.name)

def text(s):
    return s if isinstance(s,str) else json.dumps(s,ensure_ascii=False)

def norm(s):
    return " ".join(unicodedata.normalize("NFKC",s).split())

def users(ms):
    return [m["content"] for m in ms if m["role"]=="user"]

a=Path("agent_hf97_e6d06908bc08f458/answers.jsonl")
cases=[json.loads(b)[0] for i,b in read(a,"4da8736ef2e831d374fb24eb3e8eb01af894457a424d6abbbee29e1d7d32a33a") if i<=16]
assert len(cases)==16 and all(c[0]=="chat" for c in cases)
_,key,n,x=cases[0]
idx=read(d/"index.jsonl","41844f9a134e323c9271c36d583c8537a07915e8ca6d2b661ad321fa42064adb")
links=[z for _,b in idx if (z:=json.loads(b))[4]==key]
assert all(z[0]=="main-dev.jsonl" for z in links)
link,=[z for z in links if z[1]==n]
assert link[2]=="main" and link[5]==0
src=Path("agent_data_913a714_Rc4R6sXG/agent_rl.jsonl")
raw,=[b for i,b in read(src,"cb96bcc8096aecc5eccaab858f75d5ace1dc22da2302c2230457e29744a761ab") if i==link[3]]
dev=(d/link[0]).read_bytes().splitlines()[n-1]
u=users(json.loads(raw)["conversations"])
print("Case 1 raw line",link[3],"dev line",n,"raw user",repr(u[-1]))
print("Raw == dev bytes",raw==dev,"raw users == eval users",u==users(x["messages"]))
assert raw==dev and u==users(x["messages"])

ko=re.compile(r"[\u1100-\u11ff\u3130-\u318f\ua960-\ua97f\uac00-\ud7ff\uffa0-\uffdc]").search
questions={}
for j,c in enumerate(cases,1):
    questions.setdefault(norm(users(c[3]["messages"])[-1]),set()).add(j)
seen=set()
for path,sha in [
    (d/"math-train.jsonl","19a93b5d4ee18f0b989abb900a69dd33b9d19fc521c5e46485a640ad613cab91"),
    (data/"sft_t2t_mini.jsonl","abb1e76b2056e14728beb78db96b7b3c491a0bef1ed3e34a9b381b28f29fa518"),
    (data/"pretrain_t2t_mini.jsonl","6dd6716c84ab36897bdbfc7f88e04f4441c48c1ab7ecee88ce0b0e7d4685560c")]:
    print("Scanning",path)
    counts=Counter()
    for i,b in read(path,sha):
        row=json.loads(b)
        counts["rows"]+=1
        flags=set()
        if isinstance(row,dict) and "conversations" in row:
            hit=None
            for m in row["conversations"]:
                role=m["role"]
                t=text(m.get("content") or "")
                if ko(t): flags.add(role)
                if ko(text(m.get("reasoning_content") or "")): flags.add(role+"_reasoning")
                if path.name.startswith("sft_"):
                    if role=="user":
                        hit=questions.get(norm(t))
                        if hit: seen.update(hit)
                        if hit and 1 in hit: print("SFT line",i,"exact Case 1",t==u[-1])
                    elif role=="assistant" and hit and 1 in hit:
                        print("SFT reply Hangul",bool(ko(t)),"preview",repr(t[:96]))
                        hit=None
        elif ko(text(row.get("text",row) if isinstance(row,dict) else row)):
            flags.add("text")
        if flags: counts["hangul_rows"]+=1
        counts.update(flags)
    print(path.name,"Hangul rows",counts["hangul_rows"],"/",counts["rows"],dict(counts))
print("Chat question IDs found in SFT",sorted(seen))
print("STEP 99 SOURCE AUDIT COMPLETE | read only")
PY
