#!/usr/bin/env bash
set -euo pipefail
umask 077
: "${MINIMIND_REPLAY_ROOT:?Set MINIMIND_REPLAY_ROOT to an external replay directory}"
test -d "$MINIMIND_REPLAY_ROOT"
test ! -L "$MINIMIND_REPLAY_ROOT"
MM_REPLAY_STAGE_DIR="$(realpath "$MINIMIND_REPLAY_ROOT")/agent73_t3YAEoAO"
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
run=$(mktemp -d "$runs/agent_paired73_XXXXXXXX")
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
print(torch.cuda.get_device_name(0),"| BF16 autocast | T=0.8 | 3 x 256 | 20 dual prompts x 4 seeds x 3 weights | no updates")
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

@torch.no_grad()
def gap(tape,bs):
    vals=[[],[]]
    for (p,ids,mask,_),b in zip(tape,bs,strict=True):
        if not sum(mask): return None
        seq=torch.tensor([p+ids],device="cuda:0",dtype=torch.long)
        keep=torch.tensor(mask,device="cuda:0",dtype=torch.bool)
        lp=compute_per_token_logps(m,seq,len(ids),attention_mask=torch.ones_like(seq))
        vals[win(b)].append(lp[0].float()[keep].mean().item())
    if all(vals): return statistics.mean(vals[1])-statistics.mean(vals[0])

groups=[]
fixed=[]
for (line,x,g),z in zip(cases,rows,strict=True):
    assert line==z["line"] and list(g.items())==list(z["gold"].items())
    if len(g)==2:
        assert len(z["draws"])==4
        groups.append(dict(line=line,gold=g,draws={},gap={}))
        fixed.append((x,z["draws"]))
assert len(groups)==20
start=time.monotonic()
same=0
tapes=[]
for name,w in [(R,None),(C,ck["model"]),(E,ex)]:
    if w is not None: m.load_state_dict(w,strict=True)
    m.eval().requires_grad_(False)
    for j,(z,(x,old)) in enumerate(zip(groups,fixed,strict=True)):
        tape=[]
        bs=[]
        for b in old:
            spans=[]
            y=draw(x,b["seed"])
            y.update(metrics(z["gold"],y))
            bs.append(y)
            if name==R: same+=int(y==b)
        if name==R: tapes.append(tape)
        z["draws"][name]=bs
        z["gap"][name]=gap(tapes[j],z["draws"][R])
        if (j+1)%5==0: print(name,j+1,"/20 | seconds",round(time.monotonic()-start,1))
    if name==R: print("Step 69 exact replay",same,"/80 | comparisons use fresh Replay1280")
    batch=[z["draws"][name] for z in groups]
    flat=sum(batch,[])
    print(name,"strict",hits(flat),"/80 | any",sum(hits(b)>0 for b in batch),"/20",
          {k:sum(b[k] for b in flat) for k in ("covered","repeat","short","decode_changed")})
for a,b in [(R,C),(R,E),(C,E)]:
    pairs=[(z["draws"][a],z["draws"][b]) for z in groups]
    delta=[hits(y)-hits(x) for x,y in pairs]
    traj=[(i,j) for x,y in pairs for i,j in zip(x,y,strict=True)]
    assert all(i["seed"]==j["seed"] for i,j in traj)
    print(b,"vs",a,"gained",sum(win(i)<win(j) for i,j in traj),"lost",sum(win(i)>win(j) for i,j in traj),
          "changed",sum(sig(i)!=sig(j) for i,j in traj),"/80")
    print("Prompts better/tied/worse",sum(v>0 for v in delta),delta.count(0),sum(v<0 for v in delta))
    if len(set(delta))>1:
        rng=random.Random(73)
        boot=sorted(25*statistics.mean(rng.choices(delta,k=20)) for _ in range(10000))
        print("Strict delta pp",25*statistics.mean(delta),"prompt bootstrap 95%",boot[250],boot[9749])
    shifts=[z["gap"][b]-z["gap"][a] for z in groups if z["gap"][a] is not None]
    if shifts: print("Fixed Replay FP32 logp gap shift | mean",round(statistics.mean(shifts),7),
                     "median",round(statistics.median(shifts),7),"positive",sum(v>0 for v in shifts),"/",len(shifts))
out=run/"paired.jsonl"
out.write_text("".join(json.dumps(z,ensure_ascii=False,allow_nan=False)+"\n" for z in groups))
assert list(read(out))==groups
PY
cd "$run"
sha256sum paired.jsonl paired.log | tee SHA256SUMS
sha256sum --strict -c SHA256SUMS
echo "STEP 73 COMPLETE | 20 groups | 240 trajectories | 0 updates" | tee DONE
echo "P16v run: $run"
P16V
