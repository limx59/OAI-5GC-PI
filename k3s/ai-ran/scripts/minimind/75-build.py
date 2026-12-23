from pathlib import Path
import hashlib,sys,subprocess
p=(Path(__import__("os").environ["MINIMIND_LEGACY_SOURCE_ROOT"]) / 'agent73_t3YAEoAO/73-agentic-paired.sh')
assert p.is_file() and not p.is_symlink() and not p.parent.is_symlink()
raw=p.read_bytes()
assert hashlib.sha256(raw).hexdigest()=="b38bf0293d75dce628cfbf71f81e48fd938f2e6fae2ee1f83bec8d58a65715f1"
s=raw.decode().split("\n@torch.no_grad()\ndef gap(",1)[0]

def change(a,b):
    global s
    assert s.count(a)==1,a
    s=s.replace(a,b)

change("agent_paired73_XXXXXXXX","agent_final75_XXXXXXXX")
assert s.count("paired.log")==2
s=s.replace("paired.log","boundary.log")

change("<<SUMS\n",'''<<SUMS
d35958ccf336511c0b5c5f04dd481b81b84ba130f9469b0ebd2c6f60c4bbd588  $runs/agent_paired73_9Vn41094/paired.jsonl
f9ae224755122e107c7f0bad0159643b9b64d14a3b6a693469b7bbd290a6cf08  $PILOT/rollouts.jsonl
''')

change("20 dual prompts x 4 seeds x 3 weights","10 flip pairs | fixed final prefixes")

s+=r'''
from types import SimpleNamespace

paired=list(read(run.parent/"agent_paired73_9Vn41094/paired.jsonl"))
dual={i:(x,g) for i,x,g in cases if len(g)==2}

assert len(paired)==len(dual)==20

flips=[]
same=common=0

for z in paired:
    i=z["line"]
    x,g=dual[i]

    assert list(g.items())==list(z["gold"].items())

    for b,c in zip(z["draws"][R],z["draws"][C],strict=True):
        assert b["seed"]==c["seed"]

        if all(t["covered"] and t["reward"] in (0,3) for t in (b,c)):
            common+=1
            same+=b["turns"][:-1]==c["turns"][:-1] and b["trace"]==c["trace"]

        if win(b)!=win(c):
            flips.append((i,x,g,{R:b,C:c}))

assert common==43 and len(flips)==10

print("Same pre-final turns and trace",same,"/",common)

eosid=tok.eos_token_id

def enc(s):
    return tok(s,add_special_tokens=False).input_ids

nl,=enc("\n")

assert nl!=eosid

dbl=enc("\n\n")

print("LF",nl,"double LF",dbl,"EOS",eosid)

assert len(dbl)==1 or dbl==[nl,nl]

class Fixed:
    def rollout(self,**kw):
        prefixes.append(kw["prompt_ids"][0].tolist())
        t=parts.pop(0)
        ids=torch.tensor([enc(t)+[eosid]])

        assert ids.size(1)<=kw["max_new_tokens"]

        return SimpleNamespace(
            completions=[t],
            completion_ids=ids,
            completion_mask=torch.ones_like(ids),
            per_token_logps=torch.zeros_like(ids,dtype=torch.float32)
        )

trace=[]

pool=[("probe2",i,x,g) for i,(x,g) in dual.items()]

for c,_ in read(ref):
    if c[0] not in ("multi1","multi2"):
        continue

    x=c[3]

    pool.append((
        c[0],c[2],x,
        gold(x["messages"][-1]["content"],x["gt"],x["tools"])
    ))

assert Counter(k for k,*_ in pool)=={
    "probe2":20,"multi1":40,"multi2":40
}

inputs=[]

for k,i,x,g in pool:
    assert len(g)==int(k[-1])

    tags="\n".join(
        "<tool_call>\n"+
        json.dumps(dict(name=M,arguments=dict(expression=e)))+
        "\n</tool_call>" for e in g
    )

    vals=[str(original(M,{"expression":e},{M})["result"]) for e in g]

    text="\n".join(vals)
    parts=[tags,text]
    prefixes=[]
    trace=[]

    res=A.rollout_single(
        Fixed(),tok,copy.deepcopy(x["messages"]),x["tools"],
        max_turns=3,max_new_tokens=256,
        thinking_ratio=0,device="cpu"
    )

    assert not parts and len(prefixes)==2
    assert reward(g,res[-2],[True,True],trace)==3

    q=prefixes[-1]
    a=enc(text)

    assert res[2]+res[3]==q+a+[eosid]
    assert res[4][-1]==0

    first=len(enc(vals[0]))

    assert a[:first]==enc(vals[0])

    if len(g)==2:
        assert len(a)>first and tok.decode(a[first:]).startswith("\n")

    inputs.append((k,i,q,a,first))

print("Fixed calls, observations, targets and EOS mask PASS",len(inputs))

@torch.no_grad()
def probe(q,a,n):
    t=torch.tensor([q+a],device="cuda:0")

    v=m(
        t,
        attention_mask=torch.ones_like(t),
        logits_to_keep=len(a)+1
    ).logits[0].float()

    assert len(v)==len(a)+1 and torch.isfinite(v).all()

    lp=v.log_softmax(-1)

    out=dict(
        stop_gap=float(v[-1,eosid]-v[-1,nl]),
        stop_p=float(lp[-1,eosid].exp()),
        exact_path=v.argmax(-1).tolist()==a+[eosid]
    )

    if n<len(a):
        if len(dbl)==1:
            out["blank_p"]=float(lp[n,dbl[0]].exp())

        elif a[n]==nl and n+1<len(a):
            out["blank_p"]=float((lp[n,nl]+lp[n+1,nl]).exp())

        else:
            u=torch.tensor([q+a[:n]+[nl]],device="cuda:0")

            z=m(
                u,
                attention_mask=torch.ones_like(u),
                logits_to_keep=1
            ).logits[0,-1].float()

            out["blank_p"]=float((lp[n,nl]+z.log_softmax(-1)[nl]).exp())

        out.update(
            continue_gap=float(v[n,a[n]]-v[n,eosid]),
            early_p=float(lp[n,eosid].exp()),
            lf_p=float(lp[n,nl].exp()),
            tail_lp=statistics.mean(
                float(lp[j,a[j]]) for j in range(n,len(a))
            )
        )

    return out

def replay(x,g,b):
    global tape,spans

    tape,spans=[],[]

    y=draw(x,b["seed"])
    y.update(metrics(g,y))

    assert y==b,(b["seed"],"Step 73 mismatch")

    p,ids,mask,lp=tape[0]

    start,last=spans[-1]

    assert last[-1]==eosid
    assert mask[-1]==0
    assert start+len(last)==len(p)+len(ids)

    return (p+ids)[:start],last

data=[dict(split=k,line=i) for k,i,*_ in inputs]

prior={}
matched=0

torch.backends.cuda.matmul.allow_tf32=False

for name,w in [(R,base),(C,ck["model"]),(E,ex)]:
    m.load_state_dict(w,strict=True)

    if name!=E:
        for i,x,g,pair in flips:
            b=pair[name]
            seed=b["seed"]

            q,last=replay(x,g,b)

            if name==R:
                prior[seed]=(q,last)
                continue

            q0,t0=prior[seed]

            if q0!=q:
                print("Different pre-final tokens",i,seed)
                continue

            matched+=1

            j=next(j for j,(u,v) in enumerate(zip(t0,last)) if u!=v)

            print(
                "LOST" if win(pair[R]) else "GAIN",
                i,seed,
                "prefix",repr(tok.decode(last[:j])),
                "Replay -> ckpt",
                repr(tok.decode([t0[j]])),
                repr(tok.decode([last[j]]))
            )

    for row,(_,_,q,a,n) in zip(data,inputs,strict=True):
        row[name]=probe(q,a,n)

print(
    "Exact seed replays",2*len(flips),
    "| same final input tokens",matched,"/",len(flips)
)

print("FP32 teacher forcing | raw logits | canonical tool results | LF separator")

for k in ("probe2","multi2","multi1"):
    part=[d for d in data if d["split"]==k]

    print(k,len(part),"| Replay, ckpt, export | mean | ckpt vs Replay up/down")

    for key in part[0][R]:
        cols=[[d[m1][key] for d in part] for m1 in (R,C,E)]

        diff=[b-a for a,b in zip(*cols[:2])]

        print(
            key,
            [round(statistics.mean(c),6) for c in cols],
            "delta",round(statistics.mean(diff),6),
            sum(v>0 for v in diff),
            sum(v<0 for v in diff)
        )

with (run/"boundary.jsonl").open("x") as f:
    for d0 in data:
        print(json.dumps(d0,allow_nan=False),file=f)

assert list(read(run/"boundary.jsonl"))==data
PY
cd "$run"
sha256sum boundary.jsonl boundary.log | tee SHA256SUMS
sha256sum --strict -c SHA256SUMS
echo "STEP 75 PASS | 100 fixed inputs x 3 weights | 0 updates" | tee DONE
echo "P16v run: $run"
P16V
'''

remote=s.split("<<'P16V'",1)[1].split("\n",1)[1].split("\nP16V\n")[0]

for sh in (s,remote):
    subprocess.run(["bash","-n"],input=sh,text=True,check=True)

compile(
    remote.split("<<'PY'",1)[1].split("\n",1)[1].split("\nPY\n",1)[0],
    "probe75","exec"
)

assert "backward(" not in s
assert "opt.step(" not in s
assert "torch.save(" not in s

with open(sys.argv[1],"x") as f:
    f.write(s)

print("Step 73 SHA256, Bash and Python syntax PASS")
