from pathlib import Path
import hashlib,sys,subprocess
p=(Path(__import__("os").environ["MINIMIND_LEGACY_SOURCE_ROOT"]) / 'agent87_7jLWs5Ve/87-agentic-he-online128.sh').absolute()
assert p.is_file() and not p.is_symlink() and not p.parent.is_symlink()
raw=p.read_bytes()
h=hashlib.sha256(raw).hexdigest()
assert h+"  "+str(p) in (p.parent/"scripts.sha256").read_text().splitlines()
print("Step 87 verified",h)
t=raw.decode()
def part(a,b):
    i=t.index(a)
    return t[i:t.index(b,i)]

s=t[:t.index('p="$runs/tool_sft_replay')]+part("exec 9<",'test -s "$p/DONE"')+part('test "$(git rev-parse HEAD)','export OLD72=')+r'''
he="$runs/agent_he87_dre9yoG3"
actor="$he/out/HE_final_fp32.pth"
mix="$runs/agent_mix90_rqWPtpTi"
for dir in "$mix" "$he"; do
  test -s "$dir/DONE"
  test "$(cat "$dir/exit.code")" = 0
done
run="$runs/agent_mix91_$1"
[[ ! -L "$run" ]]
mkdir -p "$run"
echo "P16v run: $run"
inputs=$(cat <<SUMS
50aa61d958cf2a611fa3145a6de081377944ea91e21c3973e0952cbff2358b2d  $actor
b14fdf06b585dcd863e88d7f22a7952bf6142ade7f4adea9ec7438fbe4e99263  $mix/online.jsonl
b3f271b8b589b444728efbb6b32adca65674e8e0c2880497e252fac743296f47  $mix/aux.jsonl
8d533aa8853944600a2b0ddcd6d153ae4bcb3abaa54c76d9db2e92830c43c03f  $mix/input.sha256
SUMS
)
echo "$inputs" | sha256sum --strict -c -
sha256sum --strict --quiet -c "$mix/input.sha256"
if [[ -s "$run/DONE" ]]; then
  cd "$run"
  echo "$inputs" | cmp - input.sha256
  sha256sum --strict -c SHA256SUMS
  echo 0 > exit.code
  cat DONE
  exit 0
fi
echo "$inputs" > "$run/input.sha256"
trap 'echo "$?" > "$run/exit.code"' EXIT
git rev-parse HEAD > "$run/source.commit"
export PYTHONPATH="$rw:$runs/reward_test_cOhZVVVG/deps:$PWD:$PWD/trainer"
"$HOME/.venv-minimind-train/bin/python" -Bu - "$actor" "$mix" "$d" "$run" <<'PY' 2>&1 | tee -a "$run/train.log"
'''+part("import sys,json,re,math","actor,ref,d,mc,s,run=")+r'''
actor,mix,d,run=map(Path,sys.argv[1:])
'''+part("def read(p):","blocked=set()")+part("tok=AutoTokenizer","import os\n")+r'''
online=list(read(mix/"online.jsonl"))
teacher=list(read(mix/"aux.jsonl"))
assert len(online)==1024 and len(teacher)==768
cases=[]
for z in online:
    x=ds[z["line"]-1]
    g=gold(x["messages"][-1]["content"],x["gt"],x["tools"])
    assert list(g.items())==list(z["gold"].items())
    assert [t["function"]["name"] for t in x["tools"]].index(M)+1==z["pos"]
    cases.append((z["line"],x,g))
assert len({e for _,_,g in cases for e in g})==2048
assert len({z["line"] for z in online+teacher if z.get("kind") not in ("unit","copy")})==1408
for i in range(128):
    assert Counter((len(z["gold"]),z["pos"]) for z in online[8*i:8*i+8])==Counter((n,p) for n in (1,2,2,3) for p in (1,2))
    assert [z["kind"] for z in teacher[6*i:6*i+6]]=="single triple triple unit unit copy".split()
for z in teacher:
    assert len(z["parts"])==(1 if z["kind"]=="copy" else 2)
    for ctx,y in z["parts"]:
        assert ctx and 1<len(y)<=256 and len(ctx)+len(y)<=1024 and y[-1]==2 and 2 not in y[:-1]
print("128 balanced blocks | online 1024 x 4 | auxiliary 768 | frozen reference on30")
'''+part("assert torch.cuda.is_bf16_supported()","def targets(").replace("HE online 128","Mix online 1024").replace('.mkdir()', '.mkdir(exist_ok=True)').replace('f"HE_', 'f"mix_')+part("def targets(","def final_ce(")
def change(a,b):
    global s
    assert s.count(a)==1,a
    s=s.replace(a,b)
change('left,right=[obs[k] for k in g]\n        text=left+"\\n"+right',r'text="\n".join(obs[k] for k in g)')
change("assert y==enc(left)+[nl]+enc(right)+[end] and y.count(nl)==y.count(end)==1","assert y.count(nl)==len(g)-1 and y.count(end)==1")
change("torch.save(state,path)",'tmp=path.with_suffix(".tmp")\n    torch.save(state,tmp)\n    tmp.replace(path)')
s+=r'''
def ce(ctx,y,w,final):
    seq=torch.tensor([list(ctx)+y],device="cuda:0",dtype=torch.long)
    with torch.autocast("cuda",dtype=torch.bfloat16):
        v=compute_per_token_logps(m,seq,len(y),attention_mask=torch.ones_like(seq)).float()
    assert v.shape==(1,len(y))
    score=v.mean()
    if final:
        score=score+.5*v[0,-1]
        lf=[i for i,t in enumerate(y) if t==nl]
        if lf: score=score+.5*v[0,lf].mean()
    loss=-w*score
    assert loss.requires_grad and torch.isfinite(loss)
    (.01*loss).backward()
    return loss.detach().item()

def dump(x): return json.dumps(x,ensure_ascii=False,allow_nan=False)
def sha(p):
    with p.open("rb") as f: return hashlib.file_digest(f,"sha256").hexdigest()
def load(p): return torch.load(p,map_location="cpu",weights_only=True,mmap=True)
opt=adam(m)
steps=[]
counts=Counter()
files={}
pointer=run/"resume.json"
def slot(n): return run/f"state{n//8%2}.pth"
def check(n):
    state=opt.state_dict()["state"]
    assert state and {a["step"].item() for a in state.values()}=={n}
    assert all(torch.isfinite(a[k]).all() for a in state.values() for k in ("exp_avg","exp_avg_sq"))

if pointer.exists():
    info=json.loads(pointer.read_text())
    n=info["step"]
    assert 0<n<=128 and n%8==0 and sha(slot(n))==info["sha"]
    saved=torch.load(slot(n),map_location="cpu",weights_only=True)
    meta=json.loads(saved["meta"])
    assert saved["step"]==len(meta["steps"])==n and meta["run"]==run.name
    steps,files=meta["steps"],meta["files"]
    counts.update(meta["counts"])
    assert all(sha(run/k)==v for k,v in files.items())
    m.load_state_dict(saved["model"],strict=True)
    opt.load_state_dict(saved["optimizer"])
    del saved
    check(n)
    print("Resumed after block",n)

def commit(n):
    check(n)
    if n in (8,32,64,96,128):
        snapshot(n)
        name=f"out/mix_{n}_fp32.pth"
        files[name]=sha(run/name)
    meta=dump(dict(run=run.name,steps=steps,counts=counts,files=files))
    path=slot(n)
    state=opt.state_dict()
    temp=path.with_suffix(".tmp")
    torch.save(dict(model=m.state_dict(),optimizer=state,step=n,meta=meta),temp)
    saved=load(temp)
    assert saved["meta"]==meta and saved["step"]==n
    assert all(torch.equal(v.detach().cpu(),saved["model"][k]) for k,v in m.state_dict().items())
    assert saved["optimizer"]["param_groups"]==state["param_groups"]
    for i,a in state["state"].items():
        for k,v in a.items(): assert torch.equal(v.cpu(),saved["optimizer"]["state"][i][k])
    temp.replace(path)
    tmp=run/"resume.tmp"
    tmp.write_text(dump(dict(step=n,sha=sha(path))))
    tmp.replace(pointer)
    print("Checkpoint verified | block",n,flush=True)

start=time.monotonic()
offset=len(steps)
pending=[]
for i in range(offset,128):
    batch,lines,aux=[],[],[]
    for j in range(8*i+1,8*i+9):
        line,x,g=cases[j-1]
'''+part("        tape=[]","        print(json.dumps(record").replace("870000","910000")+r'''        pending.append(dump(record))
        key=f"math{len(g)}_"
        counts[key+kind]+=1
        for b in draws:
            counts[key+"strict"]+=int(b["reward"]==3)
            for q in ("covered","repeat","short"): counts[key+q]+=int(b[q])
        if kind=="mixed":
            aux.append(targets(g,draws,tape))
            lines.append(line)
            batch.extend(zip(tape,adv,strict=True))
    m.eval().requires_grad_(True)
    opt.zero_grad(set_to_none=True)
    pairs=[backward(rec,v,len(batch)) for rec,v in batch]
    assert len(aux)==len(lines)==len(batch)//4
    he=sum(ce(ctx,y,1/(len(aux)*len(items)),True) for items in aux for ctx,y in items.items())
    sup=0.
    for z in teacher[6*i:6*i+6]:
        parts=z["parts"]
        for k,(ctx,y) in enumerate(parts):
            sup+=ce(ctx,y,1/(6*len(parts)),k==len(parts)-1)
    errors=[v for ds1,k in pairs for v in ds1]
    kl=statistics.mean(k for ds1,k in pairs) if pairs else 0.
    outside=sum(not math.log(.8)<=v<=math.log(1.2) for v in errors)
    norm=torch.nn.utils.clip_grad_norm_(m.parameters(),1.,error_if_nonfinite=True).item()
    assert all(map(math.isfinite,[norm,kl,*errors])) and norm>0
    opt.step()
    opt.zero_grad(set_to_none=True)
    m.eval().requires_grad_(False)
    n=i+1
    counts["rl_steps" if batch else "aux_only"]+=1
    steps.append(dict(lines=lines,groups_seen=j,ce=he,aux_ce=sup,grad_norm=norm,sampled_kl=kl,active=len(errors),outside=outside))
    elapsed=time.monotonic()-start
    print(f"Block {n}/128 | groups {j} | mixed {len(lines)} | strict {counts['strict']}/{4*j} | KL {kl:.5f} | CE {he:.4f}/{sup:.4f} | grad {norm:.4f} | ETA {elapsed*(128-n)/(n-offset)/60:.1f} min")
    if n%8==0:
        name=f"part_{n:03d}.jsonl"
        assert len(pending)==64
        (run/name).write_text("\n".join(pending)+"\n")
        files[name]=sha(run/name)
        pending=[]
        commit(n)

updates=len(steps)
assert updates==128==counts["rl_steps"]+counts["aux_only"] and counts["rl_steps"]>0
assert all(torch.equal(before[k],v.detach().cpu()) for k,v in refnet.state_dict().items())
assert all(sha(run/k)==v for k,v in files.items())
with (run/"rollouts.jsonl").open("wb") as f:
    for n in range(8,129,8): f.write((run/f"part_{n:03d}.jsonl").read_bytes())
records=list(read(run/"rollouts.jsonl"))
assert [(z["line"],z["policy_step"]) for z in records]==[(c[0],i//8) for i,c in enumerate(cases)]
assert [b["seed"] for z in records for b in z["draws"]]==list(range(910000,914096))
assert sum(len(s["lines"]) for s in steps)==counts["mixed"]
assert counts["strict"]==sum(reward(z["gold"],b["turns"],b["eos"],b["trace"])==3 for z in records for b in z["draws"])
after=load(run/"out/mix_128_fp32.pth")
assert any(not torch.equal(v,before[k]) for k,v in after.items())
ck=slot(128)
'''+part("state=opt.state_dict()\nstates=","torch.save(dict(model=after")+part("saved=load(ck)","print(\"Train only\"")+r'''
print("Train only",dict(counts))
report=dict(counts=counts,steps=steps,updates=128,lr=3e-7,beta=.1,ce=.01,aux_ce=.01,reference="on30")
(run/"report.json").write_text(dump(report)+"\n")
PY
sha256sum --strict --quiet -c "$mix/input.sha256"
cd "$run"
sha256sum --strict -c input.sha256
sha256sum out/*.pth state?.pth resume.json source.commit input.sha256 train.log report.json rollouts.jsonl > SHA256SUMS
sha256sum --strict -c SHA256SUMS
cat SHA256SUMS
echo "STEP 91 MIX1024 PASS | 1024 groups | 4096 draws | 768 auxiliary | 128 optimizer steps" > DONE.tmp
echo 0 > exit.code
trap - EXIT
mv DONE.tmp DONE
cat DONE
echo "P16v run: $run"
P16V
'''
remote=s.split("<<'P16V'",1)[1].split("\n",1)[1].split("\nP16V\n")[0]
for sh in (s,remote):
    subprocess.run(["bash","-n"],input=sh,text=True,check=True)
compile(remote.split("<<'PY'",1)[1].split("\n",1)[1].split("\nPY\n",1)[0],"mix91","exec")
assert s.count("opt.step()")==1 and ".half()" not in s
with open(sys.argv[1],"x") as f: f.write(s)
print("Bash and Python syntax PASS")
