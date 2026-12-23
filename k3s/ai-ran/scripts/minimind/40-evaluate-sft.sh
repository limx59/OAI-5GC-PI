#!/usr/bin/env bash
set -euo pipefail
umask 077
: "${MINIMIND_REPLAY_ROOT:?Set MINIMIND_REPLAY_ROOT to an external replay directory}"
test -d "$MINIMIND_REPLAY_ROOT"
test ! -L "$MINIMIND_REPLAY_ROOT"
MM_REPLAY_STAGE_DIR="$(realpath "$MINIMIND_REPLAY_ROOT")/eval40_rmjaxb8c"
test -d "$MM_REPLAY_STAGE_DIR"
test ! -L "$MM_REPLAY_STAGE_DIR"
export MM_REPLAY_STAGE_DIR
cd "$MM_REPLAY_STAGE_DIR"
echo "Historical replay: inputs and checkpoints must be prepared separately"
set -euo pipefail
umask 077

here=$MM_REPLAY_STAGE_DIR

tag=$(sha256sum "$0" | cut -c1-16)

cd "$here/../baseline34_0iLf8vK0"

echo "=== Verify Regression Dataset ==="

sha256sum -c SHA256SUMS

reg=$(base64 -w0 regression.jsonl)

cd "$here/../eval38_rnEgYItb/results_UGUQxfqu"

echo "=== Verify Previous Evaluation ==="

sha256sum -c SHA256SUMS

prev=$(python3 -IB - <<'OLD'
import json,hashlib

r=[json.loads(x) for x in open("answers.jsonl")]

a=sorted(
    [x["id"],x["model"],x["eos"],x["raw"]]
    for x in r
)

assert len(a)==80

print(hashlib.sha256(json.dumps(a).encode()).hexdigest())
OLD
)

bash -c \
  "bash -s -- $tag $reg $prev" <<'P16V' 2>&1 | tee -a "$here/eval.log"
set -euo pipefail
umask 077

export LC_ALL=C.UTF-8
export HF_HUB_OFFLINE=1
export TOKENIZERS_PARALLELISM=false
export PYTHONDONTWRITEBYTECODE=1

unset PYTHONOPTIMIZE

cd "$HOME/minimind"

runs="$HOME/minimind-runs"

d="$runs/sft_extra_data_01_JQMWniBW"
p="$runs/sft_extra_pilot512_3qhL5Cpx"
f="$runs/sft_extra_full_01_8VevhCGa"

exec 9<"$runs/train.lock"

flock -n 9 || {
  echo "GPU job lock busy"
  exit 1
}

echo "=========================================="
echo "    MiniMind Full SFT Evaluation"
echo "=========================================="

echo "Start Time: $(date)"

echo "=== Verify MiniMind Source ==="

test "$(git rev-parse HEAD)" = 96de8920ad12d888fb5c1c8ab4a42065f4c2ed98

git diff --quiet HEAD -- model

echo "=== Verify Training Runs ==="

for a in "$p" "$f"; do

  test -s "$a/DONE"

  test "$(cat "$a/exit.code")" = 0

  cmp "$d/SHA256SUMS" "$a/input.sha256"

  (
    cd "$a"
    sha256sum -c SHA256SUMS
  )

done

echo "=== Verify Dataset ==="

(
  cd "$d"
  sha256sum -c SHA256SUMS
)

base=out/sft_p16v_b4_02_768.pth

pilot="$p/out/sft_extra_pilot512_768.pth"

full="$f/out/sft_extra_b4_01_768.pth"

echo "=== Verify Model Integrity ==="

sha256sum -c - <<SUMS
cef5adbaec120d042599058fc309945f6d23c8cf3626b60fe13268e359b5eb36  $base
b105e9007cc96d65b3b88c2d50c8a9e16173c5d83959fdd7853c1df24505099f  $pilot
a66590920128bc3147a14caead1a3b05081be99eb4b0d90e64f32a2c24d0a373  $full
c25ebf89cf31761d8e0edfce50fece355c68bf127792df6428594611f0e38be4  $d/SHA256SUMS
SUMS

"$HOME/.venv-minimind-train/bin/python" -Bu - "$@" "$d" "$p" "$base" "$pilot" "$full" <<'PY'
import base64,hashlib,json,random,re,sys,torch

from collections import Counter,defaultdict
from pathlib import Path
from transformers import AutoTokenizer
from model.model_minimind import MiniMindConfig,MiniMindForCausalLM

tag,reg,prev=sys.argv[1:4]

d,p=map(Path,sys.argv[4:6])

names=["SFT2","Pilot512","Full"]

def sha(b):
    return hashlib.sha256(b).hexdigest()

print("=== Load Frozen Regression Dataset ===")

reg=base64.b64decode(reg,validate=True)

meta=json.loads((d/"manifest.json").read_text())

assert sha(reg)==meta["baseline_sha256"]

cases=[]

for x in map(json.loads,reg.splitlines()):

    t=(x["group"]+"_"+x["mode"]).lower()

    cases.append([
        "Reg",x["id"],t,x["prompt"],x["expected"]
    ])

assert len(cases)==40

print("Regression prompts:",len(cases))

print("=== Prepare O-RAN and 5G Tests ===")

for node,k,v,other in [
    ("O-DU1","DL_PRB_PCT","83","UL_PRB_PCT=27"),
    ("NR2","RSRP_DBM","-107","RSRQ_DB=-13"),
    ("O-CU3","UE_COUNT","46","CELL_ID=31"),
    ("O-RU4","TEMP_C","52","PORT=3")
]:

    for task,suffix,ans in [
        ("extract",f",{k}={v}",v),
        ("missing","","未知")
    ]:

        q=f"记录：{node},{other}{suffix}。只输出{k}的值，字段缺失时只输出未知。"

        cases.append([
            "RAN",len(cases)-39,task,q,ans
        ])

for v in [79,80,81,63]:

    q=f"本题规定下行PRB利用率大于或等于80%就告警。O-DU上报下行{v}%。告警只输出1，否则只输出0。"

    cases.append([
        "RAN",len(cases)-39,"rule",q,str(int(v>=80))
    ])

print("O-RAN and 5G prompts:",12)

print("=== Prepare Training and Validation Tests ===")

train=(d/"train.jsonl").read_bytes().splitlines()

val=(d/"validation.jsonl").read_bytes().splitlines()

ti=meta["index"]["train"]
vi=meta["index"]["validation"]

assert len(ti)==len(train)==2816
assert len(vi)==len(val)==352

ids=json.loads((p/"indices.json").read_text())["indices"]

assert len(set(ids))==len(ids)==512
assert min(ids)>=0 and max(ids)<2816

assert [train[i] for i in ids]==(
    p/"pilot.jsonl"
).read_bytes().splitlines()

tg={tuple(g) for _,g in ti}
vg={tuple(g) for _,g in vi}

assert not tg & vg

assert not (tg|vg) & set(map(tuple,meta["blocked"]))

pool={tuple(ti[i][1]) for i in ids}

rng=random.Random(4001)

chosen=set()

for kind,n in [
    ("add",16),
    ("mul",16),
    ("code",16),
    ("capital",2),
    ("word",2)
]:

    chosen.update(
        rng.sample(
            sorted(g for g in pool if g[0]==kind),
            n
        )
    )

seen=[
    i for i,(_,g) in enumerate(ti)
    if tuple(g) in chosen
]

assert set(seen)<=set(ids)

assert len(seen)==352
assert len(chosen)==len(vg)==52

assert Counter(ti[i][0] for i in seen)==Counter(
    t for t,g in vi
)

print("Training sample prompts:",len(seen))
print("Validation prompts:",len(val))
print("Training groups:",len(chosen))
print("Validation groups:",len(vg))
print("Cross-split overlap: 0")

for split,lines,index,ii in [
    ("Val",val,vi,range(352)),
    ("Train",train,ti,seen)
]:

    for i in ii:

        u,a=json.loads(lines[i])["conversations"]

        cases.append([
            split,i,index[i][0],
            u["content"],a["content"]
        ])

assert len(cases)==len({c[3] for c in cases})==756

run=d.parent/(
    "sft_eval40_"+tag+"_"+sha(json.dumps(cases).encode())[:12]
)

run.mkdir(exist_ok=True)

print("Evaluation directory:",run)

print("=== Evaluation Configuration ===")

print("GPU:",torch.cuda.get_device_name(0))
print("Precision: FP16")
print("Prompt Prefix: A")
print("Decoding: Greedy")
print("Maximum output tokens: 64")
print("Total Prompts:",len(cases))
print("Total Responses:",len(cases)*3)

torch.manual_seed(42)

tok=AutoTokenizer.from_pretrained(
    "./model",
    local_files_only=True
)

models={}

for k,path in zip(names,sys.argv[6:],strict=True):

    print("Loading:",k)

    model=MiniMindForCausalLM(
        MiniMindConfig(
            hidden_size=768,
            num_hidden_layers=8,
            use_moe=False
        )
    )

    model.load_state_dict(
        torch.load(
            path,
            map_location="cpu",
            weights_only=True,
            mmap=True
        ),
        strict=True
    )

    models[k]=model.eval().half().cuda()

def generate(q):

    s=tok.apply_chat_template(
        [dict(role="user",content=q)],
        tokenize=False,
        add_generation_prompt=True,
        open_thinking=False
    )

    assert s.endswith("<think>\n\n</think>\n\n")

    x=tok(
        s,
        add_special_tokens=False,
        return_tensors="pt"
    ).input_ids.cuda()

    out={}

    for k,m in models.items():

        y=m.generate(
            input_ids=x.clone(),
            attention_mask=torch.ones_like(x),
            do_sample=False,
            max_new_tokens=64,
            repetition_penalty=1.0,
            eos_token_id=tok.eos_token_id,
            pad_token_id=tok.pad_token_id
        )

        a=y[0,x.size(1):].tolist()

        eos=tok.eos_token_id in a

        if eos:
            a=a[:a.index(tok.eos_token_id)]

        out[k]=[
            eos,
            tok.decode(a,skip_special_tokens=False).strip()
        ]

    return out

stats=defaultdict(Counter)

replay=[]

records=[]

print("=== Start Evaluation ===")

with torch.inference_mode():

    for n,case in enumerate(cases,1):

        split,i,t,q,key=case

        path=run/f"{n:04d}.json"

        if not path.exists():

            tmp=path.with_suffix(".tmp")

            tmp.write_text(
                json.dumps(
                    [case,generate(q)],
                    ensure_ascii=False
                )
            )

            tmp.replace(path)

        saved,answers=json.loads(path.read_text())

        assert saved==case
        assert set(answers)==set(names)

        if q.startswith("请计算9乘以6等于多少"):

            print()
            print("Protected arithmetic:",q)
            print("Expected:",key)

            for name in names:
                print(name,answers[name])

        if split=="RAN":

            print(
                "RAN",i,t,
                "target",key,
                "Full",repr(answers["Full"][1][:60])
            )

        for k in names:

            eos,raw=answers[k]

            assert type(eos)==bool
            assert isinstance(raw,str)

            if split=="Reg" and k!="Full":
                replay.append([i,k,eos,raw])

            a=raw.partition("</think>")[2].strip() if raw.startswith("<think>") else raw

            ok=(
                eos and bool(a)
                and "<think>" not in a
                and "</think>" not in a
            )

            exact=(
                (ok and a==key)
                if split=="Reg"
                else (eos and raw==key)
            )

            c=stats[split,k]

            c["EOS"]+=eos
            c[t]+=int(exact)
            c["exact"]+=int(exact)

            result=None

            if t.startswith("math_"):

                expr=q.split("等于多少")[0].removeprefix("请计算")

                num=key.split("等于")[-1].rstrip("。")

                assert num.isdigit()

                hit=re.fullmatch(
                    r"(?:"+re.escape(expr)+r"等于)?([0-9]+)[。.]?",
                    a
                )

                result=(
                    "U" if not ok or not hit
                    else "R" if hit[1]==num
                    else "W"
                )

                c[result]+=1

                c["digits"]+=int(
                    t=="math_short"
                    and ok
                    and a.isascii()
                    and a.isdigit()
                )

            records.append(
                dict(
                    split=split,
                    id=i,
                    task=t,
                    model=k,
                    prompt=q,
                    target=key,
                    eos=eos,
                    raw=raw,
                    exact=exact,
                    math=result
                )
            )

        if n==40:

            print(
                "Step 38 replay:",
                "80/80"
                if sha(json.dumps(sorted(replay)).encode())==prev
                else "DIFF"
            )

        if n==52:

            print("==========================================")
            print("       O-RAN / 5G Early Results")
            print("==========================================")

            for name in names:

                c=stats["RAN",name]

                z=[
                    r["exact"] for r in records
                    if r["split"]=="RAN"
                    and r["model"]==name
                ]

                both=sum(
                    z[j] and z[j+1]
                    for j in range(0,8,2)
                )

                print(
                    name,
                    "Extract",c["extract"],
                    "Missing",c["missing"],
                    "Both",both,
                    "Rule",c["rule"],
                    "(each /4)"
                )

        if n%25==0 or n==756:
            print("Progress",n,"/ 756")

assert len(records)==2268

tmp=run/"answers.tmp"

with tmp.open("w") as fp:

    for row in records:

        print(
            json.dumps(row,ensure_ascii=False),
            file=fp
        )

tmp.replace(run/"answers.jsonl")

print("==========================================")
print("       Final Evaluation Results")
print("==========================================")

for split in ["Reg","Train","Val","RAN"]:

    den=Counter(
        c[2] for c in cases if c[0]==split
    )

    print("\n===",split,"N",sum(den.values()),"===")

    for k in names:

        c=stats[split,k]

        print(k,"EOS",c["EOS"],end=" | ")

        if split=="Reg":

            print(
                "ShortExact",
                c["math_short"]+c["facts_short"],
                "/20"
            )

        else:

            print(
                "Exact",c["exact"],"|",
                *(f"{t}={c[t]}/{den[t]}" for t in sorted(den))
            )

        if split!="RAN":

            print(
                "  Math R/W/U",
                c["R"],c["W"],c["U"],
                "| Digits",c["digits"],
                "/",den["math_short"]
            )

print("Answers SHA256:",sha((run/"answers.jsonl").read_bytes()))

print("==========================================")
print("STEP 40 COMPLETE | 2268 responses")
print("==========================================")
PY

echo "End Time: $(date)"
P16V
