#!/usr/bin/env bash
set -euo pipefail
umask 077
export LC_ALL=C.UTF-8
cd "$HOME/minimind-runs"
if tmux has-session -t '=step113' 2>/dev/null; then
  j=$(tmux display-message -p -t step113: '#{pane_current_path}')
else
  p="$PWD/vllm110_nxz85349"
  (
    cd "$p"
    test -s DONE
    test "$(cat exit.code)" = 0
    sha256sum --strict --quiet -c SHA256SUMS
    grep -Fx "$(sha256sum profile.json)" SHA256SUMS
    sha256sum --strict -c - <<'SUMS'
698854a15a01ca0bcb60f1650ded72717f58f8439fe4a32826567c7de3deec48  client.py
5cc12b19d80968ec281bfceee042703241069513211a13994da8dc06970df0ab  work.sh
SUMS
  )
  j=$(mktemp -d "$PWD/vllm113_XXXXXXXX")
  cd "$j"
  cp "$p"/{profile.json,work.sh} .
  sed '/^def ask(q):/,/^def calc(/{ /^def calc(/!d; }; /^def answer(q):/,$d' "$p/client.py" > client.py
  cat >> client.py <<'PY'
import ast,hmac,secrets,subprocess,threading
from http.server import HTTPServer,BaseHTTPRequestHandler
if not __debug__: raise RuntimeError("Python assertions required")
addr=("127.0.0.1",8001)
route="/v1/solve"
auth="Bearer "+secrets.token_hex(32)
multi=splitq
def splitq(q):
    if re.fullmatch(r"请计算[0-9()+*-]{3,40}",q): return [q[3:]]
    return multi(q)

def solve(q,g):
    memo.clear()
    h=x["messages"][:-1]+[dict(role="user",content=q)]
    p=tok.apply_chat_template(h,tools=x["tools"],tokenize=False,
        add_generation_prompt=True,open_thinking=False)
    _,first=generate(enc(p))
    plan=code(g,first,True)
    y=repair(q,first,True)
    if y["failed"] or y["accepted"]!=calc(*g) or y["answer"] is None:
        return 502,dict(verified=False,error="incomplete",plan=plan)
    return 200,dict(verified=True,plan=plan,retries=len(memo),answer=y["answer"])

class Handler(BaseHTTPRequestHandler):
    timeout=8
    def log_message(self,*args): pass
    def reply(self,status,obj):
        data=json.dumps(obj,ensure_ascii=False).encode()
        self.send_response(status)
        self.send_header("Content-Type","application/json; charset=utf-8")
        self.send_header("Content-Length",str(len(data)))
        self.send_header("Cache-Control","no-store")
        self.end_headers()
        self.wfile.write(data)
    def do_GET(self):
        if self.path!="/health": return self.reply(404,{})
        try: ok=any(m["id"]=="minimind" for m in api("models")["data"])
        except Exception: ok=False
        self.reply(200 if ok else 503,dict(ready=ok))
    def do_POST(self):
        if self.path!=route: return self.reply(404,{})
        if not hmac.compare_digest(self.headers.get("Authorization","").encode(),auth.encode()):
            return self.reply(401,dict(error="unauthorized"))
        try:
            assert self.headers.get_content_type()=="application/json"
            assert "Transfer-Encoding" not in self.headers
            n,=self.headers.get_all("Content-Length",[])
            assert n.isdigit() and 0<int(n)<=2048
            body=json.loads(self.rfile.read(int(n)).decode())
            assert isinstance(body,dict) and set(body)=={"question"}
            q=body["question"]
            assert isinstance(q,str) and len(q)<=160
            g=splitq(q)
            for e in g:
                for node in ast.walk(ast.parse(e,mode="eval")):
                    assert type(node) in (ast.Expression,ast.BinOp,ast.Add,ast.Sub,ast.Mult,ast.Constant)
                    if isinstance(node,ast.Constant): assert type(node.value)==int
        except (ValueError,AssertionError,SyntaxError,TypeError,RecursionError):
            return self.reply(400,dict(verified=False,error="invalid_input"))
        try: status,result=solve(q,g)
        except Exception as exc:
            print("Agent error",type(exc).__name__)
            return self.reply(502,dict(verified=False,error="upstream_or_tool"))
        print("Solve",status,"plan",result["plan"],"retries",len(memo))
        self.reply(status,result)

def test(q=None,authenticated=True):
    c=http.client.HTTPConnection(*addr,timeout=390)
    headers={"Content-Type":"application/json"}
    if authenticated: headers["Authorization"]=auth
    try:
        if q is None: c.request("GET","/health")
        else: c.request("POST",route,json.dumps(dict(question=q)),headers)
        r=c.getresponse()
        return r.status,json.loads(r.read())
    finally: c.close()

with HTTPServer(addr,Handler) as server:
    with open("agent.key","x") as f: print(auth[7:],file=f)
    threading.Thread(target=server.serve_forever,daemon=True).start()
    assert test()==(200,{"ready":True})
    assert test("请计算12+34",False)[0]==401
    assert test("请计算(552+399*6")[0]==400
    print("Health, auth and invalid expression PASS")
    for i,(q,w) in enumerate([
        ("请计算(741+138)*17","14943"),
        ("请计算417+326*5，另外请计算919-77","2047\n842"),
        ("请计算(408+461)*15，另外请计算303-913，另外请计算552+399*6","13035\n-610\n2946")],1):
        status,z=test(q)
        assert status==200 and z["verified"] and z["answer"]==w,(i,status,z)
        print("Test",i,"PASS",repr(w))
    print("STEP 113 API READY | http://127.0.0.1:8001/v1/solve")
    print("P16v run:",Path.cwd())
    print("Enter = detach and keep serving | Ctrl+C = stop Step 113")
    try:
        while True:
            input()
            subprocess.run(["tmux","detach-client","-s","step113"])
    except (EOFError,KeyboardInterrupt): pass
PY
  cat > start.sh <<'START'
set -o pipefail
umask 077
trap ':' INT
sha256sum --strict -c SHA256SUMS && bash work.sh 2>&1 | tee -i console.log
rc=$?
echo "$rc" > exit.code
echo "Worker exit: $rc | $PWD"
read -r -p "Press Enter to close Step 113. " reply
exit "$rc"
START
  bash -n start.sh
  python3 -IB -c 'compile(open("client.py").read(),"client.py","exec")'
  sha256sum client.py work.sh start.sh profile.json > SHA256SUMS
  tmux new-session -d -s step113 -c "$j" 'exec bash start.sh'
fi
tmux attach-session -t step113
echo "P16v run: $j"
if [[ -s "$j/exit.code" ]]; then
  tail -12 "$j/console.log" || true
  exit "$(cat "$j/exit.code")"
fi
grep -E '^(Health,|Test |STEP 113 API READY)' "$j/console.log" || true
echo "Detached | run the same script to attach"
