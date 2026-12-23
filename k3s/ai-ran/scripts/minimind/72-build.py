from pathlib import Path
import hashlib,subprocess,sys

def checked(name,pin):
    p=Path("local",name).absolute()
    assert p.is_file() and not p.is_symlink() and not p.parent.is_symlink()
    raw=p.read_bytes()
    h=hashlib.sha256(raw).hexdigest()
    assert h.startswith(pin) and h+"  "+str(p) in (p.parent/"scripts.sha256").read_text().splitlines(),name
    print("Verified",p.name,h)
    return raw.decode()

a=checked("agent71_xJ17s6KH/71-agentic-update1.sh","ebe934ea117ddc33567ac8844359b4079103139ee15b0104f09fd02a7a123ce9")
e=checked("agent68_BQanhK3f/68-eval-replay1280.sh","9e19e54d909f130c")

def part(t,x,y):
    i=t.index(x)
    return t[i:t.index(y,i)]

def change(x,y,n=1):
    global s
    assert s.count(x)==n,(x,s.count(x))
    s=s.replace(x,y)

s=a[:a.index("rows=list(read(")]
change("update.log","pilot.log")
change("agent_update71_","agent_pilot72_")
change("<<SUMS\n","<<SUMS\n2a0bf030de77f306617aa1bc19c8b71faa2a55264f22a1bd44a74b901ec010cc  $s/dev.meta.jsonl\n")
change('sha256sum "$actor" "$archive"','sha256sum "$actor" "$archive" "$ref" "$s/dev.meta.jsonl" "$d/math-train.jsonl"')
change("rng=random.Random(69)",'''import os
for z in read(Path(os.environ["ARCHIVE70"])): blocked.update(z["gold"])
rng=random.Random(72)''')
change("if counts[k]>=10","if k not in ((2,1),(2,2)) or counts[k]>=16")
change("len(cases)==60","len(cases)==32")
change("{(n,p):10 for n in (1,2,3) for p in (1,2)}","{(2,1):16,(2,2):16}")
change("==120 and excluded","==64 and excluded")
change("Distinct expressions 120","Distinct expressions 64 | Step 69 excluded")
change("2 groups x 4 | AdamW 3e-7 | 1 update","32 x 4 | AdamW 3e-7 | beta 0.1")
change("and sum(mask)>0 ","")
change('    e=a.get("expression")\n    try:', '    if not isinstance(a,dict): a={}\n    e=a.get("expression")\n    try:')
s+=part(a,"def advantage(","for j,((")+part(a,"def backward(","    loss=-torch.minimum")
change("def backward(rec,a):","def backward(rec,a,size):")
s+=r'''
    with torch.no_grad(),torch.autocast("cuda",dtype=torch.bfloat16):
        ref_lp=compute_per_token_logps(refnet,seq,len(ids),attention_mask=torch.ones_like(seq))
    diff=ref_lp[0].float()[keep]-cur[0].float()[keep]
    kl=torch.expm1(diff)-diff
    loss=(0.1*kl-torch.minimum(ratio*a,ratio.clamp(.8,1.2)*a)).mean()/size
    assert loss.requires_grad and torch.isfinite(ratio).all() and torch.isfinite(loss)
    loss.backward()
    return delta.detach().tolist(),kl.detach().mean().item()

'''+part(a,"def adam(net):","pre=gaps()")+r'''
refnet=MiniMindForCausalLM(MiniMindConfig(hidden_size=768,num_hidden_layers=8,use_moe=False))
refnet.load_state_dict(before,strict=True)
refnet.eval().requires_grad_(False).cuda()
opt=adam(m)
steps=[]
batch=[]
lines=[]
counts=Counter()
start=time.monotonic()
with (run/"rollouts.jsonl").open("x") as log:
    for j,(line,x,g) in enumerate(cases,1):
        tape=[]
        draws=[]
        for t in range(4):
            spans=[]
            b=draw(x,720000+4*j+t)
            b.update(metrics(g,b))
            draws.append(b)
        binary=[int(b["reward"]==3) for b in draws]
        adv=advantage(binary)
        assert len(tape)==4 and all(v<=0 or y for v,y in zip(adv,binary))
        bad=any(not b["active"] or b["decode_changed"] for b in draws)
        kind="skip" if bad else "mixed" if 0<sum(binary)<4 else "flat"
        counts[kind]+=1
        counts["strict"]+=sum(binary)
        record=dict(line=line,gold=g,draws=draws,adv=adv,kind=kind,policy_step=len(steps))
        print(json.dumps(record,ensure_ascii=False,allow_nan=False),file=log,flush=True)
        if kind=="mixed":
            lines.append(line)
            batch.extend(zip(tape,adv,strict=True))
        if len(batch)==8 or (j==32 and batch):
            m.eval().requires_grad_(True)
            opt.zero_grad(set_to_none=True)
            pairs=[backward(rec,v,len(batch)) for rec,v in batch]
            errors=[v for ds1,k in pairs for v in ds1]
            kl=statistics.mean(k for ds1,k in pairs)
            outside=sum(not math.log(.8)<=v<=math.log(1.2) for v in errors)
            norm=torch.nn.utils.clip_grad_norm_(m.parameters(),1.,error_if_nonfinite=True).item()
            assert all(map(math.isfinite,[norm,kl,*errors])) and norm>0
            opt.step()
            opt.zero_grad(set_to_none=True)
            m.eval().requires_grad_(False)
            steps.append(dict(lines=lines,grad_norm=norm,sampled_kl=kl,active=len(errors),outside=outside))
            print("Update",len(steps),steps[-1])
            batch,lines=[],[]
        if j%4==0: print("Groups",j,"/32",dict(counts),"seconds",round(time.monotonic()-start,1))
updates=len(steps)
assert updates>0,"No usable mixed groups. Weights not saved."
assert not batch and updates==(counts["mixed"]+1)//2<=16
assert all(torch.equal(before[k],v.detach().cpu()) for k,v in refnet.state_dict().items())
print("Reference unchanged | updates",updates,"| unique parameters",len(list(m.parameters())))
'''+part(a,"after={k:v.detach().cpu()","report=dict(groups=")
change("agent_update1_","agent_pilot32_",2)
change("=={1}","=={updates}")
change("step=1)","step=updates)")
change('["step"]==1','["step"]==updates')
change('"step 1"','"step",updates')
s+=r'''
report=dict(counts=counts,steps=steps,updates=updates,lr=3e-7,beta=.1,changed=changed,exported=exported)
(run/"report.json").write_text(json.dumps(report,indent=2,allow_nan=False)+"\n")
PY
cd "$run"
sha256sum --strict -c input.sha256
sha256sum out/*.pth checkpoints/*.pth source.commit input.sha256 train.log report.json rollouts.jsonl > train.sha256
sha256sum --strict -c train.sha256
echo "PILOT TRAINING PASS" | tee TRAIN_DONE
cd "$HOME/minimind"
"$HOME/.venv-minimind-train/bin/python" -Bu - "$run" "$ref" "$s/dev.meta.jsonl" <<'EVAL' 2>&1 | tee "$run/eval.log"
'''+part(e,"import sys,json,re,math","d=Path(sys.argv[1])")+part(e,"def score(","from dataset.lm_dataset")+r'''
from reward63 import gold,reward,num,M
run,ref,meta_file=map(Path,sys.argv[1:])
tok=AutoTokenizer.from_pretrained("./model",local_files_only=True)
F,N,R="Full3072","Replay1280","Agent32"
names=(F,N,R)
prev=[(c,{F:a[F],N:a[N]}) for c,a in map(json.loads,ref.open())]
cases=[c for c,a in prev]
meta=list(map(json.loads,meta_file.open()))
assert len(cases)==504 and len(meta)==320
assert all(cases[j][1]==m["id"] for j,m in enumerate(meta,64))
G={}
for j in [*range(48,64),*range(384,504)]:
    x=cases[j][3]
    G[j]=gold(x["messages"][-1]["content"],x["gt"],x["tools"])
paths={R:run/"out/agent_pilot32_768.pth"}
print("Step 68 regression | FP16 greedy | 3 x 256")
'''+part(e,"models={}","print(\"STEP 68 COMPLETE")
change("Step 66 inputs","Step 68 inputs")
change("vs Multi","vs Replay")
change("Full3072 | MultiCall640 | Replay1280","Full3072 | Replay1280 | Agent32")
change("Full Multi Replay","Full Replay Agent32")
change('run/"SHA256SUMS"','run/"eval.sha256"')
s+=r'''
EVAL
cd "$run"
cat train.sha256 eval.sha256 > SHA256SUMS
sha256sum eval.log >> SHA256SUMS
sha256sum --strict -c SHA256SUMS
sha256sum --strict -c input.sha256
sha256sum out/*.pth checkpoints/*.pth answers.jsonl
echo "STEP 72 COMPLETE | 32 groups | 128 samples | 504 evaluated" | tee DONE
echo "P16v run: $run"
P16V
'''
remote=part(s,"<<'P16V'","\nP16V\n").split("\n",1)[1]
for sh in (s,remote):
    subprocess.run(["bash","-n"],input=sh,text=True,check=True)
for tag in ("PY","EVAL"):
    compile(part(remote,"<<'"+tag+"'","\n"+tag+"\n").split("\n",1)[1],tag,"exec")
with open(sys.argv[1],"x") as f: f.write(s)
print("Bash and Python syntax PASS")
