#!/usr/bin/env bash
set -euo pipefail
umask 077
: "${MINIMIND_REPLAY_ROOT:?Set MINIMIND_REPLAY_ROOT to an external replay directory}"
test -d "$MINIMIND_REPLAY_ROOT"
test ! -L "$MINIMIND_REPLAY_ROOT"
MM_REPLAY_STAGE_DIR="$(realpath "$MINIMIND_REPLAY_ROOT")/agent92_J89fbvuX"
test -d "$MM_REPLAY_STAGE_DIR"
test ! -L "$MM_REPLAY_STAGE_DIR"
export MM_REPLAY_STAGE_DIR
cd "$MM_REPLAY_STAGE_DIR"
echo "Historical replay: inputs and checkpoints must be prepared separately"
set -euo pipefail
umask 077
here=$MM_REPLAY_STAGE_DIR
sha256sum --strict --quiet -c "$here/scripts.sha256"
tag=$(sha256sum "$0" | cut -c1-16)
bash -c \
  "bash -s -- $tag" <<'P16V' 2>&1 | tee -a "$here/eval.log"
set -euo pipefail
umask 077
export CUDA_VISIBLE_DEVICES=0 HF_HUB_OFFLINE=1 HF_DATASETS_OFFLINE=1
export TOKENIZERS_PARALLELISM=false PYTHONDONTWRITEBYTECODE=1 GIT_OPTIONAL_LOCKS=0 LC_ALL=C.UTF-8
unset PYTHONOPTIMIZE RANK WORLD_SIZE LOCAL_RANK
cd "$HOME/minimind"
runs="$HOME/minimind-runs"
rw="$runs/agent_reward63_j3AOEQZb"
d="$runs/agent_split_01_6Ira12KJ"
mc="$runs/multicall64_52eRxk1P"
s="$runs/tool_sft_data_01_Hgc4M6KY"
p="$runs/tool_sft_replay1280_aALX4sCS"
actor="$p/out/tool_sft_replay1280_768.pth"
ref="$runs/tool_eval68_9e19e54d909f130c_ae5bed16a102/answers.jsonl"
exec 9<"$runs/train.lock"
flock -n 9 || { echo "GPU busy"; exit 1; }
test -s "$p/DONE"
test "$(cat "$p/exit.code")" = 0
test "$(git rev-parse HEAD)" = 96de8920ad12d888fb5c1c8ab4a42065f4c2ed98
git diff --quiet HEAD -- model trainer dataset/lm_dataset.py

v="$runs/agent_valid84_nA4hyWJx"
test -s "$v/DONE"
test "$(cat "$v/exit.code")" = 0

export MIX91="$runs/agent_mix91_618d72a8da2ea8fb"
export OLD88="$runs/agent_eval88_fd521921e8368f3a"

for dir in "$MIX91" "$OLD88"; do
  [[ -d "$dir" && ! -L "$dir" ]]
  test -s "$dir/DONE"
  test "$(cat "$dir/exit.code")" = 0
done

echo "=== Verify Step 91 completed training ==="

sha256sum --strict -c - <<SUMS
3192f005c9fa51c446823a5d7c937feb438a00b08a05b360c437803a502b2313  $OLD88/answers.jsonl
4cfc2b7293ec787ee2172d8cf99b50e1bb2387610d8620161c36dc016476fde1  $MIX91/out/mix_128_fp32.pth
78fdb21c00c7eb036af5047e3973c066a29fc4cb2000ba12a83daacc9e9471b9  $MIX91/out/mix_32_fp32.pth
d84ecf161947520e60d849c28ba6090768fd724e9c76d8f28c8b6dd19616d1da  $MIX91/out/mix_64_fp32.pth
a91b50d1a69f39c6a22ee4194a10a7b7f04bc47ad04624bdb5958a2115b30d5d  $MIX91/out/mix_8_fp32.pth
9cb7c67357505dc1a78443fee578f6e0faafb2fb08169495907cbad377f99077  $MIX91/out/mix_96_fp32.pth
f48eccc71289591d325a8f06401bc10a02094a812058b55dd11db65055475787  $MIX91/report.json
13f6d20f5d9fa0de2abc8b00ea7a923dd46938d446bdef59f13c43dbee6fb2ab  $MIX91/rollouts.jsonl
7a9ec35d8a7c728141b83b36ea901864d7a2e9b28b4e7036a452a1b0715b33d3  $MIX91/input.sha256
b3ae9d3a6f8044a8b5d5a14668d0cb7a3ad2bb043093e637b40ae01bbbbb52ae  $v/cohort.jsonl
2a0bf030de77f306617aa1bc19c8b71faa2a55264f22a1bd44a74b901ec010cc  $s/dev.meta.jsonl
5f9e4365bab233590be31946bf15a458aff5be66df2bc5eac58a3c878ce076a6  $d/math-dev.jsonl
e0f26eaff2cb4774b3b97d0ff69315cc803fbdb3ac376f4d242a93d2622b7fc8  trainer/train_agent.py
8d41bf986c9b12a40abc2efc3573796c09b130e3f96520ca8b327cf17e6c689f  $rw/reward63.py
c50de8a1980786c6c3b6b82fe0c26a03febeafd8951af77519e55ef46de4527e  $actor
ee37f1d7d591a654f68b4b7750a4284bef35a13d8c078ebc42594bcbaca0dc72  $ref
SUMS

(
  cd "$MIX91"
  sha256sum --strict --quiet -c SHA256SUMS
  sha256sum --strict --quiet -c input.sha256
)

mixid=$(sha256sum "$MIX91/SHA256SUMS" | cut -c1-16)
echo "Step 91 verified | inference only"
echo "Step 92 | greedy evaluation of five checkpoints | $mixid"

run="$runs/agent_eval92_$1_$mixid"
[[ ! -L "$run" ]]
mkdir -p "$run"
echo "P16v run: $run"
if [[ -s "$run/DONE" ]]; then
  cd "$run"
  sha256sum --strict -c SHA256SUMS
  tail -85 eval.log
  cat DONE
  exit 0
fi
trap 'echo "$?" > "$run/exit.code"' EXIT
export PYTHONPATH="$rw:$runs/reward_test_cOhZVVVG/deps:$PWD:$PWD/trainer"
"$HOME/.venv-minimind-train/bin/python" -Bu - "$run" "$ref" "$s/dev.meta.jsonl" "$actor" "$v" "$d" <<'EVAL' 2>&1 | tee "$run/eval.log"
import sys,json,re,math,copy,hashlib,torch,time
from pathlib import Path
from collections import Counter,defaultdict
from types import SimpleNamespace
from transformers import AutoTokenizer
from model.model_minimind import MiniMindConfig,MiniMindForCausalLM
import trainer.train_agent as A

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



from reward63 import gold,reward,num,M
run,ref,meta_file=map(Path,sys.argv[1:4])
tok=AutoTokenizer.from_pretrained("./model",local_files_only=True)
F,N,R="Full3072","Replay1280","Agent32"
names=(F,N,R)
prev=[(c,{F:a[F],N:a[N]}) for c,a in map(json.loads,ref.open())]
cases=[c for c,a in prev]
meta=list(map(json.loads,meta_file.open()))
assert len(cases)==504 and len(meta)==320
assert all(cases[j][1]==m["id"] for j,m in enumerate(meta,64))
G={}
for j in [*range(48,64),*range(384,504)]:
    x=cases[j][3]
    G[j]=gold(x["messages"][-1]["content"],x["gt"],x["tools"])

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

import os

root=Path(os.environ["MIX91"])
archive=list(map(json.loads,(Path(os.environ["OLD88"])/"answers.jsonl").open()))

assert len(cases)==584
assert [c for c,a in archive]==cases
assert all(set(a)=={N,R,"on6","on12","on24","on30"} for c,a in archive)

base=("Replay1280","on30")
archive=[(c,{k:a[k] for k in base}) for c,a in archive]

rep=json.loads((root/"report.json").read_text())
assert rep["reference"]=="on30"
assert rep["updates"]==len(rep["steps"])==128

counts=rep["counts"]
assert counts["rl_steps"]==123
assert counts["aux_only"]==5
assert counts["strict"]==1886
assert counts["mixed"]==294

seen=set()
lines=set()
hist=Counter()
hits=0

with (root/"rollouts.jsonl").open() as stream:
    for i,z in enumerate(map(json.loads,stream)):
        assert z["policy_step"]==i//8
        assert z["line"] not in lines
        assert [b["seed"] for b in z["draws"]]==list(range(910000+i*4,910004+i*4))
        lines.add(z["line"])
        seen.update(z["gold"])
        hist[len(z["gold"])]+=1
        hits+=sum(b["reward"]==3 for b in z["draws"])

assert len(lines)==1024
assert hist=={1:256,2:512,3:256}
assert hits==counts["strict"]
assert len(seen)==2048
assert seen.isdisjoint(e for g in G.values() for e in g)

print("Step 91 verified | RL steps",counts["rl_steps"],
      "| auxiliary only",counts.get("aux_only",0),
      "| train strict",hits,"/4096 | exact math expression overlap 0")

paths={f"mix{n}":root/"out"/f"mix_{n}_fp32.pth"
       for n in (8,32,64,96,128)}

names=tuple(paths)
arms=(*base,*names)

assert torch.cuda.is_bf16_supported()
torch.backends.cuda.matmul.allow_tf32=False
print("New",names,"| FP32 parameters | BF16 autocast | greedy 3 x 256")
models={}

for name,path in paths.items():
    m=MiniMindForCausalLM(MiniMindConfig(hidden_size=768,num_hidden_layers=8,use_moe=False))
    m.load_state_dict(torch.load(path,map_location="cpu",weights_only=True,mmap=True),strict=True)
    models[name]=m.float().eval().cuda()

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


for j,(c,a) in enumerate(prev):
    for k in (F,N):
        b=a[k]
        if j in G: assert audit(G[j],b)==b["math63"],(j,k)
        if 64<=j<384: assert score(meta[j-64],b)==b["score"],(j,k)
print("Step 68 inputs 504/504 and archived math/dev scores verified")


assert all(p.dtype==torch.float32 for net in models.values() for p in net.parameters())

for j,(c,a) in enumerate(archive):
    for b in a.values():
        if j in G: assert audit(G[j],b)==b["math63"]
        if 64<=j<384: assert score(meta[j-64],b)==b["score"]
print("Step 88 inputs 584/584 and baseline math/dev scores verified")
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
        done+=len(names)
    h,body=path.read_text().split("\n",1)
    assert h==hashlib.sha256(body.encode()).hexdigest(),path
    case,a=json.loads(body)
    assert case==c and set(a)==set(names)
    for b in a.values():
        assert 1<=len(b["turns"])==len(b["eos"])<=3
        if j in G: b["math63"]=audit(G[j],b)
        if 64<=j<384: b["score"]=score(meta[j-64],b)
    rows.append([c,{**archive[j][1],**a}])
    if j==0 or (j+1)%24==0 or j==583:
        print(f"Progress {j+1}/584 | generated {done} | {(time.monotonic()-start)/60:.1f} min")
assert len(rows)==584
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
out=run/"answers.jsonl"
tmp=run/"answers.tmp"

tmp.write_text("".join(
    json.dumps(x,ensure_ascii=False,allow_nan=False)+"\n"
    for x in rows
))

tmp.replace(out)

assert list(map(json.loads,out.open()))==rows

sha=hashlib.sha256(out.read_bytes()).hexdigest()



def subset(cat):
    return [j for j in G if cases[j][0]==cat]

unit=[j for j,m in enumerate(meta,64)
      if (m["call"] or {}).get("name")=="unit_converter"]

assert len(unit)==128

summary={}

for k in arms:
    def totals(ids,fn):
        return sum(int(fn(j,rows[j][1][k])) for j in ids)

    stats=dict(
        single=totals(subset("multi1"),strict),
        dual=totals(dual,strict),
        triple=totals(subset("multi3"),strict),
        triple_covered=totals(
            subset("multi3"),
            lambda j,b:all(b["math63"]["observed"])
        ),
        triple_short=totals(
            subset("multi3"),
            lambda j,b:len(b["trace"])<3
        ),
        old_dev=totals(range(64,384),passed),
        units=totals(unit,passed),
        chat_no_call=totals(range(16),lambda j,b:not b["attempt"]),
        both_orders=pairs(k)
    )

    if k in paths:
        stats["path"]=str(paths[k])
        with paths[k].open("rb") as fp:
            stats["sha256"]=hashlib.file_digest(fp,"sha256").hexdigest()

    summary[k]=stats

print("=== Step 92 checkpoint comparison ===")
print("Model | single/40 dual/120 triple/40 triple_covered/40 triple_short/40 old_dev/320 units/128 chat_no_call/16 both_orders/128")

for k,v in summary.items():
    print(k,*[a for a in v.values() if isinstance(a,int)])

print("=== Case 58 triple-target comparison ===")

for k in arms:
    b=rows[57][1][k]
    print("Case 58",k,
          "calls",len(b["trace"]),
          "strict",b["math63"]["strict"],
          "final",repr(b["turns"][-1][:100]))

print("=== Changes relative to on30 ===")

for k in names:
    v=summary[k]
    refstats=summary["on30"]
    print(k,{q:v[q]-refstats[q] for q in refstats if isinstance(refstats[q],int)})

(run/"summary.json").write_text(
    json.dumps(
        dict(
            baselines=list(base),
            results=summary,
            answers_sha256=sha
        ),
        allow_nan=False,
        indent=2
    )+"\n"
)

print("Answers SHA256",sha)
EVAL

(
  cd "$MIX91"
  sha256sum --strict --quiet -c SHA256SUMS
)

cd "$run"

sha256sum answers.jsonl summary.json eval.log | tee SHA256SUMS
sha256sum --strict -c SHA256SUMS

echo "STEP 92 COMPLETE | 584 inputs | 2920 new + 1168 reused | 0 updates" > DONE.tmp
echo 0 > exit.code
trap - EXIT
mv DONE.tmp DONE
cat DONE
echo "P16v results: $run"
P16V
