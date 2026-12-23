from pathlib import Path
import hashlib,subprocess,sys

for p in sorted(Path("local").absolute().glob("agent66_*/*.sh")):
    if p.is_symlink() or p.parent.is_symlink() or not p.is_file(): continue
    raw=p.read_bytes()
    h=hashlib.sha256(raw).hexdigest()
    if not h.startswith("0302a05867e31897"): continue
    if h+"  "+str(p) in (p.parent/"scripts.sha256").read_text().splitlines(): break
else:
    raise SystemExit("Step 66 script or checksum missing")
print("Step 66 verified",h)
s=raw.decode()

def part(a,b):
    i=s.index(a)
    return s[i:s.index(b,i)]

head=s[:s.index("exec 9<")]+r'''
replay="$runs/tool_sft_replay1280_aALX4sCS"
prev="$runs/tool_eval66_0302a05867e31897_ae5bed16a102/answers.jsonl"
actor="$replay/out/tool_sft_replay1280_768.pth"
test -s "$replay/DONE"
test "$(cat "$replay/exit.code")" = 0
'''+part("exec 9<","\nSUMS")+r'''
29859b1f57eeedf0e81a85496625f58a1a53058f7413fe0f96eae41898f55738  $prev
c50de8a1980786c6c3b6b82fe0c26a03febeafd8951af77519e55ef46de4527e  $actor
SUMS
'''+part("export PYTHONPATH=","<<'PY'")+'''"$prev" "$actor" <<'PY'
'''

code=part("import sys,json,re,math","run=d.parent/(")+r'''
R="Replay1280"
names=(F,N,R)
prev=list(map(json.loads,open(sys.argv[7])))
assert len(prev)==len(cases)==504 and [c for c,a in prev]==cases
assert all(set(a)=={F,N} for c,a in prev)
run=d.parent/("tool_eval68_"+sys.argv[3]+"_"+digest(cases)[:12])
run.mkdir(exist_ok=True)
print("Results:",run)
print(torch.cuda.get_device_name(0),"| FP16 greedy | 3 x 256 | Replay1280 only")
paths={R:sys.argv[8]}
'''+part("models={}","rows=[]")+r'''
for j,(c,a) in enumerate(prev):
    for k in (F,N):
        b=a[k]
        if j in G: assert audit(G[j],b)==b["math63"],(j,k)
        if 64<=j<384: assert score(meta[j-64],b)==b["score"],(j,k)
print("Step 66 inputs 504/504 and archived math/dev scores verified")

rows=[]
done=0
start=time.monotonic()
for j,c in enumerate(cases):
    path=run/f"{j+1:03}.json"
    if not path.exists():
        b=evaluate(models[R],c[3])
        tmp=path.with_suffix(".tmp")
        tmp.write_text(json.dumps([c,b],ensure_ascii=False,allow_nan=False))
        tmp.replace(path)
        done+=1
    case,b=json.loads(path.read_text())
    assert case==c and 1<=len(b["turns"])==len(b["eos"])<=3
    if j in G: b["math63"]=audit(G[j],b)
    if 64<=j<384: b["score"]=score(meta[j-64],b)
    rows.append([c,{**prev[j][1],R:b}])
    if j in (54,57):
        print("Case",j+1,c[3]["gt"],b["math63"])
        print("Calls",[(t["name"],t["args"]) for t in b["trace"]][:5],"final",repr(b["turns"][-1][:100]))
    if j==0 or (j+1)%24==0:
        print(f"Progress {j+1}/504 | generated {done} | elapsed {(time.monotonic()-start)/60:.1f} min")

assert len(rows)==504 and all(set(a)==set(names) for c,a in rows)
def compare(label,ids,check,error=False):
    f,n,r=({j for j in ids if check(j,rows[j][1][k])} for k in names)
    up,down=("new errors","fixed") if error else ("gained","lost")
    print(label,len(f),len(n),len(r),"/",len(ids),"| vs Multi",up,len(r-n),down,len(n-r))
    return f,n,r

def repeated(j,b):
    seen=set()
    for t in b["trace"]:
        e=t["args"].get("expression")
        if t["name"]!=M or not isinstance(e,str) or re.search(r"\d\s+\d",e): continue
        e="".join(e.split())
        if e not in G[j]: continue
        if e in seen: return True
        seen.add(e)
    return False

print("=== Full3072 | MultiCall640 | Replay1280 ===")
for cat in ("math1","mathN","multi1","multi2","multi3"):
    ids=[j for j in G if cases[j][0]==cat]
    assert len(ids)==(8 if cat.startswith("math") else 40)
    f,n,r=compare(cat+" strict",ids,lambda j,b:b["math63"]["strict"])
    if cat=="multi2": print("Multi2 retained",len(n&r),"/",len(n))
    compare("All observed",ids,lambda j,b:all(b["math63"]["observed"]))
    if cat.startswith("multi"):
        compare("Repeated target",ids,repeated,error=True)
        compare("Too few calls",ids,lambda j,b:len(b["trace"])<len(G[j]),error=True)
    if cat=="multi3":
        compare("Targets 2+3 observed",ids,lambda j,b:all(b["math63"]["observed"][1:]))

print("=== Step 61 regression | Full Multi Replay ===")
for name in (M,"unit_converter","copy"):
    ids=[j for j,m in enumerate(meta,64) if (m["call"] or {}).get("name","copy")==name]
    key="copy_pass" if name=="copy" else "strict"
    f,n,r=compare(name,ids,lambda j,b:b["score"][key])
    print("Recovered",len((f-n)&r),"/",len(f-n),"| newly lost from stable",len((f&n)-r))
    if name=="copy": compare("Copy no call",ids,lambda j,b:not b["attempt"])
    else: compare("Correct first tool",ids,lambda j,b:b["score"]["pick"])
compare("Old dev total",range(64,384),lambda j,b:b["score"].get("strict",b["score"].get("copy_pass")))
compare("Chat no call",range(16),lambda j,b:not b["attempt"])
compare("Frozen legacy chain",range(16,64),lambda j,b:b["chain"])
for k in names:
    wins=Counter(m["id"] for j,m in enumerate(meta,64) if m["call"] and rows[j][1][k]["score"]["strict"])
    print(k,"tools strict in both orders",sum(v==2 for v in wins.values()),"/128")
'''+part('out=run/"answers.jsonl"','print("STEP 66 COMPLETE')+r'''
print("STEP 68 COMPLETE | 504 inputs | 1512 trajectories | 1008 reused")
'''
compile(code,"eval68","exec")
script=head+code+"\nPY\nP16V\n"
for sh in (script,script.split("<<'P16V'",1)[1].split("\n",1)[1].split("\nP16V\n")[0]):
    subprocess.run(["bash","-n"],input=sh,text=True,check=True)
with open(sys.argv[1],"x") as f: f.write(script)
print("Bash and Python syntax PASS")
