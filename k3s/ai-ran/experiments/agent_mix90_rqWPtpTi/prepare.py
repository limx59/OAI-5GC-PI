import sys,json,re,random,copy,torch
from pathlib import Path
from collections import Counter,defaultdict
from types import SimpleNamespace
from transformers import AutoTokenizer
from dataset.lm_dataset import AgentRLDataset
from reward63 import A,M,gold,reward

out,he,ref,s=map(Path,sys.argv[1:])
runs=he.parent
d=runs/"agent_split_01_6Ira12KJ"
rng=random.Random(90)
def read(p):
    with p.open() as f: yield from map(json.loads,f)
def dump(z): return json.dumps(z,ensure_ascii=False,allow_nan=False)
def save(name,rows):
    with (out/name).open("x") as f:
        for z in rows: print(dump(z),file=f)
    assert list(read(out/name))==rows

held=set()
blocked=set()
def block(q): blocked.update(re.findall(r"[0-9()+*/-]+",q))
for c,_ in read(ref):
    held.add(c[1])
    block(c[3]["messages"][-1]["content"])
for z in read(d/"math-dev.jsonl"): block(z["conversations"][-2]["content"])
for p in ("multicall64_52eRxk1P/train.meta.jsonl","agent_sample69_0a63c50865f05514/answers.jsonl",
          "agent_pilot72_96CPF0Jc/rollouts.jsonl","agent_valid84_nA4hyWJx/cohort.jsonl"):
    for z in read(runs/p): blocked.update(z["gold"])
for z in read(he/"rollouts.jsonl"): blocked.update(z["gold"])
meta=list(read(s/"train.meta.jsonl"))
assert len(meta)==2560 and held.isdisjoint(m["id"] for m in meta)
for m in meta: block(m["prompt"])

tok=AutoTokenizer.from_pretrained("./model",local_files_only=True)
ds=AgentRLDataset(str(d/"math-train.jsonl"),tok)
def enc(t): return tok(t,add_special_tokens=False).input_ids
end=tok.eos_token_id
assert enc("\n")==[234] and end==2
pool=defaultdict(list)
seen=set()
for i in rng.sample(range(len(ds)),len(ds)):
    x=ds[i]
    q=x["messages"][-1]["content"]
    try: g=gold(q,x["gt"],x["tools"])
    except ValueError: continue
    n=len(g)
    pos=[t["function"]["name"] for t in x["tools"]].index(M)+1
    bucket=pool[n,pos]
    if len(bucket)>=(192 if n==1 else 256) or blocked.intersection(g) or seen.intersection(g): continue
    seen.update(g)
    bucket.append(dict(line=i+1,pos=pos,gold=g))
    if sum(map(len,pool.values()))==1408: break
print("Pool by targets and position",dict(sorted((k,len(v)) for k,v in pool.items())))
assert len(seen)==2944 and seen.isdisjoint(blocked)
online=[]
teacher=[]
for j in range(128):
    block8=[pool[n,p].pop() for n in (1,2,2,3) for p in (1,2)]
    rng.shuffle(block8)
    online.extend(block8)
    teacher.extend([pool[1,1+j%2].pop(),pool[3,1].pop(),pool[3,2].pop()])
assert len({z["line"] for z in online+teacher})==1408 and not any(pool.values())
print("Online",len(online),Counter(len(z["gold"]) for z in online),"| 128 balanced blocks")
print("Fresh math 1408 | 2944 distinct expressions | blocked overlap 0")

class Scripted:
    def rollout(self,**kw):
        text=self.texts[len(self.parts)]
        y=enc(text)+[end]
        assert 1<len(y)<=kw["max_new_tokens"] and end not in y[:-1]
        self.parts.append((kw["prompt_ids"][0].tolist(),y))
        a=torch.tensor([y])
        return SimpleNamespace(completions=[text],completion_ids=a,completion_mask=torch.ones_like(a),
            per_token_logps=torch.zeros_like(a,dtype=torch.float32))

sizes=[]
def replay(h,tools,calls,answer,g=None):
    h=copy.deepcopy(h)
    start=len(h)
    t=Scripted()
    t.parts=[]
    tags="\n".join("<tool_call>\n"+dump(c)+"\n</tool_call>" for c in calls)
    t.texts=([tags] if calls else [])+[answer]
    _,_,p,ids,mask,_,u,last=A.rollout_single(t,tok,h,tools,max_turns=3,max_new_tokens=256,thinking_ratio=0,device="cpu")
    assert u==t.texts and not last and A.parse_tool_calls(u[0])==calls
    full=p+ids
    expected=[0]*len(full)
    for ctx,y in t.parts:
        n=len(ctx)
        assert full[:n]==ctx and full[n:n+len(y)]==y
        expected[n:n+len(y)-1]=[1]*(len(y)-1)
    assert expected[len(p):]==mask and len(full)<=1024
    sizes.append(len(full))
    obs=[json.loads(v["content"]) for v in h[start:] if v["role"]=="tool"]
    tr=[dict(name=c["name"],args=c["arguments"],result=v,fallback=False) for c,v in zip(calls,obs,strict=True)]
    if calls: assert "\n".join(str(v["result"]) for v in obs)==answer
    if g: assert reward(g,u,[True,True],tr)==3
    return [[ctx,y] for ctx,y in t.parts]

aux=defaultdict(list)
for j,z in enumerate(online+teacher):
    x=ds[z["line"]-1]
    g=z["gold"]
    calls=[dict(name=M,arguments=dict(expression=e)) for e in g]
    answer="\n".join(str(A.execute_tool(M,c["arguments"],{M})["result"]) for c in calls)
    parts=replay(x["messages"],x["tools"],calls,answer,g)
    assert parts[-1][1].count(234)==len(g)-1
    if j>=1024:
        kind="single" if len(g)==1 else "triple"
        aux[kind].append(dict(kind=kind,line=z["line"],parts=parts))

groups={i for j in range(4) for i in rng.sample(range(j,256,4),16)}
for i,(row,m) in enumerate(zip(read(s/"train.jsonl"),meta,strict=True),1):
    c=m["call"]
    if m["group"] not in groups or (c and c["name"]==M): continue
    h=row["conversations"][:2]
    assert h[-1]["content"]==m["prompt"]
    tools=json.loads(h[0]["tools"])
    kind="unit" if c else "copy"
    if c: assert c["name"]=="unit_converter"
    parts=replay(h,tools,[c] if c else [],m["answer"])
    aux[kind].append(dict(kind=kind,line=i,parts=parts))

counts={k:len(v) for k,v in aux.items()}
print("Auxiliary CE",counts,"| peak tokens",max(sizes))
assert counts==dict(single=128,triple=256,unit=256,copy=128)
for items in aux.values(): rng.shuffle(items)
mix=[aux[k].pop() for _ in range(128) for k in ("single","triple","triple","unit","unit","copy")]
assert len(sizes)==1792 and len(mix)==768
save("online.jsonl",online)
save("aux.jsonl",mix)
print("Scripted replay and mask PASS 1792 | strict math references PASS 1408")
