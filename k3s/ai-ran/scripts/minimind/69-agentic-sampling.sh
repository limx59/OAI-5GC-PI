#!/usr/bin/env bash
set -euo pipefail
umask 077
: "${MINIMIND_REPLAY_ROOT:?Set MINIMIND_REPLAY_ROOT to an external replay directory}"
test -d "$MINIMIND_REPLAY_ROOT"
test ! -L "$MINIMIND_REPLAY_ROOT"
MM_REPLAY_STAGE_DIR="$(realpath "$MINIMIND_REPLAY_ROOT")/agent69_72eTXg3t"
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
  "bash -s -- $tag" <<'P16V' 2>&1 | tee -a "$here/sample.log"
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
run="$runs/agent_sample69_$1"
exec 9<"$runs/train.lock"
flock -n 9 || { echo "GPU busy"; exit 1; }
test -s "$p/DONE"
test "$(cat "$p/exit.code")" = 0
test "$(git rev-parse HEAD)" = 96de8920ad12d888fb5c1c8ab4a42065f4c2ed98
git diff --quiet HEAD -- model trainer dataset/lm_dataset.py
sha256sum --strict -c - <<SUMS
e0f26eaff2cb4774b3b97d0ff69315cc803fbdb3ac376f4d242a93d2622b7fc8  trainer/train_agent.py
8d41bf986c9b12a40abc2efc3573796c09b130e3f96520ca8b327cf17e6c689f  $rw/reward63.py
c50de8a1980786c6c3b6b82fe0c26a03febeafd8951af77519e55ef46de4527e  $actor
ee37f1d7d591a654f68b4b7750a4284bef35a13d8c078ebc42594bcbaca0dc72  $ref
19a93b5d4ee18f0b989abb900a69dd33b9d19fc521c5e46485a640ad613cab91  $d/math-train.jsonl
5f9e4365bab233590be31946bf15a458aff5be66df2bc5eac58a3c878ce076a6  $d/math-dev.jsonl
93a8a7ca01c2b358adbe0d7ac4c998a175727cf2595d161db4e6731aae75d592  $s/train.meta.jsonl
7f5f04becb36b711c5b7c7eb3205fd859e51d668572d104d7bc0c979c75ce0d5  $mc/train.meta.jsonl
SUMS
export PYTHONPATH="$rw:$runs/reward_test_cOhZVVVG/deps:$PWD:$PWD/trainer"
"$HOME/.venv-minimind-train/bin/python" -Bu - "$actor" "$ref" "$d" "$mc" "$s" "$run" <<'PY'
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
print(torch.cuda.get_device_name(0),"| BF16 autocast | T=0.8 | 3 x 256 | 60 x 4 | no updates")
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
    return dict(seed=seed,turns=turns,eos=eos,trace=trace,unfinished=last,
                decode_changed=any(changed),length=len(p)+len(ids),active=sum(mask))

rows=[]
start=time.monotonic()
done=0
def dump(z): return json.dumps(z,allow_nan=False)
for j,(line,x,g) in enumerate(cases,1):
    path=run/f"{j:03}.cache"
    seeds=[690000+4*j+t for t in range(4)]
    if not path.exists():
        draws=[draw(x,a) for a in seeds]
        tmp=path.with_suffix(".tmp")
        body=dump([line,x,draws])
        tmp.write_text(hashlib.sha256(body.encode()).hexdigest()+"\n"+body)
        tmp.replace(path)
        done+=1
    digest,body=path.read_text().split("\n",1)
    assert hashlib.sha256(body.encode()).hexdigest()==digest,path
    idx,old,draws=json.loads(body)
    assert (idx,old)==(line,x) and [b["seed"] for b in draws]==seeds
    for b in draws: b.update(metrics(g,b))
    rows.append(dict(line=line,gold=g,draws=draws))
    if j==1 or j%5==0:
        print(f"Progress {j}/60 | new groups {done} | elapsed {(time.monotonic()-start)/60:.1f} min")

for n in (1,2,3):
    groups=[z["draws"] for z in rows if len(z["gold"])==n]
    flat=sum(groups,[])
    scores=[[b["reward"] for b in group] for group in groups]
    assert len(groups)==20 and len(flat)==80
    print("Targets",n,"| 80 trajectories",dict(Counter(round(b["reward"],3) for b in flat)))
    print("Strict",sum(b["reward"]==3 for b in flat),"|",*[f"{k}={sum(b[k] for b in flat)}" for k in ("covered","repeat","short")])
    print("Groups /20 | any_strict",sum(max(v)==3 for v in scores),
          "strict_and_lower",sum(min(v)<max(v)==3 for v in scores),
          "spread",sum(min(v)<max(v) for v in scores),
          "best_partial",sum(0<max(v)<3 for v in scores),
          "all_invalid",sum(max(v)==-1 for v in scores))
    print("Best reward",dict(Counter(round(max(v),3) for v in scores)))
all_b=[b for z in rows for b in z["draws"]]
print("Missing EOS",sum(not all(b["eos"]) for b in all_b),"unfinished",sum(b["unfinished"] for b in all_b),
      "decode_changed",sum(b["decode_changed"] for b in all_b),"zero_mask",sum(not b["active"] for b in all_b),
      "peak_tokens",max(b["length"] for b in all_b))
out=run/"answers.jsonl"
content="".join(dump(z)+"\n" for z in rows)
if out.exists():
    assert out.read_text()==content,"Archive mismatch"
else:
    tmp=out.with_suffix(".tmp")
    tmp.write_text(content)
    tmp.replace(out)
PY
cd "$run"
if [[ ! -s SHA256SUMS ]]; then sha256sum answers.jsonl > sums.tmp; mv sums.tmp SHA256SUMS; fi
cat SHA256SUMS
sha256sum --strict -c SHA256SUMS
echo "STEP 69 SAMPLING COMPLETE | 60 groups | 240 trajectories | no updates"
P16V
