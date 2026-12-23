import hashlib,subprocess,sys
from pathlib import Path

p=(Path(__import__("os").environ["MINIMIND_LEGACY_SOURCE_ROOT"]) / 'agent59_V1sGtBQW/59-eval-tool-match640.sh').absolute()
assert p.is_file() and not p.is_symlink()
raw=p.read_bytes()
h=hashlib.sha256(raw).hexdigest()
assert h.startswith("decd9fbce5cc7e2b")
assert h+"  "+str(p) in (p.parent/"scripts.sha256").read_text().splitlines()
print("Step 59 verified",h)
s=raw.decode()

def change(a,b,n=1):
    global s
    assert s.count(a)==n,(a,s.count(a))
    s=s.replace(a,b)

change("tool_eval59_","tool_eval61_")
i=s.index("export PYTHONPATH=")
s=s[:i]+r'''
full="$runs/tool_sft_full3072_wRT8k5Ny"
actor="$full/out/tool_sft_full3072_768.pth"
export REF59="$runs/tool_eval59_decd9fbce5cc7e2b_2ac01f073d8a/answers.jsonl"
test -s "$full/DONE"
test "$(cat "$full/exit.code")" = 0
sha256sum --strict -c - <<SUM61
6b13ca28701295fae852c7abcff6b8c2354f88aa92df8e193b221d77a9727ca9  $actor
b85a99f2caacf018d1007dce0836408c44ea7d7d2df433b82830a030addd5be9  $REF59
SUM61
'''+s[i:]

change("Match640","Full3072",8)
change('archive=("SFT2","Pilot640","Pair640")',
       'archive=("SFT2","Pilot640","Pair640","Match640")')
change('os.environ["REF57"]','os.environ["REF59"]')
change("Step 57","Step 59",3)
change("1152/1152","1536/1536")
change("STEP 59 COMPLETE | 384 inputs | 1536 trajectories | 1152 reused",
       "STEP 61 COMPLETE | 384 inputs | 1920 trajectories | 1536 reused")

i=s.index("assert sum(len(a) for _,a in rows)==1536")
j=s.index('    print("=== Full3072 vs"',i)
s=s[:i]+r'''
assert len(rows)==384 and all(set(a)==set(models) for c,a in rows)
assert sum(len(a) for _,a in rows)==1920
assert [len(results["Match640"][t]) for t in
        ("strict","copy","tool_both","joint","joint_both")]==[149,4,62,1,0]

print("=== Stability and frozen regression ===")
for k in models:
    z=results[k]
    copies=Counter(meta[j]["group"] for j in z["copy"])
    z["copy_both"]={g for g,n in copies.items() if n==2}
    assert z["joint_both"]<=z["copy_both"]
    z["frozen_chain"]={i for i,(c,a) in enumerate(rows[:64],1)
                       if c[0]!="chat" and a[k]["chain"]}
    print(k,"tool_both",len(z["tool_both"]),"/128",
          "copy_both",len(z["copy_both"]),"/32",
          "joint_both",len(z["joint_both"]),"/32",
          "frozen_chain",sorted(z["frozen_chain"]))

for ref in archive:
'''+s[j:]

change('if i==30 or b["chain"]:', 'if i in (30,55) or b["chain"]:')
assert all(t in s for t in ('paths={"Full3072":sys.argv[2]}',
    'models=archive+("Full3072",)','set(a)=={"Full3072"}',
    'flock -n','A.rollout_single','A.execute_tool','trace.clear',
    'def score(','max_new_tokens=256','do_sample=False'))

def block(t):
    return s.split("<<'"+t+"'",1)[1].split("\n",1)[1].split("\n"+t+"\n",1)[0]

for code in (s,block("P16V")):
    subprocess.run(["bash","-n"],input=code,text=True,check=True)
compile(block("PY"),"eval61","exec")
with open(sys.argv[1],"x") as f: f.write(s)
print("Bash and Python syntax PASS")
