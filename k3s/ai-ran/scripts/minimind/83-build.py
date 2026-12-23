from pathlib import Path
import hashlib,sys,subprocess
p=(Path(__import__("os").environ["MINIMIND_LEGACY_SOURCE_ROOT"]) / 'agent81_gJWEULsP/81-agentic-lf.sh').absolute()
assert p.is_file() and not p.is_symlink() and not p.parent.is_symlink()
raw=p.read_bytes()
h=hashlib.sha256(raw).hexdigest()
assert h+"  "+str(p) in (p.parent/"scripts.sha256").read_text().splitlines()
print("Step 81 verified",h)
s=raw.decode()
def change(a,b):
    global s
    assert s.count(a)==1,(a,s.count(a))
    s=s.replace(a,b)

change("agent_lf81_XXXXXXXX","agent_lfeos83_XXXXXXXX")
change("STEP 81 COMPLETE | 3 x 6 updates | 320 fresh draws",
       "STEP 83 COMPLETE | 4 x 6 updates | 400 fresh draws")
change("6 steps | B .01 full | U .02 full | LF .01 full + .01 separator",
       "6 steps | full .01 | LF .005/.01 x extra EOS 0/.005")
change("<<SUMS\n","""<<SUMS
284d985ef096a5d6a3d609bd8a17b473082e874074e5cb61db5fea9068613435  $runs/agent_lf81_Sbnwmb00/answers.jsonl
""")
change('arms=[R,"B","U","LF"]','''extra={"LF":(1.,0.),"H":(.5,0.),"HE":(.5,.5),"LE":(1.,.5)}
arms=[R,*extra]
print("Extra LF and final EOS coefficients", {k:(.01*a,.01*b) for k,(a,b) in extra.items()})''')
change('assert enable in ("B","U","LF")','assert enable in extra')
change('''            if enable=="U": ce=2*ce
            if enable=="LF": ce=ce-scores.float()[0,target.index(nl)]*w''',
       '''            lf,end=extra[enable]
            assert target[-1]==eosid and target.count(eosid)==1
            ce=ce-scores.float()[0,target.index(nl)]*w*lf
            if end: ce=ce-scores.float()[0,-1]*w*end''')
change("put(log,dict(arm=name,step=","put(log,dict(arm=name,extra_lf=.01*extra[name][0],extra_eos=.01*extra[name][1],step=")
change('==18 and len(list(read(run/"answers.jsonl")))==160','==24 and len(list(read(run/"answers.jsonl")))==200')
change("Replay1280 B U LF","Replay1280 LF H HE LE")
change('[(R,"B"),(R,"U"),(R,"LF"),("B","U"),("B","LF"),("U","LF")]',
       '[(R,a) for a in extra]+[("LF","HE"),("LF","H"),("H","HE"),("LF","LE"),("HE","LE")]')
change('prev=list(read(run.parent/"agent_ce79_hqWqiCZS/answers.jsonl"))',
       'prev=list(read(run.parent/"agent_lf81_Sbnwmb00/answers.jsonl"))')
i=s.index("old79={}")
j=s.index('print("Peak allocated MiB"',i)
s=s[:i]+r'''
gt={790000+2*n+k:list(g.values()) for n,(_,_,g) in enumerate(dev) for k in range(2)}
def repeat2(d):
    found=set()
    for k,b in d.items():
        if b["outcome"]!="other_final": continue
        parts=[v for v in re.split(r"[,，\n]",b["turns"][-1].strip()) if v.strip()]
        try:
            if list(map(num,parts[:3]))==gt[k]+gt[k][1:]: found.add(k)
        except ValueError: pass
    return found

for a in (R,"LF"):
    part=[z for z in prev if z["arm"]==a]
    for n,(z,(i,x,g)) in enumerate(zip(part,dev,strict=True)):
        assert z["line"]==i and list(z["gold"].items())==list(g.items())
        assert [b["seed"] for b in z["draws"]]==[790000+2*n,790001+2*n]
    archive=index([z["draws"] for z in part])
    print(a,"vs Step81 matched",sum(sig(fresh[a][k])==sig(archive[k]) for k in seeds),
          "/80 | strict flips",len(wins(fresh[a])^wins(archive)))
    if a=="LF": oldrep=repeat2(archive)
assert len(oldrep)==10
common=set(seeds)
current=repeat2(fresh["LF"])
for a,d in fresh.items():
    valid={k for k,b in d.items() if b["outcome"]!="chain_or_eos"}
    common&={k for k in valid if d[k]["prefix_ids"]==fresh[R][k]["prefix_ids"]}
    rep=repeat2(d)
    print(a,"valid",len(valid),"repeat2",len(rep),"old10 strict",len(oldrep&wins(d)),
          "new vs old10",len(rep-oldrep),"new vs fresh LF",len(rep-current),"fresh LF repeats to strict",len(current&wins(d)),"/",len(current))
    print(a,"blank",sum("\n\n" in d[k]["turns"][-1] for k in valid),
          "missing final EOS",sum(not b["eos"][-1] for b in d.values()),
          "fresh LF repeats now",dict(Counter(d[k]["outcome"] for k in current)))
print("Common valid same prefix",len(common),"strict",{a:len(wins(d)&common) for a,d in fresh.items()})
'''+s[j:]
remote=s.split("<<'P16V'",1)[1].split("\n",1)[1].split("\nP16V\n")[0]
for sh in (s,remote):
    subprocess.run(["bash","-n"],input=sh,text=True,check=True)
compile(remote.split("<<'PY'",1)[1].split("\n",1)[1].split("\nPY\n",1)[0],"lfeos83","exec")
assert "torch.save(" not in s and s.count("optimizer.step()")==1
with open(sys.argv[1],"x") as f: f.write(s)
print("Bash and Python syntax PASS")
