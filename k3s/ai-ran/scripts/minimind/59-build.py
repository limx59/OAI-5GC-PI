import hashlib,re,subprocess,sys
from pathlib import Path

p=(Path(__import__("os").environ["MINIMIND_LEGACY_SOURCE_ROOT"]) / 'agent57_LQt7ZBgC/57-eval-tool-pair640.sh').absolute()
assert p.is_file() and not p.is_symlink()
raw=p.read_bytes()
h=hashlib.sha256(raw).hexdigest()
assert h.startswith("bf9995faa7f31e1c")
assert h+"  "+str(p) in (p.parent/"scripts.sha256").read_text().splitlines()
print("Step 57 verified",h)
s=raw.decode()

def at(pattern):
    m,=re.finditer("(?m)^"+pattern,s)
    return m.start()

def change(a,b):
    global s
    assert s.count(a)==1,a
    s=s.replace(a,b)

change("tool_eval57_","tool_eval59_")
i=at("export PYTHONPATH=")
s=s[:i]+r'''
match="$runs/tool_sft_match640_7NQ6Uuqd"
actor="$match/out/tool_sft_match640_768.pth"
export REF57="$runs/tool_eval57_bf9995faa7f31e1c_2ac01f073d8a/answers.jsonl"
test -s "$match/DONE"
test "$(cat "$match/exit.code")" = 0
sha256sum --strict -c - <<SUM59
61cce9f8acc34aadf96b07725e7cbac014eb92285d2afa69317a2c5f2db458d9  $actor
1d428afc546c672571e6d7fbade8dfeafce81b1dde16c40ae2e5566a1a7f58ce  $REF57
SUM59
'''+s[i:]

s=s[:at(r"prior\s*=")]+r'''
import os
archive=("SFT2","Pilot640","Pair640")
prior=list(map(json.loads,open(os.environ["REF57"])))
assert len(prior)==384 and [c for c,a in prior]==cases
assert all(set(a)==set(archive) for c,a in prior)
paths={"Match640":sys.argv[2]}
print("Step 57 inputs matched 384/384 | Generate Match640 only")
'''+s[at(r"models\s*=\s*\{"):]

s=s[:at(r"assert len\(rows\)\s*==\s*384")]+r'''
assert len(rows)==384
for (c,a),(ref,base) in zip(rows,prior,strict=True):
    assert c==ref and set(a)=={"Match640"}
    a.update(copy.deepcopy(base))
models=archive+("Match640",)
'''+s[at(r"diff\s*="):]

change("Step 51 SFT2 replay","Step 51 SFT2 archive match")
change("Step 55 rescore mismatch","Step 57 rescore mismatch")
change("Step 55 archived trajectories and scores verified 768/768",
       "Step 57 archived trajectories and scores verified 1152/1152")

s=s[:at(r'print\("=== Pair640 vs Pilot640')]+r'''
assert not diff
assert [len(results["Pair640"][t]) for t in
        ("strict","copy","tool_both","joint","joint_both")]==[80,61,25,16,4]
assert sum(len(a) for _,a in rows)==1536
for ref in ("Pilot640","Pair640"):
    print("=== Match640 vs",ref,"===")
    for metric,B in results["Match640"].items():
        P=results[ref][metric]
        print(metric,"gained",len(B-P),"lost",len(P-B),"retained",len(P&B))
    for name in ("calculate_math","unit_converter"):
        ids={j for j,m in enumerate(meta) if m["call"] and m["call"]["name"]==name}
        assert len(ids)==128
        B=results["Match640"]["strict"]&ids
        P=results[ref]["strict"]&ids
        print(name,"gained",len(B-P),"lost",len(P-B),"retained",len(P&B))

for i,(c,a) in enumerate(rows[:64],1):
    b=a["Match640"]
    if i==30 or b["chain"]:
        print("Frozen",i,"GT",c[3]["gt"],"trace",repr(b["trace"])[:300],
              "final",repr(b["turns"][-1])[:120])
'''+s[at(r"out\s*="):]

change("STEP 57 COMPLETE | 384 inputs | 1152 trajectories | 768 reused",
       "STEP 59 COMPLETE | 384 inputs | 1536 trajectories | 1152 reused")
assert all(x in s for x in ("flock -n","A.rollout_single","A.execute_tool",
                            "trace.clear","def score(","max_new_tokens=256"))
def block(t):
    return s.split("<<'"+t+"'",1)[1].split("\n",1)[1].split("\n"+t+"\n",1)[0]

for code in (s,block("P16V")):
    subprocess.run(["bash","-n"],input=code,text=True,check=True)
compile(block("PY"),"eval59","exec")
with open(sys.argv[1],"x") as f: f.write(s)
print("Bash and Python syntax PASS")
