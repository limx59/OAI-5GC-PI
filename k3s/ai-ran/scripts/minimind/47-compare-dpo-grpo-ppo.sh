#!/usr/bin/env bash
set -euo pipefail
umask 077
: "${MINIMIND_REPLAY_ROOT:?Set MINIMIND_REPLAY_ROOT to an external replay directory}"
test -d "$MINIMIND_REPLAY_ROOT"
test ! -L "$MINIMIND_REPLAY_ROOT"
MM_REPLAY_STAGE_DIR="$(realpath "$MINIMIND_REPLAY_ROOT")/ppo47_hA3L77sN"
test -d "$MM_REPLAY_STAGE_DIR"
test ! -L "$MM_REPLAY_STAGE_DIR"
export MM_REPLAY_STAGE_DIR
cd "$MM_REPLAY_STAGE_DIR"
echo "Historical replay: inputs and checkpoints must be prepared separately"
set -euo pipefail
umask 077
here=$MM_REPLAY_STAGE_DIR
tag=$(sha256sum "$0" | cut -c1-16)
prev="$here/../grpo_eval_0RVQiRQT/29-compare-dpo-grpo.sh"
reuse=0
if [[ -f "$prev" && $(sha256sum "$prev" | cut -c1-16) == 77a681ea5b85bdae ]]; then reuse=1; fi

bash -c \
  "bash -s -- $tag $reuse" <<'P16V' 2>&1 | tee -a "$here/eval.log"
set -euo pipefail
umask 077
export LC_ALL=C.UTF-8 HF_HUB_OFFLINE=1 HF_DATASETS_OFFLINE=1
export TOKENIZERS_PARALLELISM=false CUDA_VISIBLE_DEVICES=0
unset PYTHONOPTIMIZE
cd "$HOME/minimind"
runs="$HOME/minimind-runs"
data="$runs/grpo_split_01_m1yXFOWW"
deps="$runs/reward_test_cOhZVVVG/deps"
rm_path="$HOME/internlm2-1_8b-reward"
ppo="$runs/ppo_b1_01"
old="$runs/grpo_eval_77a681ea5b85bdae_330d2051bffd"
run="$runs/ppo_eval47_$1"
exec 9<"$runs/train.lock"
flock -n 9 || { echo "GPU job lock busy"; exit 1; }

date -Is
test -d "$deps"
test "$(git rev-parse HEAD)" = 96de8920ad12d888fb5c1c8ab4a42065f4c2ed98
git diff --quiet HEAD -- model trainer/trainer_utils.py
actor="$ppo/out/ppo_p16v_b1_01_768.pth"
sha256sum -c - <<SUMS
33bd21c127388d32bc20c2071c9055d0d64a68b1bebfcc2e2d4a5dbb87249cc8  out/dpo_p16v_b2_01_768.pth
ec256d02f6a2ff746216f0b702ed041d8b6d0c1531e878591c52636d849911c7  out/grpo_p16v_b1_01_768.pth
813eaec3ee0c3bd0aefdf04bbfa2a8dab77d311ffe5a15c4bb1a4b436149ae69  $actor
49b606d68b0fb5748245692c007908d6a7436354681c6cb79f1188236c5e5571  $ppo/data.sha256
SUMS
(cd "$data" && sha256sum -c "$ppo/data.sha256")
(
  cd "$rm_path"
  echo 'ef23756eefdd5adafec225cdc3a920191f41e59a6458da54f0904229875c59ac  SHA256SUMS' | sha256sum -c -
  sha256sum --quiet -c SHA256SUMS
)
mkdir -p "$run"
export PYTHONPATH="$deps:$PWD:$PWD/trainer" HF_MODULES_CACHE="$run/modules"

"$HOME/.venv-minimind-train/bin/python" -Bu - "$data/validation.jsonl" "$actor" "$rm_path" "$old" "$run" "$2" <<'PY' 2>&1 | tee -a "$run/eval.log"
import sys,json,math,time,hashlib,unicodedata
from pathlib import Path
import torch,numpy as np
from transformers import AutoTokenizer
from model.model_minimind import MiniMindConfig,MiniMindForCausalLM
from trainer.trainer_utils import LMForRewardModel

val,actor,rm,old,root=map(Path,sys.argv[1:6])
def sha(b): return hashlib.sha256(b).hexdigest()
def digest(x): return sha(json.dumps(x,sort_keys=True).encode())
def check(ok,msg):
    if not ok: raise ValueError(msg)

raw=val.read_bytes()
check(sha(raw).startswith("330d2051bffd"),"Validation hash")
rows=[json.loads(s)["conversations"][:-1] for s in raw.splitlines() if s.strip()]
n=len(rows)
check(n==975 and all(h and h[-1]["role"]=="user" for h in rows),"Validation rows")
def group(h):
    return tuple(" ".join(unicodedata.normalize("NFKC",m["content"]).casefold().split()) for m in h if m["role"]=="user")
check(len({group(h) for h in rows})==n,"Duplicate validation groups")
names=("DPO","GRPO","PPO")
torch.manual_seed(42)
print(torch.cuda.get_device_name(0),"| 975 groups | FP16 greedy | 768 + 256")
tok=AutoTokenizer.from_pretrained("./model",local_files_only=True)
models={}
for name,path in zip(names,["out/dpo_p16v_b2_01_768.pth","out/grpo_p16v_b1_01_768.pth",actor]):
    m=MiniMindForCausalLM(MiniMindConfig(hidden_size=768,num_hidden_layers=8,use_moe=False))
    m.load_state_dict(torch.load(str(path),map_location="cpu",weights_only=True,mmap=True),strict=True)
    models[name]=m.eval().half().cuda()
judge=LMForRewardModel(str(rm),device="cuda:0",dtype=torch.float16)

@torch.inference_mode()
def answer(name,h):
    p=tok.apply_chat_template(h,tokenize=False,add_generation_prompt=True,open_thinking=False)
    x=tok(p,add_special_tokens=False,return_tensors="pt").input_ids[:,-768:].cuda()
    y=models[name].generate(input_ids=x.clone(),attention_mask=torch.ones_like(x),do_sample=False,
        max_new_tokens=256,repetition_penalty=1.0,eos_token_id=tok.eos_token_id,pad_token_id=tok.pad_token_id)
    ids=y[0,x.size(1):].tolist()
    eos=tok.eos_token_id in ids
    if eos: ids=ids[:ids.index(tok.eos_token_id)]
    text=tok.decode(ids,skip_special_tokens=True).split("</think>",1)[-1].strip()
    score=float(judge.get_score(h,text))
    g=list(zip(ids,ids[1:],ids[2:],ids[3:]))
    return dict(text=text,score=score,tokens=len(ids),cut=not eos and len(ids)==256,rep=1-len(set(g))/len(g) if g else 0)

def valid(a):
    return (isinstance(a["text"],str) and math.isfinite(a["score"]) and
            0<=a["tokens"]<=256 and isinstance(a["cut"],bool) and 0<=a["rep"]<=1)

def previous():
    check(sys.argv[6]=="1","Step 29 script not matched")
    pairs=[]
    for i in range(1,n+1):
        a=json.loads((old/f"{i:04d}.json").read_text())
        check(a["index"]==i and all(valid(a[k]) for k in names[:2]),i)
        pairs.append({k:a[k] for k in names[:2]})
    u,v=np.array([[x[k]["score"] for k in names[:2]] for x in pairs]).T
    check((round(u.mean(),5),round(v.mean(),5))==(-1.85652,-1.60977),"Baseline means")
    check(((v>u).sum(),(v==u).sum(),(v<u).sum())==(565,164,246),"Baseline wins")
    check(sum(x["DPO"]["text"]==x["GRPO"]["text"] for x in pairs)==95,"Baseline texts")
    for i in (1,325,650,975):
        for k in names[:2]:
            b=answer(k,rows[i-1])
            check(all(b[t]==pairs[i-1][k][t] for t in b),("Replay mismatch",i,k))
    return pairs

try:
    pairs=previous()
except (OSError,ValueError,KeyError,TypeError,IndexError) as e:
    print("Step 29 reuse unavailable:",str(e)[:150])
    pairs=None

run=root/("reuse_"+digest(pairs)[:12] if pairs else "fresh")
run.mkdir(exist_ok=True)
print("Results:",run)
print("Step 29 replay 8/8 PASS | Generate PPO only" if pairs else "Generate all three models")
start=time.monotonic()
done=0
results=[]
for i,h in enumerate(rows,1):
    path=run/f"{i:04d}.json"
    if path.exists():
        a=json.loads(path.read_text())
    else:
        a=dict(index=i,prompt_sha=digest(h))
        if pairs: a.update(pairs[i-1])
        for k in names:
            if k not in a: a[k]=answer(k,h)
        done+=1
    check(a["index"]==i and a["prompt_sha"]==digest(h) and all(valid(a[k]) for k in names),i)
    if pairs: check(all(a[k]==pairs[i-1][k] for k in names[:2]),i)
    if not path.exists():
        tmp=path.with_suffix(".tmp")
        tmp.write_text(json.dumps(a,ensure_ascii=False,allow_nan=False))
        tmp.replace(path)
        if done==1 or i%25==0:
            print(f"Progress {i}/{n} | ETA {(time.monotonic()-start)*(n-i)/done/60:.1f} min")
    results.append(a)

print("=== Held-out results ===")
for k in names:
    items=[a[k] for a in results]
    def avg(t): return np.mean([x[t] for x in items])
    print(k,"reward %.5f | tokens %.1f | cap %.2f%% | repeat4 %.2f%% | empty %d" %
          (avg("score"),avg("tokens"),100*avg("cut"),100*avg("rep"),sum(not x["text"] for x in items)))

ix=np.random.default_rng(42).integers(n,size=(2000,n))
for a,b in [("GRPO","DPO"),("PPO","DPO"),("PPO","GRPO")]:
    d=np.array([x[a]["score"]-x[b]["score"] for x in results])
    ci=np.quantile(d[ix].mean(axis=1),[.025,.975])
    print(a,"vs",b,"W/T/L",sum(d>0),sum(d==0),sum(d<0),"identical",sum(x[a]["text"]==x[b]["text"] for x in results))
    print("Mean delta",round(d.mean(),6),"paired 95% CI",ci)

payload="".join(json.dumps(x,ensure_ascii=False)+"\n" for x in results).encode()
tmp=run/"answers.tmp"
tmp.write_bytes(payload)
tmp.replace(run/"answers.jsonl")
(run/"SHA256SUMS").write_text(sha(payload)+"  answers.jsonl\n")
print("Answers SHA256",sha(payload))
print("STEP 47 COMPLETE | 975 prompts | 2925 responses")
PY
P16V
