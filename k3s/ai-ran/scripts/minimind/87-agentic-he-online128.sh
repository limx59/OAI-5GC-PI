#!/usr/bin/env bash
set -euo pipefail
umask 077
: "${MINIMIND_REPLAY_ROOT:?Set MINIMIND_REPLAY_ROOT to an external replay directory}"
test -d "$MINIMIND_REPLAY_ROOT"
test ! -L "$MINIMIND_REPLAY_ROOT"
MM_REPLAY_STAGE_DIR="$(realpath "$MINIMIND_REPLAY_ROOT")/agent87_7jLWs5Ve"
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
export OLD72="$runs/agent_pilot72_96CPF0Jc/rollouts.jsonl"
export DEV84="$runs/agent_valid84_nA4hyWJx/cohort.jsonl"
sha256sum --strict -c - <<SUMS
f9ae224755122e107c7f0bad0159643b9b64d14a3b6a693469b7bbd290a6cf08  $OLD72
b3ae9d3a6f8044a8b5d5a14668d0cb7a3ad2bb043093e637b40ae01bbbbb52ae  $DEV84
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
run=$(mktemp -d "$runs/agent_he87_XXXXXXXX")
echo "P16v run: $run"
trap 'echo "$?" > "$run/exit.code"' EXIT
git rev-parse HEAD > "$run/source.commit"
sha256sum "$OLD72" "$DEV84" "$PWD/trainer/train_agent.py" "$d/math-dev.jsonl" \
  "$s/train.meta.jsonl" "$mc/train.meta.jsonl" "$actor" "$archive" "$ref" "$s/dev.meta.jsonl" "$d/math-train.jsonl" "$REPORT70" "$rw/reward63.py" > "$run/input.sha256"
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
for key,n in (("OLD72",32),("DEV84",80)):
    old=list(read(Path(os.environ[key])))
    assert len(old)==n
    for z in old: blocked.update(z["gold"])
rng=random.Random(87)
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
    if k not in ((2,1),(2,2)) or counts[k]>=64 or blocked.intersection(g): continue
    counts[k]+=1
    blocked.update(g)
    cases.append((i+1,x,g))
    if len(cases)==128: break
assert counts=={(2,1):64,(2,2):64}
expr=[e for _,_,g in cases for e in g]
assert len(expr)==len(set(expr))==256 and excluded.isdisjoint(expr)
print("Train pool | (targets, calculator position)",dict(sorted(counts.items())))
print("Distinct expressions 256 | Steps 69,72,84 excluded | Step 52 math train, 64 train, math-dev and 68 exact expression overlap 0")
assert torch.cuda.is_bf16_supported()
run.mkdir(exist_ok=True)
print("Results:",run)
print(torch.cuda.get_device_name(0),"| BF16 autocast | T=0.8 | 3 x 256 | HE online 128 x 4 | AdamW 3e-7 | beta 0.1")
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
(run/"out").mkdir()
def snapshot(label):
    path=run/"out"/f"HE_{label}_fp32.pth"
    state={k:v.detach().cpu() for k,v in m.state_dict().items()}
    assert len(state)==91 and all(v.dtype==torch.float32 and torch.isfinite(v).all() for v in state.values())
    torch.save(state,path)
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
        left,right=[obs[k] for k in g]
        text=left+"\n"+right
        assert reward(g,u[:-1]+[text],e,tr)==3
        cut=b["cut"]
        assert 0<cut<len(ids) and ids[-1]==end and not mask[-1] and all(mask[cut:-1])
        assert tok.decode(ids[cut:-1],skip_special_tokens=False)==u[-1]
        prefix=tuple(p+ids[:cut])
        y=enc(text)+[end]
        assert y==enc(left)+[nl]+enc(right)+[end] and y.count(nl)==y.count(end)==1
        prev=distinct.setdefault(prefix,y)
        assert tok.decode(y[:-1])==text and prev==y
        counts["mixed_valid"]+=1
        counts["mixed_corrected"]+=int(b["reward"]!=3)
    assert distinct
    return distinct

def final_ce(groups):
    total=0.
    for items in groups:
        w=1/(len(groups)*len(items))
        for prefix,y in items.items():
            seq=torch.tensor([list(prefix)+y],device="cuda:0",dtype=torch.long)
            with torch.autocast("cuda",dtype=torch.bfloat16):
                v=compute_per_token_logps(m,seq,len(y),attention_mask=torch.ones_like(seq))
            assert v.shape==(1,len(y))
            v=v.float()
            ce=-(v.mean()+.5*v[0,y.index(nl)]+.5*v[0,-1])*w
            assert ce.requires_grad and torch.isfinite(ce)
            total+=ce.detach().item()
            (.01*ce).backward()
    return total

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
            b=draw(x,870000+4*(j-1)+t)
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
        print(json.dumps(record,ensure_ascii=False,allow_nan=False),file=log,flush=True)
        if kind=="mixed":
            aux.append(targets(g,draws,tape))
            lines.append(line)
            batch.extend(zip(tape,adv,strict=True))
        if len(batch)==8 or (j==128 and batch):
            m.eval().requires_grad_(True)
            opt.zero_grad(set_to_none=True)
            pairs=[backward(rec,v,len(batch)) for rec,v in batch]
            assert len(aux)==len(lines)==len(batch)//4
            ce=final_ce(aux)
            errors=[v for ds1,k in pairs for v in ds1]
            kl=statistics.mean(k for ds1,k in pairs)
            outside=sum(not math.log(.8)<=v<=math.log(1.2) for v in errors)
            norm=torch.nn.utils.clip_grad_norm_(m.parameters(),1.,error_if_nonfinite=True).item()
            assert all(map(math.isfinite,[norm,kl,*errors])) and norm>0
            opt.step()
            opt.zero_grad(set_to_none=True)
            m.eval().requires_grad_(False)
            steps.append(dict(lines=lines,groups_seen=j,ce=ce,prefixes=sum(map(len,aux)),grad_norm=norm,sampled_kl=kl,active=len(errors),outside=outside))
            print("Update",len(steps),steps[-1])
            if len(steps) in (6,12,24): snapshot(len(steps))
            batch,lines,aux=[],[],[]
        if j%4==0: print("Groups",j,"/128",dict(counts),"seconds",round(time.monotonic()-start,1))
updates=len(steps)
assert updates>0,"No usable mixed groups. Weights not saved."
assert not batch and updates==(counts["mixed"]+1)//2<=64
assert all(torch.equal(before[k],v.detach().cpu()) for k,v in refnet.state_dict().items())
print("Reference unchanged | updates",updates,"| unique parameters",len(list(m.parameters())))

records=list(read(run/"rollouts.jsonl"))
assert len(records)==128 and len({z["line"] for z in records})==128
assert [b["seed"] for z in records for b in z["draws"]]==list(range(870000,870512))
assert [(z["policy_step"],z["line"]) for z in records if z["kind"]=="mixed"]==[
    (i,line) for i,t in enumerate(steps) for line in t["lines"]]
assert not aux and counts["mixed_valid"]-counts["mixed_corrected"]==sum(
    b["reward"]==3 for z in records if z["kind"]=="mixed" for b in z["draws"])
after=snapshot("final")
assert any(not torch.equal(v,before[k]) for k,v in after.items())
ck=run/"checkpoints/HE_final.pth"
ck.parent.mkdir()
state=opt.state_dict()
states=state["state"]
assert states and {t["step"].item() for t in states.values()}=={updates}
assert all(t[k].dtype==torch.float32 and torch.isfinite(t[k]).all()
           for t in states.values() for k in ("exp_avg","exp_avg_sq"))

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

print("AdamW reload PASS | updates",updates,"| peak MiB",round(torch.cuda.max_memory_allocated()/2**20,1))
print("Train only",dict(counts),"| CE prefixes",sum(z["prefixes"] for z in steps))
report=dict(counts=counts,steps=steps,updates=updates,lr=3e-7,beta=.1,ce=.01,extra_lf=.005,extra_eos=.005)
(run/"report.json").write_text(json.dumps(report,indent=2,allow_nan=False)+"\n")
PY
cd "$run"
sha256sum --strict -c input.sha256
sha256sum out/*.pth checkpoints/*.pth source.commit input.sha256 train.log report.json rollouts.jsonl | tee SHA256SUMS
sha256sum --strict -c SHA256SUMS
echo "STEP 87 HE ONLINE PASS | 128 groups | 512 draws | training only" | tee DONE
echo "P16v run: $run"
P16V
