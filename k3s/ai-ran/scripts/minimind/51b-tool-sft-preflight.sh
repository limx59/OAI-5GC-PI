#!/usr/bin/env bash
set -euo pipefail
umask 077
: "${MINIMIND_REPLAY_ROOT:?Set MINIMIND_REPLAY_ROOT to an external replay directory}"
test -d "$MINIMIND_REPLAY_ROOT"
test ! -L "$MINIMIND_REPLAY_ROOT"
MM_REPLAY_STAGE_DIR="$(realpath "$MINIMIND_REPLAY_ROOT")/agent51b_PVCq1pRa"
test -d "$MM_REPLAY_STAGE_DIR"
test ! -L "$MM_REPLAY_STAGE_DIR"
export MM_REPLAY_STAGE_DIR
cd "$MM_REPLAY_STAGE_DIR"
echo "Historical replay: inputs and checkpoints must be prepared separately"
set -euo pipefail
umask 077

cd "$MM_REPLAY_STAGE_DIR"

a=../agent51a_rZvqF8rv/answers.jsonl

echo "95f883eb461d057a0ab5b77a56c0a523ca48ed1b5d3da74c0c9174804a5fda43  $a" |
  sha256sum -c -

python3 -IB -c 'import json,sys
c,ans=json.loads(open(sys.argv[1],"rb").readlines()[54])
print("Case 55",c[0],repr(c[3]["messages"][-1]["content"]),"GT",c[3]["gt"])
print("Available tools",[t["function"]["name"] for t in c[3]["tools"]])' "$a"

bash -c 'bash -s' <<'P16V'
set -euo pipefail
umask 077

export CUDA_VISIBLE_DEVICES="" HF_HUB_OFFLINE=1 HF_DATASETS_OFFLINE=1
export TOKENIZERS_PARALLELISM=false LC_ALL=C.UTF-8
export PYTHONDONTWRITEBYTECODE=1 GIT_OPTIONAL_LOCKS=0

unset PYTHONOPTIMIZE

cd "$HOME/minimind"

test "$(git rev-parse HEAD)" = 96de8920ad12d888fb5c1c8ab4a42065f4c2ed98

git diff --quiet HEAD -- model trainer dataset/lm_dataset.py

sha256sum -c - <<'SUMS'
abb1e76b2056e14728beb78db96b7b3c491a0bef1ed3e34a9b381b28f29fa518  dataset/sft_t2t_mini.jsonl
7e6eb82f760d2e7db3cfbc60a74bed9a179b7d8667fd8b49e4a3c010391707ab  dataset/lm_dataset.py
e0f26eaff2cb4774b3b97d0ff69315cc803fbdb3ac376f4d242a93d2622b7fc8  trainer/train_agent.py
SUMS

export PYTHONPATH="$HOME/minimind-runs/reward_test_cOhZVVVG/deps:$PWD:$PWD/trainer"

"$HOME/.venv-minimind-train/bin/python" -Bu - <<'PY'
import os,tempfile,json,re,copy
from collections import Counter
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

work=tempfile.TemporaryDirectory()
root=Path(work.name)

os.environ["HF_DATASETS_CACHE"]=str(root/"cache")

import torch
from transformers import AutoTokenizer
from dataset import lm_dataset as lm
import trainer.train_agent as A

def names(v):
    if isinstance(v,str):
        try:
            v=json.loads(v)
        except ValueError:
            return set()

    if isinstance(v,dict):
        v=[v]

    if not isinstance(v,list):
        return set()

    out=set()

    for t in v:
        fn=t.get("function",t) if isinstance(t,dict) else None

        if isinstance(fn,dict) and isinstance(fn.get("name"),str) and fn["name"].strip():
            out.add(fn["name"])

    return out

print("=== Original SFT coverage by row ===")

stats=Counter()
calls=Counter()

known={t["function"]["name"] for t in A.TOOLS}

with open("dataset/sft_t2t_mini.jsonl","rb") as f:
    for line in f:
        if not line.strip():
            continue

        stats["rows"]+=1

        if stats["rows"]%200000==0:
            print("Rows",stats["rows"])

        c=json.loads(line)["conversations"]

        flags=set()
        declared=set()
        pending=set()
        got=False

        for m in c:
            role=m["role"]
            text=m.get("content") or ""

            if not isinstance(text,str):
                text=str(text)

            if role=="system":
                declared=names(m.get("tools"))

                if declared:
                    flags.add("tools")

            if role in ("system","user"):
                pending=set()
                got=False

            if role=="tool" and text.strip():
                flags.add("observation")
                got=bool(pending)

            if role!="assistant":
                continue

            a=names(m.get("tool_calls"))

            b=names(A.parse_tool_calls(text)) if "<tool_call>" in text else set()

            if a:
                flags.add("structured")

            if b:
                flags.add("inline")

            if a or b:
                pending=a|b
                calls.update(pending)
                flags.add("call")
                got=False

            else:
                if got and text.strip() and "<tool_call>" not in text:
                    flags.add("chain")

                    if pending<=declared:
                        flags.add("declared_chain")

                        if pending<=known:
                            flags.add("six_tool_chain")

                        if "calculate_math" in pending:
                            flags.add("math_chain")

                pending=set()
                got=False

        stats.update(flags)

assert stats["rows"]==905718

for k in "rows tools structured inline call observation chain declared_chain six_tool_chain math_chain".split():
    print(k,stats[k])

print("Calls by name (assistant turns)",{k:calls[k] for k in sorted(known)})

print("=== Synthetic SFT vs Agent rollout ===")

tok=AutoTokenizer.from_pretrained("./model",local_files_only=True)

tools=[
    t for t in A.TOOLS
    if t["function"]["name"] in ("get_current_time","calculate_math")
][::-1]

assert len(tools)==2

call=dict(
    name="calculate_math",
    arguments={"expression":"317*24"}
)

obs=A.execute_tool(call["name"],call["arguments"],known)

assert float(obs["result"])==7608

def msg(role,text,**kw):
    m=dict(
        role=role,
        content=text,
        tools=None,
        tool_calls=None,
        reasoning_content=None
    )
    m.update(kw)
    return m

h=[
    msg("system","你是一个助手。",tools=json.dumps(tools,ensure_ascii=False)),
    msg("user","请计算317*24")
]

choices=[
    msg("assistant","",tool_calls=json.dumps([
        dict(type="function",function=call)
    ])),
    msg("assistant","<tool_call>\n"+json.dumps(call)+"\n</tool_call>")
]

p=root/"probe.jsonl"

with p.open("w") as f:
    for a in choices:
        chat=h+[
            a,
            msg("tool",json.dumps(obs,ensure_ascii=False)),
            msg("assistant","7608")
        ]

        print(json.dumps(dict(conversations=chat),ensure_ascii=False),file=f)

ds=lm.SFTDataset(str(p),tok,max_length=1024)

def enc(s):
    return tok(s,add_special_tokens=False).input_ids

class Replay:
    def rollout(self,**kw):
        text=self.answers.pop(0)

        ids=torch.tensor([enc(text)+[tok.eos_token_id]])

        return SimpleNamespace(
            completion_ids=ids,
            completion_mask=torch.ones_like(ids),
            per_token_logps=torch.zeros_like(ids,dtype=torch.float32),
            completions=[text]
        )

post=lm.post_processing_chat
passed=[]

for i,mode in enumerate(["structured","inline"]):
    try:
        raw=ds.create_chat_prompt(ds.samples[i]["conversations"])

        print(mode,"render",repr(raw.rsplit(tok.bos_token+"user\n",1)[-1][-550:]))

        for remove in (False,True):
            s=post(raw,remove_empty_think=remove)

            with patch.object(
                lm,
                "post_processing_chat",
                lambda t:post(t,remove_empty_think=remove)
            ):
                ids,labels=[v.tolist() for v in ds[i]]

            seq=tok(s).input_ids

            spans=list(re.finditer(
                re.escape(tok.bos_token+"assistant\n")+
                "(.*?)"+
                re.escape(tok.eos_token+"\n"),
                s,re.S
            ))

            assert len(spans)==2,"Expected two assistant spans"

            gold=[-100]*1024

            for z in spans:
                start,end=len(enc(s[:z.start(1)])),len(enc(s[:z.end()]))
                gold[start:end]=seq[start:end]

            mask=(
                len(seq)<=1024
                and ids==seq+[tok.pad_token_id]*(1024-len(seq))
                and labels==gold
                and labels.count(tok.eos_token_id)==2
            )

            first,final=[
                z[1].removeprefix("<think>\n\n</think>\n\n")
                for z in spans
            ]

            parsed=A.parse_tool_calls(first)

            assert len(parsed)==1 and all(
                parsed[0].get(k)==v for k,v in call.items()
            ),"Call mismatch"

            assert final=="7608","Final mismatch"

            e=Replay()
            e.answers=[first,final]

            out=A.rollout_single(
                e,tok,copy.deepcopy(h),tools,
                max_turns=3,
                thinking_ratio=0,
                device="cpu"
            )

            live=out[2]+out[3]+enc("\n")

            aligned=not e.answers and not out[-1] and live==seq

            if not aligned:
                j=next(
                    (n for n,(u,v) in enumerate(zip(seq,live)) if u!=v),
                    min(len(seq),len(live))
                )

                for label,arr in [("SFT",seq),("Agent",live)]:
                    print(label,"diff at",j,repr(tok.decode(arr[max(0,j-6):j+22])))

            print(
                mode,
                "drop_think",remove,
                "tokens",len(seq),
                "mask",mask,
                "rollout_equal",aligned
            )

            if mask and aligned:
                passed.append([mode,remove])

    except Exception as exc:
        print("REVIEW",mode,type(exc).__name__,str(exc)[:300])

print("Aligned variants",passed)

work.cleanup()

print("STEP 51b TEMPLATE PASS" if passed else "STEP 51b TEMPLATE REVIEW")
PY
P16V
