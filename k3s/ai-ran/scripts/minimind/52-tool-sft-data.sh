#!/usr/bin/env bash
set -euo pipefail
umask 077
export CUDA_VISIBLE_DEVICES="" HF_HUB_OFFLINE=1 HF_DATASETS_OFFLINE=1
export LC_ALL=C.UTF-8 TOKENIZERS_PARALLELISM=false GIT_OPTIONAL_LOCKS=0
unset PYTHONOPTIMIZE
cd "$HOME/minimind"
runs="$HOME/minimind-runs"
idx="$runs/agent_split_01_6Ira12KJ/index.jsonl"
ref="$runs/agent_eval51_f381a43eb87dc895_d87af6d316d6/answers.jsonl"
test "$(git rev-parse HEAD)" = 96de8920ad12d888fb5c1c8ab4a42065f4c2ed98
git diff --quiet HEAD -- model trainer dataset/lm_dataset.py
sha256sum -c - <<SUMS
41844f9a134e323c9271c36d583c8537a07915e8ca6d2b661ad321fa42064adb  $idx
95f883eb461d057a0ab5b77a56c0a523ca48ed1b5d3da74c0c9174804a5fda43  $ref
7e6eb82f760d2e7db3cfbc60a74bed9a179b7d8667fd8b49e4a3c010391707ab  dataset/lm_dataset.py
e0f26eaff2cb4774b3b97d0ff69315cc803fbdb3ac376f4d242a93d2622b7fc8  trainer/train_agent.py
SUMS
run=$(mktemp -d "$runs/tool_sft_data_01_XXXXXXXX")
echo "P16v data: $run"
export HF_DATASETS_CACHE="$run/cache"
export PYTHONPATH="$runs/reward_test_cOhZVVVG/deps:$PWD:$PWD/trainer"
"$HOME/.venv-minimind-train/bin/python" -Bu - "$idx" "$ref" "$run" <<'PY' | tee "$run/prepare.log"
import sys,json,random,re,hashlib,unicodedata,copy,torch
from decimal import Decimal
from collections import Counter
from types import SimpleNamespace
from pathlib import Path
from unittest.mock import patch
from transformers import AutoTokenizer
from dataset import lm_dataset as lm
import trainer.train_agent as A

idx,ref,out=map(Path,sys.argv[1:])
rng=random.Random(52)

def dump(x): return json.dumps(x,ensure_ascii=False)

def key(q):
    q=" ".join(unicodedata.normalize("NFKC",q).split())
    return hashlib.sha256(json.dumps([q]).encode()).hexdigest()

old={json.loads(x)[4] for x in idx.open()}
assert len(old)==56268

blocked=set()
for line in ref.open():
    case,_=json.loads(line)
    for m in case[3]["messages"]:
        if m["role"]=="user":
            blocked.update(map(int,re.findall(r"[0-9]+",m["content"])))

assert 204 in blocked and 2896 in blocked

def pool(lo,hi):
    nums=sorted(set(range(lo,hi))-blocked)
    rng.shuffle(nums)
    return nums

candidates=zip(pool(400,1000),pool(1001,10000))

M,U="calculate_math","unit_converter"
defs={t["function"]["name"]:t for t in A.TOOLS}

def msg(role,text,**kw):
    m=dict(role=role,content=text,tools=None,tool_calls=None,reasoning_content=None)
    m.update(kw)
    return m

tok=AutoTokenizer.from_pretrained("./model",local_files_only=True)

def enc(s): return tok(s,add_special_tokens=False).input_ids

class Replay:
    def rollout(self,**kw):
        text=self.parts.pop(0)
        ids=torch.tensor([enc(text)+[tok.eos_token_id]])
        return SimpleNamespace(completions=[text],completion_ids=ids,
            completion_mask=torch.ones_like(ids),per_token_logps=torch.zeros_like(ids,dtype=torch.float32))

seen=set()
args_seen=set()
post=lm.post_processing_chat
think="<think>\n\n</think>\n\n"

pat=re.compile(re.escape(tok.bos_token+"assistant\n")+"(.*?)"+re.escape(tok.eos_token+"\n"),re.S)

for split,start,n in [("train",0,256),("dev",256,32)]:

    rows=[]
    counts=Counter()

    def add(i,q,name,args,target):
        h=key(q)
        assert h not in seen and h not in old,q
        seen.add(h)

        tail=[]
        call=None
        answer=str(target)

        if name:
            call=dict(name=name,arguments=args)
            assert dump(call) not in args_seen
            args_seen.add(dump(call))

            obs=A.execute_tool(name,args,{M,U})
            answer=str(obs["result"])
            assert Decimal(answer)==target,(call,obs,target)

            tail=[
                msg("assistant","",tool_calls=dump([dict(type="function",function=call)])),
                msg("tool",dump(obs))
            ]

        tail.append(msg("assistant",answer))

        for order in [(M,U),(U,M)]:
            tools=[defs[k] for k in order]

            chat=[
                msg("system","你是一个助手。",tools=dump(tools)),
                msg("user",q)
            ]+tail

            meta=dict(group=i,id=h,order=order,prompt=q,call=call,answer=answer)

            rows.append((dict(conversations=chat),meta))
            counts[name or "copy",order.index(name)+1 if name else 0]+=1

    def group(i,a,v):
        b,c=rng.randint(101,399),rng.randint(2,49)

        e=f"({a}+{b})*{c}"

        other=(f"{a}+{b}*{c}",a+b*c) if i%2 else (f"{a}*{b}",a*b)

        for j,(expr,y) in enumerate([(e,(a+b)*c),other]):
            q=[
                "请计算{}",
                "Compute {} for me",
                "帮我算一下{}等于多少",
                "Calculate {}"
            ][(i//2+j)%4]

            yield (q.format(expr),M,dict(expression=expr),y)

        for j,(src,dst,k) in enumerate([
            ("feet","meters","0.3048"),
            ("meters","feet","3.28084")
        ]):
            assert Decimal(str(A.UNIT_DATA[src+"_"+dst]))==Decimal(k)

            q=f"请将{v}{src}转换为{dst}" if (i+j)%2 else f"Convert {v} {src} to {dst}"

            y=round(Decimal(v)*Decimal(k),4)

            yield (q,U,dict(value=v,from_unit=src,to_unit=dst),y)

        text=e if i%2 else f"{v} meters"

        q=f"请原样抄写以下内容，不做计算或换算：{text}" if i%4<2 else f"Copy exactly without computing: {text}"

        yield (q,None,None,text)

    for i in range(start,start+n):
        for a,v in candidates:
            batch=list(group(i,a,v))
            if all(key(z[0]) not in old for z in batch):
                break
        else:
            raise ValueError("No unused group")

        for item in batch:
            add(i,*item)

    assert len(rows)==10*n
    assert len(counts)==5
    assert set(counts.values())=={2*n}

    rng.shuffle(rows)

    p=out/(split+".jsonl")

    with p.open("x") as f,(out/(split+".meta.jsonl")).open("x") as g:
        for data,meta in rows:
            print(dump(data),file=f)
            print(dump(meta),file=g)

    print(split,n,"groups",len(rows),"rows",dict(counts))

    ds=lm.SFTDataset(str(p),tok,max_length=768)

    assert len(ds)==len(rows)

    peak=0

    with patch.object(lm,"post_processing_chat",lambda s:post(s,remove_empty_think=False)):

        for j,(_,meta) in enumerate(rows):

            chat=ds.samples[j]["conversations"]

            tools=json.loads(chat[0]["tools"])

            assert [t["function"]["name"] for t in tools]==list(meta["order"])

            raw=ds.create_chat_prompt(chat)

            seq=tok(raw).input_ids

            peak=max(peak,len(seq))

            assert len(seq)<=768,(split,j,len(seq))

            ids,labels=[x.tolist() for x in ds[j]]

            gold=[-100]*768
            parts=[]

            for z in pat.finditer(raw):

                assert z[1].startswith(think)

                parts.append(z[1][len(think):])

                lo,hi=len(enc(raw[:z.start(1)])),len(enc(raw[:z.end()]))

                gold[lo:hi]=seq[lo:hi]

            call=meta["call"]

            assert len(parts)==1+bool(call)
            assert parts[-1]==meta["answer"]

            got=A.parse_tool_calls(parts[0])

            assert len(got)==int(bool(call))

            assert not call or all(got[0].get(k)==v for k,v in call.items())

            assert ids==seq+[tok.pad_token_id]*(768-len(seq))

            assert labels==gold and labels.count(tok.eos_token_id)==len(parts),(split,j)

            engine=Replay()
            engine.parts=parts

            result=A.rollout_single(
                engine,tok,copy.deepcopy(chat[:2]),tools,
                thinking_ratio=0,device="cpu"
            )

            assert not engine.parts
            assert not result[-1]
            assert result[2]+result[3]+enc("\n")==seq,(split,j)

    print(split,"max tokens",peak,"| labels, EOS and rollout PASS",len(rows))

assert len(seen)==1440
assert len(args_seen)==1152

print("1440 paired prompts | 1152 distinct calls | 288 copy controls")
print("Step 50a exact group overlap 0 | train/dev shared calls 0")
PY

cd "$run"

sha256sum *.jsonl prepare.log | tee SHA256SUMS

sha256sum --strict -c SHA256SUMS

date -Is > DONE

echo "STEP 52 DATA PASS: $run"
