import hashlib,subprocess,sys
from pathlib import Path
p=(Path(__import__("os").environ["MINIMIND_LEGACY_SOURCE_ROOT"]) / 'agent72_I5jDacXX/72-agentic-pilot32.sh').absolute()
assert p.is_file() and not p.is_symlink() and not p.parent.is_symlink()
raw=p.read_bytes()
h=hashlib.sha256(raw).hexdigest()
assert h=="e6c19eefc38724fc19a5098901e5d58e84bf1fb5d6e738fd605f4f8a1e3ef47e"
assert h+"  "+str(p) in (p.parent/"scripts.sha256").read_text().splitlines()
print("Step 72 verified",h)
t=raw.decode()
def part(a,b):
    i=t.index(a)
    return t[i:t.index(b,i)]

s=t[:t.index('archive="$runs/')].replace("pilot.log","eval.log")
s+=part("exec 9<","sha256sum --strict -c - <<SUMS")+r'''
v="$runs/agent_valid84_nA4hyWJx"
test -s "$v/DONE"
test "$(cat "$v/exit.code")" = 0
sha256sum --strict -c - <<SUMS
649f0009a05786ddb903b5bdc9377d66090b72db45af1223b6042158b398c35b  $v/HE_fp32.pth
b3ae9d3a6f8044a8b5d5a14668d0cb7a3ad2bb043093e637b40ae01bbbbb52ae  $v/cohort.jsonl
2a0bf030de77f306617aa1bc19c8b71faa2a55264f22a1bd44a74b901ec010cc  $s/dev.meta.jsonl
5f9e4365bab233590be31946bf15a458aff5be66df2bc5eac58a3c878ce076a6  $d/math-dev.jsonl
'''+part("e0f26eaff2cb4774","19a93b5d4ee18f0b")+r'''SUMS
run="$runs/agent_reg85_$1"
[[ ! -L "$run" ]]
mkdir -p "$run"
echo "P16v run: $run"
if [[ -s "$run/DONE" ]]; then
  cd "$run"
  sha256sum --strict -c SHA256SUMS
  tail -40 eval.log
  cat DONE
  exit 0
fi
trap 'echo "$?" > "$run/exit.code"' EXIT
export PYTHONPATH="$rw:$runs/reward_test_cOhZVVVG/deps:$PWD:$PWD/trainer"
"$HOME/.venv-minimind-train/bin/python" -Bu - "$run" "$ref" "$s/dev.meta.jsonl" "$actor" "$v" "$d" <<'EVAL' 2>&1 | tee "$run/eval.log"
'''+part("import sys,json,re,math,copy,hashlib,torch,time","paths={R:").replace("map(Path,sys.argv[1:])","map(Path,sys.argv[1:4])")+r'''
from dataset.lm_dataset import AgentRLDataset
actor,v,d=map(Path,sys.argv[4:])
cohort=list(map(json.loads,(v/"cohort.jsonl").open()))
assert len(cohort)==len({z["line"] for z in cohort})==80
ds=AgentRLDataset(str(d/"math-dev.jsonl"),tok)
for z in cohort:
    x=ds[z["line"]-1]
    assert x["messages"][-1]["content"]==z["prompt"] and x["tools"]==z["tools"]
    g=gold(z["prompt"],x["gt"],x["tools"])
    assert len(g)==2 and list(g.items())==list(z["gold"].items())
    G[len(cases)]=g
    cases.append(["dual84",str(z["line"]),z["line"],x])
R="HE"
names=(N,R)
paths={N:actor,R:v/"HE_fp32.pth"}
assert torch.cuda.is_bf16_supported()
torch.backends.cuda.matmul.allow_tf32=False
print("Replay1280 vs HE | FP32 parameters | BF16 autocast | greedy 3 x 256")
'''+part("models={}","rows=[]").replace("m.eval().half().cuda()","m.float().eval().cuda()")+r'''
assert all(p.dtype==torch.float32 for net in models.values() for p in net.parameters())
rows=[]
start=time.monotonic()
done=0
for j,c in enumerate(cases):
    path=run/f"{j+1:03}.json"
    if not path.exists():
        with torch.autocast("cuda",dtype=torch.bfloat16):
            a={k:evaluate(models[k],copy.deepcopy(c[3])) for k in names}
        body=json.dumps([c,a],ensure_ascii=False,allow_nan=False)
        tmp=path.with_suffix(".tmp")
        tmp.write_text(hashlib.sha256(body.encode()).hexdigest()+"\n"+body)
        tmp.replace(path)
        done+=2
    h,body=path.read_text().split("\n",1)
    assert h==hashlib.sha256(body.encode()).hexdigest(),path
    case,a=json.loads(body)
    assert case==c and set(a)==set(names)
    for b in a.values():
        assert 1<=len(b["turns"])==len(b["eos"])<=3
        if j in G: b["math63"]=audit(G[j],b)
        if 64<=j<384: b["score"]=score(meta[j-64],b)
    rows.append([c,a])
    if j==0 or (j+1)%24==0 or j==583:
        print(f"Progress {j+1}/584 | generated {done} | {(time.monotonic()-start)/60:.1f} min")
assert len(rows)==584
print("=== Replay1280 | HE | paired greedy ===")
def compare(label,ids,check,error=False):
    u,v=({j for j in ids if check(j,rows[j][1][k])} for k in names)
    up,down=("new errors","fixed") if error else ("gained","lost")
    print(label,len(u),len(v),"/",len(ids),up,len(v-u),down,len(u-v))
    return u,v

'''+part("def repeated(","print(\"=== Full3072")+r'''
for cat in ("math1","mathN","multi1","multi2","multi3","dual84"):
    ids=[j for j in G if cases[j][0]==cat]
    assert len(ids)==(80 if cat=="dual84" else 8 if cat.startswith("math") else 40)
    compare(cat+" strict",ids,lambda j,b:b["math63"]["strict"])
    compare("All observed",ids,lambda j,b:all(b["math63"]["observed"]))
    if cat in ("multi2","multi3","dual84"):
        compare("Repeated target",ids,repeated,True)
        compare("Too few calls",ids,lambda j,b:len(b["trace"])<len(G[j]),True)
print("=== Old skills | Replay1280 | HE ===")
for name in (M,"unit_converter","copy"):
    ids=[j for j,m in enumerate(meta,64) if (m["call"] or {}).get("name","copy")==name]
    key="copy_pass" if name=="copy" else "strict"
    u,v=compare(name,ids,lambda j,b:b["score"][key])
    if u-v: print("Lost case IDs",sorted(j+1 for j in u-v)[:20])
'''+part('    if name=="copy": compare("Copy no call"','out=run/"answers.jsonl"')+part('out=run/"answers.jsonl"','(run/"eval.sha256")')+r'''
print("Answers SHA256",sha)
EVAL
cd "$run"
sha256sum answers.jsonl eval.log | tee SHA256SUMS
sha256sum --strict -c SHA256SUMS
echo "STEP 85 COMPLETE | 504 + 80 inputs | 1168 trajectories | 0 updates" | tee DONE
P16V
'''
remote=s.split("<<'P16V'",1)[1].split("\n",1)[1].split("\nP16V\n")[0]
for sh in (s,remote):
    subprocess.run(["bash","-n"],input=sh,text=True,check=True)
compile(remote.split("<<'EVAL'",1)[1].split("\n",1)[1].split("\nEVAL\n",1)[0],"reg85","exec")
assert not any(x in s for x in ("optimizer.step(","torch.save(",".half()","do_sample=True"))
with open(sys.argv[1],"x") as f: f.write(s)
print("Bash and Python syntax PASS")
