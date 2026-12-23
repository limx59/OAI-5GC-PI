import hashlib,subprocess,sys
from pathlib import Path
def read(name):
    p=Path("local",name).absolute()
    assert p.is_file() and not p.is_symlink() and not p.parent.is_symlink()
    b=p.read_bytes()
    h=hashlib.sha256(b).hexdigest()
    assert h+"  "+str(p) in (p.parent/"scripts.sha256").read_text().splitlines()
    print("Verified",p.name,h)
    return b.decode()

t=read("agent72_I5jDacXX/72-agentic-pilot32.sh").split("opt=adam(m)\n",1)[0]
s=read("agent75_6wX1CJZ1/75-agentic-final-boundary.sh").split("def replay(x,g,b):",1)[0]
s+=t[t.index("def advantage(v):"):]
def change(a,b):
    global s
    assert s.count(a)==1,a
    s=s.replace(a,b)

change("agent_final75_XXXXXXXX","agent_eos76_XXXXXXXX")
assert s.count("boundary.log")==2
s=s.replace("boundary.log","ab.log")
change("10 flip pairs | fixed final prefixes | no updates","6 matched one-step EOS comparisons")
change("<<SUMS\n",'''<<SUMS
de3349c7efa170f858bd952f78c4b5afdb3ff8a2232a619c2c3047c413c953a7  $runs/agent_final75_XOfzUcbO/boundary.jsonl
''')
change("def backward(rec,a,size):","def backward(rec,a,size,add):")
change("    old=torch.tensor(lp",'''    if add:
        assert ids[-1]==eosid and mask[-1]==0 and lp[-1]<=0
        keep[-1]=True
    old=torch.tensor(lp''')
change("    loss=(0.1*kl-torch.minimum(ratio*a,ratio.clamp(.8,1.2)*a)).mean()/size",'''    terms=0.1*kl-torch.minimum(ratio*a,ratio.clamp(.8,1.2)*a)
    if add:
        assert len(terms)==sum(mask)+1 and sum(mask)>0
        eos_delta.append(float(delta[-1].detach()))
        loss=(terms[:-1].mean()+terms[-1]/sum(mask))/size
    else:
        loss=terms.mean()/size''')

s+=r'''
torch.backends.cuda.matmul.allow_tf32=False
control=m
opt=adam(control)
branch=MiniMindForCausalLM(MiniMindConfig(hidden_size=768,num_hidden_layers=8,use_moe=False))
branch.eval().requires_grad_(False).cuda()
check=list(read(run.parent/"agent_final75_XOfzUcbO/boundary.jsonl"))
assert [(d0["split"],d0["line"]) for d0 in check]==[(k,i) for k,i,*_ in inputs]
groups=[z for z in train if z["kind"]=="mixed"]
assert len(groups)==12 and ck["step"]==6
assert [z["policy_step"] for z in groups]==[j//2 for j in range(12)]

def update(net,optimizer,enable):
    global m
    m=net.eval().requires_grad_(True)
    optimizer.zero_grad(set_to_none=True)
    for rec,v,eligible in batch:
        backward(rec,v,len(batch),enable and eligible)
    norm=torch.nn.utils.clip_grad_norm_(m.parameters(),1.,error_if_nonfinite=True).item()
    assert math.isfinite(norm) and norm>0
    optimizer.step()
    optimizer.zero_grad(set_to_none=True)
    m.requires_grad_(False)
    out=[probe(q,a,n) for k,i,q,a,n in inputs]
    m=control
    return norm,out

def verify(scores,name):
    delta=max(abs(b[key]-d0[name][key]) for d0,b in zip(check,scores,strict=True) for key in b)
    print("Step 75",name,"max absolute difference",delta)
    assert delta<1e-5

verify([probe(q,a,n) for k,i,q,a,n in inputs],R)
effects=[]
with (run/"effects.jsonl").open("x") as log:
    for j in range(6):
        batch=[]
        eos_delta=[]
        info=[]
        for z in groups[2*j:2*j+2]:
            x=ds[z["line"]-1]
            trace=[]
            g=gold(x["messages"][-1]["content"],x["gt"],x["tools"])
            assert list(g.items())==list(z["gold"].items())
            adv=advantage([win(b) for b in z["draws"]])
            assert adv==z["adv"] and min(adv)<0<max(adv)
            for b,v in zip(z["draws"],adv,strict=True):
                tape,spans=[],[]
                y=draw(x,b["seed"])
                y.update(metrics(g,y))
                assert b==y,("Step 72 replay mismatch",j+1,z["line"],b["seed"])
                rec,=tape
                p,ids,mask,lp=rec
                start,last=spans[-1]
                final=b["turns"][-1]
                eligible=bool(b["eos"][-1] and not b["unfinished"] and
                              "<tool_call" not in final and "</tool_call" not in final)
                if eligible:
                    assert start+len(last)==len(p)+len(ids) and last[-1]==eosid
                    assert ids[-1]==eosid and mask[-1]==0 and math.isfinite(lp[-1])
                info.append(dict(seed=b["seed"],adv=v,added=eligible,old=lp[-1] if eligible else None))
                batch.append((rec,v,eligible))
        assert len(batch)==8
        branch.load_state_dict(control.state_dict(),strict=True)
        alt=adam(branch)
        alt.load_state_dict(copy.deepcopy(opt.state_dict()))
        na,a1=update(control,opt,False)
        nb,b1=update(branch,alt,True)
        del alt
        assert len(eos_delta)==sum(t["added"] for t in info)>0
        outside=sum(not math.log(.8)<=v<=math.log(1.2) for v in eos_delta)
        print("Step",j+1,"norm A/B",round(na,6),round(nb,6),"EOS added",len(eos_delta),
              "max abs log ratio",round(max(map(abs,eos_delta),default=0),6),"outside",outside)
        print(json.dumps(dict(step=j+1,training=info,eos_delta=eos_delta,norm=[na,nb],A=a1,B=b1),
                         allow_nan=False),file=log,flush=True)
        effect={}
        for k in ("probe2","multi2","multi1"):
            ix=[i for i,t in enumerate(inputs) if t[0]==k]
            effect[k]={key:statistics.mean(b1[i][key]-a1[i][key] for i in ix) for key in a1[ix[0]]}
        effects.append(effect)
        print("multi2 B-A",{k:round(v,7) for k,v in effect["multi2"].items()})

assert all(torch.equal(v.detach().cpu(),before[k]) for k,v in refnet.state_dict().items())
assert len(list(read(run/"effects.jsonl")))==6
delta=dist(control.state_dict(),{k:v.cuda() for k,v in ck["model"].items()})
print("Control vs Step 72 checkpoint L2",delta)
assert math.isfinite(delta)
verify(a1,C)
print("=== Local B-A effects | mean across six steps | positive negative ===")
for k in ("probe2","multi2","multi1"):
    for key in effects[0][k]:
        vals=[t[k][key] for t in effects]
        print(k,key,round(statistics.mean(vals),8),sum(v>0 for v in vals),sum(v<0 for v in vals))
print("Peak allocated MiB",round(torch.cuda.max_memory_allocated()/2**20,1))
PY
cd "$run"
sha256sum effects.jsonl ab.log | tee SHA256SUMS
sha256sum --strict -c SHA256SUMS
echo "STEP 76 PASS | 48 replays | 6 paired updates | no weights saved" | tee DONE
echo "P16v run: $run"
P16V
'''
remote=s.split("<<'P16V'",1)[1].split("\n",1)[1].split("\nP16V\n")[0]
for sh in (s,remote):
    subprocess.run(["bash","-n"],input=sh,text=True,check=True)
compile(remote.split("<<'PY'",1)[1].split("\n",1)[1].split("\nPY\n",1)[0],"ab76","exec")
assert "torch.save(" not in s and s.count("optimizer.step()")==1
with open(sys.argv[1],"x") as f:
    f.write(s)
print("Bash and Python syntax PASS")
