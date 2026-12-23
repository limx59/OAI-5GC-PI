from pathlib import Path
import hashlib,sys,subprocess
p=(Path(__import__("os").environ["MINIMIND_LEGACY_SOURCE_ROOT"]) / 'agent85_C3kObTI5/85-agentic-he-regression.sh').absolute()
assert p.is_file() and not p.is_symlink() and not p.parent.is_symlink()
raw=p.read_bytes()
h=hashlib.sha256(raw).hexdigest()
assert h.startswith("219885e90dc206b2")
assert h+"  "+str(p) in (p.parent/"scripts.sha256").read_text().splitlines()
print("Step 85 verified",h)
t=raw.decode()
def part(a,b):
    i=t.index(a)
    return t[i:t.index(b,i)]

s=t[:t.index('paths={N:actor')]
def change(a,b):
    global s
    assert s.count(a)==1,(a,s.count(a))
    s=s.replace(a,b)

change("agent_reg85_$1","agent_eval88_$1")
change("tail -40 eval.log","tail -60 eval.log")
change("sha256sum --strict -c - <<SUMS",'''export OLD85="$runs/agent_reg85_219885e90dc206b2"
export HE87="$runs/agent_he87_dre9yoG3"
for dir in "$OLD85" "$HE87"; do
  test -s "$dir/DONE"
  test "$(cat "$dir/exit.code")" = 0
done
sha256sum --strict -c - <<SUMS
549884a85211150fa50f54f8f989183efe8215dcbcd80b902feb7aa3ec57320e  $OLD85/answers.jsonl
5dd8581847f05a8d0bdbb7c94e1c57eb24f348f5421e37a5f0c34f69eb8a0e23  $HE87/report.json
07086e4f7ed72be7514c4b275eeb085ed50901605cd08cd0557be7841d006dbc  $HE87/rollouts.jsonl
7ea1c9c6445e35bf8bdda8ce7505b322d074d20c95c51bc3ccf6afc30a83f894  $HE87/out/HE_6_fp32.pth
0707df42d057ad650e9726c4f3ce82c45cf19717430e377c128b466f6dda5dc6  $HE87/out/HE_12_fp32.pth
e724756eb4b09e5ae1467d4792b79d7cf9328e76a0d7d71bf2e9283b310af0f6  $HE87/out/HE_24_fp32.pth
50aa61d958cf2a611fa3145a6de081377944ea91e21c3973e0952cbff2358b2d  $HE87/out/HE_final_fp32.pth''')
s+=r'''
import os
root=Path(os.environ["HE87"])
archive=list(map(json.loads,(Path(os.environ["OLD85"])/"answers.jsonl").open()))
assert len(cases)==584 and [c for c,a in archive]==cases
assert all(set(a)=={N,R} for c,a in archive)
rep=json.loads((root/"report.json").read_text())
train=list(map(json.loads,(root/"rollouts.jsonl").open()))
assert len(train)==128 and rep["updates"]==len(rep["steps"])==30
hist=Counter(sum(b["reward"]==3 for b in z["draws"]) for z in train)
assert hist[0]==47 and hist[4]==21 and sum(k*v for k,v in hist.items())==194
seen={e for z in train for e in z["gold"]}
assert len(seen)==256 and seen.isdisjoint(e for g in G.values() for e in g)
print("Train histogram",dict(sorted(hist.items())),"| exact math expression overlap 0")
paths={f"on{n}":root/"out"/f"HE_{label}_fp32.pth" for n,label in [(6,6),(12,12),(24,24),(30,"final")]}
names=tuple(paths)
arms=(N,R,*names)
assert torch.cuda.is_bf16_supported()
torch.backends.cuda.matmul.allow_tf32=False
print("New",names,"| FP32 parameters | BF16 autocast | greedy 3 x 256")
'''+part('models={}',"rows=[]")+r'''
for j,(c,a) in enumerate(archive):
    for b in a.values():
        if j in G: assert audit(G[j],b)==b["math63"]
        if 64<=j<384: assert score(meta[j-64],b)==b["score"]
print("Step 85 inputs 584/584 and baseline math/dev scores verified")
'''+part("rows=[]",'print("=== Replay1280 | HE')+part("def repeated(","for cat in (")
change("done+=2","done+=len(names)")
change("rows.append([c,a])","rows.append([c,{**archive[j][1],**a}])")
s+=r'''
print("=== Greedy counts |",*arms,"===")
def vals(ids,fn):
    return [sum(fn(j,rows[j][1][k]) for j in ids) for k in arms]
def show(label,ids,fn,paired=False):
    print(label,*vals(ids,fn),"/",len(ids))
    if paired:
        wins=[{j for j in ids if fn(j,rows[j][1][k])} for k in arms]
        for key,u in zip(arms[:2],wins[:2]):
            print("  vs",key,"gained/lost",*[f"{len(v-u)}/{len(u-v)}" for v in wins[2:]])

strict=lambda j,b:b["math63"]["strict"]
dual=[]
for cat in ("math1","mathN","multi1","multi2","multi3","dual84"):
    ids=[j for j in G if cases[j][0]==cat]
    assert len(ids)==(80 if cat=="dual84" else 8 if cat.startswith("math") else 40)
    if cat in ("multi2","dual84"): dual.extend(ids)
    show(cat+" strict",ids,strict,cat in ("multi2","dual84"))
    show("All observed",ids,lambda j,b:all(b["math63"]["observed"]))
    if cat in ("multi2","multi3","dual84"):
        show("Repeat",ids,repeated)
        show("Too few",ids,lambda j,b:len(b["trace"])<len(G[j]))
    if cat=="multi3":
        print("Distinct hits",*vals(ids,lambda j,b:sum(b["math63"]["observed"])),"/ 120")
        show("Third observed",ids,lambda j,b:b["math63"]["observed"][2])
assert len(dual)==len({tuple(G[j]) for j in dual})==120
show("Dual combined strict",dual,strict,True)
for pos in (0,1):
    sub=[j for j in dual if [t["function"]["name"] for t in cases[j][3]["tools"]].index(M)==pos]
    show(f"Dual position {pos+1}",sub,strict)
def valid_chain(j,b):
    u=b["turns"]
    return reward(G[j],u[:-1]+["\n".join(map(str,G[j].values()))],b["eos"],b["trace"])==3
show("Dual valid chain",dual,valid_chain)
show("Dual final errors",dual,lambda j,b:valid_chain(j,b) and not strict(j,b))
print("=== Regression |",*arms,"===")
passed=lambda j,b:b["score"].get("strict",b["score"].get("copy_pass"))
for name in (M,"unit_converter","copy"):
    ids=[j for j,m in enumerate(meta,64) if (m["call"] or {}).get("name","copy")==name]
    show(name,ids,passed,name=="unit_converter")
    if name=="unit_converter":
        show("Correct unit result",ids,lambda j,b:b["score"]["result"])
        show("Pass on cases 140/202/246",[139,201,245],passed)
    if name=="copy": show("Copy no call",ids,lambda j,b:not b["attempt"])
show("Old dev",range(64,384),passed,True)
show("Chat no call",range(16),lambda j,b:not b["attempt"])
show("Legacy chain",range(16,64),lambda j,b:b["chain"])
def pairs(k):
    wins=Counter(m["id"] for j,m in enumerate(meta,64) if m["call"] and rows[j][1][k]["score"]["strict"])
    return sum(v==2 for v in wins.values())
print("Both tool orders",*map(pairs,arms),"/ 128")
assert all(set(a)==set(arms) for c,a in rows)
'''+t[t.index('out=run/"answers.jsonl"'):]
change("STEP 85 COMPLETE | 504 + 80 inputs | 1168 trajectories","STEP 88 COMPLETE | 584 inputs | 2336 new + 1168 reused")
remote=s.split("<<'P16V'",1)[1].split("\n",1)[1].split("\nP16V\n")[0]
for sh in (s,remote):
    subprocess.run(["bash","-n"],input=sh,text=True,check=True)
compile(remote.split("<<'EVAL'",1)[1].split("\n",1)[1].split("\nEVAL\n",1)[0],"eval88","exec")
assert not any(x in s for x in ("optimizer.step(","torch.save(",".half()","do_sample=True"))
with open(sys.argv[1],"x") as f: f.write(s)
print("Bash and Python syntax PASS")
