#!/usr/bin/env bash
set -euo pipefail
umask 077
cd "$HOME/minimind-runs"
if tmux has-session -t '=step106' 2>/dev/null; then
  j=$(tmux display-message -p -t step106: '#{pane_current_path}')
else
  j=$(mktemp -d "$PWD/vllm106_XXXXXXXX")
  cd "$j"
  cat > client.py <<'PY'
import http.client,json,runpy,sys
from pathlib import Path
from transformers import AutoTokenizer

hf,archive,smoke,secret=map(Path,sys.argv[1:])
helpers=runpy.run_path(str(smoke))
key=secret.read_text().strip()
assert len(key)==64
rows=list(map(json.loads,archive.open()))
assert len(rows)==584
tok=AutoTokenizer.from_pretrained(hf,local_files_only=True,trust_remote_code=False)
assert tok.eos_token_id==2 and len(tok)==6400

def api(path,body=None):
    c=http.client.HTTPConnection("127.0.0.1",8000,timeout=90)
    try:
        c.request("GET" if body is None else "POST","/v1/"+path,
                  None if body is None else json.dumps(body),
                  {"Authorization":"Bearer "+key,"Content-Type":"application/json"})
        r=c.getresponse()
        data=r.read()
        if r.status!=200: raise RuntimeError((path,r.status,data[:300]))
        return json.loads(data)
    finally:
        c.close()

def enc(t): return tok(t,add_special_tokens=False).input_ids
def generate(p):
    assert len(p)+256<=2048
    res=api("completions",dict(model="minimind",prompt=p,temperature=0,
        max_tokens=256,return_token_ids=True,skip_special_tokens=False))
    y=res["choices"][0]
    ids=y.get("token_ids")
    assert ids and ids[-1]==2 and y["finish_reason"]=="stop",("Check EOS",y["finish_reason"],str(ids)[-50:])
    return ids,tok.decode(ids[:-1],skip_special_tokens=False)

assert "minimind" in [v["id"] for v in api("models")["data"]]
print("Step 105 API connected | minimind")
passed=requests=tools=0
with open("results.jsonl","x") as log:
    for i,n in [(67,0),(55,1),(140,1),(520,2),(452,3)]:
        case,ref=rows[i-1]
        x,b=case[3],ref["vLLM1280"]
        def render(m):
            return tok.apply_chat_template(m,tools=x["tools"],tokenize=False,
                add_generation_prompt=True,open_thinking=False)
        h=x["messages"]
        p=enc(render(h))
        ids,t=generate(p)
        turns=[t]
        calls=helpers["parse"](t) if "<tool_call" in t else []
        assert isinstance(calls,list) and len(calls)<=3,(i,t[:240])
        trace=[]
        for call in calls:
            name=call["name"]
            assert name in ("calculate_math","unit_converter")
            result=helpers["execute"](call)
            trace.append(dict(name=name,args=call["arguments"],result=result,fallback=False))
        if trace:
            mark="<|obs_marker_106|>"
            m=h+[dict(role="assistant",content=t+mark)]
            m.extend(dict(role="tool",content=json.dumps(z["result"],ensure_ascii=False)) for z in trace)
            s=render(m)
            assert s.count(mark)==1
            tail=enc(s.split(mark)[1])
            _,final=generate(p+ids+(tail[1:] if tail[:1]==[2] else tail))
            turns.append(final)
        ok=(len(trace)==n and trace==b["trace"] and turns==b["turns"]
            and b["eos"]==[True]*len(turns) and len(turns)==1+bool(n))
        requests+=len(turns)
        tools+=len(trace)
        passed+=int(ok)
        print("Case",i,"calls",len(trace),"final",repr(turns[-1][:100]),"match",ok)
        print(json.dumps(dict(case=i,trace=trace,turns=turns,match=ok),ensure_ascii=False),file=log,flush=True)
print("Matched",passed,"/5 | generations",requests,"| tool calls",tools)
assert (passed,requests,tools)==(5,9,7)
PY
  cat > work.sh <<'WORK'
set -euo pipefail
umask 077
echo "P16v run: $PWD"
export CUDA_VISIBLE_DEVICES="" HF_HUB_OFFLINE=1 TOKENIZERS_PARALLELISM=false LC_ALL=C.UTF-8
runs="$HOME/minimind-runs"
ex="$runs/agent_export96_7IhQZwzL"
a="$runs/vllm104_dadf9744cf483ba6/answers.jsonl"
s="$runs/vllm103c_KGTaXD3I/smoke.py"
k="$runs/vllm105_cYTyFmj5/api.key"
[[ -s "$k" && ! -L "$k" ]]
(cd "$ex" && sha256sum --strict --quiet -c SHA256SUMS)
sha256sum --strict -c - <<SUMS
9f605037d7b420585d3c7450f5bc5a91374f3d8d95621e7c07940b8541ad7242  $s
b99fd6fe41b22fa9a68975fd897ce961cbfb027f63e045254d658990eec80963  $a
SUMS
"$HOME/.venv-minimind-vllm/bin/python" -IBu client.py "$ex/hf" "$a" "$s" "$k"
sha256sum client.py work.sh start.sh results.jsonl > SHA256SUMS
sha256sum --strict -c SHA256SUMS
echo "STEP 106 API TOOLS PASS | 5 cases | 0 updates" | tee DONE
WORK
  cat > start.sh <<'START'
set -o pipefail
umask 077
bash work.sh 2>&1 | tee console.log
rc=$?
echo "$rc" > exit.code
echo "Worker exit: $rc | $PWD"
read -r -p "Press Enter to close Step 106. " reply
exit "$rc"
START
  bash -n work.sh
  bash -n start.sh
  tmux new-session -d -s step106 -c "$j" 'exec bash start.sh'
fi
tmux attach-session -t step106
echo "P16v run: $j"
if [[ -s "$j/exit.code" ]]; then
  tail -20 "$j/console.log"
  exit "$(cat "$j/exit.code")"
fi
echo "Detached | reattach to step106"
