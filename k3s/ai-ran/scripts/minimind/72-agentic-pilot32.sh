#!/usr/bin/env bash
set -euo pipefail
umask 077
: "${MINIMIND_REPLAY_ROOT:?Set MINIMIND_REPLAY_ROOT to an external replay directory}"
test -d "$MINIMIND_REPLAY_ROOT"
test ! -L "$MINIMIND_REPLAY_ROOT"
MM_REPLAY_STAGE_DIR="$(realpath "$MINIMIND_REPLAY_ROOT")/agent72_I5jDacXX"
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
  "bash -s -- $tag" <<'P16V' 2>&1 | tee -a "$here/pilot.log"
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
archive="$runs/agent_sample69_0a63c50865f05514/answers.jsonl"
export REPORT70="$runs/agent_backward70_f0140dcc924cb74d/report_1797716965693669444.json"
exec 9<"$runs/train.lock"
flock -n 9 || { echo "GPU busy"; exit 1; }
test -s "$p/DONE"
test "$(cat "$p/exit.code")" = 0
test "$(git rev-parse HEAD)" = 96de8920ad12d888fb5c1c8ab4a42065f4c2ed98
git diff --quiet HEAD -- model trainer dataset/lm_dataset.py
sha256sum --strict -c - <<SUMS
2a0bf030de77f306617aa1bc19c8b71faa2a55264f22a1bd44a74b901ec010cc  $s/dev.meta.jsonl
b9b7e817c053a2a634348e3c249831d6d4a00d1608b841382e56ec61289ec098  $REPORT70
8111ffa8ba732ec7314d1386dba684498b4645c8928872893078655ddd109ef8  $archive
e0f26eaff2cb4774b3b97d0ff69315cc803fbdb3ac376f4d242a93d2622b7fc8  trainer/train_agent.py
8d41bf986c9b12a40abc2efc3573796c09b130e3f96520ca8b327cf17e6c689f  $rw/reward63.py
c50de8a1980786c6c3b6b82fe0c26a03febeafd8951af77519e55ef46de4527e  $actor
ee37f1d7d591a654f68b4b7750a4284bef35a13d8c078ebc42594bcbaca0dc72  $ref
19a93b5d4ee18f0b989abb900a69dd33b9d19fc521c5e46485a640ad613cab91  $d/math-train.jsonl
5f9e4365bab233590be31946bf15a458aff5be66df2bc5eac58a3c878ce076a6  $d/math-dev.jsonl
93a8a7ca01c2b358adbe0d7ac4c998a175727cf2595d161db4e6731aae75d592  $s/train.meta.jsonl
7f5f04becb36b711c5b7c7eb3205fd859e51d668572d104d7bc0c979c75ce0d5  $mc/train.meta.jsonl
SUMS
run=$(mktemp -d "$runs/agent_pilot72_XXXXXXXX")
echo "P16v run: $run"
trap 'echo "$?" > "$run/exit.code"' EXIT
git rev-parse HEAD > "$run/source.commit"
sha256sum "$actor" "$archive" "$ref" "$s/dev.meta.jsonl" "$d/math-train.jsonl" "$REPORT70" "$rw/reward63.py" > "$run/input.sha256"
export ARCHIVE70="$archive"
export PYTHONPATH="$rw:$runs/reward_test_cOhZVVVG/deps:$PWD:$PWD/trainer"
"$HOME/.venv-minimind-train/bin/python" -Bu - "$actor" "$ref" "$d" "$mc" "$s" "$run" <<'PY' 2>&1 | tee "$run/train.log"
import sys,json,re,math,copy,random,time,torch,hashlib
from collections import Counter
from pathlib import Path
from transformers import AutoTokenizer
from model.model_minimind import MiniMindConfig,MiniMindForCausalLM
from dataset.lm_dataset import AgentRLDataset
from trainer.rollout_engine import TorchRolloutEngine
from reward63 import A,M,gold,num,reward

actor,ref,d,mc,s,run=map(Path,sys.argv[1:])
def read(p):
    with p.open() as f: yield from map(json.loads,f)
blocked=set()
def block(q): blocked.update(re.findall(r"[0-9()+*/-]+",q))
for c,_ in read(ref): block(c[3]["messages"][-1]["content"])
for x in read(d/"math-dev.jsonl"): block(x["conversations"][-2]["content"])
for x in read(mc/"train.meta.jsonl"): blocked.update(x["gold"])
for x in read(s/"train.meta.jsonl"):
    if x["call"] and x["call"]["name"]==M: blocked.add(x["call"]["arguments"]["expression"])

tok=AutoTokenizer.from_pretrained("./model",local_files_only=True)
ds=AgentRLDataset(str(d/"math-train.jsonl"),tok)
import os
for z in read(Path(os.environ["ARCHIVE70"])): blocked.update(z["gold"])
rng=random.Random(72)
order=list(range(len(ds)))
rng.shuffle(order)
cases=[]
excluded=blocked.copy()
counts=Counter()
for i in order:
    x=ds[i]
    q=x["messages"][-1]["content"]
    try: g=gold(q,x["gt"],x["tools"])
    except ValueError: continue
    pos=[t["function"]["name"] for t in x["tools"]].index(M)+1
    k=len(g),pos
    if k not in ((2,1),(2,2)) or counts[k]>=16 or blocked.intersection(g): continue
    counts[k]+=1
    blocked.update(g)
    cases.append((i+1,x,g))
    if len(cases)==32: break
assert counts=={(2,1):16,(2,2):16}
expr=[e for _,_,g in cases for e in g]
assert len(expr)==len(set(expr))==64 and excluded.isdisjoint(expr)
print("Train pool | (targets, calculator position)",dict(sorted(counts.items())))
print("Distinct expressions 64 | Step 69 excluded | Step 52 math train, 64 train, math-dev and 68 exact expression overlap 0")
assert torch.cuda.is_bf16_supported()
run.mkdir(exist_ok=True)
print("Results:",run)
print(torch.cuda.get_device_name(0),"| BF16 autocast | T=0.8 | 3 x 256 | 32 x 4 | AdamW 3e-7 | beta 0.1")
m=MiniMindForCausalLM(MiniMindConfig(hidden_size=768,num_hidden_layers=8,use_moe=False))
m.load_state_dict(torch.load(actor,map_location="cpu",weights_only=True,mmap=True),strict=True)
m.eval().requires_grad_(False).cuda()

class Probe(TorchRolloutEngine):
    def rollout(self,**kw):
        assert kw["temperature"]==0.8 and kw["num_generations"]==1
        z=super().rollout(**kw)
        n=int(z.completion_mask[0].sum().item())
        ids=z.completion_ids[0,:n].tolist()
        end=bool(ids and ids[-1]==tok.eos_token_id)
        spans.append((kw["prompt_ids"].size(1),ids))
        eos.append(end)
        raw=tok.decode(ids[:-1] if end else ids,skip_special_tokens=False)
        changed.append(raw!=z.completions[0])
        return z
engine=Probe(m,tok,device="cuda:0",autocast_ctx=torch.autocast("cuda",dtype=torch.bfloat16))
original=A.execute_tool
def watch(name,a,valid_names=None):
    if not isinstance(a,dict): a={}
    e=a.get("expression")
    try:
        if name==M and (not isinstance(e,str) or not re.fullmatch(r"[0-9 .()+*/%-]{1,120}",e) or "**" in e):
            r={"error":"restricted expression"}
        else:
            r=original(name,a,valid_names)
        json.dumps([a,r],allow_nan=False)
    except (ValueError,TypeError,OverflowError,RecursionError,KeyError,AttributeError):
        a,r={},{"error":"invalid arguments"}
    trace.append(dict(name=name,args=a,result=r,fallback=False if name==M else None))
    return r
A.execute_tool=watch

def metrics(g,b):
    hits=[]
    for t in b["trace"]:
        a=t["args"]
        e=a.get("expression")
        if t["name"]!=M or len(a)!=1 or not isinstance(e,str) or re.search(r"\d\s+\d",e): continue
        k="".join(e.split())
        try:
            if k in g and num(t["result"]["result"])==g[k]: hits.append(k)
        except (KeyError,ValueError): pass
    r=reward(g,b["turns"],b["eos"],b["trace"])
    return dict(reward=r,covered=len(set(hits))==len(g),repeat=len(hits)>len(set(hits)),
                short=len(b["trace"])<len(g))

@torch.no_grad()
def draw(x,seed):
    global trace,eos,changed
    trace,eos,changed=[],[],[]
    random.seed(seed)
    torch.manual_seed(seed)
    _,_,p,ids,mask,lp,turns,last=A.rollout_single(engine,tok,copy.deepcopy(x["messages"]),
        x["tools"],max_turns=3,max_new_tokens=256,thinking_ratio=0,device="cuda:0")
    assert len(ids)==len(mask)==len(lp) and all(map(math.isfinite,lp))
    assert 1<=len(eos)==len(turns)<=3
    expected=[0]*len(ids)
    for start,tokens in spans:
        k=start-len(p)
        assert k>=0 and ids[k:k+len(tokens)]==tokens
        expected[k:k+len(tokens)]=[int(t!=tok.eos_token_id) for t in tokens]
    assert expected==mask and len(spans)==len(turns)
    tape.append((p,ids,mask,lp))
    return dict(seed=seed,turns=turns,eos=eos,trace=trace,unfinished=last,
                decode_changed=any(changed),length=len(p)+len(ids),active=sum(mask))

import os,statistics
from trainer.rollout_engine import compute_per_token_logps

def advantage(v):
    avg=statistics.mean(v)
    return [(a-avg)/(statistics.pstdev(v)+1e-4) for a in v]

def backward(rec,a,size):
    p,ids,mask,lp=rec
    seq=torch.tensor([p+ids],device="cuda:0",dtype=torch.long)
    keep=torch.tensor(mask,device="cuda:0",dtype=torch.bool)
    old=torch.tensor(lp,device="cuda:0",dtype=torch.float32)[keep]
    with torch.autocast("cuda",dtype=torch.bfloat16):
        cur=compute_per_token_logps(m,seq,len(ids),attention_mask=torch.ones_like(seq))
    delta=cur[0].float()[keep]-old
    ratio=delta.exp()

    with torch.no_grad(),torch.autocast("cuda",dtype=torch.bfloat16):
        ref_lp=compute_per_token_logps(refnet,seq,len(ids),attention_mask=torch.ones_like(seq))
    diff=ref_lp[0].float()[keep]-cur[0].float()[keep]
    kl=torch.expm1(diff)-diff
    loss=(0.1*kl-torch.minimum(ratio*a,ratio.clamp(.8,1.2)*a)).mean()/size
    assert loss.requires_grad and torch.isfinite(ratio).all() and torch.isfinite(loss)
    loss.backward()
    return delta.detach().tolist(),kl.detach().mean().item()

def adam(net):
    return torch.optim.AdamW(net.parameters(),lr=3e-7,weight_decay=0.,foreach=False)

assert all(p.dtype==torch.float32 for p in m.parameters())
before={k:v.detach().cpu().clone() for k,v in m.state_dict().items()}

refnet=MiniMindForCausalLM(MiniMindConfig(hidden_size=768,num_hidden_layers=8,use_moe=False))
refnet.load_state_dict(before,strict=True)
refnet.eval().requires_grad_(False).cuda()
opt=adam(m)
steps=[]
batch=[]
lines=[]
counts=Counter()
start=time.monotonic()
with (run/"rollouts.jsonl").open("x") as log:
    for j,(line,x,g) in enumerate(cases,1):
        tape=[]
        draws=[]
        for t in range(4):
            spans=[]
            b=draw(x,720000+4*j+t)
            b.update(metrics(g,b))
            draws.append(b)
        binary=[int(b["reward"]==3) for b in draws]
        adv=advantage(binary)
        assert len(tape)==4 and all(v<=0 or y for v,y in zip(adv,binary))
        bad=any(not b["active"] or b["decode_changed"] for b in draws)
        kind="skip" if bad else "mixed" if 0<sum(binary)<4 else "flat"
        counts[kind]+=1
        counts["strict"]+=sum(binary)
        record=dict(line=line,gold=g,draws=draws,adv=adv,kind=kind,policy_step=len(steps))
        print(json.dumps(record,ensure_ascii=False,allow_nan=False),file=log,flush=True)
        if kind=="mixed":
            lines.append(line)
            batch.extend(zip(tape,adv,strict=True))
        if len(batch)==8 or (j==32 and batch):
            m.eval().requires_grad_(True)
            opt.zero_grad(set_to_none=True)
            pairs=[backward(rec,v,len(batch)) for rec,v in batch]
            errors=[v for ds1,k in pairs for v in ds1]
            kl=statistics.mean(k for ds1,k in pairs)
            outside=sum(not math.log(.8)<=v<=math.log(1.2) for v in errors)
            norm=torch.nn.utils.clip_grad_norm_(m.parameters(),1.,error_if_nonfinite=True).item()
            assert all(map(math.isfinite,[norm,kl,*errors])) and norm>0
            opt.step()
            opt.zero_grad(set_to_none=True)
            m.eval().requires_grad_(False)
            steps.append(dict(lines=lines,grad_norm=norm,sampled_kl=kl,active=len(errors),outside=outside))
            print("Update",len(steps),steps[-1])
            batch,lines=[],[]
        if j%4==0: print("Groups",j,"/32",dict(counts),"seconds",round(time.monotonic()-start,1))
updates=len(steps)
assert updates>0,"No usable mixed groups. Weights not saved."
assert not batch and updates==(counts["mixed"]+1)//2<=16
assert all(torch.equal(before[k],v.detach().cpu()) for k,v in refnet.state_dict().items())
print("Reference unchanged | updates",updates,"| unique parameters",len(list(m.parameters())))
after={k:v.detach().cpu() for k,v in m.state_dict().items()}
half={k:v.half() for k,v in after.items()}
assert len(after)==91 and before.keys()==after.keys()
assert all(torch.isfinite(v).all() for v in [*after.values(),*half.values()])
changed=sum(not torch.equal(before[k],v) for k,v in after.items())
exported=sum(not torch.equal(before[k].half(),v) for k,v in half.items())
print("Changed tensors FP32",changed,"FP16",exported,"of",len(after))
assert changed>0
state=opt.state_dict()
states=state["state"]
assert states and {t["step"].item() for t in states.values()}=={updates}
assert all(t[k].dtype==torch.float32 and torch.isfinite(t[k]).all()
           for t in states.values() for k in ("exp_avg","exp_avg_sq"))

out=run/"out/agent_pilot32_768.pth"
ck=run/"checkpoints/agent_pilot32_768.pth"
out.parent.mkdir()
ck.parent.mkdir()
torch.save(half,out)
torch.save(dict(model=after,optimizer=state,step=updates),ck)
def load(path): return torch.load(path,map_location="cpu",weights_only=True,mmap=True)
saved=load(ck)
net=MiniMindForCausalLM(MiniMindConfig(hidden_size=768,num_hidden_layers=8,use_moe=False))
net.load_state_dict(saved["model"],strict=True)
assert saved["step"]==updates and all(torch.equal(v,after[k]) for k,v in net.state_dict().items())
restored=adam(net)
restored.load_state_dict(saved["optimizer"])
check=restored.state_dict()
assert check["state"].keys()==states.keys() and check["param_groups"]==state["param_groups"]
for i,t in states.items():
    for k in ("step","exp_avg","exp_avg_sq"):
        assert torch.equal(t[k].cpu(),check["state"][i][k].cpu())
fp16=load(out)
net.load_state_dict(fp16,strict=True)
assert fp16.keys()==half.keys() and all(torch.equal(v,half[k]) for k,v in fp16.items())
print("Model, export and AdamW reload PASS | optimizer states",len(states),"step",updates)
print("Peak allocated MiB",round(torch.cuda.max_memory_allocated()/2**20,1))

report=dict(counts=counts,steps=steps,updates=updates,lr=3e-7,beta=.1,changed=changed,exported=exported)
(run/"report.json").write_text(json.dumps(report,indent=2,allow_nan=False)+"\n")
PY
cd "$run"
sha256sum --strict -c input.sha256
sha256sum out/*.pth checkpoints/*.pth source.commit input.sha256 train.log report.json rollouts.jsonl > train.sha256
sha256sum --strict -c train.sha256
echo "PILOT TRAINING PASS" | tee TRAIN_DONE
cd "$HOME/minimind"
"$HOME/.venv-minimind-train/bin/python" -Bu - "$run" "$ref" "$s/dev.meta.jsonl" <<'EVAL' 2>&1 | tee "$run/eval.log"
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
run,ref,meta_file=map(Path,sys.argv[1:])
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
paths={R:run/"out/agent_pilot32_768.pth"}
print("Step 68 regression | FP16 greedy | 3 x 256")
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
print("Step 68 inputs 504/504 and archived math/dev scores verified")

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
    print(label,len(f),len(n),len(r),"/",len(ids),"| vs Replay",up,len(r-n),down,len(n-r))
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

print("=== Full3072 | Replay1280 | Agent32 ===")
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

print("=== Step 61 regression | Full Replay Agent32 ===")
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

(run/"eval.sha256").write_text(sha+"  answers.jsonl\n")

print("Answers SHA256",sha)



EVAL
cd "$run"
cat train.sha256 eval.sha256 > SHA256SUMS
sha256sum eval.log >> SHA256SUMS
sha256sum --strict -c SHA256SUMS
sha256sum --strict -c input.sha256
sha256sum out/*.pth checkpoints/*.pth answers.jsonl
echo "STEP 72 COMPLETE | 32 groups | 128 samples | 504 evaluated" | tee DONE
echo "P16v run: $run"
P16V
