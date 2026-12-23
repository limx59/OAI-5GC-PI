import http.client,json,runpy,sys
from pathlib import Path
from transformers import AutoTokenizer

hf,archive,smoke,secret=map(Path,sys.argv[1:])
helpers=runpy.run_path(str(smoke))
key=secret.read_text().strip()
assert len(key)==64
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
from decimal import Decimal,InvalidOperation
M,U="calculate_math","unit_converter"
x=json.loads(archive.read_text())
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

def calc(*expr):
    return [dict(name=M,arguments=dict(expression=e)) for e in expr]
import re,io,contextlib,itertools
from collections import Counter
def code(g,t,end):
    if not end: return "!"
    if "<tool_call" not in t and "</tool_call" not in t: return "-"
    calls=helpers["parse"](t)
    if not calls: return "?"
    want=calc(*g)
    return "".join(str(want.index(c)+1) if c in want else "X" for c in calls)

def splitq(q):
    e=r"([0-9()+*-]{3,40})"
    sep=r"，(?:另外|顺便)请计算"
    m=re.fullmatch("请计算"+e+sep+e+"(?:"+sep+e+")?",q)
    if not m: raise ValueError("Unexpected prompt format")
    g=[t for t in m.groups() if t]
    assert len(set(g))==len(g)
    return g

def retry(e):
    if e not in memo:
        h=x["messages"][:-1]+[dict(role="user",content="请计算"+e)]
        p=tok.apply_chat_template(h,tools=x["tools"],tokenize=False,
            add_generation_prompt=True,open_thinking=False)
        try:
            _,t=generate(enc(p))
            memo[e]=dict(text=t,calls=helpers["parse"](t))
        except AssertionError as exc:
            memo[e]=dict(error=str(exc)[:140],calls=None)
    return memo[e]["calls"]

def repair(q,first,end):
    g=splitq(q)
    calls=(helpers["parse"](first) or []) if end else []
    kept,missing,failed=[],[],[]
    for e,want in zip(g,calc(*g),strict=True):
        if want in calls:
            kept.append(calls[calls.index(want)])
        else:
            missing.append(e)
            a=retry(e)
            if a==[want]: kept.append(a[0])
            else: failed.append(e)
    answer=None
    if not failed:
        assert kept==calc(*g)
        answer="\n".join(execute(c)["result"] for c in kept)
    return dict(missing=missing,failed=failed,accepted=kept,answer=answer)

memo={}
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
