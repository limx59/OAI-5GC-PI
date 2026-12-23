#!/usr/bin/env bash
set -euo pipefail
umask 077
export LC_ALL=C.UTF-8 PATH="$HOME/.local/bin:/usr/lib/wsl/lib:$PATH"
export HF_HUB_OFFLINE=1 HF_DATASETS_OFFLINE=1 TOKENIZERS_PARALLELISM=false
export CUDA_VISIBLE_DEVICES=0 PYTHONDONTWRITEBYTECODE=1 GIT_OPTIONAL_LOCKS=0
unset RANK WORLD_SIZE LOCAL_RANK PYTHONOPTIMIZE
repo="$HOME/minimind"
runs="$HOME/minimind-runs"
data="$runs/multicall64_52eRxk1P"
full="$runs/tool_sft_full3072_wRT8k5Ny"
test -s "$full/DONE"
test "$(cat "$full/exit.code")" = 0
py="$HOME/.venv-minimind-train/bin/python"
base=out/tool_sft_full3072_768.pth
sha=6b13ca28701295fae852c7abcff6b8c2354f88aa92df8e193b221d77a9727ca9
exec 9<"$runs/train.lock"
flock -n 9 || { echo "GPU job lock busy"; exit 1; }

cd "$repo"
test "$(git rev-parse HEAD)" = 96de8920ad12d888fb5c1c8ab4a42065f4c2ed98
git diff --quiet HEAD -- model trainer dataset/lm_dataset.py
echo "$sha  $full/$base" | sha256sum -c -
test -s "$data/DONE"
run=$(mktemp -d "$runs/tool_sft_replay1280_XXXXXXXX")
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
ac8cb331221d2e09f6c3e52b60fff18f4388dd07929144eb1e76f206f0b0b4e3  train.jsonl
7f5f04becb36b711c5b7c7eb3205fd859e51d668572d104d7bc0c979c75ce0d5  train.meta.jsonl
716f1a1fb747ad6ad6ce5bbeccf07c525df49567ae09b367defc305529cb212d  dev.jsonl
eb16a154990cc8cb0a7d211167d16a4225abbcc0c083e2cd9541d3e2ab957ee9  dev.meta.jsonl
SUMS
(cd "$data" && sha256sum --strict -c "$run/input.sha256")
echo "$sha  $base" > "$run/base.sha256"
(
  cd "$full"
  for x in full.jsonl full.meta.jsonl; do
    grep -Fx "$(sha256sum "$x")" SHA256SUMS || { echo "Check Step 60: $x" >&2; exit 1; }
  done
) > "$run/replay.sha256"
(cd "$full" && sha256sum --strict -c "$run/replay.sha256")
ref="$runs/tool_eval66_0302a05867e31897_ae5bed16a102/answers.jsonl"
echo "29859b1f57eeedf0e81a85496625f58a1a53058f7413fe0f96eae41898f55738  $ref" | sha256sum -c -
git rev-parse HEAD > "$run/source.commit"
git archive HEAD trainer | tar -x -C "$run"
mkdir "$run/out" "$run/checkpoints"
ln -s "$repo/model" "$run/model"
cp --reflink=auto "$full/$base" "$run/out/"
cd "$run"
echo "$sha  $base" | sha256sum -c -
export PYTHONPATH="$run:$repo:$run/trainer" HF_DATASETS_CACHE="$run/cache"
nvidia-smi --query-gpu=timestamp,memory.used,utilization.gpu,temperature.gpu \
  --format=csv,noheader,nounits -l 1 >gpu.csv 2>gpu.err 9>&- &
gpu=$!
cd trainer

"$py" -Bu - "$data" "$full" "$ref" <<'TRAIN' 2>&1 | tee "$run/train.log"
import json,re,sys,runpy,torch
from pathlib import Path
from collections import Counter
from unittest.mock import patch
from dataset import lm_dataset as lm

assert torch.cuda.is_available() and torch.cuda.is_bf16_supported(),"CUDA BF16 required"
print("GPU",torch.cuda.get_device_name(0))

d=Path(sys.argv[1])

sample=list(map(json.loads,(d/"train.meta.jsonl").open()))
dev=list(map(json.loads,(d/"dev.meta.jsonl").open()))
assert len(sample)==640 and len(dev)==120
assert len({m["id"] for m in sample+dev})==760
assert Counter(len(m["gold"]) for m in sample)=={1:160,2:240,3:240}
assert Counter(len(m["gold"]) for m in dev)=={1:40,2:40,3:40}
assert Counter(m["order"].index("calculate_math") for m in sample)=={0:320,1:320}
assert len({e for m in sample+dev for e in m["gold"]})==1600
data=(d/"train.jsonl").read_bytes()
assert len(data.splitlines())==640

import random,hashlib
full=Path(sys.argv[2])
held=[json.loads(line)[0][1] for line in open(sys.argv[3])]
assert len(held)==504 and len(set(held))==344
rng=random.Random(67)
groups={g for k in range(16) for g in rng.sample(range(k,256,16),5)}
rows=(full/"full.jsonl").read_bytes().splitlines()
meta=list(map(json.loads,(full/"full.meta.jsonl").open()))
assert len(rows)==len(meta)==3072
batch=list(zip(data.splitlines(),sample,strict=True))
cells=Counter()
for j,m in enumerate(meta):
    if m["group"] not in groups: continue
    if m["call"]:
        if m["call"]["name"]!="unit_converter": continue
        kind=m["call"]["arguments"]["from_unit"]
    else:
        a=m["answer"]
        kind=a.split()[-1] if " " in a else ("brackets" if a.startswith("(") else "other_math")
    cells[m["mode"],kind,m["prompt"].isascii(),tuple(m["order"])]+=1
    batch.append((rows[j],dict(m,full_row=j)))

for mode,size,count in (("copy",16,20),("tool",8,40)):
    vals=[v for k,v in cells.items() if k[0]==mode]
    assert len(vals)==size and set(vals)=={count},cells
assert Counter(m["group"] for _,m in batch[640:])=={g:8 for g in groups}
rng.shuffle(batch)
sample=[m for _,m in batch]
ids={m["id"] for m in sample}
assert len(sample)==1280 and len(ids)==960 and ids.isdisjoint(held)
assert len({(m["id"],tuple(m["order"])) for m in sample})==1280
with open("../mix.jsonl","xb") as f,open("../mix.meta.jsonl","x") as g:
    for row,m in batch:
        f.write(row+b"\n")
        print(json.dumps(m,ensure_ascii=False),file=g)
with open("../mix.sha256","x") as f:
    for name in ("mix.jsonl","mix.meta.jsonl"):
        h=hashlib.sha256((Path("..")/name).read_bytes()).hexdigest()
        print(h+"  "+name,file=f)
print("Replay1280 | math 640 | unit 320 | copy 320 | Step 66 ID overlap 0")
tokens=Counter()

print("MultiCall640 | targets 160/240/240 | calculator positions 320/320 | dev overlap 0")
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

    assert len(seq)<=768 and x.tolist()==seq+[tok.pad_token_id]*(768-len(seq)),i

    pat=re.escape(tok.bos_token+"assistant\n")+"(.*?)"+re.escape(tok.eos_token+"\n")

    spans=list(re.finditer(pat,raw,re.S))

    m=sample[i]
    n=len(m["gold"]) if "gold" in m else int(bool(m["call"]))
    assert len(spans)==1+bool(n) and len(chat)==(4+n if n else 3),i
    assert spans[0][1].count("<tool_call>")==n,i
    assert all(t["role"]=="tool" for t in chat[3:-1]),i
    if "gold" not in m: assert chat[-1]["content"]==m["answer"],i
    stats["calls"]+=n

    gold=[-100]*768

    for z in spans:
        assert z[1].startswith("<think>\n\n</think>\n\n")
        a,b=[len(tok(raw[:k],add_special_tokens=False).input_ids) for k in (z.start(1),z.end())]
        gold[a:b]=seq[a:b]

    assert y.tolist()==gold and gold.count(tok.eos_token_id)==len(spans),i

    task="math"+str(n) if "gold" in m else ("unit" if n else "copy")
    tokens[task]+=768-gold.count(-100)
    seen[i]+=1
    stats["eos"]+=len(spans)

    return x,y

sys.argv=["train_full_sft.py"]+"""
--from_weight tool_sft_full3072 --from_resume 0
--save_dir ../out --save_weight tool_sft_replay1280
--data_path ../mix.jsonl --device cuda:0 --dtype bfloat16
--hidden_size 768 --num_hidden_layers 8 --use_moe 0
--batch_size 4 --accumulation_steps 8 --max_seq_len 768
--epochs 1 --learning_rate 5e-6 --seed 44 --num_workers 0
--log_interval 1 --save_interval 320
""".split()

print("Arguments"," ".join(sys.argv))

with patch.object(lm,"post_processing_chat",keep),patch.object(lm.SFTDataset,"__getitem__",checked):
    runpy.run_path("train_full_sft.py",run_name="__main__")

assert seen==Counter(range(1280)) and stats=={"post":1280,"eos":2240,"calls":1680},(seen,stats)

print("TRAIN MASK PASS | 1280 rows | 2240 assistant EOS | 1680 calls | keep empty think")
print("Supervised tokens",dict(tokens))
print("Peak allocated MiB",round(torch.cuda.max_memory_allocated()/2**20,1))
TRAIN

cd "$run"
grep -q '^TRAIN MASK PASS' train.log
out=out/tool_sft_replay1280_768.pth
ck=checkpoints/tool_sft_replay1280_768_resume.pth

CUDA_VISIBLE_DEVICES="" "$py" -IBu - "$base" "$out" "$ck" <<'VERIFY'
import math,re,sys,torch
from pathlib import Path

torch.set_num_threads(4)

p=re.findall(r"\((\d+)/320\),\s*loss:\s*([^,\s]+)",Path("train.log").read_text())

assert [int(i) for i,v in p]==list(range(1,321)),p

loss=[float(v) for i,v in p]

assert all(map(math.isfinite,loss))

for i in range(0,320,40):
    print(f"Steps {i+1}-{i+40} mean loss {sum(loss[i:i+40])/40:.6f}")
print("Mean loss",round(sum(loss)/len(loss),6))

b,w,c=[
    torch.load(f,map_location="cpu",weights_only=True,mmap=True)
    for f in sys.argv[1:]
]

assert (c["epoch"],c["step"])==(0,320)

states=c["optimizer"]["state"].values()

assert {float(s["step"]) for s in states}=={40}

assert all(torch.isfinite(t).all() for s in states for t in s.values() if torch.is_tensor(t))

assert len(w)==91 and b.keys()==w.keys()==c["model"].keys()

for k,v in w.items():
    z=c["model"][k]
    assert v.shape==b[k].shape and torch.isfinite(v).all() and torch.isfinite(z).all(),k
    assert torch.equal(v,z.to(v.dtype)),k

changed=sum(not torch.equal(v,b[k]) for k,v in w.items())

assert changed>0

print("320 microbatches | 40 optimizer updates | changed tensors",changed,"/ 91")
print("Model and checkpoint PASS")
VERIFY

echo "$sha  $full/$base" | sha256sum -c -

(cd "$data" && sha256sum --strict -c "$run/input.sha256")

awk -F, '$2+0>p{p=$2+0} END{if(p) print "Sampled peak MiB",p}' gpu.csv

sha256sum "$out" "$ck"
sha256sum "$out" "$ck" mix.jsonl mix.meta.jsonl mix.sha256 replay.sha256 base.sha256 source.commit input.sha256 train.log > SHA256SUMS

sha256sum --strict -c SHA256SUMS

sha256sum --strict -c mix.sha256
(cd "$full" && sha256sum --strict -c "$run/replay.sha256")
sha256sum --strict -c base.sha256
date -Is > DONE

echo "STEP 67 REPLAY1280 SFT PASS: $run"
