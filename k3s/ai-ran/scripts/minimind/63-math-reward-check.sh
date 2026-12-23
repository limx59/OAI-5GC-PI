#!/usr/bin/env bash
set -euo pipefail
umask 077

export CUDA_VISIBLE_DEVICES="" HF_HUB_OFFLINE=1 HF_DATASETS_OFFLINE=1
export PYTHONDONTWRITEBYTECODE=1 TOKENIZERS_PARALLELISM=false GIT_OPTIONAL_LOCKS=0 LC_ALL=C.UTF-8

unset PYTHONOPTIMIZE

cd "$HOME/minimind"

runs="$HOME/minimind-runs"
d="$runs/agent_split_01_6Ira12KJ"
a="$runs/tool_eval61_4277439982064862_2ac01f073d8a/answers.jsonl"

test "$(git rev-parse HEAD)" = 96de8920ad12d888fb5c1c8ab4a42065f4c2ed98

git diff --quiet HEAD -- trainer model dataset/lm_dataset.py

sha256sum --strict -c - <<SUMS
e0f26eaff2cb4774b3b97d0ff69315cc803fbdb3ac376f4d242a93d2622b7fc8  trainer/train_agent.py
2557b3bb1b7ebc30013bf0b4ea4888159200653145b10eb18c5e7f4b88fd8cd3  $a
41844f9a134e323c9271c36d583c8537a07915e8ca6d2b661ad321fa42064adb  $d/index.jsonl
SUMS

(cd "$d" && test -s DONE && grep -Fx "$(sha256sum math-train.jsonl)" SHA256SUMS)

run=$(mktemp -d "$runs/agent_reward63_XXXXXXXX")

echo "P16v run: $run"

export PYTHONPATH="$runs/reward_test_cOhZVVVG/deps:$PWD:$PWD/trainer"

cat > "$run/reward63.py" <<'PY'
import json,re,sys,copy
from collections import Counter
import trainer.train_agent as A

M="calculate_math"

def num(s):
    s=str(s).strip()
    if not re.fullmatch(r"[+-]?[0-9]{1,18}(?:\.0+)?",s):
        raise ValueError("integer")
    return int(s.split(".")[0])

def gold(q,gt,tools):
    if M not in {t["function"]["name"] for t in tools}:
        raise ValueError("tools")
    es=re.findall(r"[0-9()+*/-]+",q)
    if not 1<=len(es)==len(gt)<=3 or len(set(es))!=len(es):
        raise ValueError("count")
    g={}
    for e,v in zip(es,gt):
        if len(e)>64 or "**" in e or "//" in e or not re.search(r"[+*/-]",e):
            raise ValueError("syntax")
        obs=A.execute_tool(M,{"expression":e},{M})
        if "error" in obs or num(obs["result"])!=num(v):
            raise ValueError("GT")
        g[e]=num(v)
    if len(set(g.values()))!=len(g):
        raise ValueError("duplicate GT")
    return g

def unique(pairs):
    if len(dict(pairs))!=len(pairs):
        raise ValueError("duplicate key")
    return dict(pairs)

def reward(g,turns,eos,trace):
    if not (2<=len(turns)==len(eos)<=3 and all(eos) and trace):
        return -1.
    if "<tool_call" in turns[-1] or "</tool_call" in turns[-1]:
        return -1.
    seen=set()
    i=0
    try:
        for turn in turns[:-1]:
            pat=r"<tool_call>(.*?)</tool_call>"
            tags=re.findall(pat,turn,re.S)
            if not tags or re.sub(pat,"",turn,flags=re.S).strip():
                return -1.
            for raw in tags:
                call=json.loads(raw,object_pairs_hook=unique)
                args=call["arguments"]
                e=args["expression"]
                if call!={"name":M,"arguments":{"expression":e}}:
                    return -1.
                if re.search(r"[0-9]\s+[0-9]",e):
                    return -1.
                k="".join(e.split())
                t=trace[i]
                i+=1
                if k not in g or k in seen or t["name"]!=M or t["args"]!=args:
                    return -1.
                if t["fallback"] or "error" in t["result"] or num(t["result"]["result"])!=g[k]:
                    return -1.
                seen.add(k)
        if i!=len(trace):
            return -1.
    except (ValueError,TypeError,KeyError,IndexError,RecursionError):
        return -1.
    try:
        final=[num(s) for s in re.split(r"[,，\n]",turns[-1].strip())]
    except ValueError:
        return 0.
    if final!=[g[e] for e in g if e in seen]:
        return 0.
    return 3. if len(seen)==len(g) else 2*len(seen)/len(g)

if __name__=="__main__":
    import torch
    from types import SimpleNamespace
    from transformers import AutoTokenizer

    rows=list(map(json.loads,open(sys.argv[1])))
    assert len(rows)==384

    def tag(e):
        return "<tool_call>\n"+json.dumps(dict(name=M,arguments=dict(expression=e)))+"\n</tool_call>"

    def obs(e,v):
        return dict(name=M,args=dict(expression=e),result=dict(result=str(v)),fallback=False)

    x=rows[54][0][3]
    g=gold(x["messages"][-1]["content"],x["gt"],x["tools"])
    e="(204+456)*24"
    assert g=={e:15840}

    def probe(expr,ans,v):
        return reward(g,[tag(expr),ans],[True,True],[obs(expr,v)])

    args=dict(text="Good morning",target_language="chinese")
    other="translate_text"

    tc="<tool_call>"+json.dumps(dict(name=other,arguments=args))+"</tool_call>"

    tr=[dict(name=other,args=args,result={"translated_text":"早上好"},fallback=False)]

    scores=[
        probe(e,"15840",15840),
        probe("204+456","15840",660),
        probe(e,"15840",660),
        reward(g,[tc,"15840"],[True,True],tr),
        probe(e,"15840 or 660",15840),
        reward(g,["15840"],[True],[])
    ]

    print("Case 55 correct / partial expr / bad observation / wrong tool / contradiction / no call",scores)

    assert scores==[3,-1,-1,-1,0,-1]

    x=rows[57][0][3]
    g=gold(x["messages"][-1]["content"],x["gt"],x["tools"])

    assert list(g.values())==[8264,24136022,13]

    tags=list(map(tag,g))
    answer="\n".join(x["gt"])
    turns=["\n".join(tags),answer]

    tok=AutoTokenizer.from_pretrained("./model",local_files_only=True)

    queue=turns.copy()
    lengths=[]

    class Replay:
        def rollout(self,**kw):
            s=queue.pop(0)
            ids=tok(s,add_special_tokens=False).input_ids+[tok.eos_token_id]
            lengths.append(len(ids))
            assert len(ids)<=kw["max_new_tokens"]
            t=torch.tensor([ids])
            return SimpleNamespace(
                completion_ids=t,
                completion_mask=torch.ones_like(t),
                per_token_logps=torch.zeros_like(t,dtype=torch.float32),
                completions=[s]
            )

    h=copy.deepcopy(x["messages"])
    start=len(h)

    out=A.rollout_single(
        Replay(),tok,h,x["tools"],
        max_turns=3,max_new_tokens=256,
        thinking_ratio=0,device="cpu"
    )

    results=[json.loads(m["content"]) for m in h[start:] if m["role"]=="tool"]

    assert not queue and out[-2]==turns and not out[-1] and len(results)==3

    n,m=lengths

    assert out[4]==[1]*(n-1)+[0]*(len(out[4])-n-m+1)+[1]*(m-1)+[0]

    tr=[obs(k,v["result"]) for k,v in zip(g,results)]

    def check(calls,final,trace,done=True):
        return reward(g,["\n".join(calls),final],[True,done],trace)

    s=[check(tags[:n],"\n".join(x["gt"][:n]),tr[:n]) for n in (1,2,3)]

    print("Case 58 scripted CPU replay | tokens",lengths,"observations",results,"rewards",s)

    assert 0<s[0]<s[1]<s[2]==3
    assert check(tags[:1]*3,answer,tr[:1]*3)==-1
    assert check(tags,answer,tr,False)==-1
    assert check(tags,",".join(reversed(x["gt"])),tr)==0
    assert all(check(tags,sep.join(x["gt"]),tr)==3 for sep in (",",", ","，"))
    assert check(tags[:1],answer,tr[:1])==0
    assert check(tags,answer,tr+[tr[0]])==-1
    assert num("32.0")==32

    print("Counterexamples PASS")

    print("=== Full3072 frozen math replay ===")

    for i,(c,a) in enumerate(rows[48:64],49):
        x,b=c[3],a["Full3072"]
        try:
            g=gold(x["messages"][-1]["content"],x["gt"],x["tools"])
        except ValueError as err:
            print(i,c[0],"UNSCORED",err)
            continue
        v=reward(g,b["turns"],b["eos"],b["trace"])
        print(i,c[0],"targets",len(g),"calls",len(b["trace"]),"reward",round(v,4))

    accepted,rejected=Counter(),Counter()

    for line in open(sys.argv[2]):
        row=json.loads(line)
        h=row["conversations"]
        try:
            g=gold(h[-2]["content"],row["gt"],json.loads(h[0]["tools"]))
            accepted[len(g)]+=1
        except ValueError as err:
            rejected[str(err)]+=1

    print("Math train eligible by targets",dict(accepted),"excluded",dict(rejected))

    assert sum(accepted.values())+sum(rejected.values())==17857
    assert all(accepted[n] for n in (1,2,3))
PY

"$HOME/.venv-minimind-train/bin/python" -Bu "$run/reward63.py" "$a" "$d/math-train.jsonl" 2>&1 | tee "$run/check.log"

cd "$run"

sha256sum reward63.py check.log | tee SHA256SUMS

sha256sum --strict -c SHA256SUMS

date -Is > DONE

echo "STEP 63 MATH REWARD CHECK PASS: $run"

