#!/usr/bin/env bash
set -euo pipefail
umask 077
: "${MINIMIND_REPLAY_ROOT:?Set MINIMIND_REPLAY_ROOT to an external replay directory}"
test -d "$MINIMIND_REPLAY_ROOT"
test ! -L "$MINIMIND_REPLAY_ROOT"
MM_REPLAY_STAGE_DIR="$(realpath "$MINIMIND_REPLAY_ROOT")/agent85_C3kObTI5"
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
sha256sum --strict -c - <<SUMS
649f0009a05786ddb903b5bdc9377d66090b72db45af1223b6042158b398c35b  $v/HE_fp32.pth
b3ae9d3a6f8044a8b5d5a14668d0cb7a3ad2bb043093e637b40ae01bbbbb52ae  $v/cohort.jsonl
2a0bf030de77f306617aa1bc19c8b71faa2a55264f22a1bd44a74b901ec010cc  $s/dev.meta.jsonl
5f9e4365bab233590be31946bf15a458aff5be66df2bc5eac58a3c878ce076a6  $d/math-dev.jsonl
e0f26eaff2cb4774b3b97d0ff69315cc803fbdb3ac376f4d242a93d2622b7fc8  trainer/train_agent.py
8d41bf986c9b12a40abc2efc3573796c09b130e3f96520ca8b327cf17e6c689f  $rw/reward63.py
c50de8a1980786c6c3b6b82fe0c26a03febeafd8951af77519e55ef46de4527e  $actor
ee37f1d7d591a654f68b4b7750a4284bef35a13d8c078ebc42594bcbaca0dc72  $ref
SUMS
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
paths={N:actor,R:v/"HE_fp32.pth"}
assert torch.cuda.is_bf16_supported()
torch.backends.cuda.matmul.allow_tf32=False
print("Replay1280 vs HE | FP32 parameters | BF16 autocast | greedy 3 x 256")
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


print("Answers SHA256",sha)
EVAL
cd "$run"
sha256sum answers.jsonl eval.log | tee SHA256SUMS
sha256sum --strict -c SHA256SUMS
echo "STEP 85 COMPLETE | 504 + 80 inputs | 1168 trajectories | 0 updates" | tee DONE
P16V
