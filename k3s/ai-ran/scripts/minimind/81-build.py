from pathlib import Path
import hashlib,sys,subprocess
p=(Path(__import__("os").environ["MINIMIND_LEGACY_SOURCE_ROOT"]) / 'agent79_SGHSaCQm/79-agentic-ce6.sh').absolute()
assert p.is_file() and not p.is_symlink() and not p.parent.is_symlink()
raw=p.read_bytes()
h=hashlib.sha256(raw).hexdigest()
assert h+"  "+str(p) in (p.parent/"scripts.sha256").read_text().splitlines()
print("Step 79 verified",h)
s=raw.decode()
def change(a,b):
    global s
    assert s.count(a)==1,(a,s.count(a))
    s=s.replace(a,b)

change("agent_ce79_XXXXXXXX","agent_lf81_XXXXXXXX")
change("STEP 79 COMPLETE","STEP 81 COMPLETE")
change("6 cumulative steps | final CE 0.01","6 steps | B .01 full | U .02 full | LF .01 full + .01 separator")
change("<<SUMS\n","""<<SUMS
59fb372859a7c420dfcb7726c4274b692ba448a99b28897c8537add1d25229fe  $runs/agent_ce79_hqWqiCZS/answers.jsonl
""")
change('arms=[R,"A","twin","B"]',r'''arms=[R,"B","U","LF"]
assert (nl,eosid)==(234,2)
assert sum(len(a) for _,a in prepared)==13
for _,items in prepared:
    for prefix,target,w in items:
        left,right=tok.decode(target[:-1]).split("\n")
        assert left and right and target.count(nl)==1
        assert target==enc(left)+[nl]+enc(right)+[eosid]
print("13 final targets | single LF between two values | EOS last")''')
change('step(control,opt,name=="B")','step(control,opt,name)')
change('len(ce_log)==(len(aux) if name=="B" else 0)','len(ce_log)==len(aux)')
change('            ce=-scores.float().mean()*w',r'''            assert enable in ("B","U","LF") and scores.shape==(1,len(target))
            ce=-scores.float().mean()*w
            if enable=="U": ce=2*ce
            if enable=="LF": ce=ce-scores.float()[0,target.index(nl)]*w''')
change('        spans.append((kw["prompt_ids"].size(1),ids))',r'''        spans.append((kw["prompt_ids"].size(1),ids))
        prompt_tokens.append(kw["prompt_ids"][0].tolist())''')
change('spans,tape=[],[]','spans,tape,prompt_tokens=[],[],[]')
change('                bs.append(b)',r'''                b["prefix_ids"]=prompt_tokens[-1]
                b["last_ids"]=spans[-1][1]
                bs.append(b)''')
change("Replay1280 A twin B","Replay1280 B U LF")
change('[(R,"A"),(R,"B"),("A","twin"),("A","B"),("twin","B")]',
       '[(R,"B"),(R,"U"),(R,"LF"),("B","U"),("B","LF"),("U","LF")]')
change('print("Peak allocated MiB"',r'''
prev=list(read(run.parent/"agent_ce79_hqWqiCZS/answers.jsonl"))
def index(groups):
    dd={b["seed"]:b for bs in groups for b in bs}
    assert set(dd)==set(range(790000,790080))
    return dd
fresh={a:index(samples[a]) for a in arms}
seeds=set(fresh[R])
def wins(d): return {k for k in d if win(d[k])}
old79={}
for a in (R,"B"):
    part=[z for z in prev if z["arm"]==a]
    for z,(i,x,g) in zip(part,dev,strict=True):
        assert z["line"]==i and list(z["gold"].items())==list(g.items())
    old79[a]=index([z["draws"] for z in part])
    print(a,"vs Step79 matched",sum(sig(fresh[a][k])==sig(old79[a][k]) for k in seeds),
          "/80 | strict flips",len(wins(fresh[a])^wins(old79[a])))
lost=wins(old79[R])-wins(old79["B"])
def direct(x,y):
    t=y["last_ids"]
    return (win(x) and y["outcome"]=="early" and x["prefix_ids"]==y["prefix_ids"]
            and t[-1:]==[eosid] and x["last_ids"][:len(t)]==t[:-1]+[nl])
common=set(seeds)
for a,d in fresh.items():
    valid={k for k,b in d.items() if b["outcome"]!="chain_or_eos"}
    common&={k for k in valid if d[k]["prefix_ids"]==fresh[R][k]["prefix_ids"]}
    finals=[d[k]["turns"][-1] for k in valid]
    print(a,"old losses",len(lost),dict(Counter(d[k]["outcome"] for k in lost)),
          "| fresh strict to early LF/EOS",sum(direct(fresh[R][k],d[k]) for k in seeds))
    print(a,"valid",len(valid),"extra lines",sum(len(t.strip().splitlines())>2 for t in finals),
          "double LF",sum("\n\n" in t for t in finals),"missing final EOS /80",sum(not b["eos"][-1] for b in d.values()))
print("Common valid and identical final input IDs",len(common),"strict",
      {a:len(wins(d)&common) for a,d in fresh.items()})
print("Peak allocated MiB"''')
remote=s.split("<<'P16V'",1)[1].split("\n",1)[1].split("\nP16V\n")[0]
for sh in (s,remote):
    subprocess.run(["bash","-n"],input=sh,text=True,check=True)
compile(remote.split("<<'PY'",1)[1].split("\n",1)[1].split("\nPY\n",1)[0],"lf81","exec")
assert "torch.save(" not in s and s.count("optimizer.step()")==1
with open(sys.argv[1],"x") as f: f.write(s)
print("Bash and Python syntax PASS")
