from pathlib import Path
import hashlib,sys,subprocess
p=(Path(__import__("os").environ["MINIMIND_LEGACY_SOURCE_ROOT"]) / 'agent83_Ev6bAbvZ/83-agentic-lf-eos.sh').absolute()
assert p.is_file() and not p.is_symlink() and not p.parent.is_symlink()
raw=p.read_bytes()
h=hashlib.sha256(raw).hexdigest()
assert h+"  "+str(p) in (p.parent/"scripts.sha256").read_text().splitlines()
print("Step 83 verified",h)
s=raw.decode()
def change(a,b):
    global s
    assert s.count(a)==1,(a,s.count(a))
    s=s.replace(a,b)

change("agent_lfeos83_XXXXXXXX","agent_valid84_XXXXXXXX")
change("STEP 83 COMPLETE | 4 x 6 updates | 400 fresh draws | no weights saved",
       "STEP 84 COMPLETE | 2 x 6 updates | 480 fresh draws | HE FP32 saved")
change("6 steps | full .01 | LF .005/.01 x extra EOS 0/.005","HE and LF | 6 steps each | fresh dual dev")
change("<<SUMS\n","""<<SUMS
5ca94ed4b4c03fb09bcdf28a7af9bedf8d1e4229479ef92432935549beab3d4d  $runs/agent_lfeos83_UmUA6ltg/answers.jsonl
eb16a154990cc8cb0a7d211167d16a4225abbcc0c083e2cd9541d3e2ab957ee9  $mc/dev.meta.jsonl
""")
change("sha256sum steps.jsonl answers.jsonl paired.log","sha256sum HE_fp32.pth cohort.jsonl steps.jsonl answers.jsonl paired.log")
change('extra={"LF":(1.,0.),"H":(.5,0.),"HE":(.5,.5),"LE":(1.,.5)}','extra={"HE":(.5,.5),"LF":(1.,0.)}')
i=s.index("dev=[(i,x,g)")
j=s.index("def outcome(g,b):",i)
s=s[:i]+r'''
ban=set(expr)
for z in train+tapes:
    ban.update(z["gold"])
for src in (mc/"train.meta.jsonl",mc/"dev.meta.jsonl",run.parent/"agent_lfeos83_UmUA6ltg/answers.jsonl"):
    for z in read(src): ban.update(z["gold"])
for c,_ in read(ref):
    ban.update(re.findall(r"[0-9()+*/-]+",c[3]["messages"][-1]["content"]))
for z in read(s/"train.meta.jsonl"):
    if z["call"] and z["call"]["name"]==M: ban.add(z["call"]["arguments"]["expression"])

ds84=AgentRLDataset(str(d/"math-dev.jsonl"),tok)
order84=list(range(len(ds84)))
random.Random(84).shuffle(order84)
dev=[]
used=set()
positions=[]
counts84=Counter()
for i in order84:
    x=ds84[i]
    if len(x["gt"])!=2: continue
    trace=[]
    try: g=gold(x["messages"][-1]["content"],x["gt"],x["tools"])
    except ValueError: continue
    pos=[t["function"]["name"] for t in x["tools"]].index(M)+1
    if counts84[pos]>=40 or ban.intersection(g) or used.intersection(g): continue
    dev.append((i+1,x,g))
    positions.append(pos)
    used.update(g)
    counts84[pos]+=1
    if len(dev)==80: break
trace=[]
assert len(dev)==80 and counts84=={1:40,2:40},counts84
assert len(used)==160 and ban.isdisjoint(used)
with (run/"cohort.jsonl").open("x") as f:
    for n,(i,x,g) in enumerate(dev):
        put(f,dict(line=i,position=positions[n],prompt=x["messages"][-1]["content"],
                   tools=x["tools"],gold=g,seeds=[840000+2*n,840001+2*n]))
print("Fresh dev | 80 prompts | 160 unique expressions | blocked overlap 0 | positions",dict(counts84))
print("Primary HE vs Replay1280 | secondary HE vs LF | end-to-end strict")
'''+s[j:]
change("        samples[name]=[]",r'''        if name=="HE":
            path=run/"HE_fp32.pth"
            with path.open("xb") as f:
                torch.save({k:v.detach().cpu() for k,v in m.state_dict().items()},f)
            saved=load(path)
            assert saved.keys()==before.keys() and all(saved[k].dtype==torch.float32 for k in keys)
            assert all(torch.equal(saved[k],v.detach().cpu()) for k,v in m.state_dict().items())
            m.load_state_dict(saved,strict=True)
            print("HE FP32 reload PASS | L2 vs Replay",dist(saved,before))
            del saved
        samples[name]=[]''')
change('"/40 | elapsed seconds"','"/80 | elapsed seconds"')
change('print(name,"/80",','print(name,"/160",')
change('==24 and len(list(read(run/"answers.jsonl")))==200','==12 and len(list(read(run/"answers.jsonl")))==240')
change("Fixed endpoints | Replay1280 LF H HE LE","Old fixed probes | Replay1280 HE LF")
change("40 prompts x 2 paired seeds","80 fresh dev prompts x 2 paired seeds")
change('[(R,a) for a in extra]+[("LF","HE"),("LF","H"),("H","HE"),("LF","LE"),("HE","LE")]',
       '[(R,"HE"),("LF","HE"),(R,"LF")]')
change("len(tr)==80","len(tr)==160")
i=s.index("    if len(set(d))>1:",s.index('print("=== End-to-end strict'))
j=s.index("def index(groups):",i)
s=s[:i]+r'''    cells=[[u for u,p in zip(d,positions,strict=True) if p==pos] for pos in (1,2)]
    assert list(map(len,cells))==[40,40]
    rng=random.Random(84)
    boot=sorted(.625*sum(sum(rng.choices(c,k=40)) for c in cells) for _ in range(10000))
    print("Delta pp",.625*sum(d),"position-stratified prompt bootstrap 95%",boot[250],boot[9749])
'''+s[j:]
i=s.index('for a in (R,"LF"):',s.index("def repeat2(d):"))
j=s.index('print("Peak allocated MiB"',i)
s=s[:i]+r'''
common=set(seeds)
rep=repeat2(fresh["LF"])
for a,d in fresh.items():
    valid={k for k,b in d.items() if b["outcome"]!="chain_or_eos"}
    common&={k for k in valid if d[k]["prefix_ids"]==fresh[R][k]["prefix_ids"]}
    print(a,"valid",len(valid),"repeat2",len(repeat2(d)),"missing final EOS",sum(not b["eos"][-1] for b in d.values()))
    print(a,"strict by calculator position /80",[sum(hits(bs) for bs,p in zip(samples[a],positions,strict=True) if p==pos) for pos in (1,2)])
    print(a,"LF repeat2 outcomes",dict(Counter(d[k]["outcome"] for k in rep)))
print("Common valid same prefix",len(common),"strict",{a:len(wins(d)&common) for a,d in fresh.items()})
'''+s[j:]
assert s.count("790000")==3
s=s.replace("790000","840000").replace("790080","840160")
remote=s.split("<<'P16V'",1)[1].split("\n",1)[1].split("\nP16V\n")[0]
for sh in (s,remote):
    subprocess.run(["bash","-n"],input=sh,text=True,check=True)
compile(remote.split("<<'PY'",1)[1].split("\n",1)[1].split("\nPY\n",1)[0],"validate84","exec")
assert s.count("torch.save(")==1 and s.count("optimizer.step()")==1
with open(sys.argv[1],"x") as f: f.write(s)
print("Bash and Python syntax PASS")
