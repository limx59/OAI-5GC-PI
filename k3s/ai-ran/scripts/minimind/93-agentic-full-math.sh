#!/usr/bin/env bash
set -euo pipefail
umask 077
: "${MINIMIND_REPLAY_ROOT:?Set MINIMIND_REPLAY_ROOT to an external replay directory}"
test -d "$MINIMIND_REPLAY_ROOT"
test ! -L "$MINIMIND_REPLAY_ROOT"
MM_REPLAY_STAGE_DIR="$(realpath "$MINIMIND_REPLAY_ROOT")/agent93_N4ASyEDP"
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
  "bash -s -- $tag" <<'P16V' 2>&1 | tee -a "$here/online.log"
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
exec 9<"$runs/train.lock"
flock -n 9 || { echo "GPU busy"; exit 1; }
test "$(git rev-parse HEAD)" = 96de8920ad12d888fb5c1c8ab4a42065f4c2ed98
git diff --quiet HEAD -- model trainer dataset/lm_dataset.py

he="$runs/agent_mix91_618d72a8da2ea8fb"
ev="$runs/agent_eval92_6b815762db7cf9ba_703222edb6f6d2af"
actor="$he/out/mix_96_fp32.pth"
mix="$runs/agent_mix90_rqWPtpTi"
for dir in "$mix" "$he" "$ev"; do
  test -s "$dir/DONE"
  test "$(cat "$dir/exit.code")" = 0
done
run="$runs/agent_full93_$1"
[[ ! -L "$run" ]]
mkdir -p "$run"
echo "P16v run: $run"
df -h "$run"
inputs=$(cat <<SUMS
5634a0ef80f7f4dced1365dac277bde8b4cac9d56e4d1236c12c938f3df6bb77  $ev/answers.jsonl
a329ecce54393e6245837813d7447b965212aa61f4fa0dd6f486a09973185f5e  $ev/summary.json
9cb7c67357505dc1a78443fee578f6e0faafb2fb08169495907cbad377f99077  $actor
b14fdf06b585dcd863e88d7f22a7952bf6142ade7f4adea9ec7438fbe4e99263  $mix/online.jsonl
b3f271b8b589b444728efbb6b32adca65674e8e0c2880497e252fac743296f47  $mix/aux.jsonl
8d533aa8853944600a2b0ddcd6d153ae4bcb3abaa54c76d9db2e92830c43c03f  $mix/input.sha256
SUMS
)
echo "$inputs" | sha256sum --strict -c -
sha256sum --strict --quiet -c "$mix/input.sha256"
if [[ -s "$run/DONE" ]]; then
  cd "$run"
  echo "$inputs" | cmp - input.sha256
  sha256sum --strict --quiet -c SHA256SUMS
  echo 0 > exit.code
  cat DONE
  exit 0
fi
echo "$inputs" > "$run/input.sha256"
trap 'echo "$?" > "$run/exit.code"' EXIT
git rev-parse HEAD > "$run/source.commit"
export PYTHONPATH="$rw:$runs/reward_test_cOhZVVVG/deps:$PWD:$PWD/trainer"
"$HOME/.venv-minimind-train/bin/python" -Bu - "$actor" "$mix" "$d" "$run" "$ev" <<'PY' 2>&1 | tee -a "$run/train.log"
import sys,json,re,math,copy,random,time,torch,hashlib
from collections import Counter
from pathlib import Path
from transformers import AutoTokenizer
from model.model_minimind import MiniMindConfig,MiniMindForCausalLM
from dataset.lm_dataset import AgentRLDataset
from trainer.rollout_engine import TorchRolloutEngine
from reward63 import A,M,gold,num,reward


actor,mix,d,run,ev=map(Path,sys.argv[1:])
def read(p):
    with p.open() as f: yield from map(json.loads,f)
tok=AutoTokenizer.from_pretrained("./model",local_files_only=True)
ds=AgentRLDataset(str(d/"math-train.jsonl"),tok)


from types import SimpleNamespace
import unicodedata
def dump(x): return json.dumps(x,ensure_ascii=False,allow_nan=False)
def enc(t): return tok(t,add_special_tokens=False).input_ids
end=tok.eos_token_id
class Scripted:
    def rollout(self,**kw):
        text=self.texts[len(self.parts)]
        y=enc(text)+[end]
        assert 1<len(y)<=kw["max_new_tokens"] and end not in y[:-1]
        self.parts.append((kw["prompt_ids"][0].tolist(),y))
        a=torch.tensor([y])
        return SimpleNamespace(completions=[text],completion_ids=a,completion_mask=torch.ones_like(a),
            per_token_logps=torch.zeros_like(a,dtype=torch.float32))

sizes=[]
def replay(h,tools,calls,answer,g=None):
    h=copy.deepcopy(h)
    start=len(h)
    t=Scripted()
    t.parts=[]
    tags="\n".join("<tool_call>\n"+dump(c)+"\n</tool_call>" for c in calls)
    t.texts=([tags] if calls else [])+[answer]
    _,_,p,ids,mask,_,u,last=A.rollout_single(t,tok,h,tools,max_turns=3,max_new_tokens=256,thinking_ratio=0,device="cpu")
    assert u==t.texts and not last and A.parse_tool_calls(u[0])==calls
    full=p+ids
    expected=[0]*len(full)
    for ctx,y in t.parts:
        n=len(ctx)
        assert full[:n]==ctx and full[n:n+len(y)]==y
        expected[n:n+len(y)-1]=[1]*(len(y)-1)
    assert expected[len(p):]==mask and len(full)<=1024
    sizes.append(len(full))
    obs=[json.loads(v["content"]) for v in h[start:] if v["role"]=="tool"]
    tr=[dict(name=c["name"],args=c["arguments"],result=v,fallback=False) for c,v in zip(calls,obs,strict=True)]
    if calls: assert "\n".join(str(v["result"]) for v in obs)==answer
    if g: assert reward(g,u,[True,True],tr)==3
    return [[ctx,y] for ctx,y in t.parts]


blocked=set()
def block(q): blocked.update(re.findall(r"[0-9()+*/-]+",q))
for c,_ in read(ev/"answers.jsonl"): block(c[3]["messages"][-1]["content"])
for z in read(d/"math-dev.jsonl"): block(z["conversations"][-2]["content"])
for z in read(mix.parent/"agent_sample69_0a63c50865f05514/answers.jsonl"): blocked.update(z["gold"])
teacher=list(read(mix/"aux.jsonl"))
assert [z["kind"] for z in teacher]=="single triple triple unit unit copy".split()*128
rng=random.Random(93)
order=[]
seen=set()
skip=Counter()
for i in rng.sample(range(len(ds)),len(ds)):
    x=ds[i]
    question=x["messages"][-1]["content"]
    try: g=gold(question,x["gt"],x["tools"])
    except ValueError as e:
        skip[str(e)]+=1
        continue
    key=" ".join(unicodedata.normalize("NFKC",question).split())
    if blocked.intersection(g) or key in seen:
        skip["held" if blocked.intersection(g) else "duplicate"]+=1
        continue
    seen.add(key)
    order.append((i+1,x,g))
N=len(order)
B=(N+7)//8
print("Eligible groups",N,"by targets",dict(Counter(len(g) for _,_,g in order)),"excluded",dict(skip))
assert N+sum(skip.values())==len(ds) and {len(g) for _,_,g in order}=={1,2,3}
cases=order
refs=[]
plan=run/"plan.jsonl"
tmp=plan.with_suffix(".tmp")
with tmp.open("w") as f:
    for i,(line,x,g) in enumerate(cases,1):
        calls=[dict(name=M,arguments=dict(expression=e)) for e in g]
        answer="\n".join(str(A.execute_tool(M,c["arguments"],{M})["result"]) for c in calls)
        (ctx,y),last=replay(x["messages"],x["tools"],calls,answer,g)
        k=len(y)-1
        if len(g)==3:
            two=enc("\n".join("<tool_call>\n"+dump(c)+"\n</tool_call>" for c in calls[:2]))+[end]
            k=next(j for j,(a,b) in enumerate(zip(two,y)) if a!=b)
            assert y[k]!=end
        refs.append((ctx,y,k))
        sig=hashlib.sha256(dump([ctx,y]).encode()).hexdigest()
        print(dump(dict(line=line,gold=g,boundary=k,sha256=sig)),file=f)
        if i%1000==0: print("Verified references",i,"/",N)
if plan.exists(): assert plan.read_bytes()==tmp.read_bytes()
tmp.replace(plan)
print("STEP 93 DATA PASS | groups",N,"draws",4*N,"updates",B,"peak reference tokens",max(sizes))
assert torch.cuda.is_bf16_supported()
run.mkdir(exist_ok=True)
print("Results:",run)
print(torch.cuda.get_device_name(0),"| BF16 autocast | T=0.8 | 3 x 256 | full math | mix96 reference | AdamW 3e-7 | beta 0.1")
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

torch.backends.cuda.matmul.allow_tf32=False
def enc(t): return tok(t,add_special_tokens=False).input_ids
nl,=enc("\n")
end=tok.eos_token_id
assert (nl,end)==(234,2)
aux=[]
(run/"out").mkdir(exist_ok=True)
def snapshot(label):
    path=run/"out"/f"mix_{label}_fp32.pth"
    state={k:v.detach().cpu() for k,v in m.state_dict().items()}
    assert len(state)==91 and all(v.dtype==torch.float32 and torch.isfinite(v).all() for v in state.values())
    tmp=path.with_suffix(".tmp")
    torch.save(state,tmp)
    tmp.replace(path)
    check=torch.load(path,map_location="cpu",mmap=True,weights_only=True)
    assert state.keys()==check.keys() and all(torch.equal(v,check[k]) for k,v in state.items())
    print("FP32 verified",path.name,"step",len(steps))
    return state

def targets(g,draws,tape):
    distinct={}
    for b,(p,ids,mask,lp) in zip(draws,tape,strict=True):
        u,e,tr=b["turns"],b["eos"],b["trace"]
        if b["unfinished"] or "<tool_call" in u[-1] or "</tool_call" in u[-1]: continue
        if reward(g,u[:-1]+["\n".join(map(str,g.values()))],e,tr)!=3: continue
        obs={"".join(t["args"]["expression"].split()):str(t["result"]["result"]) for t in tr}
        text="\n".join(obs[k] for k in g)
        assert reward(g,u[:-1]+[text],e,tr)==3
        cut=b["cut"]
        assert 0<cut<len(ids) and ids[-1]==end and not mask[-1] and all(mask[cut:-1])
        assert tok.decode(ids[cut:-1],skip_special_tokens=False)==u[-1]
        prefix=tuple(p+ids[:cut])
        y=enc(text)+[end]
        assert y.count(nl)==len(g)-1 and y.count(end)==1
        prev=distinct.setdefault(prefix,y)
        assert tok.decode(y[:-1])==text and prev==y
        counts["mixed_valid"]+=1
        counts["mixed_corrected"]+=int(b["reward"]!=3)
    assert distinct
    return distinct


def ce(ctx,y,w,final,boundary=None):
    seq=torch.tensor([list(ctx)+y],device="cuda:0",dtype=torch.long)
    with torch.autocast("cuda",dtype=torch.bfloat16):
        v=compute_per_token_logps(m,seq,len(y),attention_mask=torch.ones_like(seq)).float()
    assert v.shape==(1,len(y))
    score=v.mean()
    if boundary is not None: score=score+.25*v[0,boundary]
    if final:
        score=score+.5*v[0,-1]
        lf=[i for i,t in enumerate(y) if t==nl]
        if lf: score=score+.5*v[0,lf].mean()
    loss=-w*score
    assert loss.requires_grad and torch.isfinite(loss)
    (.01*loss).backward()
    return loss.detach().item()

def dump(x): return json.dumps(x,ensure_ascii=False,allow_nan=False)
def sha(p):
    with p.open("rb") as f: return hashlib.file_digest(f,"sha256").hexdigest()
def load(p): return torch.load(p,map_location="cpu",weights_only=True,mmap=True)
opt=adam(m)
steps=[]
counts=Counter()
files={plan.name:sha(plan)}
pointer=run/"resume.json"
def slot(n): return run/f"state{(n+7)//8%2}.pth"
def check(n):
    state=opt.state_dict()["state"]
    assert state and {a["step"].item() for a in state.values()}=={n}
    assert all(torch.isfinite(a[k]).all() for a in state.values() for k in ("exp_avg","exp_avg_sq"))

if pointer.exists():
    info=json.loads(pointer.read_text())
    n=info["step"]
    assert 0<n<=B and (n%8==0 or n==B) and sha(slot(n))==info["sha"]
    saved=torch.load(slot(n),map_location="cpu",weights_only=True)
    meta=json.loads(saved["meta"])
    assert saved["step"]==len(meta["steps"])==n and meta["run"]==run.name
    steps,files=meta["steps"],meta["files"]
    counts.update(meta["counts"])
    assert all(sha(run/k)==v for k,v in files.items())
    m.load_state_dict(saved["model"],strict=True)
    opt.load_state_dict(saved["optimizer"])
    del saved
    check(n)
    print("Resumed after block",n)

def commit(n):
    check(n)
    if n in (8,64,128,B) or n%256==0:
        snapshot(n)
        name=f"out/mix_{n}_fp32.pth"
        files[name]=sha(run/name)
    meta=dump(dict(run=run.name,steps=steps,counts=counts,files=files))
    path=slot(n)
    state=opt.state_dict()
    temp=path.with_suffix(".tmp")
    torch.save(dict(model=m.state_dict(),optimizer=state,step=n,meta=meta),temp)
    saved=load(temp)
    assert saved["meta"]==meta and saved["step"]==n
    assert all(torch.equal(v.detach().cpu(),saved["model"][k]) for k,v in m.state_dict().items())
    assert saved["optimizer"]["param_groups"]==state["param_groups"]
    for i,a in state["state"].items():
        for k,v in a.items(): assert torch.equal(v.cpu(),saved["optimizer"]["state"][i][k])
    temp.replace(path)
    tmp=run/"resume.tmp"
    tmp.write_text(dump(dict(step=n,sha=sha(path))))
    tmp.replace(pointer)
    print("Checkpoint verified | block",n,flush=True)

start=time.monotonic()
offset=len(steps)
pending=[]
for i in range(offset,B):
    batch,lines,aux=[],[],[]
    for j in range(8*i+1,min(8*i+8,N)+1):
        line,x,g=cases[j-1]
        tape=[]
        draws=[]
        for t in range(4):
            spans=[]
            b=draw(x,9300000+4*(j-1)+t)
            b.update(metrics(g,b))
            b["cut"]=spans[-1][0]-len(tape[-1][0])
            draws.append(b)
        binary=[int(b["reward"]==3) for b in draws]
        adv=advantage(binary)
        assert len(tape)==4 and all(v<=0 or y for v,y in zip(adv,binary))
        bad=any(not b["active"] or b["decode_changed"] for b in draws)
        kind="skip" if bad else "mixed" if 0<sum(binary)<4 else "flat"
        counts[kind]+=1
        counts["strict"]+=sum(binary)
        record=dict(line=line,tape=tape,gold=g,draws=draws,adv=adv,kind=kind,policy_step=len(steps))
        pending.append(dump(record))
        key=f"math{len(g)}_"
        counts[key+kind]+=1
        for b in draws:
            counts[key+"strict"]+=int(b["reward"]==3)
            for q in ("covered","repeat","short"): counts[key+q]+=int(b[q])
        if kind=="mixed":
            aux.append(targets(g,draws,tape))
            lines.append(line)
            batch.extend(zip(tape,adv,strict=True))
    m.eval().requires_grad_(True)
    opt.zero_grad(set_to_none=True)
    pairs=[backward(rec,v,len(batch)) for rec,v in batch]
    assert len(aux)==len(lines)==len(batch)//4
    he=sum(ce(ctx,y,1/(len(aux)*len(items)),True) for items in aux for ctx,y in items.items())
    guides=refs[8*i:8*i+8]
    guide=sum(ce(p,y,1/len(guides),False,k) for p,y,k in guides)
    sup=0.
    for z in teacher[6*(i%128):6*(i%128)+6]:
        parts=z["parts"]
        for k,(ctx,y) in enumerate(parts):
            sup+=ce(ctx,y,1/(6*len(parts)),k==len(parts)-1)
    errors=[v for ds1,k in pairs for v in ds1]
    kl=statistics.mean(k for ds1,k in pairs) if pairs else 0.
    outside=sum(not math.log(.8)<=v<=math.log(1.2) for v in errors)
    norm=torch.nn.utils.clip_grad_norm_(m.parameters(),1.,error_if_nonfinite=True).item()
    assert all(map(math.isfinite,[norm,kl,*errors])) and norm>0
    opt.step()
    opt.zero_grad(set_to_none=True)
    m.eval().requires_grad_(False)
    n=i+1
    counts["rl_steps" if batch else "aux_only"]+=1
    steps.append(dict(lines=lines,groups_seen=j,ce=he,aux_ce=sup,call_ce=guide,grad_norm=norm,sampled_kl=kl,active=len(errors),outside=outside))
    elapsed=time.monotonic()-start
    print(f"Block {n}/{B} | triple strict {counts['math3_strict']} | guide {guide:.4f} | groups {j} | mixed {len(lines)} | strict {counts['strict']}/{4*j} | KL {kl:.5f} | CE {he:.4f}/{sup:.4f} | grad {norm:.4f} | ETA {elapsed*(B-n)/(n-offset)/60:.1f} min")
    if n%8==0 or n==B:
        name=f"part_{n:03d}.jsonl"
        assert len(pending)==min(n*8,N)-64*((n-1)//8)
        (run/name).write_text("\n".join(pending)+"\n")
        files[name]=sha(run/name)
        pending=[]
        commit(n)

updates=len(steps)
assert updates==B==counts["rl_steps"]+counts["aux_only"] and counts["rl_steps"]>0
assert all(torch.equal(before[k],v.detach().cpu()) for k,v in refnet.state_dict().items())
assert all(sha(run/k)==v for k,v in files.items())
with (run/"rollouts.jsonl").open("wb") as f:
    for n in [*range(8,B,8),B]:
        for z in read(run/f"part_{n:03d}.jsonl"):
            assert len(z.pop("tape"))==4
            f.write((dump(z)+"\n").encode())
records=list(read(run/"rollouts.jsonl"))
assert [(z["line"],z["policy_step"]) for z in records]==[(c[0],i//8) for i,c in enumerate(cases)]
assert [b["seed"] for z in records for b in z["draws"]]==list(range(9300000,9300000+4*N))
assert sum(len(s["lines"]) for s in steps)==counts["mixed"]
assert counts["strict"]==sum(reward(z["gold"],b["turns"],b["eos"],b["trace"])==3 for z in records for b in z["draws"])
after=load(run/f"out/mix_{B}_fp32.pth")
assert any(not torch.equal(v,before[k]) for k,v in after.items())
ck=slot(B)
state=opt.state_dict()
states=state["state"]
assert states and {t["step"].item() for t in states.values()}=={updates}
assert all(t[k].dtype==torch.float32 and torch.isfinite(t[k]).all()
           for t in states.values() for k in ("exp_avg","exp_avg_sq"))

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

print("AdamW reload PASS | updates",updates,"| peak MiB",round(torch.cuda.max_memory_allocated()/2**20,1))

print("Train only",dict(counts))
report=dict(counts=counts,steps=steps,updates=B,groups=N,call_ce=.01,boundary=.25,lr=3e-7,beta=.1,ce=.01,aux_ce=.01,reference="mix96")
(run/"report.json").write_text(dump(report)+"\n")
PY
sha256sum --strict --quiet -c "$mix/input.sha256"
cd "$run"
sha256sum --strict -c input.sha256
sha256sum out/*.pth state?.pth resume.json source.commit input.sha256 plan.jsonl part_*.jsonl train.log report.json rollouts.jsonl > SHA256SUMS
sha256sum --strict --quiet -c SHA256SUMS
grep -v '  part_' SHA256SUMS
echo "STEP 93 FULL MATH PASS | mix96 | verified" > DONE.tmp
echo 0 > exit.code
trap - EXIT
mv DONE.tmp DONE
cat DONE
echo "P16v run: $run"
P16V
