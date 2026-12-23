import hashlib,sys,subprocess
from pathlib import Path
p=(Path(__import__("os").environ["MINIMIND_LEGACY_SOURCE_ROOT"]) / 'agent76_6VH7zVDe/76-agentic-eos-ab.sh').absolute()
assert p.is_file() and not p.is_symlink() and not p.parent.is_symlink()
raw=p.read_bytes()
h=hashlib.sha256(raw).hexdigest()
assert h+"  "+str(p) in (p.parent/"scripts.sha256").read_text().splitlines()
print("Step 76 verified",h)
src=raw.decode()
assert src.count("\neffects=[]")==1
s=src.split("\neffects=[]",1)[0]
s=s.replace("agent_eos76_XXXXXXXX","agent_eos76a_XXXXXXXX").replace("ab.log","paired.log")
s=s.replace("6 matched one-step EOS comparisons","32 x 4 fresh | A / twin / B")
s+=r'''
branch.load_state_dict(ck["model"],strict=True)
m=branch
verify([probe(q,a,n) for k,i,q,a,n in inputs],C)
m=control
oldsteps=json.loads((pilot/"report.json").read_text())["steps"]
assert len(oldsteps)==6 and len({z["line"] for z in train})==32

def fork(add):
    branch.load_state_dict(control.state_dict(),strict=True)
    alt=adam(branch)
    alt.load_state_dict(copy.deepcopy(opt.state_dict()))
    return step(branch,alt,add)

def step(net,optimizer,add):
    random.seed(seed)
    torch.manual_seed(seed)
    ans=update(net,optimizer,add)
    assert {v["step"].item() for v in optimizer.state_dict()["state"].values()}=={j+1}
    return ans

def put(f,x):
    print(json.dumps(x,ensure_ascii=False,allow_nan=False),file=f,flush=True)

counts=Counter()
batch=[]
lines=[]
effects=[]
with (run/"tape.jsonl").open("x") as log,(run/"effects.jsonl").open("x") as out:
    for i,z in enumerate(train,1):
        line=z["line"]
        x=ds[line-1]
        trace=[]
        g=gold(x["messages"][-1]["content"],x["gt"],x["tools"])
        assert list(g.items())==list(z["gold"].items())
        tape,draws,flags=[],[],[]
        for k,old in enumerate(z["draws"]):
            seed=720000+4*i+k
            assert seed==old["seed"]
            spans=[]
            y=draw(x,seed)
            y.update(metrics(g,y))
            draws.append(y)
            if y!=old:
                counts["different"]+=1
                if counts["different"]<=3 or seed==720100:
                    print("Archive diff",line,seed,[k for k in y if y[k]!=old.get(k)],
                          "reward",old["reward"],y["reward"])
            elif seed==720100:
                print("Line",line,"seed 720100 matches archive in this run")
            p,ids,mask,lp=tape[-1]
            start,last=spans[-1]
            text=y["turns"][-1]
            ok=y["eos"][-1] and not y["unfinished"] and "<tool_call" not in text and "</tool_call" not in text
            if ok:
                assert start+len(last)==len(p)+len(ids) and last[-1]==ids[-1]==eosid
                assert mask[-1]==0 and math.isfinite(lp[-1])
            flags.append(ok)
        assert len(draws)==len(tape)==4
        wins=list(map(win,draws))
        adv=advantage(wins)
        bad=any(not b["active"] or b["decode_changed"] for b in draws)
        kind="skip" if bad else "mixed" if 0<sum(wins)<4 else "flat"
        counts[kind]+=1
        counts["strict"]+=sum(wins)
        j=len(effects)
        put(log,dict(line=line,gold=g,policy_step=j,kind=kind,draws=draws,adv=adv,tape=tape,eligible=flags))
        if kind=="mixed":
            lines.append(line)
            batch.extend(zip(tape,adv,flags,strict=True))
        if i%4==0: print("Groups",i,"/32",dict(counts))
        if len(batch)<8 and i<32 or not batch: continue
        assert len(batch) in (4,8)
        eos_delta=[]
        nt,t=fork(False)
        twin={k:v.detach().clone() for k,v in branch.state_dict().items()}
        nb,b=fork(True)
        na,a=step(control,opt,False)
        assert len(eos_delta)==sum(add for _,_,add in batch)>0
        aa=dist(control.state_dict(),twin)
        ab=dist(control.state_dict(),branch.state_dict())
        del twin
        orig=oldsteps[j] if j<len(oldsteps) else {}
        print("Update",j+1,lines,"norm A/twin/B",na,nt,nb,
              "Step72 norm for same lines",orig.get("grad_norm") if orig.get("lines")==lines else None)
        print("L2 twin-A / B-A",aa,ab,"EOS",len(eos_delta),
              "outside",sum(not math.log(.8)<=v<=math.log(1.2) for v in eos_delta))
        put(out,dict(step=j+1,lines=lines,norm=[na,nt,nb],l2=[aa,ab],eos_delta=eos_delta,A=a,twin=t,B=b))
        effect={}
        for k in ("probe2","multi2","multi1"):
            ix=[n for n,q in enumerate(inputs) if q[0]==k]
            for key in a[ix[0]]:
                d=[b[n][key]-a[n][key] for n in ix]
                noise=[abs(t[n][key]-a[n][key]) for n in ix]
                effect[k,key]=(statistics.mean(d),statistics.mean(map(abs,d)),statistics.mean(noise))
        effects.append(effect)
        print("multi2 early_p | mean B-A, abs B-A, abs twin-A",effect["multi2","early_p"])
        batch,lines=[],[]

assert not batch and len(effects)==(counts["mixed"]+1)//2>0
assert all(torch.equal(v.detach().cpu(),before[k]) for k,v in refnet.state_dict().items())
assert len(list(read(run/"tape.jsonl")))==32
assert len(list(read(run/"effects.jsonl")))==len(effects)
print("Fresh groups",dict(counts),"archive draw matches",128-counts["different"],"/128")
print("New A vs Step 72 checkpoint L2",dist(control.state_dict(),{k:v.cuda() for k,v in ck["model"].items()}))
print("=== Paired steps",len(effects),"| mean B-A | mean abs B-A | mean abs twin-A | up/down ===")
for k,key in effects[0]:
    d,e,n=zip(*(v[k,key] for v in effects))
    print(k,key,*(round(statistics.mean(col),9) for col in (d,e,n)),sum(x>0 for x in d),sum(x<0 for x in d))
print("Peak allocated MiB",round(torch.cuda.max_memory_allocated()/2**20,1))
PY
cd "$run"
sha256sum tape.jsonl effects.jsonl paired.log | tee SHA256SUMS
sha256sum --strict -c SHA256SUMS
echo "STEP 76a COMPLETE | 128 fresh draws | no weights saved" | tee DONE
echo "P16v run: $run"
P16V
'''
remote=s.split("<<'P16V'",1)[1].split("\n",1)[1].split("\nP16V\n")[0]
for sh in (s,remote):
    subprocess.run(["bash","-n"],input=sh,text=True,check=True)
compile(remote.split("<<'PY'",1)[1].split("\n",1)[1].split("\nPY\n",1)[0],"paired76a","exec")
assert "torch.save(" not in s and s.count("optimizer.step()")==1
assert "agent_eos76a_XXXXXXXX" in s and "paired.log" in s
with open(sys.argv[1],"x") as f: f.write(s)
print("Bash and Python syntax PASS")
