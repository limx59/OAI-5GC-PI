import sys,json,re,random,copy,torch,unicodedata,hashlib
from pathlib import Path
from collections import Counter,defaultdict
from types import SimpleNamespace
from unittest.mock import patch
from transformers import AutoTokenizer
from dataset import lm_dataset as lm
from reward63 import gold,reward,A,M

d,s,a,out=map(Path,sys.argv[1:])
rng=random.Random(64)

def read(p):
    return map(json.loads,p.open())

def dump(x):
    return json.dumps(x,ensure_ascii=False)

def key(q):
    q=" ".join(unicodedata.normalize("NFKC",q).split())
    return hashlib.sha256(json.dumps([q]).encode()).hexdigest()

def terms(q):
    return re.findall(r"[0-9()+*/-]+",q)

blocked=set()
used=set()

for c,_ in read(a):
    used.add(c[1])
    blocked.update(terms(c[3]["messages"][-1]["content"]))

for split in ("train","dev"):
    for m in read(s/(split+".meta.jsonl")):
        used.add(m["id"])
        if m["call"] and m["call"]["name"]==M:
            blocked.add(m["call"]["arguments"]["expression"])

pool=defaultdict(list)
dev_expr=set()

for split in ("train","dev"):
    counts=Counter()
    why=Counter()

    for line,row in enumerate(read(d/("math-"+split+".jsonl")),1):
        h=row["conversations"]
        q=h[-2]["content"]
        tools=json.loads(h[0]["tools"])

        if split=="dev":
            dev_expr.update(terms(q))

        try:
            g=gold(q,row["gt"],tools)
        except ValueError as err:
            label=str(err)

            if label=="syntax":
                for e in terms(q):
                    if len(e)>64:
                        label="long"
                    elif "**" in e:
                        label="power"
                    elif "//" in e:
                        label="floor_div"
                    elif not re.search(r"[+*/-]",e):
                        label="no_operator"
                    else:
                        continue

                    if why[label]<2 and split=="train":
                        print(label,repr(e),repr(q)[:180],row["gt"])
                    break

            why[label]+=1
            continue

        counts[len(g)]+=1
        names=[t["function"]["name"] for t in tools]
        assert len(names)==len(set(names))==2 and M in names
        pool[split].append((line,row,g,key(q),names))

    print(split,"eligible",dict(counts),"excluded",dict(why))

    if split=="train":
        assert counts=={1:3835,2:3048,3:5220} and sum(why.values())==5754
    else:
        assert sum(counts.values())+sum(why.values())==1002

def msg(role,text):
    return dict(role=role,content=text,tools=None,tool_calls=None,reasoning_content=None)

for split,quota in [("dev",{1:40,2:40,3:40}),("train",{1:160,2:240,3:240})]:

    if split=="train":
        blocked.update(dev_expr)

    cells=defaultdict(list)

    for item in pool[split]:
        i,row,g,k,names=item
        cells[len(g),tuple(names)].append(item)

    for v in cells.values():
        rng.shuffle(v)

    chosen=[]

    for n,count in quota.items():
        buckets=[v for (j,_),v in cells.items() if j==n]

        while count:
            rng.shuffle(buckets)
            before=count

            for v in buckets:
                while v and count:
                    i,row,g,k,names=v.pop()

                    if k in used or blocked.intersection(g):
                        continue

                    used.add(k)
                    blocked.update(g)
                    chosen.append((i,row,g,k,names))
                    count-=1
                    break

            assert count<before,(split,n,count)

    rng.shuffle(chosen)

    print(split,len(chosen),"targets",dict(quota),"calculator positions",
          dict(Counter(z[-1].index(M)+1 for z in chosen)))

    with (out/(split+".jsonl")).open("x") as f,(out/(split+".meta.jsonl")).open("x") as mf:

        for i,row,g,k,names in chosen:
            h=row["conversations"][:2]

            meta=dict(line=i,id=k,order=names,prompt=h[1]["content"],gold=g)

            print(dump(meta),file=mf)

            if split=="dev":
                print(dump(row),file=f)
                continue

            calls=[dict(name=M,arguments=dict(expression=e)) for e in g]

            tags="\n".join("<tool_call>\n"+dump(c)+"\n</tool_call>" for c in calls)

            results=[A.execute_tool(M,c["arguments"],set(names)) for c in calls]

            chat=h+[msg("assistant",tags)]+[msg("tool",dump(v)) for v in results]

            chat.append(msg("assistant","\n".join(str(v["result"]) for v in results)))

            print(dump(dict(conversations=chat)),file=f)

tr=list(read(out/"train.meta.jsonl"))
dv=list(read(out/"dev.meta.jsonl"))

assert len(tr)==640 and len(dv)==120 and len({m["id"] for m in tr+dv})==760

expr=[e for m in tr+dv for e in m["gold"]]

assert len(set(expr))==len(expr)==1600

assert dev_expr.isdisjoint(e for m in tr for e in m["gold"])

print("760 unique prompts | 1600 unique expressions | train vs math-dev exact expression overlap 0")

tok=AutoTokenizer.from_pretrained("./model",local_files_only=True)

def enc(t):
    return tok(t,add_special_tokens=False).input_ids

class Replay:
    def rollout(self,**kw):
        t=self.parts.pop(0)
        ids=enc(t)+[tok.eos_token_id]
        assert len(ids)<=kw["max_new_tokens"]
        z=torch.tensor([ids])
        return SimpleNamespace(
            completions=[t],
            completion_ids=z,
            completion_mask=torch.ones_like(z),
            per_token_logps=torch.zeros_like(z,dtype=torch.float32)
        )

ds=lm.SFTDataset(str(out/"train.jsonl"),tok,max_length=768)

assert len(ds)==640

peak=0

pat=re.compile(re.escape(tok.bos_token+"assistant\n")+"(.*?)"+re.escape(tok.eos_token+"\n"),re.S)

with patch.object(lm,"post_processing_chat",lambda t:t):
    for j,m in enumerate(tr):

        h=ds.samples[j]["conversations"]

        assert h[1]["content"]==m["prompt"]

        raw=ds.create_chat_prompt(h)
        ids=enc(raw)
        peak=max(peak,len(ids))

        assert len(ids)<=768,(j,len(ids))

        x,y=ds[j]

        assert x.tolist()==ids+[tok.pad_token_id]*(768-len(ids))

        labels=[-100]*768

        spans=list(pat.finditer(raw))

        assert len(spans)==2

        for z in spans:
            lo,hi=len(enc(raw[:z.start(1)])),len(enc(raw[:z.end()]))
            labels[lo:hi]=ids[lo:hi]

        assert y.tolist()==labels and labels.count(tok.eos_token_id)==2,j

        engine=Replay()
        engine.parts=[h[2]["content"],h[-1]["content"]]

        context=copy.deepcopy(h[:2])

        res=A.rollout_single(
            engine,tok,context,json.loads(h[0]["tools"]),
            max_turns=3,max_new_tokens=256,
            thinking_ratio=0,device="cpu"
        )

        assert not engine.parts and not res[-1] and res[2]+res[3]+enc("\n")==ids,j

        trace=[
            dict(
                name=c["name"],
                args=c["arguments"],
                result=json.loads(v["content"]),
                fallback=False
            )
            for c,v in zip(A.parse_tool_calls(res[-2][0]),context[3:],strict=True)
        ]

        assert reward(m["gold"],res[-2],[True,True],trace)==3,j

print("640 labels, EOS, rollout and reward PASS | peak tokens",peak)
