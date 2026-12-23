#!/usr/bin/env bash
set -euo pipefail
umask 077
: "${MINIMIND_REPLAY_ROOT:?Set MINIMIND_REPLAY_ROOT to an external replay directory}"
test -d "$MINIMIND_REPLAY_ROOT"
test ! -L "$MINIMIND_REPLAY_ROOT"
MM_REPLAY_STAGE_DIR="$(realpath "$MINIMIND_REPLAY_ROOT")/agent68_BQanhK3f"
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

replay="$runs/tool_sft_replay1280_aALX4sCS"
prev="$runs/tool_eval66_0302a05867e31897_ae5bed16a102/answers.jsonl"
actor="$replay/out/tool_sft_replay1280_768.pth"
test -s "$replay/DONE"
test "$(cat "$replay/exit.code")" = 0
exec 9<"$runs/train.lock"

flock -n 9 || { echo "GPU busy"; exit 1; }

test "$(git rev-parse HEAD)" = 96de8920ad12d888fb5c1c8ab4a42065f4c2ed98
git diff --quiet HEAD -- model trainer dataset/lm_dataset.py

sha256sum --strict -c - <<SUMS
e0f26eaff2cb4774b3b97d0ff69315cc803fbdb3ac376f4d242a93d2622b7fc8  trainer/train_agent.py
6b13ca28701295fae852c7abcff6b8c2354f88aa92df8e193b221d77a9727ca9  $a
f2b3743a81cc56d3f0fde53ea3b7d593c5f4472cd46fde5ab21191d7ac435836  $b
2557b3bb1b7ebc30013bf0b4ea4888159200653145b10eb18c5e7f4b88fd8cd3  $ref
2a0bf030de77f306617aa1bc19c8b71faa2a55264f22a1bd44a74b901ec010cc  $meta
8d41bf986c9b12a40abc2efc3573796c09b130e3f96520ca8b327cf17e6c689f  $rw/reward63.py
716f1a1fb747ad6ad6ce5bbeccf07c525df49567ae09b367defc305529cb212d  $d/dev.jsonl
eb16a154990cc8cb0a7d211167d16a4225abbcc0c083e2cd9541d3e2ab957ee9  $d/dev.meta.jsonl
29859b1f57eeedf0e81a85496625f58a1a53058f7413fe0f96eae41898f55738  $prev
c50de8a1980786c6c3b6b82fe0c26a03febeafd8951af77519e55ef46de4527e  $actor
SUMS
export PYTHONPATH="$rw:$runs/reward_test_cOhZVVVG/deps:$PWD:$PWD/trainer"
"$HOME/.venv-minimind-train/bin/python" -Bu - "$d" "$a" "$1" "$ref" "$b" "$meta" "$prev" "$actor" <<'PY'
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


print("STEP 68 COMPLETE | 504 inputs | 1512 trajectories | 1008 reused")

PY
P16V
