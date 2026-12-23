from pathlib import Path
import hashlib,subprocess,sys
def read(name):
    p=Path("local",name).absolute()
    assert p.is_file() and not p.is_symlink() and not p.parent.is_symlink()
    return p,p.read_bytes()
p,b=read("agent91_BSkVK77J/91-agentic-mix1024.sh")
h=hashlib.sha256(b).hexdigest()
assert h=="618d72a8da2ea8fbd9cef8f5d726c72652a36bf612138da925383b304ca32292"
assert h+"  "+str(p) in (p.parent/"scripts.sha256").read_text().splitlines()
_,q=read("agent90_rAe5nqtK/90-agentic-mix1024.sh")
q=q.split(b"<<'PY'\n",1)[1].split(b"\nPY\n",1)[0]+b"\n"
assert hashlib.sha256(q).hexdigest()=="a2e32527f35d59dca8bba6b2cce6e468d14de68f64004c1db1f5431589e3a2a6"
q=q.decode()
s=b.decode()
def sub(a,b):
    global s
    assert s.count(a)==1,(a,s.count(a))
    s=s.replace(a,b)

sub('he="$runs/agent_he87_dre9yoG3"', '''he="$runs/agent_mix91_618d72a8da2ea8fb"
ev="$runs/agent_eval92_6b815762db7cf9ba_703222edb6f6d2af"''')
sub('"$mix" "$he";','"$mix" "$he" "$ev";')
sub('HE_final_fp32.pth','mix_96_fp32.pth')
sub('agent_mix91_$1','agent_full93_$1')
sub('50aa61d958cf2a611fa3145a6de081377944ea91e21c3973e0952cbff2358b2d', '''5634a0ef80f7f4dced1365dac277bde8b4cac9d56e4d1236c12c938f3df6bb77  $ev/answers.jsonl
a329ecce54393e6245837813d7447b965212aa61f4fa0dd6f486a09973185f5e  $ev/summary.json
9cb7c67357505dc1a78443fee578f6e0faafb2fb08169495907cbad377f99077''')
sub('echo "P16v run: $run"\ninputs=', 'echo "P16v run: $run"\ndf -h "$run"\ninputs=')
sub('"$run" <<', '"$run" "$ev" <<')
sub('actor,mix,d,run=', 'actor,mix,d,run,ev=')

s=s[:s.index("online=list(read(")]+r'''
from types import SimpleNamespace
import unicodedata
def dump(x): return json.dumps(x,ensure_ascii=False,allow_nan=False)
def enc(t): return tok(t,add_special_tokens=False).input_ids
end=tok.eos_token_id
'''+q[q.index("class Scripted:"):q.index("aux=defaultdict(list)")]+r'''
blocked=set()
def block(q): blocked.update(re.findall(r"[0-9()+*/-]+",q))
for c,_ in read(ev/"answers.jsonl"): block(c[3]["messages"][-1]["content"])
for z in read(d/"math-dev.jsonl"): block(z["conversations"][-2]["content"])
for z in read(mix.parent/"agent_sample69_0a63c50865f05514/answers.jsonl"): blocked.update(z["gold"])
teacher=list(read(mix/"aux.jsonl"))
assert [z["kind"] for z in teacher]=="single triple triple unit unit copy".split()*128
rng=random.Random(93)
order=[]
seen=set()
skip=Counter()
for i in rng.sample(range(len(ds)),len(ds)):
    x=ds[i]
    question=x["messages"][-1]["content"]
    try: g=gold(question,x["gt"],x["tools"])
    except ValueError as e:
        skip[str(e)]+=1
        continue
    key=" ".join(unicodedata.normalize("NFKC",question).split())
    if blocked.intersection(g) or key in seen:
        skip["held" if blocked.intersection(g) else "duplicate"]+=1
        continue
    seen.add(key)
    order.append((i+1,x,g))
N=len(order)
B=(N+7)//8
print("Eligible groups",N,"by targets",dict(Counter(len(g) for _,_,g in order)),"excluded",dict(skip))
assert N+sum(skip.values())==len(ds) and {len(g) for _,_,g in order}=={1,2,3}
cases=order
refs=[]
plan=run/"plan.jsonl"
tmp=plan.with_suffix(".tmp")
with tmp.open("w") as f:
    for i,(line,x,g) in enumerate(cases,1):
        calls=[dict(name=M,arguments=dict(expression=e)) for e in g]
        answer="\n".join(str(A.execute_tool(M,c["arguments"],{M})["result"]) for c in calls)
        (ctx,y),last=replay(x["messages"],x["tools"],calls,answer,g)
        k=len(y)-1
        if len(g)==3:
            two=enc("\n".join("<tool_call>\n"+dump(c)+"\n</tool_call>" for c in calls[:2]))+[end]
            k=next(j for j,(a,b) in enumerate(zip(two,y)) if a!=b)
            assert y[k]!=end
        refs.append((ctx,y,k))
        sig=hashlib.sha256(dump([ctx,y]).encode()).hexdigest()
        print(dump(dict(line=line,gold=g,boundary=k,sha256=sig)),file=f)
        if i%1000==0: print("Verified references",i,"/",N)
if plan.exists(): assert plan.read_bytes()==tmp.read_bytes()
tmp.replace(plan)
print("STEP 93 DATA PASS | groups",N,"draws",4*N,"updates",B,"peak reference tokens",max(sizes))
'''+s[s.index("assert torch.cuda.is_bf16_supported()"):]

sub("Mix online 1024 x 4","full math | mix96 reference")
sub("def ce(ctx,y,w,final):","def ce(ctx,y,w,final,boundary=None):")
sub("    score=v.mean()","    score=v.mean()\n    if boundary is not None: score=score+.25*v[0,boundary]")
sub("files={}","files={plan.name:sha(plan)}")
sub("n//8%2","(n+7)//8%2")
sub("0<n<=128 and n%8==0","0<n<=B and (n%8==0 or n==B)")
sub("if n in (8,32,64,96,128):","if n in (8,64,128,B) or n%256==0:")
sub("range(offset,128)","range(offset,B)")
sub("range(8*i+1,8*i+9)","range(8*i+1,min(8*i+8,N)+1)")
sub("    sup=0.",'''    guides=refs[8*i:8*i+8]
    guide=sum(ce(p,y,1/len(guides),False,k) for p,y,k in guides)
    sup=0.''')
sub("teacher[6*i:6*i+6]","teacher[6*(i%128):6*(i%128)+6]")
sub("aux_ce=sup,","aux_ce=sup,call_ce=guide,")
sub("Block {n}/128","Block {n}/{B} | triple strict {counts['math3_strict']} | guide {guide:.4f}")
sub("elapsed*(128-n)","elapsed*(B-n)")
sub("if n%8==0:","if n%8==0 or n==B:")
sub("len(pending)==64","len(pending)==min(n*8,N)-64*((n-1)//8)")
sub("updates==128==","updates==B==")
sub('for n in range(8,129,8): f.write((run/f"part_{n:03d}.jsonl").read_bytes())',r'''for n in [*range(8,B,8),B]:
        for z in read(run/f"part_{n:03d}.jsonl"):
            assert len(z.pop("tape"))==4
            f.write((dump(z)+"\n").encode())''')
sub("910000+4","9300000+4")
sub("range(910000,914096)","range(9300000,9300000+4*N)")
sub('run/"out/mix_128_fp32.pth"','run/f"out/mix_{B}_fp32.pth"')
sub("ck=slot(128)","ck=slot(B)")
sub("updates=128,","updates=B,groups=N,call_ce=.01,boundary=.25,")
sub('reference="on30"','reference="mix96"')
sub("source.commit input.sha256 train.log","source.commit input.sha256 plan.jsonl part_*.jsonl train.log")
sub("cat SHA256SUMS","grep -v '  part_' SHA256SUMS")
s=s.replace("sha256sum --strict -c SHA256SUMS","sha256sum --strict --quiet -c SHA256SUMS")
sub("STEP 91 MIX1024 PASS | 1024 groups | 4096 draws | 768 auxiliary | 128 optimizer steps","STEP 93 FULL MATH PASS | mix96 | verified")
remote=s.split("<<'P16V'",1)[1].split("\n",1)[1].split("\nP16V\n")[0]
for sh in (s,remote): subprocess.run(["bash","-n"],input=sh,text=True,check=True)
compile(remote.split("<<'PY'",1)[1].split("\n",1)[1].split("\nPY\n")[0],"full93","exec")
assert s.count("opt.step()")==1
with open(sys.argv[1],"x") as f: f.write(s)
print("Step 90/91 sources, Bash and Python syntax PASS")
