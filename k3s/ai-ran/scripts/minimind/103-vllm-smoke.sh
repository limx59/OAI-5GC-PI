#!/usr/bin/env bash
set -eu
umask 077
if tmux has-session -t '=step103' 2>/dev/null; then
  exec tmux attach-session -t '=step103'
fi
cd "$HOME/minimind-runs"
j=$(mktemp -d "$PWD/vllm103_XXXXXXXX")
cd "$j"
cat > smoke.py <<'PY'
import ast,json,operator,re,sys,time

def calc(n):
    if isinstance(n,ast.Constant) and type(n.value)==int:
        return n.value
    ops={ast.Add:operator.add,ast.Sub:operator.sub,ast.Mult:operator.mul,ast.Div:operator.truediv}
    assert isinstance(n,ast.BinOp) and type(n.op) in ops
    return ops[type(n.op)](calc(n.left),calc(n.right))

def execute(c):
    a=c["arguments"]
    if c["name"]=="unit_converter":
        assert a==dict(value=7263,from_unit="meters",to_unit="feet")
        return {"result":round(a["value"]*3.28084,4)}
    assert c["name"]=="calculate_math"
    s=a["expression"].strip()
    assert re.fullmatch(r"[0-9()+*/ .-]{1,100}",s)
    return {"result":str(calc(ast.parse(s,mode="eval").body))}

def parse(t):
    tag=r"<tool_call>(.*?)</tool_call>"
    if re.sub(tag,"",t,flags=re.S).strip(): return None
    try: return [json.loads(s) for s in re.findall(tag,t,re.S)]
    except ValueError: return None

def main():
    from transformers import AutoTokenizer
    from vllm import LLM,SamplingParams
    from vllm.platforms import current_platform
    assert current_platform.is_cuda()
    hf,a=sys.argv[1:]
    rows=list(map(json.loads,open(a)))
    assert len(rows)==584
    tok=AutoTokenizer.from_pretrained(hf,local_files_only=True,trust_remote_code=False)
    assert tok.eos_token_id==2 and len(tok)==6400
    def enc(s): return tok(s,add_special_tokens=False).input_ids
    t0=time.monotonic()
    llm=LLM(model=hf,trust_remote_code=False,dtype="bfloat16",enforce_eager=True,
        gpu_memory_utilization=0.45,max_model_len=2048,max_num_seqs=1,
        max_num_batched_tokens=2048,enable_prefix_caching=False,generation_config="vllm")
    print("Engine ready in seconds",round(time.monotonic()-t0,2))
    sp=SamplingParams(temperature=0,max_tokens=256,stop_token_ids=[2],detokenize=False)
    def gen(p):
        assert len(p)+256<=2048
        o,=llm.generate([{"prompt_token_ids":p}],sp,use_tqdm=False)
        assert list(o.prompt_token_ids)==p
        y,=o.outputs
        ids=list(y.token_ids)
        assert ids and y.finish_reason in ("stop","length")
        txt=tok.decode(ids[:-1] if ids[-1]==2 else ids,skip_special_tokens=False)
        return ids,txt
    matched=loops=0
    with open("results.jsonl","x") as log:
        for i in (67,55,140,520,452):
            c,d=rows[i-1]
            x,b=c[3],d["HF1280"]
            h=x["messages"]
            print("Prompt",i,repr(h[-1]["content"][:180]))
            def render(m):
                return tok.apply_chat_template(m,tools=x["tools"],tokenize=False,
                    add_generation_prompt=True,open_thinking=False)
            p=enc(render(h))
            ids,t=gen(p)
            tokens,turns=[ids],[t]
            want=[dict(name=z["name"],arguments=z["args"]) for z in b["trace"]]
            calls=parse(t) if want else []
            ok=calls==want if want else "<tool_call" not in t and "</tool_call" not in t
            print("Case",i,"calls match",ok,"HF calls",len(want))
            if not ok: print("First output",repr(t[:320]))
            if want and ok and ids[-1]==2:
                obs=[execute(call) for call in calls]
                assert obs==[z["result"] for z in b["trace"]],(i,obs)
                mark="<|obs_marker_103|>"
                m=h+[dict(role="assistant",content=t+mark)]
                m.extend(dict(role="tool",content=json.dumps(z,ensure_ascii=False)) for z in obs)
                s=render(m)
                assert s.count(mark)==1
                tail=enc(s.split(mark)[1])
                more,final=gen(p+ids+(tail[1:] if tail[:1]==[2] else tail))
                tokens.append(more)
                turns.append(final)
                loops+=1
            eos=[z[-1]==2 for z in tokens]
            same=ok and turns==b["turns"] and eos==b["eos"]
            matched+=int(same)
            print("Tokens",list(map(len,tokens)),"EOS",eos,"same",same,
                  "last",repr(turns[-1][:120]),"HF",repr(b["turns"][-1][:100]))
            print(json.dumps(dict(case=i,tokens=tokens,turns=turns,eos=eos,
                  calls_match=ok,same=same),ensure_ascii=False),file=log,flush=True)
    print("Local tool rounds",loops,"/4 | HF turns + EOS match",matched,"/5")

if __name__=="__main__":
    main()
PY
cat > work.sh <<'WORK'
set -euo pipefail
umask 077
echo "P16v run: $PWD"
export PATH="$HOME/.local/bin:/usr/lib/wsl/lib:$PATH" LC_ALL=C.UTF-8
export CUDA_VISIBLE_DEVICES=0 HF_HUB_OFFLINE=1 TOKENIZERS_PARALLELISM=false
export VLLM_NO_USAGE_STATS=1 DO_NOT_TRACK=1 VLLM_WORKER_MULTIPROC_METHOD=spawn
unset PYTHONPATH PYTHONHOME PYTHONOPTIMIZE RANK WORLD_SIZE LOCAL_RANK
runs="$HOME/minimind-runs"
ex="$runs/agent_export96_7IhQZwzL"
d="$runs/vllm102_ePSo8OLa"
a="$runs/agent_hf97_e6d06908bc08f458/answers.jsonl"
py="$HOME/.venv-minimind-vllm/bin/python"
exec 9<"$runs/train.lock"
flock -n 9 || { echo "GPU busy"; exit 1; }
for dir in "$d" "$ex"; do
  (cd "$dir" && test -s DONE && test "$(cat exit.code)" = 0 && sha256sum --strict --quiet -c SHA256SUMS)
done
uv pip freeze --python "$py" > infer.freeze
cmp "$d/infer.freeze" infer.freeze
sha256sum --strict -c - <<SUMS
919751082a953870732928c1614d5313dd79c26c65febe9c4b15b6f69b3c37f2  $ex/hf/model.safetensors
4da8736ef2e831d374fb24eb3e8eb01af894457a424d6abbbee29e1d7d32a33a  $a
SUMS
"$py" -IBu smoke.py "$ex/hf" "$a"
WORK
cat > start.sh <<'START'
set -o pipefail
umask 077
(
  set -e
  bash work.sh 2>&1 | tee smoke.log
  sha256sum smoke.py work.sh start.sh infer.freeze results.jsonl smoke.log > SHA256SUMS
  sha256sum --strict -c SHA256SUMS
  echo "STEP 103 INFERENCE COMPLETE | 5 cases | 0 updates" | tee DONE
)
rc=$?
echo "$rc" > exit.code
echo "Worker exit: $rc | $PWD"
read -r -p "Press Enter to close this pane. " reply
exit "$rc"
START
bash -n work.sh
bash -n start.sh
exec tmux new-session -s step103 -c "$j" 'exec bash ./start.sh'
