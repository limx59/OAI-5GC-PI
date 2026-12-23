from pathlib import Path
import hashlib,subprocess,sys
p=(Path(__import__("os").environ["MINIMIND_LEGACY_SOURCE_ROOT"]) / 'agent70_Gpr8WHRY/70-agentic-backward.sh')
assert p.is_file() and not p.is_symlink() and not p.parent.is_symlink()
raw=p.read_bytes()
assert hashlib.sha256(raw).hexdigest()=="f0140dcc924cb74d2f0d5f27b21ffb1d550600fe39f8ef74eff607fc116be00d"
s=raw.decode().split("\nstats={n:Counter()",1)[0]
def change(a,b):
    global s
    assert s.count(a)==1,a
    s=s.replace(a,b)

change("backward.log","paired.log")
change('run="$runs/agent_backward70_$1"','export PILOT="$runs/agent_pilot72_96CPF0Jc"')
change("<<SUMS\n","""<<SUMS
1d8cb7c9bbd054b455cecedc0f13ddc969347ed90b69b8afd8d051f90316ddce  $PILOT/out/agent_pilot32_768.pth
7d6625ac3c4c7a0ed75960dabd2551cfe9c76bb956ee5e97cc4862f061e766d6  $PILOT/checkpoints/agent_pilot32_768.pth
7f7a28adb8ef2b3199814f44537f559d06d8b7278733f1f26f90f78eabaeaa15  $PILOT/answers.jsonl
""")
change("export ARCHIVE70=",r'''(
  cd "$PILOT"
  test -s DONE
  test "$(cat exit.code)" = 0
  grep -Fxq "$(sha256sum rollouts.jsonl)" SHA256SUMS
  sha256sum --strict -c SHA256SUMS
)
run=$(mktemp -d "$runs/agent_paired73_XXXXXXXX")
echo "P16v run: $run"
trap 'echo "$?" > "$run/exit.code"' EXIT
export ARCHIVE70=''')
change("<<'PY'\n","<<'PY' 2>&1 | tee \"$run/paired.log\"\n")
change("dual target backward | no optimizer","20 dual prompts x 4 seeds x 3 weights | no updates")
change("and sum(mask)>0 ","")
change('    e=a.get("expression")\n    try:', '    if not isinstance(a,dict): a={}\n    e=a.get("expression")\n    try:')
s+=r'''
pilot=Path(os.environ["PILOT"])
train=list(read(pilot/"rollouts.jsonl"))
assert len(train)==32 and not set(expr).intersection(e for z in train for e in z["gold"])
def win(b): return int(b["reward"]==3)
def hits(bs): return sum(map(win,bs))
hist=Counter(hits(z["draws"]) for z in train)
assert all(len(z["draws"])==4 for z in train)
assert sum(k*v for k,v in hist.items())==26 and hist[0]+hist[4]==20
print("Step 72 strict per group",dict(sorted(hist.items())),"| all wrong",hist[0],"all correct",hist[4])
R,C,E="Replay1280","Agent32-ckpt","Agent32-export"
def sig(b): return b["turns"],b["eos"],b["trace"]
drift=[]
for i,((c,a),(q,v)) in enumerate(zip(read(ref),read(pilot/"answers.jsonl"),strict=True),1):
    assert c==q and a[R]==v[R]
    if sig(a[R])!=sig(v["Agent32"]): drift.append((i,c[0]))
assert i==504
print("Greedy trajectory changes /504",len(drift),Counter(t for _,t in drift),drift[:12])
def load(p): return torch.load(p,map_location="cpu",weights_only=True,mmap=True)
ck=load(pilot/"checkpoints/agent_pilot32_768.pth")
ex=load(pilot/"out/agent_pilot32_768.pth")
assert ck["step"]==6 and ck["model"].keys()==ex.keys()
assert all(torch.equal(v.half(),ex[k]) for k,v in ck["model"].items())
base=load(actor)
keys=[n for n,_ in m.named_parameters()]
def dist(u,v):
    return math.sqrt(sum((u[k].float()-v[k].float()).square().sum().item() for k in keys))
print("L2 change vs Replay | checkpoint",dist(ck["model"],base),"export",dist(ex,base),
      "rounding error",dist(ck["model"],ex))

@torch.no_grad()
def gap(tape,bs):
    vals=[[],[]]
    for (p,ids,mask,_),b in zip(tape,bs,strict=True):
        if not sum(mask): return None
        seq=torch.tensor([p+ids],device="cuda:0",dtype=torch.long)
        keep=torch.tensor(mask,device="cuda:0",dtype=torch.bool)
        lp=compute_per_token_logps(m,seq,len(ids),attention_mask=torch.ones_like(seq))
        vals[win(b)].append(lp[0].float()[keep].mean().item())
    if all(vals): return statistics.mean(vals[1])-statistics.mean(vals[0])

groups=[]
fixed=[]
for (line,x,g),z in zip(cases,rows,strict=True):
    assert line==z["line"] and list(g.items())==list(z["gold"].items())
    if len(g)==2:
        assert len(z["draws"])==4
        groups.append(dict(line=line,gold=g,draws={},gap={}))
        fixed.append((x,z["draws"]))
assert len(groups)==20
start=time.monotonic()
same=0
tapes=[]
for name,w in [(R,None),(C,ck["model"]),(E,ex)]:
    if w is not None: m.load_state_dict(w,strict=True)
    m.eval().requires_grad_(False)
    for j,(z,(x,old)) in enumerate(zip(groups,fixed,strict=True)):
        tape=[]
        bs=[]
        for b in old:
            spans=[]
            y=draw(x,b["seed"])
            y.update(metrics(z["gold"],y))
            bs.append(y)
            if name==R: same+=int(y==b)
        if name==R: tapes.append(tape)
        z["draws"][name]=bs
        z["gap"][name]=gap(tapes[j],z["draws"][R])
        if (j+1)%5==0: print(name,j+1,"/20 | seconds",round(time.monotonic()-start,1))
    if name==R: print("Step 69 exact replay",same,"/80 | comparisons use fresh Replay1280")
    batch=[z["draws"][name] for z in groups]
    flat=sum(batch,[])
    print(name,"strict",hits(flat),"/80 | any",sum(hits(b)>0 for b in batch),"/20",
          {k:sum(b[k] for b in flat) for k in ("covered","repeat","short","decode_changed")})
for a,b in [(R,C),(R,E),(C,E)]:
    pairs=[(z["draws"][a],z["draws"][b]) for z in groups]
    delta=[hits(y)-hits(x) for x,y in pairs]
    traj=[(i,j) for x,y in pairs for i,j in zip(x,y,strict=True)]
    assert all(i["seed"]==j["seed"] for i,j in traj)
    print(b,"vs",a,"gained",sum(win(i)<win(j) for i,j in traj),"lost",sum(win(i)>win(j) for i,j in traj),
          "changed",sum(sig(i)!=sig(j) for i,j in traj),"/80")
    print("Prompts better/tied/worse",sum(v>0 for v in delta),delta.count(0),sum(v<0 for v in delta))
    if len(set(delta))>1:
        rng=random.Random(73)
        boot=sorted(25*statistics.mean(rng.choices(delta,k=20)) for _ in range(10000))
        print("Strict delta pp",25*statistics.mean(delta),"prompt bootstrap 95%",boot[250],boot[9749])
    shifts=[z["gap"][b]-z["gap"][a] for z in groups if z["gap"][a] is not None]
    if shifts: print("Fixed Replay FP32 logp gap shift | mean",round(statistics.mean(shifts),7),
                     "median",round(statistics.median(shifts),7),"positive",sum(v>0 for v in shifts),"/",len(shifts))
out=run/"paired.jsonl"
out.write_text("".join(json.dumps(z,ensure_ascii=False,allow_nan=False)+"\n" for z in groups))
assert list(read(out))==groups
PY
cd "$run"
sha256sum paired.jsonl paired.log | tee SHA256SUMS
sha256sum --strict -c SHA256SUMS
echo "STEP 73 COMPLETE | 20 groups | 240 trajectories | 0 updates" | tee DONE
echo "P16v run: $run"
P16V
'''
remote=s.split("<<'P16V'",1)[1].split("\n",1)[1].split("\nP16V\n")[0]
for sh in (s,remote):
    subprocess.run(["bash","-n"],input=sh,text=True,check=True)
compile(remote.split("<<'PY'",1)[1].split("\n",1)[1].split("\nPY\n",1)[0],"paired73","exec")
assert "backward(" not in s and "opt.step(" not in s and "torch.save(" not in s
with open(sys.argv[1],"x") as f: f.write(s)
print("Step 70 SHA256, Bash and Python syntax PASS")
