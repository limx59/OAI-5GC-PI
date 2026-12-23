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
run=$(mktemp -d "$runs/tool_sft_match640_XXXXXXXX")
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
ids=[i for i,m in enumerate(meta) if m["group"] in range(8,72)]
sample=[meta[i] for i in ids]
old=json.loads((d.parent/"tool_sft_smoke80_PRTMp3wo/indices.json").read_text())
assert len(old)==80 and set(old)=={i for i,m in enumerate(meta) if m["group"] in range(8)}
assert not set(old).intersection(ids)
dev=list(map(json.loads,(d/"dev.meta.jsonl").open()))
assert len(dev)==320
for key in ("group","id"):
    assert not {m[key] for m in sample}.intersection(m[key] for m in dev)
print("Smoke index overlap 0 | Dev group and prompt overlap 0")
assert len(ids)==640
assert Counter(m["group"] for m in sample)=={i:10 for i in range(8,72)}
assert len({m["id"] for m in sample})==320
assert len({(m["id"],tuple(m["order"])) for m in sample})==640

counts=Counter()
for m in sample:
    name=m["call"]["name"] if m["call"] else "copy"
    counts[name,m["order"].index(name)+1 if m["call"] else 0]+=1

assert len(counts)==5 and set(counts.values())=={128}

print("640 rows | 320 pairs | 64 groups",dict(counts))

Path("../indices.json").write_text(json.dumps(ids))
Path("../pilot.jsonl").write_bytes(b"".join(rows[i]+b"\n" for i in ids))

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


import hashlib
src=d.parent/"tool_sft_pair640_DMQtcu3y"
pilot=d.parent/"tool_sft_pilot640_79kC3AqZ/pilot.jsonl"
pool=Path("../pilot.jsonl").read_bytes()
assert pool==pilot.read_bytes(),"Step 54 rows changed"
original=pool.splitlines()

def checked_lines(name,sha):
    raw=(src/name).read_bytes()
    assert hashlib.sha256(raw).hexdigest()==sha,name
    return raw.splitlines()

data56=checked_lines("paired.jsonl","c88054c85056cfc2bada7959b737a039c826ec2f8f353f1ae667fa315467d6fe")
meta56=checked_lines("paired.meta.jsonl","078955452aa794a6422029d67d33dbfcb0fb45b84d11de66a80fd4cf1dcaf7d2")
assert len(data56)==len(meta56)==len(original)==640

chosen={}
balance=Counter()
for line,rawmeta in zip(data56,meta56,strict=True):
    z=json.loads(rawmeta)
    if z["mode"]!="copy": continue
    g=z["group"]
    pos=z["source_row"]
    positive=sample[pos]
    args=positive["call"]["arguments"]
    if "expression" in args:
        text=args["expression"]
        kind="brackets" if text.startswith("(") else "other_math"
    else:
        kind=args["from_unit"]
        text=str(args["value"])+" "+kind
    if kind!=("brackets","meters","feet","other_math")[(g-8)//16]: continue
    assert z["answer"]==text and z["prompt"].endswith(text)
    assert positive["group"]==g and positive["order"]==z["order"]
    en=z["prompt"].isascii()
    assert en==positive["prompt"].isascii()
    chat=json.loads(line)["conversations"]
    assert [x["role"] for x in chat]==["system","user","assistant"]
    assert chat[0]==json.loads(original[pos])["conversations"][0]
    assert chat[1]["content"]==z["prompt"] and chat[2]["content"]==text
    assert not z["call"] and not chat[2].get("tool_calls")
    key=(g,tuple(z["order"]))
    assert key not in chosen
    chosen[key]=(line,z)
    balance[kind,en,key[1]]+=1

assert len(chosen)==128 and len(balance)==16 and set(balance.values())=={8}
target=original.copy()
actual=sample.copy()
for j,m in enumerate(sample):
    if not m["call"]:
        target[j],actual[j]=chosen.pop((m["group"],tuple(m["order"])))
assert not chosen
assert sum(bool(m["call"]) and target[i]==original[i] for i,m in enumerate(sample))==512
assert len({m["id"] for m in actual})==320
assert len({(m["id"],tuple(m["order"])) for m in actual})==640
for k in ("id","group"):
    assert not {m[k] for m in actual}&{m[k] for m in dev}
print("Step 54 tool rows unchanged at same positions: 512/512")
print("Copy rows 128 | changed prompts",sum(a["prompt"]!=b["prompt"] for a,b in zip(sample,actual)))
print("4 types x 2 languages x 2 orders x 8 | Dev ID/group overlap 0")
sample=actual
with open("../match.jsonl","xb") as stream:
    stream.write(b"\n".join(target)+b"\n")
with open("../match.meta.jsonl","x") as stream:
    for m in sample: print(json.dumps(m,ensure_ascii=False),file=stream)

sys.argv=["train_full_sft.py"]+"""
--from_weight sft_p16v_b4_02 --from_resume 0
--save_dir ../out --save_weight tool_sft_match640
--data_path ../match.jsonl --device cuda:0 --dtype bfloat16
--hidden_size 768 --num_hidden_layers 8 --use_moe 0
--batch_size 4 --accumulation_steps 4 --max_seq_len 512
--epochs 1 --learning_rate 5e-6 --seed 44 --num_workers 0
--log_interval 1 --save_interval 160
""".split()

print("Arguments"," ".join(sys.argv))

with patch.object(lm,"post_processing_chat",keep),patch.object(lm.SFTDataset,"__getitem__",checked):
    runpy.run_path("train_full_sft.py",run_name="__main__")

assert seen==Counter(range(640)) and stats=={"post":640,"eos":1152},(seen,stats)

print("TRAIN MASK PASS | 640 rows | 1152 assistant EOS | keep empty think")
print("Peak allocated MiB",round(torch.cuda.max_memory_allocated()/2**20,1))
TRAIN

cd "$run"
grep -q '^TRAIN MASK PASS' train.log
out=out/tool_sft_match640_768.pth
ck=checkpoints/tool_sft_match640_768_resume.pth

CUDA_VISIBLE_DEVICES="" "$py" -IBu - "$base" "$out" "$ck" <<'VERIFY'
import math,re,sys,torch
from pathlib import Path

torch.set_num_threads(4)

p=re.findall(r"\((\d+)/160\),\s*loss:\s*([^,\s]+)",Path("train.log").read_text())

assert [int(i) for i,v in p]==list(range(1,161)),p

loss=[float(v) for i,v in p]

assert all(map(math.isfinite,loss))

for i in range(0,160,40):
    print(f"Steps {i+1}-{i+40} mean loss {sum(loss[i:i+40])/40:.6f}")
print("Mean loss",round(sum(loss)/len(loss),6))

b,w,c=[
    torch.load(f,map_location="cpu",weights_only=True,mmap=True)
    for f in sys.argv[1:]
]

assert (c["epoch"],c["step"])==(0,160)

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

print("160 microbatches | 40 optimizer updates | changed tensors",changed,"/ 91")
print("Model and checkpoint PASS")
VERIFY

echo "$sha  $repo/$base" | sha256sum -c -

(cd "$data" && sha256sum --strict -c "$run/input.sha256")

awk -F, '$2+0>p{p=$2+0} END{if(p) print "Sampled peak MiB",p}' gpu.csv

sha256sum "$out" "$ck"
sha256sum "$out" "$ck" match.jsonl match.meta.jsonl pilot.jsonl indices.json source.commit input.sha256 train.log > SHA256SUMS

sha256sum --strict -c SHA256SUMS

date -Is > DONE

echo "STEP 58 TOOL SFT MATCH640 PASS: $run"
