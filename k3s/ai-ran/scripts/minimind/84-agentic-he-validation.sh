#!/usr/bin/env bash
set -euo pipefail
umask 077
: "${MINIMIND_REPLAY_ROOT:?Set MINIMIND_REPLAY_ROOT to an external replay directory}"
test -d "$MINIMIND_REPLAY_ROOT"
test ! -L "$MINIMIND_REPLAY_ROOT"
MM_REPLAY_STAGE_DIR="$(realpath "$MINIMIND_REPLAY_ROOT")/agent84_zf2aSKJ0"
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
  "bash -s -- $tag" <<'P16V' 2>&1 | tee -a "$here/paired.log"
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
export PILOT="$runs/agent_pilot72_96CPF0Jc"
exec 9<"$runs/train.lock"
flock -n 9 || { echo "GPU busy"; exit 1; }
test -s "$p/DONE"
test "$(cat "$p/exit.code")" = 0
test "$(git rev-parse HEAD)" = 96de8920ad12d888fb5c1c8ab4a42065f4c2ed98
git diff --quiet HEAD -- model trainer dataset/lm_dataset.py
sha256sum --strict -c - <<SUMS
5ca94ed4b4c03fb09bcdf28a7af9bedf8d1e4229479ef92432935549beab3d4d  $runs/agent_lfeos83_UmUA6ltg/answers.jsonl
eb16a154990cc8cb0a7d211167d16a4225abbcc0c083e2cd9541d3e2ab957ee9  $mc/dev.meta.jsonl
284d985ef096a5d6a3d609bd8a17b473082e874074e5cb61db5fea9068613435  $runs/agent_lf81_Sbnwmb00/answers.jsonl
59fb372859a7c420dfcb7726c4274b692ba448a99b28897c8537add1d25229fe  $runs/agent_ce79_hqWqiCZS/answers.jsonl
fd54f8f0cdf3745707812a2a8052a35feb3655e672fe3083e2283c581f8411b3  $runs/agent_aux78_o3jHj7W8/effects.jsonl
ef3f5e24da9dc8cf48d78a1c183e3175f42f34e405f387ffc3538f1186ac9576  $runs/agent_eos76a_33Efj26D/tape.jsonl
af463650ad88cd3dd6b44ee4ff2da1c1870f4a2962456d5cb94c545b8d552109  $runs/agent_eos76a_33Efj26D/effects.jsonl
de3349c7efa170f858bd952f78c4b5afdb3ff8a2232a619c2c3047c413c953a7  $runs/agent_final75_XOfzUcbO/boundary.jsonl
d35958ccf336511c0b5c5f04dd481b81b84ba130f9469b0ebd2c6f60c4bbd588  $runs/agent_paired73_9Vn41094/paired.jsonl
f9ae224755122e107c7f0bad0159643b9b64d14a3b6a693469b7bbd290a6cf08  $PILOT/rollouts.jsonl
1d8cb7c9bbd054b455cecedc0f13ddc969347ed90b69b8afd8d051f90316ddce  $PILOT/out/agent_pilot32_768.pth
7d6625ac3c4c7a0ed75960dabd2551cfe9c76bb956ee5e97cc4862f061e766d6  $PILOT/checkpoints/agent_pilot32_768.pth
7f7a28adb8ef2b3199814f44537f559d06d8b7278733f1f26f90f78eabaeaa15  $PILOT/answers.jsonl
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
(
  cd "$PILOT"
  test -s DONE
  test "$(cat exit.code)" = 0
  grep -Fxq "$(sha256sum rollouts.jsonl)" SHA256SUMS
  sha256sum --strict -c SHA256SUMS
)
run=$(mktemp -d "$runs/agent_valid84_XXXXXXXX")
echo "P16v run: $run"
trap 'echo "$?" > "$run/exit.code"' EXIT
export ARCHIVE70="$archive"
export PYTHONPATH="$rw:$runs/reward_test_cOhZVVVG/deps:$PWD:$PWD/trainer"
"$HOME/.venv-minimind-train/bin/python" -Bu - "$actor" "$ref" "$d" "$mc" "$s" "$run" <<'PY' 2>&1 | tee "$run/paired.log"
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
rng=random.Random(69)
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
    if counts[k]>=10 or blocked.intersection(g): continue
    counts[k]+=1
    blocked.update(g)
    cases.append((i+1,x,g))
    if len(cases)==60: break
assert counts=={(n,p):10 for n in (1,2,3) for p in (1,2)}
expr=[e for _,_,g in cases for e in g]
assert len(expr)==len(set(expr))==120 and excluded.isdisjoint(expr)
print("Train pool | (targets, calculator position)",dict(sorted(counts.items())))
print("Distinct expressions 120 | Step 52 math train, 64 train, math-dev and 68 exact expression overlap 0")
assert torch.cuda.is_bf16_supported()
run.mkdir(exist_ok=True)
print("Results:",run)
print(torch.cuda.get_device_name(0),"| BF16 autocast | T=0.8 | 3 x 256 | fixed tape | HE and LF | 6 steps each | fresh dual dev")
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
        prompt_tokens.append(kw["prompt_ids"][0].tolist())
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

rows=list(read(Path(os.environ["ARCHIVE70"])))
assert len(rows)==len(cases)==60
pilot=Path(os.environ["PILOT"])
train=list(read(pilot/"rollouts.jsonl"))
assert len(train)==32 and not set(expr).intersection(e for z in train for e in z["gold"])
def win(b): return int(b["reward"]==3)
def hits(bs): return sum(map(win,bs))
hist=Counter(hits(z["draws"]) for z in train)
assert all(len(z["draws"])==4 for z in train)
assert sum(k*v for k,v in hist.items())==26 and hist[0]+hist[4]==20
print("Step 72 strict per group",dict(sorted(hist.items())),"| all wrong",hist[0],"all correct",hist[4])
R,C,E="Replay1280","Agent32-ckpt","Agent32-export"
def sig(b): return b["turns"],b["eos"],b["trace"]
drift=[]
for i,((c,a),(q,v)) in enumerate(zip(read(ref),read(pilot/"answers.jsonl"),strict=True),1):
    assert c==q and a[R]==v[R]
    if sig(a[R])!=sig(v["Agent32"]): drift.append((i,c[0]))
assert i==504
print("Greedy trajectory changes /504",len(drift),Counter(t for _,t in drift),drift[:12])
def load(p): return torch.load(p,map_location="cpu",weights_only=True,mmap=True)
ck=load(pilot/"checkpoints/agent_pilot32_768.pth")
ex=load(pilot/"out/agent_pilot32_768.pth")
assert ck["step"]==6 and ck["model"].keys()==ex.keys()
assert all(torch.equal(v.half(),ex[k]) for k,v in ck["model"].items())
base=load(actor)
keys=[n for n,_ in m.named_parameters()]
def dist(u,v):
    return math.sqrt(sum((u[k].float()-v[k].float()).square().sum().item() for k in keys))
print("L2 change vs Replay | checkpoint",dist(ck["model"],base),"export",dist(ex,base),
      "rounding error",dist(ck["model"],ex))

from types import SimpleNamespace

paired=list(read(run.parent/"agent_paired73_9Vn41094/paired.jsonl"))
dual={i:(x,g) for i,x,g in cases if len(g)==2}

assert len(paired)==len(dual)==20

flips=[]
same=common=0

for z in paired:
    i=z["line"]
    x,g=dual[i]

    assert list(g.items())==list(z["gold"].items())

    for b,c in zip(z["draws"][R],z["draws"][C],strict=True):
        assert b["seed"]==c["seed"]

        if all(t["covered"] and t["reward"] in (0,3) for t in (b,c)):
            common+=1
            same+=b["turns"][:-1]==c["turns"][:-1] and b["trace"]==c["trace"]

        if win(b)!=win(c):
            flips.append((i,x,g,{R:b,C:c}))

assert common==43 and len(flips)==10

print("Same pre-final turns and trace",same,"/",common)

eosid=tok.eos_token_id

def enc(s):
    return tok(s,add_special_tokens=False).input_ids

nl,=enc("\n")

assert nl!=eosid

dbl=enc("\n\n")

print("LF",nl,"double LF",dbl,"EOS",eosid)

assert len(dbl)==1 or dbl==[nl,nl]

class Fixed:
    def rollout(self,**kw):
        prefixes.append(kw["prompt_ids"][0].tolist())
        t=parts.pop(0)
        ids=torch.tensor([enc(t)+[eosid]])

        assert ids.size(1)<=kw["max_new_tokens"]

        return SimpleNamespace(
            completions=[t],
            completion_ids=ids,
            completion_mask=torch.ones_like(ids),
            per_token_logps=torch.zeros_like(ids,dtype=torch.float32)
        )

trace=[]

pool=[("probe2",i,x,g) for i,(x,g) in dual.items()]

for c,_ in read(ref):
    if c[0] not in ("multi1","multi2"):
        continue

    x=c[3]

    pool.append((
        c[0],c[2],x,
        gold(x["messages"][-1]["content"],x["gt"],x["tools"])
    ))

assert Counter(k for k,*_ in pool)=={
    "probe2":20,"multi1":40,"multi2":40
}

inputs=[]

for k,i,x,g in pool:
    assert len(g)==int(k[-1])

    tags="\n".join(
        "<tool_call>\n"+
        json.dumps(dict(name=M,arguments=dict(expression=e)))+
        "\n</tool_call>" for e in g
    )

    vals=[str(original(M,{"expression":e},{M})["result"]) for e in g]

    text="\n".join(vals)
    parts=[tags,text]
    prefixes=[]
    trace=[]

    res=A.rollout_single(
        Fixed(),tok,copy.deepcopy(x["messages"]),x["tools"],
        max_turns=3,max_new_tokens=256,
        thinking_ratio=0,device="cpu"
    )

    assert not parts and len(prefixes)==2
    assert reward(g,res[-2],[True,True],trace)==3

    q=prefixes[-1]
    a=enc(text)

    assert res[2]+res[3]==q+a+[eosid]
    assert res[4][-1]==0

    first=len(enc(vals[0]))

    assert a[:first]==enc(vals[0])

    if len(g)==2:
        assert len(a)>first and tok.decode(a[first:]).startswith("\n")

    inputs.append((k,i,q,a,first))

print("Fixed calls, observations, targets and EOS mask PASS",len(inputs))

@torch.no_grad()
def probe(q,a,n):
    t=torch.tensor([q+a],device="cuda:0")

    v=m(
        t,
        attention_mask=torch.ones_like(t),
        logits_to_keep=len(a)+1
    ).logits[0].float()

    assert len(v)==len(a)+1 and torch.isfinite(v).all()

    lp=v.log_softmax(-1)

    out=dict(
        stop_gap=float(v[-1,eosid]-v[-1,nl]),
        stop_p=float(lp[-1,eosid].exp()),
        exact_path=v.argmax(-1).tolist()==a+[eosid]
    )

    if n<len(a):
        if len(dbl)==1:
            out["blank_p"]=float(lp[n,dbl[0]].exp())

        elif a[n]==nl and n+1<len(a):
            out["blank_p"]=float((lp[n,nl]+lp[n+1,nl]).exp())

        else:
            u=torch.tensor([q+a[:n]+[nl]],device="cuda:0")

            z=m(
                u,
                attention_mask=torch.ones_like(u),
                logits_to_keep=1
            ).logits[0,-1].float()

            out["blank_p"]=float((lp[n,nl]+z.log_softmax(-1)[nl]).exp())

        out.update(
            continue_gap=float(v[n,a[n]]-v[n,eosid]),
            early_p=float(lp[n,eosid].exp()),
            lf_p=float(lp[n,nl].exp()),
            tail_lp=statistics.mean(
                float(lp[j,a[j]]) for j in range(n,len(a))
            )
        )

    return out

def advantage(v):
    avg=statistics.mean(v)
    return [(a-avg)/(statistics.pstdev(v)+1e-4) for a in v]

def backward(rec,a,size,add):
    p,ids,mask,lp=rec
    seq=torch.tensor([p+ids],device="cuda:0",dtype=torch.long)
    keep=torch.tensor(mask,device="cuda:0",dtype=torch.bool)
    if add:
        assert ids[-1]==eosid and mask[-1]==0 and lp[-1]<=0
        keep[-1]=True
    old=torch.tensor(lp,device="cuda:0",dtype=torch.float32)[keep]
    with torch.autocast("cuda",dtype=torch.bfloat16):
        cur=compute_per_token_logps(m,seq,len(ids),attention_mask=torch.ones_like(seq))
    delta=cur[0].float()[keep]-old
    ratio=delta.exp()

    with torch.no_grad(),torch.autocast("cuda",dtype=torch.bfloat16):
        ref_lp=compute_per_token_logps(refnet,seq,len(ids),attention_mask=torch.ones_like(seq))
    diff=ref_lp[0].float()[keep]-cur[0].float()[keep]
    kl=torch.expm1(diff)-diff
    terms=0.1*kl-torch.minimum(ratio*a,ratio.clamp(.8,1.2)*a)
    if add:
        assert len(terms)==sum(mask)+1 and sum(mask)>0
        eos_delta.append(float(delta[-1].detach()))
        loss=(terms[:-1].mean()+terms[-1]/sum(mask))/size
    else:
        loss=terms.mean()/size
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
control=m
opt=adam(control)
branch=MiniMindForCausalLM(MiniMindConfig(hidden_size=768,num_hidden_layers=8,use_moe=False))
branch.eval().requires_grad_(False).cuda()
check=list(read(run.parent/"agent_final75_XOfzUcbO/boundary.jsonl"))
assert [(d0["split"],d0["line"]) for d0 in check]==[(k,i) for k,i,*_ in inputs]
groups=[z for z in train if z["kind"]=="mixed"]
assert len(groups)==12 and ck["step"]==6
assert [z["policy_step"] for z in groups]==[j//2 for j in range(12)]

def update(net,optimizer,enable):
    global m
    m=net.eval().requires_grad_(True)
    optimizer.zero_grad(set_to_none=True)
    for rec,v,eligible in batch:
        ratios.extend(backward(rec,v,len(batch),False)[0])
    if enable:
        for prefix,target,w in aux:
            seq=torch.tensor([prefix+target],device="cuda:0",dtype=torch.long)
            with torch.autocast("cuda",dtype=torch.bfloat16):
                scores=compute_per_token_logps(m,seq,len(target),attention_mask=torch.ones_like(seq))
            assert scores.numel()==len(target)
            assert enable in extra and scores.shape==(1,len(target))
            ce=-scores.float().mean()*w
            lf,end=extra[enable]
            assert target[-1]==eosid and target.count(eosid)==1
            ce=ce-scores.float()[0,target.index(nl)]*w*lf
            if end: ce=ce-scores.float()[0,-1]*w*end
            assert ce.requires_grad and torch.isfinite(ce)
            ce_log.append(float(ce.detach()))
            (0.01*ce).backward()
    norm=torch.nn.utils.clip_grad_norm_(m.parameters(),1.,error_if_nonfinite=True).item()
    assert math.isfinite(norm) and norm>0
    optimizer.step()
    optimizer.zero_grad(set_to_none=True)
    m.requires_grad_(False)
    out=[probe(q,a,n) for k,i,q,a,n in inputs]
    m=control
    return norm,out

def verify(scores,name):
    delta=max(abs(b[key]-d0[name][key]) for d0,b in zip(check,scores,strict=True) for key in b)
    print("Step 75",name,"max absolute difference",delta)
    assert delta<1e-5

verify([probe(q,a,n) for k,i,q,a,n in inputs],R)
branch.load_state_dict(ck["model"],strict=True)
m=branch
verify([probe(q,a,n) for k,i,q,a,n in inputs],C)
m=control
oldsteps=json.loads((pilot/"report.json").read_text())["steps"]
assert len(oldsteps)==6 and len({z["line"] for z in train})==32

def fork(add):
    branch.load_state_dict(control.state_dict(),strict=True)
    alt=adam(branch)
    alt.load_state_dict(copy.deepcopy(opt.state_dict()))
    return step(branch,alt,add)

def step(net,optimizer,add):
    random.seed(seed)
    torch.manual_seed(seed)
    ans=update(net,optimizer,add)
    assert {v["step"].item() for v in optimizer.state_dict()["state"].values()}=={j+1}
    return ans

def put(f,x):
    print(json.dumps(x,ensure_ascii=False,allow_nan=False),file=f,flush=True)


source=run.parent/"agent_eos76a_33Efj26D"
tapes=list(read(source/"tape.jsonl"))
history=list(read(source/"effects.jsonl"))
assert len(tapes)==32 and len(history)==6
assert [(z["line"],z["gold"]) for z in tapes]==[(z["line"],z["gold"]) for z in train]
mixed=[z for z in tapes if z["kind"]=="mixed"]
assert len(mixed)==12
prepared=[]
usable=corrected=0
for j,old in enumerate(history):
    batch,aux=[],[]
    pair=mixed[2*j:2*j+2]
    assert old["step"]==j+1 and old["lines"]==[z["line"] for z in pair]
    for z in pair:
        g=z["gold"]
        assert z["policy_step"]==j and len(g)==2 and excluded.isdisjoint(g) and not set(expr).intersection(g)
        assert z["adv"]==advantage([win(b) for b in z["draws"]])
        distinct={}
        for b,rec,v,ok in zip(z["draws"],z["tape"],z["adv"],z["eligible"],strict=True):
            p,ids,mask,lp=rec
            assert ok and not b["decode_changed"] and ids[-1]==eosid and mask[-1]==0
            assert len(ids)==len(mask)==len(lp) and sum(mask)==b["active"]>0
            batch.append((rec,v,ok))
            turns,tr=b["turns"],b["trace"]
            assert reward(g,turns,b["eos"],tr)==b["reward"]
            if reward(g,turns[:-1]+["\n".join(map(str,g.values()))],b["eos"],tr)!=3: continue
            results={"".join(t["args"]["expression"].split()):str(t["result"]["result"]) for t in tr}
            text="\n".join(results[e] for e in g)
            assert reward(g,turns[:-1]+[text],b["eos"],tr)==3
            cut=len(ids)-1
            while cut and mask[cut-1]: cut-=1
            assert cut>0 and tok.decode(ids[cut:-1],skip_special_tokens=False)==turns[-1]
            prefix=tuple(p+ids[:cut])
            target=enc(text)+[eosid]
            assert target.count(eosid)==1 and tok.decode(target[:-1])==text
            assert distinct.setdefault(prefix,target)==target
            usable+=1
            corrected+=int(not win(b))
        assert distinct
        aux.extend((list(q),a,0.5/len(distinct)) for q,a in distinct.items())
    assert len(batch)==8 and math.isclose(sum(w for q,a,w in aux),1)
    prepared.append((batch,aux))
assert (usable,corrected)==(35,17)
print("48 RL draws | 35 valid chains | 17 corrected | unique prefixes",sum(len(a) for _,a in prepared))
print("Final only | observed values + LF + EOS | equal weight per prompt")

old=list(read(run.parent/"agent_aux78_o3jHj7W8/effects.jsonl"))
assert len(old)==len(prepared)==6
for j,(_,aux) in enumerate(prepared):
    assert old[j]["step"]==j+1 and old[j]["coefficient"]==.01
    assert old[j]["aux"]==list(map(list,aux))

ban=set(expr)
for z in train+tapes:
    ban.update(z["gold"])
for src in (mc/"train.meta.jsonl",mc/"dev.meta.jsonl",run.parent/"agent_lfeos83_UmUA6ltg/answers.jsonl"):
    for z in read(src): ban.update(z["gold"])
for c,_ in read(ref):
    ban.update(re.findall(r"[0-9()+*/-]+",c[3]["messages"][-1]["content"]))
for z in read(s/"train.meta.jsonl"):
    if z["call"] and z["call"]["name"]==M: ban.add(z["call"]["arguments"]["expression"])

ds84=AgentRLDataset(str(d/"math-dev.jsonl"),tok)
order84=list(range(len(ds84)))
random.Random(84).shuffle(order84)
dev=[]
used=set()
positions=[]
counts84=Counter()
for i in order84:
    x=ds84[i]
    if len(x["gt"])!=2: continue
    trace=[]
    try: g=gold(x["messages"][-1]["content"],x["gt"],x["tools"])
    except ValueError: continue
    pos=[t["function"]["name"] for t in x["tools"]].index(M)+1
    if counts84[pos]>=40 or ban.intersection(g) or used.intersection(g): continue
    dev.append((i+1,x,g))
    positions.append(pos)
    used.update(g)
    counts84[pos]+=1
    if len(dev)==80: break
trace=[]
assert len(dev)==80 and counts84=={1:40,2:40},counts84
assert len(used)==160 and ban.isdisjoint(used)
with (run/"cohort.jsonl").open("x") as f:
    for n,(i,x,g) in enumerate(dev):
        put(f,dict(line=i,position=positions[n],prompt=x["messages"][-1]["content"],
                   tools=x["tools"],gold=g,seeds=[840000+2*n,840001+2*n]))
print("Fresh dev | 80 prompts | 160 unique expressions | blocked overlap 0 | positions",dict(counts84))
print("Primary HE vs Replay1280 | secondary HE vs LF | end-to-end strict")
def outcome(g,b):
    if win(b): return "strict"
    u=b["turns"]
    if reward(g,u[:-1]+["\n".join(map(str,g.values()))],b["eos"],b["trace"])!=3:
        return "chain_or_eos"
    try:
        if num(u[-1])==next(iter(g.values())): return "early"
    except ValueError: pass
    return "other_final"

extra={"HE":(.5,.5),"LF":(1.,0.)}
arms=[R,*extra]
print("Extra LF and final EOS coefficients", {k:(.01*a,.01*b) for k,(a,b) in extra.items()})
assert (nl,eosid)==(234,2)
assert sum(len(a) for _,a in prepared)==13
for _,items in prepared:
    for prefix,target,w in items:
        left,right=tok.decode(target[:-1]).split("\n")
        assert left and right and target.count(nl)==1
        assert target==enc(left)+[nl]+enc(right)+[eosid]
print("13 final targets | single LF between two values | EOS last")
fixed={R:[z[R] for z in check]}
samples={}
start=time.monotonic()
with (run/"steps.jsonl").open("x") as log,(run/"answers.jsonl").open("x") as out:
    for name in arms:
        control.load_state_dict(before,strict=True)
        m=control.eval().requires_grad_(False)
        assert all(torch.equal(v.detach().cpu(),before[k]) for k,v in m.state_dict().items())
        if name!=R:
            opt=adam(control)
            for j,(batch,aux) in enumerate(prepared):
                seed=78000+j
                ratios,ce_log=[],[]
                norm,v=step(control,opt,name)
                assert len(ce_log)==len(aux)
                assert len(ratios)==sum(sum(rec[2]) for rec,_,_ in batch)
                assert all(map(math.isfinite,ratios))
                outside=sum(not math.log(.8)<=u<=math.log(1.2) for u in ratios)
                ep=statistics.mean(v[i]["early_p"] for i,q in enumerate(inputs) if q[0]=="multi2")
                print(name,j+1,"norm",round(norm,5),"CE",round(sum(ce_log),6),
                      "outside",outside,"/",len(ratios),"multi2 early_p",round(ep,7))
                put(log,dict(arm=name,extra_lf=.01*extra[name][0],extra_eos=.01*extra[name][1],step=j+1,lines=old[j]["lines"],norm=norm,ce=sum(ce_log),
                    outside=outside,tokens=len(ratios),max_abs_logratio=max(map(abs,ratios)),fixed=v))
            fixed[name]=v
            del opt
        if name=="HE":
            path=run/"HE_fp32.pth"
            with path.open("xb") as f:
                torch.save({k:v.detach().cpu() for k,v in m.state_dict().items()},f)
            saved=load(path)
            assert saved.keys()==before.keys() and all(saved[k].dtype==torch.float32 for k in keys)
            assert all(torch.equal(saved[k],v.detach().cpu()) for k,v in m.state_dict().items())
            m.load_state_dict(saved,strict=True)
            print("HE FP32 reload PASS | L2 vs Replay",dist(saved,before))
            del saved
        samples[name]=[]
        for n,(i,x,g) in enumerate(dev):
            bs=[]
            for k in range(2):
                spans,tape,prompt_tokens=[],[],[]
                b=draw(x,840000+2*n+k)
                b.update(metrics(g,b))
                b["outcome"]=outcome(g,b)
                b["prefix_ids"]=prompt_tokens[-1]
                b["last_ids"]=spans[-1][1]
                bs.append(b)
            samples[name].append(bs)
            put(out,dict(arm=name,line=i,gold=g,draws=bs))
            if (n+1)%10==0: print(name,n+1,"/80 | elapsed seconds",round(time.monotonic()-start))
        flat=sum(samples[name],[])
        print(name,"/160",dict(Counter(b["outcome"] for b in flat)),
              {k:sum(b[k] for b in flat) for k in ("covered","short","repeat","decode_changed")})
assert all(torch.equal(v.detach().cpu(),before[k]) for k,v in refnet.state_dict().items())
assert len(list(read(run/"steps.jsonl")))==12 and len(list(read(run/"answers.jsonl")))==240
print("=== Old fixed probes | Replay1280 HE LF ===")
for key in ("multi2","probe2","multi1"):
    ix=[i for i,q in enumerate(inputs) if q[0]==key]
    for metric in fixed[R][ix[0]]:
        vals=[[fixed[t][i][metric] for i in ix] for t in arms]
        print(key,metric,*[sum(v) if metric=="exact_path" else round(statistics.mean(v),7) for v in vals])
print("=== End-to-end strict | 80 fresh dev prompts x 2 paired seeds ===")
for a,b in [(R,"HE"),("LF","HE"),(R,"LF")]:
    pairs=list(zip(samples[a],samples[b],strict=True))
    d=[hits(y)-hits(x) for x,y in pairs]
    tr=[(i,j) for x,y in pairs for i,j in zip(x,y,strict=True)]
    assert len(tr)==160 and all(i["seed"]==j["seed"] for i,j in tr)
    print(b,"vs",a,"gained",sum(win(i)<win(j) for i,j in tr),"lost",sum(win(i)>win(j) for i,j in tr),
          "better/tied/worse",sum(v>0 for v in d),d.count(0),sum(v<0 for v in d))
    print("Flips",dict(Counter((i["outcome"],j["outcome"]) for i,j in tr if win(i)!=win(j))))
    cells=[[u for u,p in zip(d,positions,strict=True) if p==pos] for pos in (1,2)]
    assert list(map(len,cells))==[40,40]
    rng=random.Random(84)
    boot=sorted(.625*sum(sum(rng.choices(c,k=40)) for c in cells) for _ in range(10000))
    print("Delta pp",.625*sum(d),"position-stratified prompt bootstrap 95%",boot[250],boot[9749])
def index(groups):
    dd={b["seed"]:b for bs in groups for b in bs}
    assert set(dd)==set(range(840000,840160))
    return dd
fresh={a:index(samples[a]) for a in arms}
seeds=set(fresh[R])
def wins(d): return {k for k in d if win(d[k])}

gt={840000+2*n+k:list(g.values()) for n,(_,_,g) in enumerate(dev) for k in range(2)}
def repeat2(d):
    found=set()
    for k,b in d.items():
        if b["outcome"]!="other_final": continue
        parts=[v for v in re.split(r"[,，\n]",b["turns"][-1].strip()) if v.strip()]
        try:
            if list(map(num,parts[:3]))==gt[k]+gt[k][1:]: found.add(k)
        except ValueError: pass
    return found


common=set(seeds)
rep=repeat2(fresh["LF"])
for a,d in fresh.items():
    valid={k for k,b in d.items() if b["outcome"]!="chain_or_eos"}
    common&={k for k in valid if d[k]["prefix_ids"]==fresh[R][k]["prefix_ids"]}
    print(a,"valid",len(valid),"repeat2",len(repeat2(d)),"missing final EOS",sum(not b["eos"][-1] for b in d.values()))
    print(a,"strict by calculator position /80",[sum(hits(bs) for bs,p in zip(samples[a],positions,strict=True) if p==pos) for pos in (1,2)])
    print(a,"LF repeat2 outcomes",dict(Counter(d[k]["outcome"] for k in rep)))
print("Common valid same prefix",len(common),"strict",{a:len(wins(d)&common) for a,d in fresh.items()})
print("Peak allocated MiB",round(torch.cuda.max_memory_allocated()/2**20,1))
PY
cd "$run"
sha256sum HE_fp32.pth cohort.jsonl steps.jsonl answers.jsonl paired.log | tee SHA256SUMS
sha256sum --strict -c SHA256SUMS
echo "STEP 84 COMPLETE | 2 x 6 updates | 480 fresh draws | HE FP32 saved" | tee DONE
echo "P16v run: $run"
P16V
