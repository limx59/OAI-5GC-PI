import hashlib,re,sys,subprocess
from pathlib import Path

p=(Path(__import__("os").environ["MINIMIND_LEGACY_SOURCE_ROOT"]) / 'agent55_qbcg8Bqp/55-eval-tool-pilot640.sh').absolute()

assert p.is_file() and not p.is_symlink()

raw=p.read_bytes()
h=hashlib.sha256(raw).hexdigest()

assert h.startswith("5822c33d81b640d6")
assert h+"  "+str(p) in (p.parent/"scripts.sha256").read_text().splitlines()

print("Step 55 verified",h)

s=raw.decode()

assert s.count("tool_eval55_")==1

s=s.replace("tool_eval55_","tool_eval57_")

i=s.index("export PYTHONPATH=")

s=s[:i]+r'''
pair="$runs/tool_sft_pair640_DMQtcu3y"

actor="$pair/out/tool_sft_pair640_768.pth"

export REF55="$runs/tool_eval55_5822c33d81b640d6_2ac01f073d8a/answers.jsonl"

test -s "$pair/DONE"

test "$(cat "$pair/exit.code")" = 0

sha256sum --strict -c - <<SUM57
cafa22435f2b2ef8a29c20e095458f3f527b38eba4e896e5387aa7a06ee145e0  $actor
abec0850ecb2b3ced110a8a99f262bcf52490974291cd63a559b592f111a8f7a  $REF55
SUM57
'''+s[i:]

def at(name):
    m,=re.finditer(r"(?m)^"+name+r"\s*=",s)
    return m.start()

first,models,diff,out=map(at,("paths","models","diff","out"))

assert first<models<diff<out

before=r'''
import os

prior=list(map(json.loads,open(os.environ["REF55"])))

assert [c for c,a in prior]==cases
assert all(set(a)=={"SFT2","Pilot640"} for c,a in prior)

paths={"Pair640":sys.argv[2]}

print("Step 55 inputs matched 384/384 | Generate Pair640 only")
'''

merge=r'''
assert len(rows)==384

for (c,a),(ref,base) in zip(rows,prior,strict=True):
    assert c==ref and set(a)=={"Pair640"}
    a.update(copy.deepcopy(base))

models=("SFT2","Pilot640","Pair640")
'''

report=r'''
for (_,a),(_,base) in zip(rows,prior,strict=True):
    assert all(a[k]==base[k] for k in base),"Step 55 rescore mismatch"

print("Step 55 archived trajectories and scores verified 768/768")

results={}

for k in models:

    tool={}
    ctrl={}
    wins=set()
    correct=set()
    bins=defaultdict(Counter)
    counts=Counter()

    for j,(m,(_,a)) in enumerate(zip(meta,rows[64:],strict=True)):

        b=a[k]
        z=b["score"]
        g=m["group"]
        order=tuple(m["order"])
        lang="EN" if m["prompt"].isascii() else "ZH"

        if m["call"]:

            args=m["call"]["arguments"]

            if "expression" in args:
                text=args["expression"]
                label="math"
            else:
                text=str(args["value"])+" "+args["from_unit"]
                label="from_"+args["from_unit"]

            tool[g,text,order]=z["strict"]

            counts["tool_no_tag"]+=int(not b["attempt"])

            if z["strict"]:
                wins.add(j)

            ok=z["strict"]

        else:

            text=m["answer"]

            ctrl[g,text,order]=z["copy_pass"]

            label="copy_unit" if "meters" in text else "copy_math"

            counts["copy_tag"]+=int(b["attempt"])
            counts["copy_parsed"]+=int(bool(b["trace"]))

            if z["copy_pass"]:
                correct.add(j)

            ok=z["copy_pass"]

        bins[label,lang].update(n=1,passed=int(ok))

    assert len(tool)==256
    assert len(ctrl)==64
    assert ctrl.keys()<=tool.keys()

    joint={t for t in ctrl if ctrl[t] and tool[t]}

    groups=Counter(t[0] for t in ctrl)

    assert len(groups)==32 and set(groups.values())=={2}

    both={
        g for g,n in Counter(t[0] for t in joint).items()
        if n==2
    }

    results[k]=dict(
        strict=wins,
        copy=correct,
        tool_both=success[k],
        joint=joint,
        joint_both=both
    )

    print(k,dict(counts),{key:len(v) for key,v in results[k].items()})

    print(" ".join(
        f"{t}-{l} {v['passed']}/{v['n']}"
        for (t,l),v in sorted(bins.items())
    ))

    math16=[
        a[k] for c,a in rows[:64]
        if c[0].startswith("math")
    ]

    assert len(math16)==16

    print("Frozen math first calculator",sum(
        bool(b["trace"]) and b["trace"][0]["name"]=="calculate_math"
        for b in math16
    ),"/16")

assert [len(x) for x in results["Pilot640"].values()]==[148,11,61,9,2]

print("=== Pair640 vs Pilot640 ===")

for metric,B in results["Pair640"].items():

    P=results["Pilot640"][metric]

    print(metric,
          "gained",len(B-P),
          "lost",len(P-B),
          "retained",len(P&B))

for i,(c,a) in enumerate(rows[:64],1):

    b=a["Pair640"]

    if i==30 or b["chain"]:
        print("Frozen",i,
              "GT",c[3]["gt"],
              "trace",repr(b["trace"])[:300],
              "final",repr(b["turns"][-1])[:120])
'''

cut,=re.finditer(r"(?m)^a,\s*b\s*=\s*success\[",s)

s=s[:first]+before+s[models:diff]+merge+s[diff:cut.start()]+report+s[out:]

s=s.replace(
    "STEP 55 COMPLETE | 384 inputs | 768 trajectories",
    "STEP 57 COMPLETE | 384 inputs | 1152 trajectories | 768 reused"
)

assert all(t in s for t in (
    "STEP 57 COMPLETE",
    "A.execute_tool",
    "A.rollout_single",
    "trace.clear",
    "flock -n"
))

def block(t):
    return s.split("<<'"+t+"'",1)[1].split("\n",1)[1].split("\n"+t+"\n",1)[0]

for code in (s,block("P16V")):
    subprocess.run(["bash","-n"],input=code,text=True,check=True)

compile(block("PY"),"eval57","exec")

with open(sys.argv[1],"x") as f:
    f.write(s)

print("Bash and Python syntax PASS")
