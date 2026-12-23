from pathlib import Path
import hashlib,subprocess,sys
p=(Path(__import__("os").environ["MINIMIND_LEGACY_SOURCE_ROOT"]) / 'agent70_Gpr8WHRY/70-agentic-backward.sh')
assert p.is_file() and not p.is_symlink() and not p.parent.is_symlink()
raw=p.read_bytes()
assert hashlib.sha256(raw).hexdigest()=="f0140dcc924cb74d2f0d5f27b21ffb1d550600fe39f8ef74eff607fc116be00d"
src=raw.decode()
s=src.split("\nreports=[]\n",1)[0]
def change(a,b):
    global s
    assert s.count(a)==1,a
    s=s.replace(a,b)

change("backward.log","update.log")
change('run="$runs/agent_backward70_$1"','export REPORT70="$runs/agent_backward70_f0140dcc924cb74d/report_1797716965693669444.json"')
change("<<SUMS\n","""<<SUMS
b9b7e817c053a2a634348e3c249831d6d4a00d1608b841382e56ec61289ec098  $REPORT70
""")
change('export ARCHIVE70=',r'''run=$(mktemp -d "$runs/agent_update71_XXXXXXXX")
echo "P16v run: $run"
trap 'echo "$?" > "$run/exit.code"' EXIT
git rev-parse HEAD > "$run/source.commit"
sha256sum "$actor" "$archive" "$REPORT70" "$rw/reward63.py" > "$run/input.sha256"
export ARCHIVE70=''')
change("<<'PY'\n","<<'PY' 2>&1 | tee \"$run/train.log\"\n")
change("dual target backward | no optimizer","2 groups x 4 | AdamW 3e-7 | 1 update")
change(".mean()/4",".mean()/8")

s+=r'''
selected=json.loads(Path(os.environ["REPORT70"]).read_text())["groups"]
assert len(selected)==len({z["line"] for z in selected})==2
batch=[]
for report in selected:
    line,x,g,z=next(t for t in pool if t[0]==report["line"])
    tape=[]
    for b in z["draws"]:
        spans=[]
        y=draw(x,b["seed"])
        y.update(metrics(g,y))
        assert y==b,(line,b["seed"],"rollout mismatch")
    scores=[b["reward"] for b in z["draws"]]
    adv=advantage([int(r==3) for r in scores])
    assert [b["seed"] for b in z["draws"]]==report["seeds"]
    assert scores==report["scores"] and adv==report["adv"] and min(adv)<0<max(adv)
    assert len(tape)==4 and sum(sum(t[2]) for t in tape)==report["active"]
    batch.extend(zip(tape,adv,strict=True))
    print("Replayed",line,"scores",scores,"active",report["active"])
assert len(batch)==8

@torch.no_grad()
def gaps():
    vals=[]
    for (p,ids,mask,_),a in batch:
        seq=torch.tensor([p+ids],device="cuda:0",dtype=torch.long)
        keep=torch.tensor(mask,device="cuda:0",dtype=torch.bool)
        lp=compute_per_token_logps(m,seq,len(ids),attention_mask=torch.ones_like(seq))
        vals.append((lp[0].float()[keep].mean().item(),a))
    out=[]
    for j in (0,4):
        group=vals[j:j+4]
        out.append(statistics.mean(v for v,a in group if a>0)-statistics.mean(v for v,a in group if a<0))
    assert all(map(math.isfinite,out))
    return out

def adam(net):
    return torch.optim.AdamW(net.parameters(),lr=3e-7,weight_decay=0.,foreach=False)

assert all(p.dtype==torch.float32 for p in m.parameters())
before={k:v.detach().cpu().clone() for k,v in m.state_dict().items()}
pre=gaps()
m.eval().requires_grad_(True)
opt=adam(m)
opt.zero_grad(set_to_none=True)
errors=[]
for rec,a in batch:
    errors.extend(backward(rec,a))
assert all(map(math.isfinite,errors))
outside=sum(not math.log(.8)<=v<=math.log(1.2) for v in errors)
norm=torch.nn.utils.clip_grad_norm_(m.parameters(),1.0,error_if_nonfinite=True).item()
print("Active",len(errors),"outside clip",outside,"grad norm",norm)
assert outside==0 and math.isfinite(norm) and norm>0
opt.step()
opt.zero_grad(set_to_none=True)
post=gaps()
shift=[b-a for a,b in zip(pre,post)]
print("FP32 logp gaps before",pre,"after",post,"mean shift",statistics.mean(shift))

after={k:v.detach().cpu() for k,v in m.state_dict().items()}
half={k:v.half() for k,v in after.items()}
assert len(after)==91 and before.keys()==after.keys()
assert all(torch.isfinite(v).all() for v in [*after.values(),*half.values()])
changed=sum(not torch.equal(before[k],v) for k,v in after.items())
exported=sum(not torch.equal(before[k].half(),v) for k,v in half.items())
print("Changed tensors FP32",changed,"FP16",exported,"of",len(after))
assert changed>0
state=opt.state_dict()
states=state["state"]
assert states and {t["step"].item() for t in states.values()}=={1}
assert all(t[k].dtype==torch.float32 and torch.isfinite(t[k]).all()
           for t in states.values() for k in ("exp_avg","exp_avg_sq"))

out=run/"out/agent_update1_768.pth"
ck=run/"checkpoints/agent_update1_768.pth"
out.parent.mkdir()
ck.parent.mkdir()
torch.save(half,out)
torch.save(dict(model=after,optimizer=state,step=1),ck)
def load(path): return torch.load(path,map_location="cpu",weights_only=True,mmap=True)
saved=load(ck)
net=MiniMindForCausalLM(MiniMindConfig(hidden_size=768,num_hidden_layers=8,use_moe=False))
net.load_state_dict(saved["model"],strict=True)
assert saved["step"]==1 and all(torch.equal(v,after[k]) for k,v in net.state_dict().items())
restored=adam(net)
restored.load_state_dict(saved["optimizer"])
check=restored.state_dict()
assert check["state"].keys()==states.keys() and check["param_groups"]==state["param_groups"]
for i,t in states.items():
    for k in ("step","exp_avg","exp_avg_sq"):
        assert torch.equal(t[k].cpu(),check["state"][i][k].cpu())
fp16=load(out)
net.load_state_dict(fp16,strict=True)
assert fp16.keys()==half.keys() and all(torch.equal(v,half[k]) for k,v in fp16.items())
print("Model, export and AdamW reload PASS | optimizer states",len(states),"step 1")
print("Peak allocated MiB",round(torch.cuda.max_memory_allocated()/2**20,1))
report=dict(groups=selected,updates=1,lr=3e-7,weight_decay=0,grad_norm=norm,
            active=len(errors),outside=outside,changed=changed,exported=exported,
            pre=pre,post=post,shift=shift)
(run/"report.json").write_text(json.dumps(report,indent=2,allow_nan=False)+"\n")
PY
cd "$run"
sha256sum --strict -c input.sha256
sha256sum out/*.pth checkpoints/*.pth source.commit input.sha256 train.log report.json > SHA256SUMS
cat SHA256SUMS
sha256sum --strict -c SHA256SUMS
echo "STEP 71 UPDATE PASS | 2 groups | 8 trajectories | 1 optimizer update" | tee DONE
echo "P16v run: $run"
P16V
'''
remote=s.split("<<'P16V'",1)[1].split("\n",1)[1].split("\nP16V\n")[0]
for part in (s,remote):
    subprocess.run(["bash","-n"],input=part,text=True,check=True)
code=remote.split("<<'PY'",1)[1].split("\n",1)[1].split("\nPY\n",1)[0]
compile(code,"update71","exec")
assert code.count("opt.step()")==1
with open(sys.argv[1],"x") as f: f.write(s)
print("Step 70 SHA256, Bash and Python syntax PASS")
