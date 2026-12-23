#!/usr/bin/env bash
set -euo pipefail
umask 077
: "${MINIMIND_REPLAY_ROOT:?Set MINIMIND_REPLAY_ROOT to an external replay directory}"
test -d "$MINIMIND_REPLAY_ROOT"
test ! -L "$MINIMIND_REPLAY_ROOT"
MM_REPLAY_STAGE_DIR="$(realpath "$MINIMIND_REPLAY_ROOT")/agent61_vyHnuiR9"
test -d "$MM_REPLAY_STAGE_DIR"
test ! -L "$MM_REPLAY_STAGE_DIR"
export MM_REPLAY_STAGE_DIR
cd "$MM_REPLAY_STAGE_DIR"
echo "Historical replay: inputs and checkpoints must be prepared separately"
set -euo pipefail
umask 077
here=$MM_REPLAY_STAGE_DIR
tag=$(sha256sum "$0" | cut -c1-16)
bash -c \
  "bash -s -- $tag" <<'P16V' 2>&1 | tee -a "$here/eval.log"
set -euo pipefail
umask 077
export CUDA_VISIBLE_DEVICES=0 HF_HUB_OFFLINE=1 HF_DATASETS_OFFLINE=1
export TOKENIZERS_PARALLELISM=false LC_ALL=C.UTF-8
unset PYTHONOPTIMIZE RANK LOCAL_RANK WORLD_SIZE
cd "$HOME/minimind"
runs="$HOME/minimind-runs"
d="$runs/tool_sft_data_01_Hgc4M6KY"
p="$runs/tool_sft_pilot640_79kC3AqZ"
ref="$runs/agent_eval51_f381a43eb87dc895_d87af6d316d6/answers.jsonl"
actor="$p/out/tool_sft_pilot640_768.pth"
test -s "$p/DONE" && test -s "$d/DONE" || exit 1
test "$(cat "$p/exit.code")" = 0
export PYTHONDONTWRITEBYTECODE=1
exec 9<"$runs/train.lock"

flock -n 9 || { echo "GPU busy"; exit 1; }

test "$(git rev-parse HEAD)" = 96de8920ad12d888fb5c1c8ab4a42065f4c2ed98
git diff --quiet HEAD -- model trainer dataset/lm_dataset.py

sha256sum -c - <<SUMS
e0f26eaff2cb4774b3b97d0ff69315cc803fbdb3ac376f4d242a93d2622b7fc8  trainer/train_agent.py
cef5adbaec120d042599058fc309945f6d23c8cf3626b60fe13268e359b5eb36  out/sft_p16v_b4_02_768.pth
45f6beeb799da24256bc670f599523c663e508976ab1629ad8844f6b2135e76b  $actor
f7e7121549ea1f2bfda02fb0ea1def28cbac8050170299c55b07431ceb589d47  $d/dev.jsonl
2a0bf030de77f306617aa1bc19c8b71faa2a55264f22a1bd44a74b901ec010cc  $d/dev.meta.jsonl
95f883eb461d057a0ab5b77a56c0a523ca48ed1b5d3da74c0c9174804a5fda43  $ref
SUMS

pair="$runs/tool_sft_pair640_DMQtcu3y"

actor="$pair/out/tool_sft_pair640_768.pth"

export REF55="$runs/tool_eval55_5822c33d81b640d6_2ac01f073d8a/answers.jsonl"

test -s "$pair/DONE"

test "$(cat "$pair/exit.code")" = 0

sha256sum --strict -c - <<SUM57
cafa22435f2b2ef8a29c20e095458f3f527b38eba4e896e5387aa7a06ee145e0  $actor
abec0850ecb2b3ced110a8a99f262bcf52490974291cd63a559b592f111a8f7a  $REF55
SUM57

match="$runs/tool_sft_match640_7NQ6Uuqd"
actor="$match/out/tool_sft_match640_768.pth"
export REF57="$runs/tool_eval57_bf9995faa7f31e1c_2ac01f073d8a/answers.jsonl"
test -s "$match/DONE"
test "$(cat "$match/exit.code")" = 0
sha256sum --strict -c - <<SUM59
61cce9f8acc34aadf96b07725e7cbac014eb92285d2afa69317a2c5f2db458d9  $actor
1d428afc546c672571e6d7fbade8dfeafce81b1dde16c40ae2e5566a1a7f58ce  $REF57
SUM59

full="$runs/tool_sft_full3072_wRT8k5Ny"
actor="$full/out/tool_sft_full3072_768.pth"
export REF59="$runs/tool_eval59_decd9fbce5cc7e2b_2ac01f073d8a/answers.jsonl"
test -s "$full/DONE"
test "$(cat "$full/exit.code")" = 0
sha256sum --strict -c - <<SUM61
6b13ca28701295fae852c7abcff6b8c2354f88aa92df8e193b221d77a9727ca9  $actor
b85a99f2caacf018d1007dce0836408c44ea7d7d2df433b82830a030addd5be9  $REF59
SUM61
export PYTHONPATH="$runs/reward_test_cOhZVVVG/deps:$PWD:$PWD/trainer"
"$HOME/.venv-minimind-train/bin/python" -Bu - "$d" "$actor" "$1" "$ref" <<'PY'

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

run=d.parent/("tool_eval61_"+sys.argv[3]+"_"+digest(cases)[:12])
run.mkdir(exist_ok=True)

print("Results:",run)
print(torch.cuda.get_device_name(0),"| FP16 greedy | 3 x 256 | 64 frozen + 320 dev")


import os


import os
archive=("SFT2","Pilot640","Pair640","Match640")
prior=list(map(json.loads,open(os.environ["REF59"])))
assert len(prior)==384 and [c for c,a in prior]==cases
assert all(set(a)==set(archive) for c,a in prior)
paths={"Full3072":sys.argv[2]}
print("Step 59 inputs matched 384/384 | Generate Full3072 only")
models={}

for name,path in paths.items():
    m=MiniMindForCausalLM(MiniMindConfig(hidden_size=768,num_hidden_layers=8,use_moe=False))
    m.load_state_dict(torch.load(path,map_location="cpu",weights_only=True,mmap=True),strict=True)
    models[name]=m.eval().half().cuda()

class Greedy:
    def rollout(self,prompt_ids,attention_mask,max_new_tokens,**kw):
        y=self.m.generate(
            input_ids=prompt_ids,
            attention_mask=attention_mask,
            do_sample=False,
            max_new_tokens=max_new_tokens,
            repetition_penalty=1.0,
            eos_token_id=tok.eos_token_id,
            pad_token_id=tok.pad_token_id
        )

        a=y[:,prompt_ids.size(1):]
        ids=a[0].tolist()
        self.eos.append(bool(ids and ids[-1]==tok.eos_token_id))

        text=tok.decode(
            ids[:-1] if self.eos[-1] else ids,
            skip_special_tokens=False
        )

        return SimpleNamespace(
            completion_ids=a,
            completion_mask=torch.ones_like(a),
            per_token_logps=torch.zeros_like(a,dtype=torch.float32),
            completions=[text]
        )

original=A.execute_tool

def monitor(name,a,valid_names=None):
    fallback=False

    if name=="calculate_math":
        e=a.get("expression")

        if not isinstance(e,str) or not re.fullmatch(r"[0-9 .()+*/%-]{1,120}",e) or "**" in e:
            r={"error":"restricted expression"}
        else:
            r=original(name,a,valid_names)
    else:
        r=original(name,a,valid_names)

    if "error" not in r:
        if name=="calculate_math":
            try:
                fallback=not math.isfinite(float(r["result"]))
            except (ValueError,TypeError,OverflowError):
                fallback=True

        if name=="get_current_weather":
            fallback=a.get("location") not in A.WEATHER_DATA

        if name=="get_current_time":
            fallback=a.get("timezone","Asia/Shanghai") not in A.TIME_DATA

        if name=="unit_converter":
            fallback=(a["from_unit"]+"_"+a["to_unit"]).lower() not in A.UNIT_DATA

        if name=="get_exchange_rate":
            fallback=(a["from_currency"],a["to_currency"]) not in A.EXCHANGE_DATA

        if name=="translate_text":
            fallback=(a["text"],a["target_language"]) not in A.TRANSLATE_DATA

    try:
        json.dumps([a,r],allow_nan=False)
    except ValueError:
        a,r={},{"error":"nonfinite"}

    trace.append(dict(name=name,args=a,result=r,fallback=fallback))
    return r

A.execute_tool=monitor

spec={t["function"]["name"]:t["function"]["parameters"] for t in A.TOOLS}

def valid(raw):
    try:
        obj=json.loads(raw)
        p=spec[obj["name"]]
        a=obj.get("arguments",{})

        if isinstance(a,str):
            a=json.loads(a)

        if not isinstance(a,dict) or not set(p["required"])<=a.keys()<=p["properties"].keys():
            return False

        return all(
            isinstance(v,str) and v.strip()
            if p["properties"][k]["type"]=="string"
            else type(v) in (int,float) and math.isfinite(v)
            for k,v in a.items()
        )

    except (KeyError,ValueError,TypeError,OverflowError,RecursionError):
        return False

@torch.inference_mode()
def evaluate(m,x):
    engine=Greedy()
    engine.m=m
    engine.eos=[]
    trace.clear()

    result=A.rollout_single(
        engine,tok,copy.deepcopy(x["messages"]),x["tools"],
        max_turns=3,max_new_tokens=256,
        thinking_ratio=0,device="cuda"
    )

    turns,last=result[-2:]
    gt=x["gt"]
    text=turns[-1].split("</think>",1)[-1].strip()

    attempt=any(re.search(r"</?tool_call",s) for s in turns)

    raw=re.findall(r"<tool_call>(.*?)</tool_call>","\n".join(turns),re.S)

    malformed=not (
        len(raw)==len(trace)==sum(s.count("<tool_call") for s in turns)
        ==sum(s.count("</tool_call") for s in turns)
        and all(map(valid,raw))
    )

    fallback=any(c["fallback"] for c in trace)

    ok=bool(trace) and not malformed and not fallback and all(
        "error" not in c["result"] for c in trace
    )

    closed=bool(text) and not last and all(engine.eos) and not re.search(
        r"</?(tool_|think)|<\|im_",text
    )

    hit=bool(gt) and closed and len(A.validate_gt_in_text(text,gt))==len(gt)

    return dict(
        attempt=attempt,
        parsed=bool(trace),
        ok=ok,
        fallback=fallback,
        malformed=malformed,
        closed=closed,
        hit=hit,
        chain=hit and ok and len(trace)==len(gt),
        turns=turns,
        eos=engine.eos,
        trace=trace.copy()
    )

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



assert len(rows)==384
for (c,a),(ref,base) in zip(rows,prior,strict=True):
    assert c==ref and set(a)=={"Full3072"}
    a.update(copy.deepcopy(base))
models=archive+("Full3072",)
diff=[
    i+1 for i,((_,a),(_,b)) in enumerate(zip(old,rows))
    if any(a["SFT2"][k]!=b["SFT2"][k] for k in ("turns","eos"))
]

print("Step 51 SFT2 archive match",64-len(diff),"/64 | changed",diff)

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


for (_,a),(_,base) in zip(rows,prior,strict=True):
    assert all(a[k]==base[k] for k in base),"Step 59 rescore mismatch"

print("Step 59 archived trajectories and scores verified 1536/1536")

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


assert not diff
assert [len(results["Pair640"][t]) for t in
        ("strict","copy","tool_both","joint","joint_both")]==[80,61,25,16,4]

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
    print("=== Full3072 vs",ref,"===")
    for metric,B in results["Full3072"].items():
        P=results[ref][metric]
        print(metric,"gained",len(B-P),"lost",len(P-B),"retained",len(P&B))
    for name in ("calculate_math","unit_converter"):
        ids={j for j,m in enumerate(meta) if m["call"] and m["call"]["name"]==name}
        assert len(ids)==128
        B=results["Full3072"]["strict"]&ids
        P=results[ref]["strict"]&ids
        print(name,"gained",len(B-P),"lost",len(P-B),"retained",len(P&B))

for i,(c,a) in enumerate(rows[:64],1):
    b=a["Full3072"]
    if i in (30,55) or b["chain"]:
        print("Frozen",i,"GT",c[3]["gt"],"trace",repr(b["trace"])[:300],
              "final",repr(b["turns"][-1])[:120])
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
print("STEP 61 COMPLETE | 384 inputs | 1920 trajectories | 1536 reused")

PY
P16V
