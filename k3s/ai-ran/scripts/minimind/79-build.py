from pathlib import Path
import hashlib,sys,subprocess
p=(Path(__import__("os").environ["MINIMIND_LEGACY_SOURCE_ROOT"]) / 'agent78_y0qq4ghg/78-agentic-final-ce.sh').absolute()
assert p.is_file() and not p.is_symlink() and not p.parent.is_symlink()
raw=p.read_bytes()
h=hashlib.sha256(raw).hexdigest()
assert h+"  "+str(p) in (p.parent/"scripts.sha256").read_text().splitlines()
print("Step 78 verified",h)
src=raw.decode()
assert src.count("\neffects=[]\n")==1
s=src.split("\neffects=[]\n")[0]
s=s.replace("agent_aux78_XXXXXXXX","agent_ce79_XXXXXXXX")
s=s.replace("fixed tape | A / twin / B + final CE 0.01","fixed tape | 6 cumulative steps | final CE 0.01")
s=s.replace("<<SUMS\n","""<<SUMS
fd54f8f0cdf3745707812a2a8052a35feb3655e672fe3083e2283c581f8411b3  $runs/agent_aux78_o3jHj7W8/effects.jsonl
""")
s+=r'''
old=list(read(run.parent/"agent_aux78_o3jHj7W8/effects.jsonl"))
assert len(old)==len(prepared)==6
for j,(_,aux) in enumerate(prepared):
    assert old[j]["step"]==j+1 and old[j]["coefficient"]==.01
    assert old[j]["aux"]==list(map(list,aux))
dev=[(i,x,g) for k,i,x,g in pool if k=="multi2"]
assert len({i for i,x,g in dev})==len(dev)==40
assert {e for _,_,g in dev for e in g}.isdisjoint(e for z in tapes for e in z["gold"])
def outcome(g,b):
    if win(b): return "strict"
    u=b["turns"]
    if reward(g,u[:-1]+["\n".join(map(str,g.values()))],b["eos"],b["trace"])!=3:
        return "chain_or_eos"
    try:
        if num(u[-1])==next(iter(g.values())): return "early"
    except ValueError: pass
    return "other_final"

arms=[R,"A","twin","B"]
fixed={R:[z[R] for z in check]}
samples={}
start=time.monotonic()
with (run/"steps.jsonl").open("x") as log,(run/"answers.jsonl").open("x") as out:
    for name in arms:
        control.load_state_dict(before,strict=True)
        m=control.eval().requires_grad_(False)
        assert all(torch.equal(v.detach().cpu(),before[k]) for k,v in m.state_dict().items())
        if name!=R:
            opt=adam(control)
            for j,(batch,aux) in enumerate(prepared):
                seed=78000+j
                ratios,ce_log=[],[]
                norm,v=step(control,opt,name=="B")
                assert len(ce_log)==(len(aux) if name=="B" else 0)
                assert len(ratios)==sum(sum(rec[2]) for rec,_,_ in batch)
                assert all(map(math.isfinite,ratios))
                outside=sum(not math.log(.8)<=u<=math.log(1.2) for u in ratios)
                ep=statistics.mean(v[i]["early_p"] for i,q in enumerate(inputs) if q[0]=="multi2")
                print(name,j+1,"norm",round(norm,5),"CE",round(sum(ce_log),6),
                      "outside",outside,"/",len(ratios),"multi2 early_p",round(ep,7))
                put(log,dict(arm=name,step=j+1,lines=old[j]["lines"],norm=norm,ce=sum(ce_log),
                    outside=outside,tokens=len(ratios),max_abs_logratio=max(map(abs,ratios)),fixed=v))
            fixed[name]=v
            del opt
        samples[name]=[]
        for n,(i,x,g) in enumerate(dev):
            bs=[]
            for k in range(2):
                spans,tape=[],[]
                b=draw(x,790000+2*n+k)
                b.update(metrics(g,b))
                b["outcome"]=outcome(g,b)
                bs.append(b)
            samples[name].append(bs)
            put(out,dict(arm=name,line=i,gold=g,draws=bs))
            if (n+1)%10==0: print(name,n+1,"/40 | elapsed seconds",round(time.monotonic()-start))
        flat=sum(samples[name],[])
        print(name,"/80",dict(Counter(b["outcome"] for b in flat)),
              {k:sum(b[k] for b in flat) for k in ("covered","short","repeat","decode_changed")})
assert all(torch.equal(v.detach().cpu(),before[k]) for k,v in refnet.state_dict().items())
assert len(list(read(run/"steps.jsonl")))==18 and len(list(read(run/"answers.jsonl")))==160
print("=== Fixed endpoints | Replay1280 A twin B ===")
for key in ("multi2","probe2","multi1"):
    ix=[i for i,q in enumerate(inputs) if q[0]==key]
    for metric in fixed[R][ix[0]]:
        vals=[[fixed[t][i][metric] for i in ix] for t in arms]
        print(key,metric,*[sum(v) if metric=="exact_path" else round(statistics.mean(v),7) for v in vals])
print("=== End-to-end strict | 40 prompts x 2 paired seeds ===")
for a,b in [(R,"A"),(R,"B"),("A","twin"),("A","B"),("twin","B")]:
    pairs=list(zip(samples[a],samples[b],strict=True))
    d=[hits(y)-hits(x) for x,y in pairs]
    tr=[(i,j) for x,y in pairs for i,j in zip(x,y,strict=True)]
    assert len(tr)==80 and all(i["seed"]==j["seed"] for i,j in tr)
    print(b,"vs",a,"gained",sum(win(i)<win(j) for i,j in tr),"lost",sum(win(i)>win(j) for i,j in tr),
          "better/tied/worse",sum(v>0 for v in d),d.count(0),sum(v<0 for v in d))
    print("Flips",dict(Counter((i["outcome"],j["outcome"]) for i,j in tr if win(i)!=win(j))))
    if len(set(d))>1:
        rng=random.Random(79)
        boot=sorted(1.25*sum(rng.choices(d,k=40)) for _ in range(10000))
        print("Delta pp",1.25*sum(d),"prompt bootstrap 95%",boot[250],boot[9749])
'''+src[src.index('print("Peak allocated MiB"'):]
s=s.replace("sha256sum effects.jsonl paired.log","sha256sum steps.jsonl answers.jsonl paired.log")
s=s.replace("STEP 78 COMPLETE | 6 local comparisons | final CE","STEP 79 COMPLETE | 3 x 6 updates | 320 fresh draws")
assert "STEP 79 COMPLETE" in s and "agent_ce79_XXXXXXXX" in s
remote=s.split("<<'P16V'",1)[1].split("\n",1)[1].split("\nP16V\n")[0]
for sh in (s,remote):
    subprocess.run(["bash","-n"],input=sh,text=True,check=True)
compile(remote.split("<<'PY'",1)[1].split("\n",1)[1].split("\nPY\n",1)[0],"ce79","exec")
assert "torch.save(" not in s and s.count("optimizer.step()")==1
with open(sys.argv[1],"x") as f: f.write(s)
print("Bash and Python syntax PASS")
