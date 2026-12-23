#!/usr/bin/env bash
set -euo pipefail
umask 077
export LC_ALL=C.UTF-8
attach105() {
  tmux attach-session -t step105
  echo "P16v log: $j/console.log"
  if [[ -s "$j/exit.code" ]] || ! tmux has-session -t '=step105' 2>/dev/null; then
    echo "Session ended | exit $(cat "$j/exit.code" 2>/dev/null || echo unknown)"
    tail -15 "$j/console.log" | grep -v 'API READY' || true
    return 1
  fi
  grep -E '^(P16v run:|Health, API|Case 67 PASS|Chat HTTP PASS|STEP 105 API READY)' "$j/console.log" || true
}
if tmux has-session -t '=step105' 2>/dev/null; then
  j=$(tmux display-message -p -t step105: '#{pane_start_path}')
  attach105
  exit 0
fi
cd "$HOME/minimind-runs"
j=$(mktemp -d "$PWD/vllm105_XXXXXXXX")
echo "P16v run: $j"
cd "$j"
cat > serve.py <<'PY'
import http.client,json,os,secrets,select,signal,socket,subprocess,sys,time
from pathlib import Path
from transformers import AutoTokenizer

hf,archive,cli=sys.argv[1:]
with socket.socket() as s:
    s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
    s.bind(("127.0.0.1",8000))
c,a=json.loads(Path(archive).read_bytes().splitlines()[66])
x,b=c[3],a["vLLM1280"]
assert b["turns"]==["9567 meters"] and not b["trace"] and b["eos"]==[True]
tok=AutoTokenizer.from_pretrained(hf,local_files_only=True,trust_remote_code=False)
text=tok.apply_chat_template(x["messages"],tools=x["tools"],tokenize=False,
    add_generation_prompt=True,open_thinking=False)
ids=tok(text,add_special_tokens=False).input_ids
flags=subprocess.check_output([cli,"serve","--help=all"],text=True)
cmd=[cli,"serve",hf,"--served-model-name","minimind","--host","127.0.0.1",
     "--port","8000","--dtype","bfloat16","--enforce-eager",
     "--max-model-len","2048","--max-num-seqs","1","--max-num-batched-tokens","2048",
     "--gpu-memory-utilization","0.45","--generation-config","vllm"]
for flag in ("--disable-prefix-caching","--no-enable-prefix-caching"):
    if flag in flags:
        cmd.append(flag)
        break
if "--default-chat-template-kwargs" in flags:
    cmd.extend(["--default-chat-template-kwargs",'{"open_thinking":false}'])
key=secrets.token_hex(32)
with open("api.key","x") as f: print(key,file=f)

def call(path,body=None,auth=True):
    conn=http.client.HTTPConnection("127.0.0.1",8000,timeout=60 if body else 3)
    headers={"Content-Type":"application/json"}
    if auth: headers["Authorization"]="Bearer "+key
    try:
        conn.request("GET" if body is None else "POST",path,
                     None if body is None else json.dumps(body),headers)
        r=conn.getresponse()
        return r.status,r.read()
    finally:
        conn.close()

def api(path,body=None):
    status,data=call("/v1/"+path,body)
    if status!=200: raise RuntimeError((path,status,data[:360]))
    return json.loads(data)

def stop(*args): raise SystemExit(128+args[0])
signal.signal(signal.SIGINT,stop)
signal.signal(signal.SIGHUP,stop)
signal.signal(signal.SIGTERM,stop)
p=subprocess.Popen(cmd,env=dict(os.environ,VLLM_API_KEY=key),stdin=subprocess.DEVNULL)
try:
    for i in range(150):
        if p.poll() is not None: raise RuntimeError(("vLLM exited",p.returncode))
        try:
            if call("/health",auth=False)[0]==200: break
        except OSError: pass
        time.sleep(2)
    else: raise TimeoutError("vLLM startup")
    assert call("/v1/models",auth=False)[0] in (401,403),"Missing API authentication"
    assert "minimind" in [z["id"] for z in api("models")["data"]]
    print("Health, API auth and model PASS")
    common=dict(model="minimind",temperature=0,max_tokens=32)
    y=api("completions",dict(common,prompt=ids))["choices"][0]
    assert y["finish_reason"]=="stop" and y["text"]==b["turns"][0],y
    print("Case 67 PASS",repr(y["text"]))
    msgs=[dict(role=t["role"],content=t["content"]) for t in x["messages"]]
    z=api("chat/completions",dict(common,messages=msgs,
          chat_template_kwargs={"open_thinking":False}))["choices"][0]
    msg=z["message"]
    assert msg["role"]=="assistant" and (msg["content"] or "").strip(),z
    print("Chat HTTP PASS",z["finish_reason"],repr(msg["content"][:100]))
    assert p.poll() is None
    print("STEP 105 API READY | http://127.0.0.1:8000/v1 | minimind")
    print("P16v run:",Path.cwd())
    print("Enter = detach and keep serving | Ctrl+C = stop server")
    while p.poll() is None:
        if select.select([sys.stdin],[],[],2)[0] and sys.stdin.readline():
            subprocess.run(["tmux","detach-client","-s","step105"])
    raise SystemExit(p.returncode)
finally:
    if p.poll() is None:
        p.terminate()
        try: p.wait(timeout=30)
        except subprocess.TimeoutExpired:
            p.kill()
            p.wait()
PY
cat > work.sh <<'WORK'
set -euo pipefail
umask 077
echo "P16v run: $PWD"
export PATH="$HOME/.local/bin:/usr/lib/wsl/lib:$PATH" LC_ALL=C.UTF-8 CC=/usr/bin/gcc
export HF_HUB_OFFLINE=1 HF_DATASETS_OFFLINE=1 TOKENIZERS_PARALLELISM=false CUDA_VISIBLE_DEVICES=0
export VLLM_NO_USAGE_STATS=1 DO_NOT_TRACK=1 VLLM_WORKER_MULTIPROC_METHOD=spawn PYTHONUNBUFFERED=1
unset PYTHONPATH PYTHONHOME PYTHONOPTIMIZE RANK WORLD_SIZE LOCAL_RANK VLLM_API_KEY
runs="$HOME/minimind-runs"
ex="$runs/agent_export96_7IhQZwzL"
prev="$runs/vllm104_dadf9744cf483ba6"
v="$HOME/.venv-minimind-vllm/bin"
exec 9<"$runs/train.lock"
flock -n 9 || { echo "GPU lock busy"; exit 1; }
for d in "$ex" "$prev"; do
  (cd "$d" && test -s DONE && test "$(cat exit.code)" = 0 && sha256sum --strict --quiet -c SHA256SUMS)
done
sha256sum --strict -c - <<SUMS
919751082a953870732928c1614d5313dd79c26c65febe9c4b15b6f69b3c37f2  $ex/hf/model.safetensors
b99fd6fe41b22fa9a68975fd897ce961cbfb027f63e045254d658990eec80963  $prev/answers.jsonl
SUMS
uv pip freeze --python "$v/python" > infer.freeze
cmp "$prev/infer.freeze" infer.freeze
sha256sum serve.py work.sh start.sh infer.freeze > SHA256SUMS
echo "Step 96 + 104 verified | starting vLLM"
exec "$v/python" -IBu serve.py "$ex/hf" "$prev/answers.jsonl" "$v/vllm"
WORK
cat > start.sh <<'START'
set -o pipefail
umask 077
trap ':' INT
bash work.sh 2>&1 | tee -i console.log
rc=$?
echo "$rc" > exit.code
echo "Worker exit: $rc | $PWD"
read -r -p "Press Enter to close this pane. " reply
exit "$rc"
START
bash -n work.sh
bash -n start.sh
tmux new-session -d -s step105 -c "$j" 'exec bash start.sh'
attach105
