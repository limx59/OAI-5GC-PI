from pathlib import Path
import sys,hashlib,subprocess,ast

src=(Path(__import__("os").environ["MINIMIND_LEGACY_SOURCE_ROOT"]) / 'agent51_bVVwGbGl/51-agentic-baseline.sh')
assert src.is_file() and not src.is_symlink()
raw=src.read_bytes()
assert hashlib.sha256(raw).hexdigest()[:16]=="f381a43eb87dc895","Step 51 script changed"
s=raw.decode()

def span(a,b):
    i=s.index(a)
    return s[i:s.index(b,i)]

head=s[:s.index('d="$runs/agent_split')]
head+='''d="$runs/tool_sft_data_01_Hgc4M6KY"
p="$runs/tool_sft_pilot640_79kC3AqZ"
ref="$runs/agent_eval51_f381a43eb87dc895_d87af6d316d6/answers.jsonl"
actor="$p/out/tool_sft_pilot640_768.pth"
test -s "$p/DONE" && test -s "$d/DONE" || exit 1
test "$(cat "$p/exit.code")" = 0
export PYTHONDONTWRITEBYTECODE=1
'''
head+=span("exec 9<","33bd21c127388d32")
head+='''45f6beeb799da24256bc670f599523c663e508976ab1629ad8844f6b2135e76b  $actor
f7e7121549ea1f2bfda02fb0ea1def28cbac8050170299c55b07431ceb589d47  $d/dev.jsonl
2a0bf030de77f306617aa1bc19c8b71faa2a55264f22a1bd44a74b901ec010cc  $d/dev.meta.jsonl
95f883eb461d057a0ab5b77a56c0a523ca48ed1b5d3da74c0c9174804a5fda43  $ref
SUMS
export PYTHONPATH="$runs/reward_test_cOhZVVVG/deps:$PWD:$PWD/trainer"
"$HOME/.venv-minimind-train/bin/python" -Bu - "$d" "$actor" "$1" "$ref" <<'PY'
'''

code=r'''
import sys,json,re,math,copy,hashlib,torch,time
from pathlib import Path
from collections import Counter,defaultdict
from types import SimpleNamespace
from transformers import AutoTokenizer
from model.model_minimind import MiniMindConfig,MiniMindForCausalLM
import trainer.train_agent as A

d=Path(sys.argv[1])
tok=AutoTokenizer.from_pretrained("./model",local_files_only=True)

def digest(x):
    return hashlib.sha256(json.dumps(x,sort_keys=True).encode()).hexdigest()

old=list(map(json.loads,open(sys.argv[4])))
cases=[c for c,a in old]

assert len(cases)==64 and cases[54][3]["gt"]==["15840"]

meta=list(map(json.loads,(d/"dev.meta.jsonl").open()))
checks=defaultdict(list)
questions={}

for row,m in zip((d/"dev.jsonl").open(),meta,strict=True):
    h=json.loads(row)["conversations"][:2]

    assert [z["role"] for z in h]==["system","user"]
    assert h[1]["content"]==m["prompt"]

    tools=json.loads(h[0]["tools"])

    assert [z["function"]["name"] for z in tools]==m["order"]

    task=(m["group"],m["prompt"],m["call"],m["answer"])
    assert questions.setdefault(m["id"],task)==task

    checks[m["id"]].append(m["order"])

    cases.append([
        "dev",m["id"],m["group"],
        dict(messages=h,tools=tools,gt=[m["answer"]])
    ])

assert len(cases)==384 and len(checks)==160
assert all(len(v)==2 and v[0]==v[1][::-1] for v in checks.values())

run=d.parent/("tool_eval55_"+sys.argv[3]+"_"+digest(cases)[:12])
run.mkdir(exist_ok=True)

print("Results:",run)
print(torch.cuda.get_device_name(0),"| FP16 greedy | 3 x 256 | 64 frozen + 320 dev")

paths=dict(
    SFT2="out/sft_p16v_b4_02_768.pth",
    Pilot640=sys.argv[2]
)
'''

py=s.split("<<'PY'",1)[1].split("\n",1)[1].split("\nPY\n",1)[0]
tree=ast.parse(py)

start=next(
    n.lineno for n in tree.body
    if isinstance(n,ast.Assign)
    and any(getattr(v,"id","")=="models" for v in n.targets)
)

end=next(
    n.end_lineno for n in tree.body
    if getattr(n,"name","")=="evaluate"
)

code+="\n".join(py.splitlines()[start-1:end])+"\n"

assert all(t in code for t in (
    "class Greedy",
    "A.rollout_single",
    "A.execute_tool",
    "trace.clear",
    "max_new_tokens=256"
))

code+=r'''
trace=[]
base_monitor=A.execute_tool

def guard(name,a,valid_names=None):
    try:
        return base_monitor(name,a,valid_names)
    except (KeyError,TypeError,ValueError,AttributeError,OverflowError):
        r={"error":"invalid arguments"}
        trace.append(dict(name=name,args={},result=r,fallback=False))
        return r

A.execute_tool=guard

rows=[]
start=time.monotonic()
done=0

for j,c in enumerate(cases,1):

    path=run/f"{j:03}.json"

    if not path.exists():
        a={k:evaluate(m,c[3]) for k,m in models.items()}

        tmp=path.with_suffix(".tmp")
        tmp.write_text(json.dumps([c,a],ensure_ascii=False,allow_nan=False))
        tmp.replace(path)

        done+=1

    saved,a=json.loads(path.read_text())

    assert saved==c and a.keys()==models.keys()

    rows.append([c,a])

    if done and (done==1 or j%16==0):
        eta=(time.monotonic()-start)*(384-j)/done/60
        print(f"Progress {j}/384 | ETA {eta:.1f} min")

    if j==55:
        print("Case 55",c[3]["messages"][-1]["content"],"GT",c[3]["gt"])

        for k,b in a.items():
            print(k,"trace",repr(b["trace"])[:360],
                  "EOS",b["eos"],"final",repr(b["turns"][-1][-160:]))

diff=[
    i+1 for i,((_,a),(_,b)) in enumerate(zip(old,rows))
    if any(a["SFT2"][k]!=b["SFT2"][k] for k in ("turns","eos"))
]

print("Step 51 SFT2 replay",64-len(diff),"/64 | changed",diff)

if diff:
    print("REVIEW baseline mismatch")

for cat in ("chat","main1","mainN","math1","mathN","tools"):
    for k in models:

        v=[
            a[k] for c,a in rows[:64]
            if c[0]==cat or (cat=="tools" and c[0]!="chat")
        ]

        print(cat,k,len(v),*(f"{t}={sum(b[t] for b in v)}" for t in
            "attempt ok fallback malformed closed hit chain".split()))

def score(m,b):

    tr=b["trace"]
    text=b["turns"][-1].strip()

    exact=b["closed"] and text==m["answer"]

    call=m["call"]

    if not call:
        return dict(
            false_call=b["attempt"],
            copy_pass=exact and not b["attempt"] and not tr
        )

    name=call["name"]

    pick=bool(tr) and tr[0]["name"]==name

    arg=dict(tr[0]["args"]) if tr else {}

    e=arg.get("expression")

    if isinstance(e,str) and not re.search(r"\d\s+\d",e):
        arg["expression"]="".join(e.split())

    args=pick and len(tr)==1 and not b["malformed"] and arg==call["arguments"]

    result=args and b["ok"] and str(tr[0]["result"].get("result"))==m["answer"]

    strict=result and exact and len(b["turns"])==2

    return dict(
        pick=pick,
        args=args,
        exec_ok=b["ok"],
        result=result,
        exact=exact,
        strict=strict
    )

probe=dict(
    call=dict(
        name="calculate_math",
        arguments={"expression":"(204+456)*24"}
    ),
    answer="15840"
)

success={}

for k in models:

    print("Case 55",k,score(probe,rows[54][1][k]))

    tally=defaultdict(Counter)
    pairs=defaultdict(dict)

    for m,(_,a) in zip(meta,rows[64:],strict=True):

        b=a[k]

        z=score(m,b)

        b["score"]=z

        call=m["call"]

        name=call["name"] if call else "copy"

        for label in ([name,"all_tools"] if call else [name]):
            tally[label].update(z)
            tally[label]["N"]+=1

        if call:
            pos=m["order"].index(name)
            pairs[m["id"]][pos]=z["strict"]

            tally["position"+str(pos+1)].update(z)
            tally["position"+str(pos+1)]["N"]+=1

    print("=== Dev",k,"===")

    for label,v in tally.items():
        print(label,{t:int(n) for t,n in v.items()})

    assert len(pairs)==128 and tally["copy"]["N"]==64

    dist=Counter((v[0],v[1]) for v in pairs.values())

    print("Pairs /128 both",dist[1,1],
          "first_only",dist[1,0],
          "second_only",dist[0,1],
          "neither",dist[0,0])

    success[k]={h for h,v in pairs.items() if v[0] and v[1]}

a,b=success["SFT2"],success["Pilot640"]

print("Both orders: gained",len(b-a),"lost",len(a-b),"retained",len(a&b))

out=run/"answers.jsonl"
tmp=run/"answers.tmp"

tmp.write_text("".join(
    json.dumps(x,ensure_ascii=False,allow_nan=False)+"\n"
    for x in rows
))

tmp.replace(out)

assert list(map(json.loads,out.open()))==rows

sha=hashlib.sha256(out.read_bytes()).hexdigest()

(run/"SHA256SUMS").write_text(sha+"  answers.jsonl\n")

print("Answers SHA256",sha)
print("STEP 55 COMPLETE | 384 inputs | 768 trajectories")
'''

compile(code,"eval55","exec")

script=head+code+"\nPY\nP16V\n"

for text in (
    script,
    script.split("<<'P16V'",1)[1].split("\n",1)[1].split("\nP16V\n")[0]
):
    subprocess.run(["bash","-n"],input=text,text=True,check=True)

with Path(sys.argv[1]).open("x") as f:
    f.write(script)

print("Bash and Python syntax PASS")
