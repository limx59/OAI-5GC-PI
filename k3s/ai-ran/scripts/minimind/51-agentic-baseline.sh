#!/usr/bin/env bash
set -euo pipefail
umask 077
: "${MINIMIND_REPLAY_ROOT:?Set MINIMIND_REPLAY_ROOT to an external replay directory}"
test -d "$MINIMIND_REPLAY_ROOT"
test ! -L "$MINIMIND_REPLAY_ROOT"
MM_REPLAY_STAGE_DIR="$(realpath "$MINIMIND_REPLAY_ROOT")/agent51_bVVwGbGl"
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
d="$runs/agent_split_01_6Ira12KJ"
ppo="$runs/ppo_b1_01/out/ppo_p16v_b1_01_768.pth"
exec 9<"$runs/train.lock"

flock -n 9 || { echo "GPU busy"; exit 1; }

test "$(git rev-parse HEAD)" = 96de8920ad12d888fb5c1c8ab4a42065f4c2ed98
git diff --quiet HEAD -- model trainer dataset/lm_dataset.py

sha256sum -c - <<SUMS
e0f26eaff2cb4774b3b97d0ff69315cc803fbdb3ac376f4d242a93d2622b7fc8  trainer/train_agent.py
cef5adbaec120d042599058fc309945f6d23c8cf3626b60fe13268e359b5eb36  out/sft_p16v_b4_02_768.pth
33bd21c127388d32bc20c2071c9055d0d64a68b1bebfcc2e2d4a5dbb87249cc8  out/dpo_p16v_b2_01_768.pth
ec256d02f6a2ff746216f0b702ed041d8b6d0c1531e878591c52636d849911c7  out/grpo_p16v_b1_01_768.pth
813eaec3ee0c3bd0aefdf04bbfa2a8dab77d311ffe5a15c4bb1a4b436149ae69  $ppo
SUMS

(
  cd "$d"
  test -s DONE
  for file in main-dev.jsonl math-dev.jsonl; do
    grep -Fx "$(sha256sum "$file")" SHA256SUMS
  done
)

export PYTHONPATH="$runs/reward_test_cOhZVVVG/deps:$PWD:$PWD/trainer"

"$HOME/.venv-minimind-train/bin/python" -Bu - "$d" "$ppo" "$1" <<'PY'
import sys,json,re,math,copy,hashlib,unicodedata
from pathlib import Path
from collections import defaultdict
from types import SimpleNamespace
import torch
from transformers import AutoTokenizer
from model.model_minimind import MiniMindConfig,MiniMindForCausalLM
from dataset.lm_dataset import AgentRLDataset
import trainer.train_agent as A

d=Path(sys.argv[1])

def digest(x):
    return hashlib.sha256(json.dumps(x,sort_keys=True).encode()).hexdigest()

tok=AutoTokenizer.from_pretrained("./model",local_files_only=True)
pools=defaultdict(dict)
quota=dict(chat=16,main1=16,mainN=16,math1=8,mathN=8)

for src,total in [("main",1914),("math",1002)]:
    ds=AgentRLDataset(str(d/f"{src}-dev.jsonl"),tok)
    assert len(ds)==total

    for i in range(total):
        x=ds[i]
        h,t,g=x["messages"],x["tools"],x["gt"]
        assert h[-1]["role"]=="user" and bool(t)==bool(g)

        k=digest([" ".join(unicodedata.normalize("NFKC",m["content"]).split())
                  for m in h if m["role"]=="user"])

        cat=src+("1" if len(g)==1 else "N") if g else "chat"
        pools[cat].setdefault(k,(i+1,x))

cases=[]

for cat,n in quota.items():
    count=0
    for k,(i,x) in sorted(pools[cat].items()):
        p=tok.apply_chat_template(x["messages"],tools=x["tools"],tokenize=False,
                                  open_thinking=False,add_generation_prompt=True)

        if len(tok(p,add_special_tokens=False).input_ids)>1024:
            continue

        cases.append([cat,k,i,x])
        count+=1

        if count==n:
            break

    assert count==n,cat

assert len({c[1] for c in cases})==64

run=d.parent/("agent_eval51_"+sys.argv[3]+"_"+digest(cases)[:12])
run.mkdir(exist_ok=True)

print("Results:",run)
print(torch.cuda.get_device_name(0),"| FP16 greedy | 3 turns x 256 |",quota)

paths=dict(SFT2="out/sft_p16v_b4_02_768.pth",
           DPO="out/dpo_p16v_b2_01_768.pth",
           GRPO="out/grpo_p16v_b1_01_768.pth",
           PPO=sys.argv[2])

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
rows=[]

for j,case in enumerate(cases,1):
    path=run/f"{j:03}.json"

    if not path.exists():
        a={k:evaluate(m,case[3]) for k,m in models.items()}
        tmp=path.with_suffix(".tmp")
        tmp.write_text(json.dumps([case,a],ensure_ascii=False,allow_nan=False))
        tmp.replace(path)

    saved,a=json.loads(path.read_text())

    assert saved==case and a.keys()==models.keys()

    rows.append([case,a])

    if j in (17,49):
        for k,b in a.items():
            print(case[0],k,"turn1",repr(b["turns"][0][:100]))

    if j==1 or j%4==0:
        print("Progress",j,"/64")

for cat in [*quota,"tools"]:
    print("===",cat,"===")

    for name in models:
        v=[a[name] for c,a in rows if c[0]==cat or (cat=="tools" and c[0]!="chat")]

        print(name,"N",len(v),*(k+"="+str(sum(int(b[k]) for b in v))
            for k in "attempt parsed ok fallback malformed closed hit chain".split()))

payload="".join(json.dumps(row,ensure_ascii=False)+"\n" for row in rows).encode()

(run/"answers.jsonl").write_bytes(payload)

sha=hashlib.sha256(payload).hexdigest()

assert hashlib.sha256((run/"answers.jsonl").read_bytes()).hexdigest()==sha

(run/"SHA256SUMS").write_text(sha+"  answers.jsonl\n")

print("Answers SHA256",sha)
print("STEP 51 COMPLETE | 64 groups | 256 trajectories")
PY
P16V
