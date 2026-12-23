#!/usr/bin/env bash
set -euo pipefail
umask 077
: "${MINIMIND_REPLAY_ROOT:?Set MINIMIND_REPLAY_ROOT to an external replay directory}"
test -d "$MINIMIND_REPLAY_ROOT"
test ! -L "$MINIMIND_REPLAY_ROOT"
MM_REPLAY_STAGE_DIR="$(realpath "$MINIMIND_REPLAY_ROOT")/agent71_xJ17s6KH"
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
  "bash -s -- $tag" <<'P16V' 2>&1 | tee -a "$here/update.log"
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
run=$(mktemp -d "$runs/agent_update71_XXXXXXXX")
echo "P16v run: $run"
trap 'echo "$?" > "$run/exit.code"' EXIT
git rev-parse HEAD > "$run/source.commit"
sha256sum "$actor" "$archive" "$REPORT70" "$rw/reward63.py" > "$run/input.sha256"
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
print(torch.cuda.get_device_name(0),"| BF16 autocast | T=0.8 | 3 x 256 | 2 groups x 4 | AdamW 3e-7 | 1 update")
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
    assert expected==mask and sum(mask)>0 and len(spans)==len(turns)
    tape.append((p,ids,mask,lp))
    return dict(seed=seed,turns=turns,eos=eos,trace=trace,unfinished=last,
                decode_changed=any(changed),length=len(p)+len(ids),active=sum(mask))

import os,statistics
from trainer.rollout_engine import compute_per_token_logps

rows=list(read(Path(os.environ["ARCHIVE70"])))
assert len(rows)==len(cases)==60
stats={n:Counter() for n in (1,2,3)}
pool=[]
def advantage(v):
    avg=statistics.mean(v)
    return [(a-avg)/(statistics.pstdev(v)+1e-4) for a in v]

for j,((line,x,g),z) in enumerate(zip(cases,rows,strict=True),1):
    assert line==z["line"] and list(g.items())==list(z["gold"].items())
    v=[]
    for t,b in enumerate(z["draws"]):
        assert b["seed"]==690000+4*j+t
        assert all(b[k]==val for k,val in metrics(g,b).items())
        v.append(b["reward"])
    assert len(v)==4
    binary=advantage([int(r==3) for r in v])
    assert all(a<=0 or r==3 for r,a in zip(v,binary))
    c=stats[len(g)]
    c["raw_spread"]+=int(max(v)>min(v))
    c["raw_positive_non_strict"]+=sum(a>1e-9 and r!=3 for r,a in zip(v,advantage(v)))
    c["covered_not_strict"]+=sum(b["covered"] and b["reward"]!=3 for b in z["draws"])
    c["binary_mixed"]+=int(max(binary)>0)
    if len(g)==2 and max(binary)>0:
        pool.append((line,x,g,z))
print("Reward and coverage replay 240/240 | binary positive non-strict 0")
for n,c in stats.items(): print("Targets",n,dict(c))
assert len(pool)>=2

def backward(rec,a):
    p,ids,mask,lp=rec
    seq=torch.tensor([p+ids],device="cuda:0",dtype=torch.long)
    keep=torch.tensor(mask,device="cuda:0",dtype=torch.bool)
    old=torch.tensor(lp,device="cuda:0",dtype=torch.float32)[keep]
    with torch.autocast("cuda",dtype=torch.bfloat16):
        cur=compute_per_token_logps(m,seq,len(ids),attention_mask=torch.ones_like(seq))
    delta=cur[0].float()[keep]-old
    ratio=delta.exp()
    loss=-torch.minimum(ratio*a,ratio.clamp(0.8,1.2)*a).mean()/8
    assert loss.requires_grad and torch.isfinite(ratio).all() and torch.isfinite(loss)
    loss.backward()
    return delta.detach().tolist()

selected=json.loads(Path(os.environ["REPORT70"]).read_text())["groups"]
assert len(selected)==len({z["line"] for z in selected})==2
batch=[]
for report in selected:
    line,x,g,z=next(t for t in pool if t[0]==report["line"])
    tape=[]
    for b in z["draws"]:
        spans=[]
        y=draw(x,b["seed"])
        y.update(metrics(g,y))
        assert y==b,(line,b["seed"],"rollout mismatch")
    scores=[b["reward"] for b in z["draws"]]
    adv=advantage([int(r==3) for r in scores])
    assert [b["seed"] for b in z["draws"]]==report["seeds"]
    assert scores==report["scores"] and adv==report["adv"] and min(adv)<0<max(adv)
    assert len(tape)==4 and sum(sum(t[2]) for t in tape)==report["active"]
    batch.extend(zip(tape,adv,strict=True))
    print("Replayed",line,"scores",scores,"active",report["active"])
assert len(batch)==8

@torch.no_grad()
def gaps():
    vals=[]
    for (p,ids,mask,_),a in batch:
        seq=torch.tensor([p+ids],device="cuda:0",dtype=torch.long)
        keep=torch.tensor(mask,device="cuda:0",dtype=torch.bool)
        lp=compute_per_token_logps(m,seq,len(ids),attention_mask=torch.ones_like(seq))
        vals.append((lp[0].float()[keep].mean().item(),a))
    out=[]
    for j in (0,4):
        group=vals[j:j+4]
        out.append(statistics.mean(v for v,a in group if a>0)-statistics.mean(v for v,a in group if a<0))
    assert all(map(math.isfinite,out))
    return out

def adam(net):
    return torch.optim.AdamW(net.parameters(),lr=3e-7,weight_decay=0.,foreach=False)

assert all(p.dtype==torch.float32 for p in m.parameters())
before={k:v.detach().cpu().clone() for k,v in m.state_dict().items()}
pre=gaps()
m.eval().requires_grad_(True)
opt=adam(m)
opt.zero_grad(set_to_none=True)
errors=[]
for rec,a in batch:
    errors.extend(backward(rec,a))
assert all(map(math.isfinite,errors))
outside=sum(not math.log(.8)<=v<=math.log(1.2) for v in errors)
norm=torch.nn.utils.clip_grad_norm_(m.parameters(),1.0,error_if_nonfinite=True).item()
print("Active",len(errors),"outside clip",outside,"grad norm",norm)
assert outside==0 and math.isfinite(norm) and norm>0
opt.step()
opt.zero_grad(set_to_none=True)
post=gaps()
shift=[b-a for a,b in zip(pre,post)]
print("FP32 logp gaps before",pre,"after",post,"mean shift",statistics.mean(shift))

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
assert states and {t["step"].item() for t in states.values()}=={1}
assert all(t[k].dtype==torch.float32 and torch.isfinite(t[k]).all()
           for t in states.values() for k in ("exp_avg","exp_avg_sq"))

out=run/"out/agent_update1_768.pth"
ck=run/"checkpoints/agent_update1_768.pth"
out.parent.mkdir()
ck.parent.mkdir()
torch.save(half,out)
torch.save(dict(model=after,optimizer=state,step=1),ck)
def load(path): return torch.load(path,map_location="cpu",weights_only=True,mmap=True)
saved=load(ck)
net=MiniMindForCausalLM(MiniMindConfig(hidden_size=768,num_hidden_layers=8,use_moe=False))
net.load_state_dict(saved["model"],strict=True)
assert saved["step"]==1 and all(torch.equal(v,after[k]) for k,v in net.state_dict().items())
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
print("Model, export and AdamW reload PASS | optimizer states",len(states),"step 1")
print("Peak allocated MiB",round(torch.cuda.max_memory_allocated()/2**20,1))
report=dict(groups=selected,updates=1,lr=3e-7,weight_decay=0,grad_norm=norm,
            active=len(errors),outside=outside,changed=changed,exported=exported,
            pre=pre,post=post,shift=shift)
(run/"report.json").write_text(json.dumps(report,indent=2,allow_nan=False)+"\n")
PY
cd "$run"
sha256sum --strict -c input.sha256
sha256sum out/*.pth checkpoints/*.pth source.commit input.sha256 train.log report.json > SHA256SUMS
cat SHA256SUMS
sha256sum --strict -c SHA256SUMS
echo "STEP 71 UPDATE PASS | 2 groups | 8 trajectories | 1 optimizer update" | tee DONE
echo "P16v run: $run"
P16V
