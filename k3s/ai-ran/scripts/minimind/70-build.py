from pathlib import Path
import hashlib,subprocess,sys
p=(Path(__import__("os").environ["MINIMIND_LEGACY_SOURCE_ROOT"]) / 'agent69_72eTXg3t/69-agentic-sampling.sh')
assert p.is_file() and not p.is_symlink() and not p.parent.is_symlink()
raw=p.read_bytes()
assert hashlib.sha256(raw).hexdigest()=="0a63c50865f055141709eb0e39401fdd060044885b088d80ddf278b57a90836e"
s=raw.decode().split("\nrows=[]\n",1)[0]
def change(a,b):
    global s
    assert s.count(a)==1,a
    s=s.replace(a,b)

change("sample.log","backward.log")
change('run="$runs/agent_sample69_$1"','''archive="$runs/agent_sample69_0a63c50865f05514/answers.jsonl"
run="$runs/agent_backward70_$1"''')
change("<<SUMS\n","""<<SUMS
8111ffa8ba732ec7314d1386dba684498b4645c8928872893078655ddd109ef8  $archive
""")
change('export PYTHONPATH=', 'export ARCHIVE70="$archive"\nexport PYTHONPATH=')
change('60 x 4 | no updates','dual target backward | no optimizer')
change('        eos.append(end)','''        spans.append((kw["prompt_ids"].size(1),ids))
        eos.append(end)''')
change('    return dict(seed=seed',r'''    expected=[0]*len(ids)
    for start,tokens in spans:
        k=start-len(p)
        assert k>=0 and ids[k:k+len(tokens)]==tokens
        expected[k:k+len(tokens)]=[int(t!=tok.eos_token_id) for t in tokens]
    assert expected==mask and sum(mask)>0 and len(spans)==len(turns)
    tape.append((p,ids,mask,lp))
    return dict(seed=seed''')

s+=r'''
import os,statistics
from trainer.rollout_engine import compute_per_token_logps

rows=list(read(Path(os.environ["ARCHIVE70"])))
assert len(rows)==len(cases)==60
stats={n:Counter() for n in (1,2,3)}
pool=[]
def advantage(v):
    avg=statistics.mean(v)
    return [(a-avg)/(statistics.pstdev(v)+1e-4) for a in v]

for j,((line,x,g),z) in enumerate(zip(cases,rows,strict=True),1):
    assert line==z["line"] and list(g.items())==list(z["gold"].items())
    v=[]
    for t,b in enumerate(z["draws"]):
        assert b["seed"]==690000+4*j+t
        assert all(b[k]==val for k,val in metrics(g,b).items())
        v.append(b["reward"])
    assert len(v)==4
    binary=advantage([int(r==3) for r in v])
    assert all(a<=0 or r==3 for r,a in zip(v,binary))
    c=stats[len(g)]
    c["raw_spread"]+=int(max(v)>min(v))
    c["raw_positive_non_strict"]+=sum(a>1e-9 and r!=3 for r,a in zip(v,advantage(v)))
    c["covered_not_strict"]+=sum(b["covered"] and b["reward"]!=3 for b in z["draws"])
    c["binary_mixed"]+=int(max(binary)>0)
    if len(g)==2 and max(binary)>0:
        pool.append((line,x,g,z))
print("Reward and coverage replay 240/240 | binary positive non-strict 0")
for n,c in stats.items(): print("Targets",n,dict(c))
assert len(pool)>=2

def backward(rec,a):
    p,ids,mask,lp=rec
    seq=torch.tensor([p+ids],device="cuda:0",dtype=torch.long)
    keep=torch.tensor(mask,device="cuda:0",dtype=torch.bool)
    old=torch.tensor(lp,device="cuda:0",dtype=torch.float32)[keep]
    with torch.autocast("cuda",dtype=torch.bfloat16):
        cur=compute_per_token_logps(m,seq,len(ids),attention_mask=torch.ones_like(seq))
    delta=cur[0].float()[keep]-old
    ratio=delta.exp()
    loss=-torch.minimum(ratio*a,ratio.clamp(0.8,1.2)*a).mean()/4
    assert loss.requires_grad and torch.isfinite(ratio).all() and torch.isfinite(loss)
    loss.backward()
    return delta.detach().tolist()

reports=[]
for line,x,g,z in pool:
    tape=[]
    fresh=[]
    for b in z["draws"]:
        spans=[]
        y=draw(x,b["seed"])
        y.update(metrics(g,y))
        fresh.append(y)
    if fresh!=z["draws"]:
        print("Seed replay differs, skipped line",line)
        continue
    v=[b["reward"] for b in fresh]
    adv=advantage([int(r==3) for r in v])
    assert min(adv)<0<max(adv) and all((a>0)==(r==3) for a,r in zip(adv,v))
    assert len(tape)==4
    m.requires_grad_(True)
    m.zero_grad(set_to_none=True)
    errors=[]
    for rec,a in zip(tape,adv,strict=True):
        errors.extend(backward(rec,a))
    norm=torch.nn.utils.clip_grad_norm_(m.parameters(),float("inf"),error_if_nonfinite=True).item()
    assert math.isfinite(norm) and norm>0
    m.zero_grad(set_to_none=True)
    m.requires_grad_(False)
    err=list(map(abs,errors))
    outside=sum(not math.log(0.8)<=v<=math.log(1.2) for v in errors)
    assert all(map(math.isfinite,err))
    reports.append(dict(line=line,seeds=[b["seed"] for b in fresh],scores=v,adv=adv,
        active=len(err),outside=outside,mean_abs=statistics.mean(err),max_abs=max(err),norm=norm))
    print("Line",line,"reward",v,"binary advantages",[round(a,4) for a in adv])
    print("Mask PASS | active",len(err),"mean/max abs log ratio",
          round(statistics.mean(err),6),round(max(err),6),"outside clip",outside,"grad norm",round(norm,6))
    if len(reports)==2: break
assert len(reports)==2,"Fewer than two reproducible mixed groups"
out=run/f"report_{time.time_ns()}.json"
with out.open("x") as f: json.dump(dict(stats=stats,groups=reports),f,allow_nan=False)
print(out.name,"SHA256",hashlib.sha256(out.read_bytes()).hexdigest())
print("Peak allocated MiB",round(torch.cuda.max_memory_allocated()/2**20,1))
PY
echo "c50de8a1980786c6c3b6b82fe0c26a03febeafd8951af77519e55ef46de4527e  $actor" | sha256sum -c -
echo "=== Local trainer integration points ==="
grep -nE '^(def rollout_batch|def rl_train_epoch)|rollout_batch\(|calculate_rewards\(|grouped_rewards|advantages =|response_mask|optimizer.step\(|scheduler.step\(|LMForRewardModel\(' trainer/train_agent.py
echo "STEP 70 BACKWARD PASS | 2 groups | 8 trajectories | 0 updates"
P16V
'''
remote=s.split("<<'P16V'",1)[1].split("\n",1)[1].split("\nP16V\n")[0]
for part in (s,remote):
    subprocess.run(["bash","-n"],input=part,text=True,check=True)
compile(remote.split("<<'PY'\n",1)[1].split("\nPY\n",1)[0],"backward70","exec")
with open(sys.argv[1],"x") as f: f.write(s)
print("Step 69 SHA256, Bash and Python syntax PASS")
