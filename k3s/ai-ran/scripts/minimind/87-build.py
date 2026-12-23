from pathlib import Path
import hashlib,subprocess,sys
p=(Path(__import__("os").environ["MINIMIND_LEGACY_SOURCE_ROOT"]) / 'agent72_I5jDacXX/72-agentic-pilot32.sh').absolute()
assert p.is_file() and not p.is_symlink() and not p.parent.is_symlink()
raw=p.read_bytes()
h=hashlib.sha256(raw).hexdigest()
assert h=="e6c19eefc38724fc19a5098901e5d58e84bf1fb5d6e738fd605f4f8a1e3ef47e"
assert h+"  "+str(p) in (p.parent/"scripts.sha256").read_text().splitlines()
print("Step 72 verified",h)
src=raw.decode()
s=src[:src.index("after={k:v.detach().cpu()")]
def change(a,b):
    global s
    assert s.count(a)==1,(a,s.count(a))
    s=s.replace(a,b)

change("pilot.log","online.log")
change("agent_pilot72_XXXXXXXX","agent_he87_XXXXXXXX")
change("sha256sum --strict -c - <<SUMS",'''export OLD72="$runs/agent_pilot72_96CPF0Jc/rollouts.jsonl"
export DEV84="$runs/agent_valid84_nA4hyWJx/cohort.jsonl"
sha256sum --strict -c - <<SUMS
f9ae224755122e107c7f0bad0159643b9b64d14a3b6a693469b7bbd290a6cf08  $OLD72
b3ae9d3a6f8044a8b5d5a14668d0cb7a3ad2bb043093e637b40ae01bbbbb52ae  $DEV84''')
change('sha256sum "$actor" "$archive"',r'''sha256sum "$OLD72" "$DEV84" "$PWD/trainer/train_agent.py" "$d/math-dev.jsonl" \
  "$s/train.meta.jsonl" "$mc/train.meta.jsonl" "$actor" "$archive"''')
change("rng=random.Random(72)",'''for key,n in (("OLD72",32),("DEV84",80)):
    old=list(read(Path(os.environ[key])))
    assert len(old)==n
    for z in old: blocked.update(z["gold"])
rng=random.Random(87)''')
change("counts[k]>=16","counts[k]>=64")
change("len(cases)==32","len(cases)==128")
change("{(2,1):16,(2,2):16}","{(2,1):64,(2,2):64}")
change("==64 and excluded","==256 and excluded")
change("Distinct expressions 64 | Step 69 excluded","Distinct expressions 256 | Steps 69,72,84 excluded")
change("32 x 4 | AdamW","HE online 128 x 4 | AdamW")
change("record=dict(line=line,gold=g",'record=dict(line=line,tape=tape,gold=g')
change("720000+4*j+t","870000+4*(j-1)+t")
change('"/32"','"/128"')
change("j==32 and batch","j==128 and batch")
change('["mixed"]+1)//2<=16','["mixed"]+1)//2<=64')
change("opt=adam(m)",r'''
torch.backends.cuda.matmul.allow_tf32=False
def enc(t): return tok(t,add_special_tokens=False).input_ids
nl,=enc("\n")
end=tok.eos_token_id
assert (nl,end)==(234,2)
aux=[]
(run/"out").mkdir()
def snapshot(label):
    path=run/"out"/f"HE_{label}_fp32.pth"
    state={k:v.detach().cpu() for k,v in m.state_dict().items()}
    assert len(state)==91 and all(v.dtype==torch.float32 and torch.isfinite(v).all() for v in state.values())
    torch.save(state,path)
    check=torch.load(path,map_location="cpu",mmap=True,weights_only=True)
    assert state.keys()==check.keys() and all(torch.equal(v,check[k]) for k,v in state.items())
    print("FP32 verified",path.name,"step",len(steps))
    return state

def targets(g,draws,tape):
    distinct={}
    for b,(p,ids,mask,lp) in zip(draws,tape,strict=True):
        u,e,tr=b["turns"],b["eos"],b["trace"]
        if b["unfinished"] or "<tool_call" in u[-1] or "</tool_call" in u[-1]: continue
        if reward(g,u[:-1]+["\n".join(map(str,g.values()))],e,tr)!=3: continue
        obs={"".join(t["args"]["expression"].split()):str(t["result"]["result"]) for t in tr}
        left,right=[obs[k] for k in g]
        text=left+"\n"+right
        assert reward(g,u[:-1]+[text],e,tr)==3
        cut=b["cut"]
        assert 0<cut<len(ids) and ids[-1]==end and not mask[-1] and all(mask[cut:-1])
        assert tok.decode(ids[cut:-1],skip_special_tokens=False)==u[-1]
        prefix=tuple(p+ids[:cut])
        y=enc(text)+[end]
        assert y==enc(left)+[nl]+enc(right)+[end] and y.count(nl)==y.count(end)==1
        prev=distinct.setdefault(prefix,y)
        assert tok.decode(y[:-1])==text and prev==y
        counts["mixed_valid"]+=1
        counts["mixed_corrected"]+=int(b["reward"]!=3)
    assert distinct
    return distinct

def final_ce(groups):
    total=0.
    for items in groups:
        w=1/(len(groups)*len(items))
        for prefix,y in items.items():
            seq=torch.tensor([list(prefix)+y],device="cuda:0",dtype=torch.long)
            with torch.autocast("cuda",dtype=torch.bfloat16):
                v=compute_per_token_logps(m,seq,len(y),attention_mask=torch.ones_like(seq))
            assert v.shape==(1,len(y))
            v=v.float()
            ce=-(v.mean()+.5*v[0,y.index(nl)]+.5*v[0,-1])*w
            assert ce.requires_grad and torch.isfinite(ce)
            total+=ce.detach().item()
            (.01*ce).backward()
    return total

opt=adam(m)''')
change("            draws.append(b)",'''            b["cut"]=spans[-1][0]-len(tape[-1][0])
            draws.append(b)''')
change("            lines.append(line)",'''            aux.append(targets(g,draws,tape))
            lines.append(line)''')
change("            errors=[",'''            assert len(aux)==len(lines)==len(batch)//4
            ce=final_ce(aux)
            errors=[''')
change("dict(lines=lines,grad_norm=", "dict(lines=lines,groups_seen=j,ce=ce,prefixes=sum(map(len,aux)),grad_norm=")
change("            batch,lines=[],[]",'''            if len(steps) in (6,12,24): snapshot(len(steps))
            batch,lines,aux=[],[],[]''')
s+=r'''
records=list(read(run/"rollouts.jsonl"))
assert len(records)==128 and len({z["line"] for z in records})==128
assert [b["seed"] for z in records for b in z["draws"]]==list(range(870000,870512))
assert [(z["policy_step"],z["line"]) for z in records if z["kind"]=="mixed"]==[
    (i,line) for i,t in enumerate(steps) for line in t["lines"]]
assert not aux and counts["mixed_valid"]-counts["mixed_corrected"]==sum(
    b["reward"]==3 for z in records if z["kind"]=="mixed" for b in z["draws"])
after=snapshot("final")
assert any(not torch.equal(v,before[k]) for k,v in after.items())
ck=run/"checkpoints/HE_final.pth"
ck.parent.mkdir()
'''+src[src.index("state=opt.state_dict()"):src.index('out=run/"out/')]+src[src.index("torch.save(dict(model=after"):src.index("fp16=load(out)")]+r'''
print("AdamW reload PASS | updates",updates,"| peak MiB",round(torch.cuda.max_memory_allocated()/2**20,1))
print("Train only",dict(counts),"| CE prefixes",sum(z["prefixes"] for z in steps))
report=dict(counts=counts,steps=steps,updates=updates,lr=3e-7,beta=.1,ce=.01,extra_lf=.005,extra_eos=.005)
(run/"report.json").write_text(json.dumps(report,indent=2,allow_nan=False)+"\n")
PY
cd "$run"
sha256sum --strict -c input.sha256
sha256sum out/*.pth checkpoints/*.pth source.commit input.sha256 train.log report.json rollouts.jsonl | tee SHA256SUMS
sha256sum --strict -c SHA256SUMS
echo "STEP 87 HE ONLINE PASS | 128 groups | 512 draws | training only" | tee DONE
echo "P16v run: $run"
P16V
'''
remote=s.split("<<'P16V'",1)[1].split("\n",1)[1].split("\nP16V\n")[0]
for sh in (s,remote):
    subprocess.run(["bash","-n"],input=sh,text=True,check=True)
compile(remote.split("<<'PY'",1)[1].split("\n",1)[1].split("\nPY\n",1)[0],"online87","exec")
assert s.count("opt.step()")==1 and ".half()" not in s
with open(sys.argv[1],"x") as f: f.write(s)
print("Bash and Python syntax PASS")
