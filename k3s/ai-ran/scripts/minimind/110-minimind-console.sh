#!/usr/bin/env bash
set -euo pipefail
umask 077
export LC_ALL=C.UTF-8
cd "$HOME/minimind-runs"
if tmux has-session -t '=step110' 2>/dev/null; then
  j=$(tmux display-message -p -t step110: '#{pane_current_path}')
else
  p="$PWD/vllm109_ICAWOLKc"
  a="$PWD/vllm104_dadf9744cf483ba6/answers.jsonl"
  (cd "$p" && test -s DONE && test "$(cat exit.code)" = 0 && sha256sum --strict --quiet -c SHA256SUMS)
  sha256sum --strict -c - <<SUMS
562231cd69ad4b90b6d598dbb70d15aa535b3d1e45e740866d8002a9a083d701  $p/client.py
695ebee04ef0203b5c362ab241a5fa270adc4f881314f77caf68f10d68551fdf  $p/work.sh
b99fd6fe41b22fa9a68975fd897ce961cbfb027f63e045254d658990eec80963  $a
SUMS
  j=$(mktemp -d "$PWD/vllm110_XXXXXXXX")
  cd "$j"
  python3 -IB - "$p" "$a" <<'BUILD'
import sys,json
from pathlib import Path
p,a=map(Path,sys.argv[1:])
x=json.loads(a.read_bytes().splitlines()[66])[0][3]
ms=x["messages"]
assert ms[-1]["role"]=="user" and all(m["role"]=="system" for m in ms[:-1])
profile=dict(tools=x["tools"],messages=ms[:-1]+[dict(role="user",content="")])
Path("profile.json").write_text(json.dumps(profile,ensure_ascii=False))
s=(p/"client.py").read_text()
t=s[:s.index("rows=list(")]+s[s.index("tok=AutoTokenizer"):s.index("sets=[")]
t=t.replace("x=rows[66][0][3]","x=json.loads(archive.read_text())")
t+=s[s.index("def code("):s.index("old=[]")]
t+=s[s.index("def splitq("):s.index("def score(")]
assert "rows[" not in t and "results.jsonl" not in t and t.count("[0-9()+*]")==1
t=t.replace("[0-9()+*]","[0-9()+*-]")
Path("client.py").write_text(t)
w=(p/"work.sh").read_text().splitlines()
w=[line for line in w if not line.startswith(("a=","b99fd6fe"))]
Path("work.sh").write_text("\n".join(w).replace('"$a"','profile.json')+"\n")
BUILD
  cat >> client.py <<'PY'
memo={}
def answer(q):
    memo.clear()
    if q.startswith("/chat "):
        y=api("chat/completions",dict(model="minimind",temperature=0,max_tokens=128,
            messages=[dict(role="user",content=q[6:])],chat_template_kwargs={"open_thinking":False}))["choices"][0]
        return dict(mode="chat",stop=y["finish_reason"],answer=y["message"]["content"])
    raw=q.startswith("/raw ")
    q=q.removeprefix("/raw ").strip()
    if not q: raise ValueError("Empty question")
    if raw or not (q.startswith("请计算") and q.count("请计算")>=2):
        calls,t=ask(q)
        return dict(mode="raw",calls=calls,answer=t)
    try: g=splitq(q)
    except (ValueError,AssertionError):
        raise ValueError("Use 2 or 3 distinct expressions with + - * ( ) and ，另外请计算 or ，顺便请计算, or /raw")
    h=x["messages"][:-1]+[dict(role="user",content=q)]
    p=tok.apply_chat_template(h,tools=x["tools"],tokenize=False,
        add_generation_prompt=True,open_thinking=False)
    _,first=generate(enc(p))
    seq=code(g,first,True)
    y=repair(q,first,True)
    print("Plan",seq,"| retry",y["missing"],"| failed",y["failed"])
    return dict(mode="assisted",plan=seq,first=first,retries=memo.copy(),**y)

def run(q,stage):
    try: z=answer(q)
    except Exception as e:
        z=dict(mode="error",answer=None,error=type(e).__name__+" "+str(e)[:160])
    print(json.dumps(dict(stage=stage,q=q,result=z),ensure_ascii=False),file=log,flush=True)
    if z["answer"] is None: print("WITHHELD",repr(z.get("error",z.get("failed"))))
    elif z["mode"]=="assisted": print("Verified tool results\n"+z["answer"])
    else: print(z["mode"],repr(z["answer"]))
    return z

tests=[
 ("请原样抄写以下内容，不做计算或换算：6842 meters",[],"6842 meters"),
 ("请将8213meters转换为feet",[dict(name=U,arguments=dict(value=8213,from_unit="meters",to_unit="feet"))],"26945.5389"),
 ("请计算(741+138)*17",calc("(741+138)*17"),"14943"),
 ("请计算417+326*5，另外请计算919-77",calc("417+326*5","919-77"),"2047\n842"),
 ("请计算(362+189)*12，另外请计算8731+1218，顺便请计算358+167*9",calc("(362+189)*12","8731+1218","358+167*9"),"6612\n9949\n1861")]
with open("events.jsonl","x") as log:
    hits=0
    for i,(q,calls,w) in enumerate(tests,1):
        z=run(q,"test")
        ok=(z.get("accepted",z.get("calls"))==calls and (z["answer"] or "").strip()==w)
        hits+=int(ok)
        print("Test",i,z["mode"],"match",ok)
    print("STEP 110 CONSOLE READY | checks",hits,"/5 | /raw text | /chat text | /exit")
    while True:
        try:
            q=input("You> ").strip()
            if q=="/exit": break
            if not q: continue
            if len(q)>512 or "<|" in q:
                print("Use up to 512 characters without control tokens")
                continue
            run(q,"interactive")
        except (EOFError,KeyboardInterrupt): break
PY
  cat > start.sh <<'START'
set -o pipefail
umask 077
bash work.sh 2>&1 | tee console.log
rc=$?
if ((rc==0)); then
  sha256sum profile.json client.py start.sh work.sh console.log events.jsonl > SHA256SUMS &&
  sha256sum --strict --quiet -c SHA256SUMS && echo "STEP 110 CLOSED | 0 updates" > DONE
  rc=$?
fi
echo "$rc" > exit.code
if ((rc)); then read -r -p "Press Enter to close Step 110. " reply; fi
exit "$rc"
START
  bash -n work.sh
  bash -n start.sh
  python3 -IB -c 'compile(open("client.py").read(),"client.py","exec")'
  tmux new-session -d -s step110 -c "$j" 'exec bash start.sh'
fi
tmux attach-session -t step110
echo "P16v run: $j"
grep -E '^(Test |Plan |STEP 110 |WITHHELD)' "$j/console.log" | tail -16 || true
if [[ -s "$j/exit.code" ]]; then
  if [[ $(cat "$j/exit.code") != 0 ]]; then tail -12 "$j/console.log"; fi
  exit "$(cat "$j/exit.code")"
fi
echo "Detached | run the same script to attach"
