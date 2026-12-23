set -euo pipefail
umask 077
export CUDA_VISIBLE_DEVICES="" HF_HUB_OFFLINE=1 HF_DATASETS_OFFLINE=1
export TOKENIZERS_PARALLELISM=false PYTHONDONTWRITEBYTECODE=1 GIT_OPTIONAL_LOCKS=0 LC_ALL=C.UTF-8
unset PYTHONOPTIMIZE RANK WORLD_SIZE LOCAL_RANK
cd "$HOME/minimind"
runs="$HOME/minimind-runs"
rw="$runs/agent_reward63_j3AOEQZb"

exec 9<"$runs/train.lock"
flock -n 9 || { echo "GPU busy"; exit 1; }
test "$(git rev-parse HEAD)" = 96de8920ad12d888fb5c1c8ab4a42065f4c2ed98
git diff --quiet HEAD -- model trainer dataset/lm_dataset.py
ex="$runs/agent_export96_7IhQZwzL"
d="$runs/agent_hf97_e6d06908bc08f458"
m="$runs/tool_sft_data_01_Hgc4M6KY/dev.meta.jsonl"
for x in "$ex" "$d"; do
  [[ -s "$x/DONE" && ! -L "$x" ]]
  test "$(cat "$x/exit.code")" = 0
done
verify97() (
  cd "$ex"
  sha256sum --strict -c SHA256SUMS
)
verify97
sha256sum --strict -c - <<SUMS
919751082a953870732928c1614d5313dd79c26c65febe9c4b15b6f69b3c37f2  $ex/hf/model.safetensors
4da8736ef2e831d374fb24eb3e8eb01af894457a424d6abbbee29e1d7d32a33a  $d/answers.jsonl
3c2b5769bf48e66429c6e4e253aab23949226a65ed0dd943cb7b3467e203fc27  $d/summary.json
2a0bf030de77f306617aa1bc19c8b71faa2a55264f22a1bd44a74b901ec010cc  $m
8d41bf986c9b12a40abc2efc3573796c09b130e3f96520ca8b327cf17e6c689f  $rw/reward63.py
e0f26eaff2cb4774b3b97d0ff69315cc803fbdb3ac376f4d242a93d2622b7fc8  trainer/train_agent.py
SUMS
run="$runs/vllm104_$1"
[[ ! -L "$run" ]]
mkdir -p "$run"
echo "P16v run: $run"
if [[ -s "$run/DONE" ]]; then
  cd "$run"
  sha256sum --strict -c SHA256SUMS
  tail -90 eval.log
  cat DONE
  exit 0
fi
trap 'echo "$?" > "$run/exit.code"' EXIT
export PATH="$HOME/.local/bin:/usr/lib/wsl/lib:$PATH"
export VLLM_NO_USAGE_STATS=1 DO_NOT_TRACK=1 VLLM_WORKER_MULTIPROC_METHOD=spawn
export CC=/usr/bin/gcc
prev="$runs/vllm103c_KGTaXD3I"
(cd "$prev" && test -s DONE && test "$(cat exit.code)" = 0 && sha256sum --strict --quiet -c SHA256SUMS)
uv pip freeze --python "$HOME/.venv-minimind-vllm/bin/python" > "$run/infer.freeze"
cmp "$prev/infer.freeze" "$run/infer.freeze"
export PYTHONPATH="$rw:$runs/reward_test_cOhZVVVG/deps:$PWD:$PWD/trainer"

"$HOME/.venv-minimind-train/bin/python" -Bu - "$run" "$d" "$m" "$ex/hf" <<'EVAL' 2>&1 | tee "$run/eval.log"
import sys,json,re,math,copy,hashlib,torch,time
from pathlib import Path
from collections import Counter,defaultdict
from types import SimpleNamespace
from transformers import AutoTokenizer
import trainer.train_agent as A

def score(m,b):

    tr=b["trace"]
    text=b["turns"][-1].strip()

    exact=b["closed"] and text==m["answer"]

    call=m["call"]

    if not call:
        return dict(
            false_call=b["attempt"],
            copy_pass=exact and not b["attempt"] and not tr
        )

    name=call["name"]

    pick=bool(tr) and tr[0]["name"]==name

    arg=dict(tr[0]["args"]) if tr else {}

    e=arg.get("expression")

    if isinstance(e,str) and not re.search(r"\d\s+\d",e):
        arg["expression"]="".join(e.split())

    args=pick and len(tr)==1 and not b["malformed"] and arg==call["arguments"]

    result=args and b["ok"] and str(tr[0]["result"].get("result"))==m["answer"]

    strict=result and exact and len(b["turns"])==2

    return dict(
        pick=pick,
        args=args,
        exec_ok=b["ok"],
        result=result,
        exact=exact,
        strict=strict
    )



from reward63 import gold,reward,num,M

import os,subprocess
run,d,m,hf=map(Path,sys.argv[1:])
R,H="HF1280","vLLM1280"
arms=(R,H)
names=(H,)
archive=[(c,{R:a[R]}) for c,a in map(json.loads,(d/"answers.jsonl").open())]
cases=[c for c,a in archive]
meta=list(map(json.loads,m.open()))
assert len(cases)==584 and len(meta)==320
assert all(cases[j][1]==z["id"] for j,z in enumerate(meta,64))
tok=AutoTokenizer.from_pretrained(hf,local_files_only=True,trust_remote_code=False)
assert len(tok)==6400 and tok.eos_token_id==2
G={}
ids={}
for j,c in enumerate(cases):
    x=c[3]
    if 48<=j<64 or j>=384:
        G[j]=gold(x["messages"][-1]["content"],x["gt"],x["tools"])
    text=tok.apply_chat_template(x["messages"],tools=x["tools"],tokenize=False,
        add_generation_prompt=True,open_thinking=False)
    ids[j+1]=tok(text,add_special_tokens=False).input_ids
ref=json.loads((hf.parent/"reload.json").read_text())
for k,v in [("prompts",ids),("vocab",tok.get_vocab())]:
    assert hashlib.sha256(json.dumps(v,sort_keys=True).encode()).hexdigest()==ref[k],k

worker=run/"engine.py"
worker.write_text("""import sys,os,json
if __name__=="__main__":
    out=os.fdopen(os.dup(1),"w",1)
    os.dup2(2,1)
    from vllm import LLM,SamplingParams
    llm=LLM(model=sys.argv[1],trust_remote_code=False,dtype="bfloat16",enforce_eager=True,
        gpu_memory_utilization=0.45,max_model_len=2048,max_num_seqs=1,
        max_num_batched_tokens=2048,enable_prefix_caching=False,generation_config="vllm")
    sp=SamplingParams(temperature=0,max_tokens=256,stop_token_ids=[2],detokenize=False)
    print("Engine ready | vLLM BF16 greedy")
    for line in sys.stdin:
        p=json.loads(line)
        assert len(p)+256<=2048
        o,=llm.generate([{"prompt_token_ids":p}],sp,use_tqdm=False)
        y,=o.outputs
        assert list(o.prompt_token_ids)==p and y.finish_reason in ("stop","length")
        print(json.dumps(list(y.token_ids)),file=out,flush=True)
""")
env=dict(os.environ,CUDA_VISIBLE_DEVICES="0")
for k in ("PYTHONPATH","PYTHONHOME"): env.pop(k,None)
cmd=[str(Path.home()/".venv-minimind-vllm/bin/python"),"-IBu",str(worker),str(hf)]
class Greedy:
    def rollout(self,prompt_ids,attention_mask,max_new_tokens,**kw):
        assert max_new_tokens==256
        print(json.dumps(prompt_ids[0].tolist()),file=self.m.stdin,flush=True)
        line=self.m.stdout.readline()
        if not line: raise RuntimeError("vLLM stopped, see engine log above")
        ids=json.loads(line)
        assert 1<=len(ids)<=256 and all(type(i)==int and 0<=i<6400 for i in ids)
        a=torch.tensor([ids],dtype=torch.long)
        self.lengths.append(len(ids))
        self.eos.append(bool(ids and ids[-1]==tok.eos_token_id))

        text=tok.decode(
            ids[:-1] if self.eos[-1] else ids,
            skip_special_tokens=False
        )

        return SimpleNamespace(
            completion_ids=a,
            completion_mask=torch.ones_like(a),
            per_token_logps=torch.zeros_like(a,dtype=torch.float32),
            completions=[text]
        )

original=A.execute_tool

def monitor(name,a,valid_names=None):
    fallback=False

    if name=="calculate_math":
        e=a.get("expression")

        if not isinstance(e,str) or not re.fullmatch(r"[0-9 .()+*/%-]{1,120}",e) or "**" in e:
            r={"error":"restricted expression"}
        else:
            r=original(name,a,valid_names)
    else:
        r=original(name,a,valid_names)

    if "error" not in r:
        if name=="calculate_math":
            try:
                fallback=not math.isfinite(float(r["result"]))
            except (ValueError,TypeError,OverflowError):
                fallback=True

        if name=="get_current_weather":
            fallback=a.get("location") not in A.WEATHER_DATA

        if name=="get_current_time":
            fallback=a.get("timezone","Asia/Shanghai") not in A.TIME_DATA

        if name=="unit_converter":
            fallback=(a["from_unit"]+"_"+a["to_unit"]).lower() not in A.UNIT_DATA

        if name=="get_exchange_rate":
            fallback=(a["from_currency"],a["to_currency"]) not in A.EXCHANGE_DATA

        if name=="translate_text":
            fallback=(a["text"],a["target_language"]) not in A.TRANSLATE_DATA

    try:
        json.dumps([a,r],allow_nan=False)
    except ValueError:
        a,r={},{"error":"nonfinite"}

    trace.append(dict(name=name,args=a,result=r,fallback=fallback))
    return r

A.execute_tool=monitor

spec={t["function"]["name"]:t["function"]["parameters"] for t in A.TOOLS}

def valid(raw):
    try:
        obj=json.loads(raw)
        p=spec[obj["name"]]
        a=obj.get("arguments",{})

        if isinstance(a,str):
            a=json.loads(a)

        if not isinstance(a,dict) or not set(p["required"])<=a.keys()<=p["properties"].keys():
            return False

        return all(
            isinstance(v,str) and v.strip()
            if p["properties"][k]["type"]=="string"
            else type(v) in (int,float) and math.isfinite(v)
            for k,v in a.items()
        )

    except (KeyError,ValueError,TypeError,OverflowError,RecursionError):
        return False

@torch.inference_mode()
def evaluate(m,x):
    engine=Greedy()
    engine.m=m
    engine.eos=[]
    engine.lengths=[]
    trace.clear()

    result=A.rollout_single(
        engine,tok,copy.deepcopy(x["messages"]),x["tools"],
        max_turns=3,max_new_tokens=256,
        thinking_ratio=0,device="cpu"
    )

    turns,last=result[-2:]
    gt=x["gt"]
    text=turns[-1].split("</think>",1)[-1].strip()

    attempt=any(re.search(r"</?tool_call",s) for s in turns)

    raw=re.findall(r"<tool_call>(.*?)</tool_call>","\n".join(turns),re.S)

    malformed=not (
        len(raw)==len(trace)==sum(s.count("<tool_call") for s in turns)
        ==sum(s.count("</tool_call") for s in turns)
        and all(map(valid,raw))
    )

    fallback=any(c["fallback"] for c in trace)

    ok=bool(trace) and not malformed and not fallback and all(
        "error" not in c["result"] for c in trace
    )

    closed=bool(text) and not last and all(engine.eos) and not re.search(
        r"</?(tool_|think)|<\|im_",text
    )

    hit=bool(gt) and closed and len(A.validate_gt_in_text(text,gt))==len(gt)

    return dict(
        attempt=attempt,
        parsed=bool(trace),
        ok=ok,
        fallback=fallback,
        malformed=malformed,
        closed=closed,
        hit=hit,
        chain=hit and ok and len(trace)==len(gt),
        turns=turns,
        eos=engine.eos,lengths=engine.lengths,
        trace=trace.copy()
    )

trace=[]
base_monitor=A.execute_tool

def guard(name,a,valid_names=None):
    try:
        return base_monitor(name,a,valid_names)
    except (KeyError,TypeError,ValueError,AttributeError,OverflowError):
        r={"error":"invalid arguments"}
        trace.append(dict(name=name,args={},result=r,fallback=False))
        return r

A.execute_tool=guard


def audit(g,b):
    v=reward(g,b["turns"],b["eos"],b["trace"])
    got=set()
    for t in b["trace"]:
        a=t["args"]
        e=a.get("expression")
        if t["name"]!=M or t["fallback"] or not isinstance(e,str): continue
        if len(a)!=1 or re.search(r"\d\s+\d",e) or "error" in t["result"]: continue
        e="".join(e.split())
        try:
            if e in g and num(t["result"]["result"])==g[e]: got.add(e)
        except (KeyError,ValueError): pass
    return dict(reward=v,strict=v==3,observed=[e in got for e in g])


for j,(c,a) in enumerate(archive):
    for b in a.values():
        if j in G: assert audit(G[j],b)==b["math63"]
        if 64<=j<384: assert score(meta[j-64],b)==b["score"]
print("Step 97 inputs 584/584 and baseline math/dev scores verified")
rows=[]
start=time.monotonic()
done=0
with subprocess.Popen(cmd,env=env,stdin=subprocess.PIPE,stdout=subprocess.PIPE,text=True) as proc:
    models={H:proc}
    for j,c in enumerate(cases):
        path=run/f"{j+1:03}.json"
        if not path.exists():
            a={k:evaluate(models[k],copy.deepcopy(c[3])) for k in names}
            body=json.dumps([c,a],ensure_ascii=False,allow_nan=False)
            tmp=path.with_suffix(".tmp")
            tmp.write_text(hashlib.sha256(body.encode()).hexdigest()+"\n"+body)
            tmp.replace(path)
            done+=len(names)
        h,body=path.read_text().split("\n",1)
        assert h==hashlib.sha256(body.encode()).hexdigest(),path
        case,a=json.loads(body)
        assert case==c and set(a)==set(names)
        for b in a.values():
            assert 1<=len(b["turns"])==len(b["eos"])<=3
            if j in G: b["math63"]=audit(G[j],b)
            if 64<=j<384: b["score"]=score(meta[j-64],b)
        rows.append([c,{**archive[j][1],**a}])
        if j==0 or (j+1)%24==0 or j==583:
            print(f"Progress {j+1}/584 | generated {done} | {(time.monotonic()-start)/60:.1f} min")
    proc.stdin.close()
    assert proc.wait()==0
assert len(rows)==584
def repeated(j,b):
    seen=set()
    for t in b["trace"]:
        e=t["args"].get("expression")
        if t["name"]!=M or not isinstance(e,str) or re.search(r"\d\s+\d",e): continue
        e="".join(e.split())
        if e not in G[j]: continue
        if e in seen: return True
        seen.add(e)
    return False



print("=== Greedy counts |",*arms,"===")
def vals(ids,fn):
    return [sum(fn(j,rows[j][1][k]) for j in ids) for k in arms]
def show(label,ids,fn,paired=False):
    print(label,*vals(ids,fn),"/",len(ids))
    if paired:
        wins=[{j for j in ids if fn(j,rows[j][1][k])} for k in arms]
        for key,u in zip(arms[:1],wins[:1]):
            print("  vs",key,"gained/lost",*[f"{len(v-u)}/{len(u-v)}" for v in wins[1:]])

strict=lambda j,b:b["math63"]["strict"]
dual=[]
for cat in ("math1","mathN","multi1","multi2","multi3","dual84"):
    ids=[j for j in G if cases[j][0]==cat]
    assert len(ids)==(80 if cat=="dual84" else 8 if cat.startswith("math") else 40)
    if cat in ("multi2","dual84"): dual.extend(ids)
    show(cat+" strict",ids,strict,cat in ("multi2","dual84"))
    show("All observed",ids,lambda j,b:all(b["math63"]["observed"]))
    if cat in ("multi2","multi3","dual84"):
        show("Repeat",ids,repeated)
        show("Too few",ids,lambda j,b:len(b["trace"])<len(G[j]))
    if cat=="multi3":
        print("Distinct hits",*vals(ids,lambda j,b:sum(b["math63"]["observed"])),"/ 120")
        show("Third observed",ids,lambda j,b:b["math63"]["observed"][2])
assert len(dual)==len({tuple(G[j]) for j in dual})==120
show("Dual combined strict",dual,strict,True)
for pos in (0,1):
    sub=[j for j in dual if [t["function"]["name"] for t in cases[j][3]["tools"]].index(M)==pos]
    show(f"Dual position {pos+1}",sub,strict)
def valid_chain(j,b):
    u=b["turns"]
    return reward(G[j],u[:-1]+["\n".join(map(str,G[j].values()))],b["eos"],b["trace"])==3
show("Dual valid chain",dual,valid_chain)
show("Dual final errors",dual,lambda j,b:valid_chain(j,b) and not strict(j,b))
print("=== Regression |",*arms,"===")
passed=lambda j,b:b["score"].get("strict",b["score"].get("copy_pass"))
for name in (M,"unit_converter","copy"):
    ids=[j for j,m in enumerate(meta,64) if (m["call"] or {}).get("name","copy")==name]
    show(name,ids,passed,name=="unit_converter")
    if name=="unit_converter":
        show("Correct unit result",ids,lambda j,b:b["score"]["result"])
        show("Pass on cases 140/202/246",[139,201,245],passed)
    if name=="copy": show("Copy no call",ids,lambda j,b:not b["attempt"])
show("Old dev",range(64,384),passed,True)
show("Chat no call (2-16)",range(1,16),lambda j,b:not b["attempt"])
show("Legacy chain",range(16,64),lambda j,b:b["chain"])
def pairs(k):
    wins=Counter(m["id"] for j,m in enumerate(meta,64) if m["call"] and rows[j][1][k]["score"]["strict"])
    return sum(v==2 for v in wins.values())
print("Both tool orders",*map(pairs,arms),"/ 128")
assert all(set(a)==set(arms) for c,a in rows)
out=run/"answers.jsonl"
tmp=run/"answers.tmp"

tmp.write_text("".join(
    json.dumps(x,ensure_ascii=False,allow_nan=False)+"\n"
    for x in rows
))

tmp.replace(out)

assert list(map(json.loads,out.open()))==rows

sha=hashlib.sha256(out.read_bytes()).hexdigest()



three=[j for j in G if cases[j][0]=="multi3"]
show("Triple valid chain",three,valid_chain)
show("Triple final errors",three,lambda j,b:valid_chain(j,b) and not strict(j,b))
def metrics(k):
    def total(ids,fn):
        return sum(int(fn(j,rows[j][1][k])) for j in ids)
    return dict(single=total([j for j in G if cases[j][0]=="multi1"],strict),
        dual=total(dual,strict),triple=total(three,strict),
        covered=total(three,lambda j,b:all(b["math63"]["observed"])),
        short=total(three,lambda j,b:len(b["trace"])<3),
        old_dev=total(range(64,384),passed),both_orders=pairs(k))
stats={k:metrics(k) for k in arms}
print("=== Step 104 | single/40 dual/120 triple/40 covered/40 short/40 old_dev/320 both_orders/128 ===")
for k,v in stats.items(): print(k,*v.values())

assert stats[R]==json.loads((d/"summary.json").read_text())["results"][R]
diff=defaultdict(list)
for i,(c,a) in enumerate(rows,1):
    x,y=a[R],a[H]
    for k in ("turns","trace","eos"):
        if x[k]!=y[k]: diff[k].append(i)
    if x["turns"][-1]!=y["turns"][-1]: diff["final"].append(i)
    if i in (55,67,93,140,288,330,452,485,520,565):
        print("Case",i,"tokens",y["lengths"],"EOS",y["eos"],"calls",len(y["trace"]),"final",repr(y["turns"][-1][:72]))
changed=set().union(*(diff[k] for k in ("turns","trace","eos")))
print("Same turns + trace + EOS",584-len(changed),"/584")
for k,ix in diff.items(): print("Changed",k,len(ix),"first IDs",ix[:20])
for label,ix,fn in [("single",[j for j in G if cases[j][0]=="multi1"],strict),
                     ("dual",dual,strict),("triple",three,strict),("old",range(64,384),passed)]:
    a,b=({j+1 for j in ix if fn(j,rows[j][1][k])} for k in arms)
    print(label,"gained",sorted(b-a),"lost",sorted(a-b))
(run/"summary.json").write_text(json.dumps(dict(results=stats,changed=diff,answers_sha256=sha),indent=2)+"\n")
print("Answers SHA256",sha)
EVAL
verify97
cd "$run"
sha256sum answers.jsonl summary.json engine.py infer.freeze eval.log | tee SHA256SUMS
sha256sum --strict -c SHA256SUMS
echo "STEP 104 COMPLETE | 584 inputs | 584 vLLM + 584 archived | 0 updates" > DONE.tmp
echo 0 > exit.code
trap - EXIT
mv DONE.tmp DONE
cat DONE
echo "P16v results: $run"
