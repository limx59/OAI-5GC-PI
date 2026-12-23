from pathlib import Path
import hashlib,sys,subprocess
p=(Path(__import__("os").environ["MINIMIND_LEGACY_SOURCE_ROOT"]) / 'agent76a_9Uxhdnav/76a-agentic-eos-paired.sh').absolute()
assert p.is_file() and not p.is_symlink() and not p.parent.is_symlink()
raw=p.read_bytes()
h=hashlib.sha256(raw).hexdigest()
assert h+"  "+str(p) in (p.parent/"scripts.sha256").read_text().splitlines()
print("Step 76a verified",h)
src=raw.decode()
s=src[:src.index("counts=Counter()",src.index("def put(f,x):"))]
def change(a,b):
    global s
    assert s.count(a)==1,a
    s=s.replace(a,b)

change("agent_eos76a_XXXXXXXX","agent_aux78_XXXXXXXX")
change("32 x 4 fresh | A / twin / B","fixed tape | A / twin / B + final CE 0.01")
change("<<SUMS\n",'''<<SUMS
ef3f5e24da9dc8cf48d78a1c183e3175f42f34e405f387ffc3538f1186ac9576  $runs/agent_eos76a_33Efj26D/tape.jsonl
af463650ad88cd3dd6b44ee4ff2da1c1870f4a2962456d5cb94c545b8d552109  $runs/agent_eos76a_33Efj26D/effects.jsonl
''')
change("        backward(rec,v,len(batch),enable and eligible)",r'''        ratios.extend(backward(rec,v,len(batch),False)[0])
    if enable:
        for prefix,target,w in aux:
            seq=torch.tensor([prefix+target],device="cuda:0",dtype=torch.long)
            with torch.autocast("cuda",dtype=torch.bfloat16):
                scores=compute_per_token_logps(m,seq,len(target),attention_mask=torch.ones_like(seq))
            assert scores.numel()==len(target)
            ce=-scores.float().mean()*w
            assert ce.requires_grad and torch.isfinite(ce)
            ce_log.append(float(ce.detach()))
            (0.01*ce).backward()''')

s+=r'''
source=run.parent/"agent_eos76a_33Efj26D"
tapes=list(read(source/"tape.jsonl"))
history=list(read(source/"effects.jsonl"))
assert len(tapes)==32 and len(history)==6
assert [(z["line"],z["gold"]) for z in tapes]==[(z["line"],z["gold"]) for z in train]
mixed=[z for z in tapes if z["kind"]=="mixed"]
assert len(mixed)==12
prepared=[]
usable=corrected=0
for j,old in enumerate(history):
    batch,aux=[],[]
    pair=mixed[2*j:2*j+2]
    assert old["step"]==j+1 and old["lines"]==[z["line"] for z in pair]
    for z in pair:
        g=z["gold"]
        assert z["policy_step"]==j and len(g)==2 and excluded.isdisjoint(g) and not set(expr).intersection(g)
        assert z["adv"]==advantage([win(b) for b in z["draws"]])
        distinct={}
        for b,rec,v,ok in zip(z["draws"],z["tape"],z["adv"],z["eligible"],strict=True):
            p,ids,mask,lp=rec
            assert ok and not b["decode_changed"] and ids[-1]==eosid and mask[-1]==0
            assert len(ids)==len(mask)==len(lp) and sum(mask)==b["active"]>0
            batch.append((rec,v,ok))
            turns,tr=b["turns"],b["trace"]
            assert reward(g,turns,b["eos"],tr)==b["reward"]
            if reward(g,turns[:-1]+["\n".join(map(str,g.values()))],b["eos"],tr)!=3: continue
            results={"".join(t["args"]["expression"].split()):str(t["result"]["result"]) for t in tr}
            text="\n".join(results[e] for e in g)
            assert reward(g,turns[:-1]+[text],b["eos"],tr)==3
            cut=len(ids)-1
            while cut and mask[cut-1]: cut-=1
            assert cut>0 and tok.decode(ids[cut:-1],skip_special_tokens=False)==turns[-1]
            prefix=tuple(p+ids[:cut])
            target=enc(text)+[eosid]
            assert target.count(eosid)==1 and tok.decode(target[:-1])==text
            assert distinct.setdefault(prefix,target)==target
            usable+=1
            corrected+=int(not win(b))
        assert distinct
        aux.extend((list(q),a,0.5/len(distinct)) for q,a in distinct.items())
    assert len(batch)==8 and math.isclose(sum(w for q,a,w in aux),1)
    prepared.append((batch,aux))
assert (usable,corrected)==(35,17)
print("48 RL draws | 35 valid chains | 17 corrected | unique prefixes",sum(len(a) for _,a in prepared))
print("Final only | observed values + LF + EOS | equal weight per prompt")

effects=[]
with (run/"effects.jsonl").open("x") as out:
    for j,(batch,aux) in enumerate(prepared):
        seed=78000+j
        ratios,ce_log=[],[]
        nt,t=fork(False)
        twin={k:v.detach().clone() for k,v in branch.state_dict().items()}
        nb,b=fork(True)
        na,a=step(control,opt,False)
        assert len(ce_log)==len(aux)
        n=sum(sum(rec[2]) for rec,_,_ in batch)
        assert len(ratios)==3*n and all(map(math.isfinite,ratios))
        outside=sum(not math.log(.8)<=v<=math.log(1.2) for v in ratios[-n:])
        aa=dist(control.state_dict(),twin)
        ab=dist(control.state_dict(),branch.state_dict())
        del twin
        drift=statistics.mean(abs(a[i]["early_p"]-history[j]["A"][i]["early_p"])
                              for i,x in enumerate(inputs) if x[0]=="multi2")
        print("Update",j+1,"CE",round(sum(ce_log),6),"norm A/twin/B",na,nt,nb)
        print("L2 twin-A / B-A",aa,ab,"A outside",outside,"/",n,"early_p drift vs 76a A",drift)
        put(out,dict(step=j+1,lines=history[j]["lines"],aux=aux,coefficient=0.01,ce=sum(ce_log),
                     norm=[na,nt,nb],l2=[aa,ab],outside=outside,drift=drift,A=a,twin=t,B=b))
'''+src[src.index("        effect={}"):src.index("        batch,lines=[],[]",src.index("        effect={}"))]+r'''
assert len(effects)==len(list(read(run/"effects.jsonl")))==6
assert all(torch.equal(v.detach().cpu(),before[k]) for k,v in refnet.state_dict().items())
'''+src[src.index('print("=== Paired steps"'):]
change("sha256sum tape.jsonl effects.jsonl","sha256sum effects.jsonl")
change("STEP 76a COMPLETE | 128 fresh draws","STEP 78 COMPLETE | 6 local comparisons | final CE")
remote=s.split("<<'P16V'",1)[1].split("\n",1)[1].split("\nP16V\n")[0]
for sh in (s,remote):
    subprocess.run(["bash","-n"],input=sh,text=True,check=True)
compile(remote.split("<<'PY'",1)[1].split("\n",1)[1].split("\nPY\n",1)[0],"aux78","exec")
assert "torch.save(" not in s and s.count("optimizer.step()")==1
with open(sys.argv[1],"x") as f: f.write(s)
print("Bash and Python syntax PASS")
