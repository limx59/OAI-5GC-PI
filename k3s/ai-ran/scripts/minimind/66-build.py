import hashlib,subprocess,sys
from pathlib import Path

p=(Path(__import__("os").environ["MINIMIND_LEGACY_SOURCE_ROOT"]) / 'agent55_qbcg8Bqp/55-eval-tool-pilot640.sh')
assert p.is_file() and not p.is_symlink()
raw=p.read_bytes()
assert hashlib.sha256(raw).hexdigest()=="5822c33d81b640d66a7e74136c1c43bb6fbd67a52d00f084ac3c9b92bb94559b"
s=raw.decode()

def part(a,b):
    i=s.index(a)
    return s[i:s.index(b,i)]

head=s[:s.index('d="$runs/tool_sft_data')]+r'''
d="$runs/multicall64_52eRxk1P"
rw="$runs/agent_reward63_j3AOEQZb"
ref="$runs/tool_eval61_4277439982064862_2ac01f073d8a/answers.jsonl"
meta="$runs/tool_sft_data_01_Hgc4M6KY/dev.meta.jsonl"
full="$runs/tool_sft_full3072_wRT8k5Ny"
new="$runs/tool_sft_multicall640_UXE18ddl"
for t in "$full" "$new"; do
  test -s "$t/DONE"
  test "$(cat "$t/exit.code")" = 0
done
test -s "$d/DONE"
test -s "$rw/DONE"
a="$full/out/tool_sft_full3072_768.pth"
b="$new/out/tool_sft_multicall640_768.pth"
export PYTHONDONTWRITEBYTECODE=1 GIT_OPTIONAL_LOCKS=0
'''+part("exec 9<","cef5adbaec120d04").replace("sha256sum -c","sha256sum --strict -c")+r'''6b13ca28701295fae852c7abcff6b8c2354f88aa92df8e193b221d77a9727ca9  $a
f2b3743a81cc56d3f0fde53ea3b7d593c5f4472cd46fde5ab21191d7ac435836  $b
2557b3bb1b7ebc30013bf0b4ea4888159200653145b10eb18c5e7f4b88fd8cd3  $ref
2a0bf030de77f306617aa1bc19c8b71faa2a55264f22a1bd44a74b901ec010cc  $meta
8d41bf986c9b12a40abc2efc3573796c09b130e3f96520ca8b327cf17e6c689f  $rw/reward63.py
716f1a1fb747ad6ad6ce5bbeccf07c525df49567ae09b367defc305529cb212d  $d/dev.jsonl
eb16a154990cc8cb0a7d211167d16a4225abbcc0c083e2cd9541d3e2ab957ee9  $d/dev.meta.jsonl
SUMS
export PYTHONPATH="$rw:$runs/reward_test_cOhZVVVG/deps:$PWD:$PWD/trainer"
"$HOME/.venv-minimind-train/bin/python" -Bu - "$d" "$a" "$1" "$ref" "$b" "$meta" <<'PY'
'''

code=part("import sys,json,re,math","old=list(")+part("def score(","probe=dict(")+r'''
from dataset.lm_dataset import AgentRLDataset
from reward63 import gold,reward,num,M
F,N="Full3072","MultiCall640"
old=list(map(json.loads,open(sys.argv[4])))
meta=list(map(json.loads,open(sys.argv[6])))
cases=[c for c,a in old]
assert len(cases)==384 and len(meta)==320
for m,(c,a) in zip(meta,old[64:],strict=True):
    assert c[1]==m["id"] and c[3]["messages"][-1]["content"]==m["prompt"]
    assert score(m,a[F])==a[F]["score"]

ds=AgentRLDataset(str(d/"dev.jsonl"),tok)
new=list(map(json.loads,(d/"dev.meta.jsonl").open()))
assert len(ds)==len(new)==120
assert Counter(len(m["gold"]) for m in new)=={1:40,2:40,3:40}
for i,m in enumerate(new):
    x=ds[i]
    assert x["messages"][-1]["role"]=="user" and x["messages"][-1]["content"]==m["prompt"]
    assert [t["function"]["name"] for t in x["tools"]]==m["order"]
    cases.append(["multi"+str(len(m["gold"])),m["id"],m["line"],x])
assert len({c[1] for c in cases[384:]})==120
assert {c[1] for c in cases[:384]}.isdisjoint(c[1] for c in cases[384:])
G={}
for j in [*range(48,64),*range(384,504)]:
    x=cases[j][3]
    G[j]=gold(x["messages"][-1]["content"],x["gt"],x["tools"])
    if j>=384: assert list(G[j].items())==list(new[j-384]["gold"].items())
print("Step 61 dev scores 320/320 | Step 64 targets 120/120 verified")

run=d.parent/("tool_eval66_"+sys.argv[3]+"_"+digest(cases)[:12])
run.mkdir(exist_ok=True)
print("Results:",run)
print(torch.cuda.get_device_name(0),"| FP16 greedy | 3 x 256 | 384 reused + 624 new")
paths={F:sys.argv[2],N:sys.argv[5]}
'''+part("models={}","rows=[]")+r'''
def audit(g,b):
    v=reward(g,b["turns"],b["eos"],b["trace"])
    got=set()
    for t in b["trace"]:
        a=t["args"]
        e=a.get("expression")
        if t["name"]!=M or t["fallback"] or not isinstance(e,str): continue
        if len(a)!=1 or re.search(r"\d\s+\d",e) or "error" in t["result"]: continue
        e="".join(e.split())
        try:
            if e in g and num(t["result"]["result"])==g[e]: got.add(e)
        except (KeyError,ValueError): pass
    return dict(reward=v,strict=v==3,observed=[e in got for e in g])

rows=[]
done=0
start=time.monotonic()
for j,c in enumerate(cases):
    path=run/f"{j+1:03}.json"
    keys=[N] if j<384 else [F,N]
    if not path.exists():
        a={k:evaluate(models[k],c[3]) for k in keys}
        tmp=path.with_suffix(".tmp")
        tmp.write_text(json.dumps([c,a],ensure_ascii=False,allow_nan=False))
        tmp.replace(path)
        done+=len(keys)
    case,a=json.loads(path.read_text())
    assert case==c and set(a)==set(keys)
    assert all(len(b["eos"])==len(b["turns"])>=1 for b in a.values())
    if j<384: a[F]=old[j][1][F]
    if 64<=j<384: a[N]["score"]=score(meta[j-64],a[N])
    if j in G:
        for k in (F,N): a[k]["math63"]=audit(G[j],a[k])
    rows.append([c,a])
    if j in (54,57):
        print("Case",j+1,"GT",c[3]["gt"])
        for k in (F,N):
            b=a[k]
            print(k,b["math63"],repr(b["turns"][-1])[:100])
    if j==0 or (j+1)%24==0:
        print(f"Progress {j+1}/504 | generated {done} | elapsed {(time.monotonic()-start)/60:.1f} min")

assert len(rows)==504 and sum(len(a) for c,a in rows)==1008
def compare(label,ids,check):
    u,v=({j for j in ids if check(rows[j][1][k])} for k in (F,N))
    print(label,"Full",len(u),"Multi",len(v),"/",len(ids),"gained",len(v-u),"lost",len(u-v))
    return len(u)

print("=== Strict math by target count ===")
for cat in ("math1","mathN","multi1","multi2","multi3"):
    ids=[j for j in G if cases[j][0]==cat]
    assert len(ids)==(8 if cat.startswith("math") else 40)
    orig=compare(cat,ids,lambda b:b["math63"]["strict"])
    if cat.startswith("math"): assert orig==(6 if cat=="math1" else 0)
    for k in (F,N):
        z=[rows[j][1][k]["math63"] for j in ids]
        print(k,"all observed",sum(all(t["observed"]) for t in z),
              "partial reward",sum(0<t["reward"]<3 for t in z))
for i in range(3):
    ids=[j for j in range(384,504) if len(G[j])>i]
    compare("Observed target "+str(i+1),ids,lambda b:b["math63"]["observed"][i])

print("=== Step 61 regression ===")
for name in (M,"unit_converter","copy"):
    ids=[i for i,m in enumerate(meta,64) if (m["call"] or {}).get("name","copy")==name]
    key="copy_pass" if name=="copy" else "strict"
    compare(name,ids,lambda b:b["score"][key])
    if name=="copy": compare("Copy no call",ids,lambda b:not b["attempt"])
compare("Chat no call",range(16),lambda b:not b["attempt"])
compare("Frozen legacy chain",range(16,64),lambda b:b["chain"])
for k in (F,N):
    wins=Counter(m["id"] for j,m in enumerate(meta,64)
                 if m["call"] and rows[j][1][k]["score"]["strict"])
    print(k,"tools strict in both orders",sum(n==2 for n in wins.values()),"/128")
'''+part('out=run/"answers.jsonl"','print("STEP 55 COMPLETE')+r'''
print("STEP 66 COMPLETE | 504 inputs | 1008 trajectories | 384 reused")
'''
compile(code,"eval66","exec")
script=head+code+"\nPY\nP16V\n"
for sh in (script,script.split("<<'P16V'",1)[1].split("\n",1)[1].split("\nP16V\n")[0]):
    subprocess.run(["bash","-n"],input=sh,text=True,check=True)
with open(sys.argv[1],"x") as f: f.write(script)
print("Step 55 SHA256, Bash and Python syntax PASS")
