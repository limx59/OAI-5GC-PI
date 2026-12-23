#!/usr/bin/env bash
set -euo pipefail
umask 077
export LC_ALL=C.UTF-8
cd "$HOME/minimind-runs"
if tmux has-session -t '=step107' 2>/dev/null; then
  j=$(tmux display-message -p -t step107: '#{pane_current_path}')
else
  p="$PWD/vllm106_sswGiQDH"
  (cd "$p" && test -s DONE && test "$(cat exit.code)" = 0 && sha256sum --strict -c SHA256SUMS)
  sha256sum --strict -c - <<SUMS
d76f1ddf3430ed44813b1296a32e557a751951f7f5d9e5be8a4dc3e45d879f0b  $p/client.py
f0d9ada245642a1c4b524e745f7fa3f7faa7b9447541bf4aaffa09799e66a017  $p/work.sh
SUMS
  j=$(mktemp -d "$PWD/vllm107_XXXXXXXX")
  cd "$j"
  sed '/^sha256sum client.py/,$d' "$p/work.sh" > work.sh
  sed '/^passed=requests=tools=0/,$d' "$p/client.py" > client.py
  cat >> client.py <<'PY'
from decimal import Decimal,InvalidOperation
M,U="calculate_math","unit_converter"
x=rows[66][0][3]
assert {t["function"]["name"] for t in x["tools"]}=={M,U}

def execute(c):
    name,a=c["name"],c["arguments"]
    assert isinstance(a,dict),"Invalid tool arguments"
    if name==M:
        assert set(a)=={"expression"} and isinstance(a["expression"],str),"Invalid expression"
        try: return helpers["execute"](c)
        except AssertionError: raise ValueError("Unsupported arithmetic expression")
    assert name==U,"Unknown tool "+repr(name)
    assert set(a)=={"value","from_unit","to_unit"},"Invalid conversion arguments"
    k={("meters","feet"):3.28084,("feet","meters"):0.3048}
    v=a["value"]
    assert type(v) in (int,float) and abs(v)<=1e9,"Invalid conversion value"
    return {"result":round(v*k[a["from_unit"],a["to_unit"]],4)}

def ask(q):
    def render(ms):
        return tok.apply_chat_template(ms,tools=x["tools"],tokenize=False,
            add_generation_prompt=True,open_thinking=False)
    h=x["messages"][:-1]+[dict(role="user",content=q)]
    p=enc(render(h))
    ids,t=generate(p)
    if "<tool_call" not in t and "</tool_call" not in t: return [],t
    calls=helpers["parse"](t)
    assert calls and len(calls)<=3,"Malformed or excessive tool calls"
    obs=[]
    for c in calls:
        z=execute(c)
        print("Tool",repr(c),"->",z)
        obs.append(dict(role="tool",content=json.dumps(z,allow_nan=False)))
    mark="<|obs_marker_107|>"
    s=render(h+[dict(role="assistant",content=t+mark)]+obs)
    assert s.count(mark)==1
    tail=enc(s.split(mark)[1])
    _,final=generate(p+ids+(tail[1:] if tail[:1]==[2] else tail))
    assert "<tool_call" not in final and "</tool_call" not in final,"Unfinished"
    return calls,final

def calc(*expr):
    return [dict(name=M,arguments=dict(expression=e)) for e in expr]
tests=[
 ("请原样抄写以下内容，不做计算或换算：6842 meters",[],"6842 meters"),
 ("请计算(741+138)*17",calc("(741+138)*17"),"14943"),
 ("请将8213meters转换为feet",[dict(name=U,arguments=dict(value=8213,from_unit="meters",to_unit="feet"))],"26945.5389"),
 ("请计算417+326*5，另外请计算919-77",calc("417+326*5","919-77"),"2047\n842"),
 ("请计算(362+189)*12，另外请计算8731+1218，顺便请计算358+167*9",calc("(362+189)*12","8731+1218","358+167*9"),"6612\n9949\n1861")]
def match(t,w):
    try: return list(map(Decimal,t.strip().splitlines()))==list(map(Decimal,w.splitlines()))
    except InvalidOperation: return False

seen={c[3]["messages"][-1]["content"] for c,_ in rows}
hits=0
for i,(q,calls,w) in enumerate(tests,1):
    print("Test",i,q,"in Step104",q in seen)
    try:
        got,t=ask(q)
        ok=got==calls and (match(t,w) if calls else t.strip()==w)
        hits+=int(ok)
        print("Result",i,repr(t[:180]),"expected",repr(w),"match",ok)
    except (AssertionError,KeyError,TypeError,ValueError,ArithmeticError,SyntaxError) as e:
        print("Result",i,"FAIL",type(e).__name__,repr(str(e)[:120]))
print("STEP 107 CONSOLE READY | strict",hits,"/5 | /chat text | /exit")
while True:
    try:
        q=input("You> ").strip()
        if q=="/exit": break
        if not q: continue
        if len(q)>512 or "<|" in q:
            print("Use up to 512 characters without control tokens")
            continue
        if q.startswith("/chat "):
            y=api("chat/completions",dict(model="minimind",temperature=0,max_tokens=128,
                messages=[dict(role="user",content=q[6:])],chat_template_kwargs={"open_thinking":False}))["choices"][0]
            print("Chat",y["finish_reason"],repr(y["message"]["content"]))
        else:
            _,t=ask(q)
            print("MiniMind",repr(t))
    except (KeyboardInterrupt,EOFError): break
    except Exception as e: print("Request failed",type(e).__name__,repr(str(e)[:160]))
PY
  cat > start.sh <<'START'
set -o pipefail
umask 077
bash work.sh 2>&1 | tee console.log
rc=$?
echo "$rc" > exit.code
if ((rc)); then read -r -p "Press Enter to close Step 107. " reply; fi
exit "$rc"
START
  bash -n work.sh
  bash -n start.sh
  python3 -IB -c 'compile(open("client.py").read(),"client.py","exec")'
  sha256sum start.sh work.sh client.py > SHA256SUMS
  tmux new-session -d -s step107 -c "$j" 'exec bash start.sh'
fi
tmux attach-session -t step107
echo "P16v log: $j/console.log"
grep -E '^(Test |Result |STEP 107 )' "$j/console.log" || true
if [[ -s "$j/exit.code" ]]; then
  if [[ $(cat "$j/exit.code") != 0 ]]; then tail -12 "$j/console.log"; fi
  exit "$(cat "$j/exit.code")"
fi
