#!/usr/bin/env bash
set -euo pipefail
umask 077
export LC_ALL=C.UTF-8 PATH="$HOME/.local/bin:/usr/lib/wsl/lib:$PATH"
export HF_HUB_OFFLINE=1 HF_DATASETS_OFFLINE=1 TOKENIZERS_PARALLELISM=false
export CUDA_VISIBLE_DEVICES=0 PYTHONDONTWRITEBYTECODE=1 GIT_OPTIONAL_LOCKS=0
unset RANK WORLD_SIZE LOCAL_RANK PYTHONOPTIMIZE
repo="$HOME/minimind"
runs="$HOME/minimind-runs"
data="$runs/tool_sft_data_01_Hgc4M6KY"
py="$HOME/.venv-minimind-train/bin/python"
base=out/sft_p16v_b4_02_768.pth
sha=cef5adbaec120d042599058fc309945f6d23c8cf3626b60fe13268e359b5eb36
exec 9<"$runs/train.lock"
flock -n 9 || { echo "GPU job lock busy"; exit 1; }

cd "$repo"
test "$(git rev-parse HEAD)" = 96de8920ad12d888fb5c1c8ab4a42065f4c2ed98
git diff --quiet HEAD -- model trainer dataset/lm_dataset.py
echo "$sha  $base" | sha256sum -c -
test -s "$data/DONE"
run=$(mktemp -d "$runs/tool_sft_full3072_XXXXXXXX")
echo "P16v run: $run"
gpu=
finish() {
  rc=$?
  if [[ -n "$gpu" ]]; then
    kill "$gpu" 2>/dev/null || true
    wait "$gpu" 2>/dev/null || true
  fi
  echo "$rc" > "$run/exit.code"
}
trap finish EXIT
cat > "$run/input.sha256" <<'SUMS'
1e8a3bff9606a07466437ed107ccff48195717b33ce4dc7964fbf85d1f746c63  train.jsonl
93a8a7ca01c2b358adbe0d7ac4c998a175727cf2595d161db4e6731aae75d592  train.meta.jsonl
f7e7121549ea1f2bfda02fb0ea1def28cbac8050170299c55b07431ceb589d47  dev.jsonl
2a0bf030de77f306617aa1bc19c8b71faa2a55264f22a1bd44a74b901ec010cc  dev.meta.jsonl
SUMS
(cd "$data" && sha256sum --strict -c "$run/input.sha256")
git rev-parse HEAD > "$run/source.commit"
git archive HEAD trainer | tar -x -C "$run"
mkdir "$run/out" "$run/checkpoints"
ln -s "$repo/model" "$run/model"
cp --reflink=auto "$base" "$run/out/"
cd "$run"
echo "$sha  $base" | sha256sum -c -
export PYTHONPATH="$run:$repo:$run/trainer" HF_DATASETS_CACHE="$run/cache"
nvidia-smi --query-gpu=timestamp,memory.used,utilization.gpu,temperature.gpu \
  --format=csv,noheader,nounits -l 1 >gpu.csv 2>gpu.err 9>&- &
gpu=$!
cd trainer

"$py" -Bu - "$data" <<'TRAIN' 2>&1 | tee "$run/train.log"
import json,re,sys,runpy,torch
from pathlib import Path
from collections import Counter
from unittest.mock import patch
from dataset import lm_dataset as lm

assert torch.cuda.is_available() and torch.cuda.is_bf16_supported(),"CUDA BF16 required"
print("GPU",torch.cuda.get_device_name(0))

d=Path(sys.argv[1])
rows=(d/"train.jsonl").read_bytes().splitlines()
meta=list(map(json.loads,(d/"train.meta.jsonl").open()))
assert len(rows)==len(meta)==2560

import hashlib,random,unicodedata
idx=d.parent/"agent_split_01_6Ira12KJ/index.jsonl"
assert hashlib.sha256(idx.read_bytes()).hexdigest()=="41844f9a134e323c9271c36d583c8537a07915e8ca6d2b661ad321fa42064adb"
dev=list(map(json.loads,(d/"dev.meta.jsonl").open()))
blocked={json.loads(t)[4] for t in idx.open()}
blocked.update(m["id"] for m in dev)
assert len(dev)==320 and not set(range(256))&{m["group"] for m in dev}

def key(q):
    text=" ".join(unicodedata.normalize("NFKC",q).split())
    return hashlib.sha256(json.dumps([text]).encode()).hexdigest()

prefix={}
for m in meta:
    if not m["call"]:
        q=m["prompt"]
        a=m["answer"]
        assert q.endswith(a)
        head=prefix.setdefault(q.isascii(),q[:-len(a)])
        assert head==q[:-len(a)]
assert len(prefix)==2

batch=[]
balance=Counter()
for j,(row,m) in enumerate(zip(rows,meta,strict=True)):
    call=m["call"]
    if not call: continue
    g=m["group"]
    en=m["prompt"].isascii()
    order=tuple(m["order"])
    args=call["arguments"]
    math=call["name"]=="calculate_math"
    if math:
        text=args["expression"]
        kind="brackets" if text.startswith("(") else "other_math"
    else:
        assert call["name"]=="unit_converter"
        kind=args["from_unit"]
        text=str(args["value"])+" "+kind
    batch.append((row,dict(m,mode="tool",source_row=j)))
    balance["tool",kind,en,order]+=1
    english_math=(g//8)%2==0
    if en!=(english_math if math else not english_math): continue
    chat=json.loads(row)["conversations"]
    q=prefix[en]+text
    short=[chat[0],dict(chat[1],content=q),dict(chat[-1],content=text)]
    assert not short[-1].get("tool_calls") and not short[-1].get("reasoning_content")
    cp=dict(m,id=key(q),prompt=q,answer=text,call=None,mode="copy",source_row=j)
    batch.append((json.dumps({"conversations":short},ensure_ascii=False).encode(),cp))
    balance["copy",kind,en,order]+=1

for mode,n in (("tool",128),("copy",64)):
    cells=[v for k,v in balance.items() if k[0]==mode]
    assert len(cells)==16 and set(cells)=={n},balance
random.Random(60).shuffle(batch)
sample=[m for row,m in batch]
assert Counter(m["group"] for m in sample)=={g:12 for g in range(256)}
assert Counter(m["call"]["name"] if m["call"] else "copy" for m in sample)==dict(
    calculate_math=1024,unit_converter=1024,copy=1024)
assert len({m["id"] for m in sample})==1536
assert len({(m["id"],tuple(m["order"])) for m in sample})==3072
assert all(key(m["prompt"])==m["id"] and m["id"] not in blocked for m in sample)
with open("../full.jsonl","xb") as f,open("../full.meta.jsonl","x") as h:
    for row,m in batch:
        f.write(row+b"\n")
        print(json.dumps(m,ensure_ascii=False),file=h)
print("Full3072 | 256 groups | math 1024 | unit 1024 | copy 1024")
print("Dev group and ID overlap 0 | Agent exact ID overlap 0")
post=lm.post_processing_chat
get=lm.SFTDataset.__getitem__
seen=Counter()
stats=Counter()

def keep(text):
    stats["post"]+=1
    return post(text,remove_empty_think=False)

def checked(ds,i):
    i=int(i)
    x,y=get(ds,i)
    tok=ds.tokenizer
    chat=ds.samples[i]["conversations"]

    assert chat[1]["content"]==sample[i]["prompt"]

    raw=ds.create_chat_prompt(chat)
    seq=tok(raw).input_ids

    assert len(seq)<=512 and x.tolist()==seq+[tok.pad_token_id]*(512-len(seq)),i

    pat=re.escape(tok.bos_token+"assistant\n")+"(.*?)"+re.escape(tok.eos_token+"\n")

    spans=list(re.finditer(pat,raw,re.S))

    assert len(spans)==1+bool(sample[i]["call"])

    gold=[-100]*512

    for z in spans:
        assert z[1].startswith("<think>\n\n</think>\n\n")
        a,b=[len(tok(raw[:k],add_special_tokens=False).input_ids) for k in (z.start(1),z.end())]
        gold[a:b]=seq[a:b]

    assert y.tolist()==gold and gold.count(tok.eos_token_id)==len(spans),i

    seen[i]+=1
    stats["eos"]+=len(spans)

    return x,y

sys.argv=["train_full_sft.py"]+"""
--from_weight sft_p16v_b4_02 --from_resume 0
--save_dir ../out --save_weight tool_sft_full3072
--data_path ../full.jsonl --device cuda:0 --dtype bfloat16
--hidden_size 768 --num_hidden_layers 8 --use_moe 0
--batch_size 4 --accumulation_steps 4 --max_seq_len 512
--epochs 1 --learning_rate 5e-6 --seed 44 --num_workers 0
--log_interval 1 --save_interval 768
""".split()

print("Arguments"," ".join(sys.argv))

with patch.object(lm,"post_processing_chat",keep),patch.object(lm.SFTDataset,"__getitem__",checked):
    runpy.run_path("train_full_sft.py",run_name="__main__")

assert seen==Counter(range(3072)) and stats=={"post":3072,"eos":5120},(seen,stats)

print("TRAIN MASK PASS | 3072 rows | 5120 assistant EOS | keep empty think")
print("Peak allocated MiB",round(torch.cuda.max_memory_allocated()/2**20,1))
TRAIN

cd "$run"
grep -q '^TRAIN MASK PASS' train.log
out=out/tool_sft_full3072_768.pth
ck=checkpoints/tool_sft_full3072_768_resume.pth

CUDA_VISIBLE_DEVICES="" "$py" -IBu - "$base" "$out" "$ck" <<'VERIFY'
import math,re,sys,torch
from pathlib import Path

torch.set_num_threads(4)

p=re.findall(r"\((\d+)/768\),\s*loss:\s*([^,\s]+)",Path("train.log").read_text())

assert [int(i) for i,v in p]==list(range(1,769)),p

loss=[float(v) for i,v in p]

assert all(map(math.isfinite,loss))

for i in range(0,768,192):
    print(f"Steps {i+1}-{i+192} mean loss {sum(loss[i:i+192])/192:.6f}")
print("Mean loss",round(sum(loss)/len(loss),6))

b,w,c=[
    torch.load(f,map_location="cpu",weights_only=True,mmap=True)
    for f in sys.argv[1:]
]

assert (c["epoch"],c["step"])==(0,768)

states=c["optimizer"]["state"].values()

assert {float(s["step"]) for s in states}=={192}

assert all(torch.isfinite(t).all() for s in states for t in s.values() if torch.is_tensor(t))

assert len(w)==91 and b.keys()==w.keys()==c["model"].keys()

for k,v in w.items():
    z=c["model"][k]
    assert v.shape==b[k].shape and torch.isfinite(v).all() and torch.isfinite(z).all(),k
    assert torch.equal(v,z.to(v.dtype)),k

changed=sum(not torch.equal(v,b[k]) for k,v in w.items())

assert changed>0

print("768 microbatches | 192 optimizer updates | changed tensors",changed,"/ 91")
print("Model and checkpoint PASS")
VERIFY

echo "$sha  $repo/$base" | sha256sum -c -

(cd "$data" && sha256sum --strict -c "$run/input.sha256")

awk -F, '$2+0>p{p=$2+0} END{if(p) print "Sampled peak MiB",p}' gpu.csv

sha256sum "$out" "$ck"
sha256sum "$out" "$ck" full.jsonl full.meta.jsonl source.commit input.sha256 train.log > SHA256SUMS

sha256sum --strict -c SHA256SUMS

date -Is > DONE

echo "STEP 60 TOOL SFT FULL3072 PASS: $run"
