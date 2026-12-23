import ast,hmac,http.client,json,operator,os,re,threading
from pathlib import Path
from http.server import BaseHTTPRequestHandler,ThreadingHTTPServer
if not __debug__: raise RuntimeError("Assertions required")
route="/v1/solve"
slots=threading.BoundedSemaphore(2)
def calc(n):
    if isinstance(n,ast.Constant) and type(n.value)==int:
        return n.value
    ops={ast.Add:operator.add,ast.Sub:operator.sub,ast.Mult:operator.mul}
    assert isinstance(n,ast.BinOp) and type(n.op) in ops
    return ops[type(n.op)](calc(n.left),calc(n.right))

def parse(t):
    tag=r"<tool_call>(.*?)</tool_call>"
    if re.sub(tag,"",t,flags=re.S).strip(): return None
    try: return [json.loads(s) for s in re.findall(tag,t,re.S)]
    except ValueError: return None

def api(path,body=None):
    c=http.client.HTTPConnection(host,port,timeout=90 if body else 3)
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

def splitq(q):
    e=r"([0-9()+*-]{3,40})"
    sep=r"，(?:另外|顺便)请计算"
    m=re.fullmatch("请计算"+e+sep+e+"(?:"+sep+e+")?",q)
    if not m: raise ValueError("Unexpected prompt format")
    g=[t for t in m.groups() if t]
    assert len(set(g))==len(g)
    return g

multi=splitq
def splitq(q):
    if re.fullmatch(r"请计算[0-9()+*-]{3,40}",q): return [q[3:]]
    return multi(q)


def calls(q):
    p=template["prefix"]+q+template["suffix"]
    y,=api("completions",dict(model="minimind",prompt=p,temperature=0,max_tokens=256,
        return_token_ids=True,skip_special_tokens=False,add_special_tokens=False))["choices"]
    ids=y["token_ids"]
    if not ids or ids[-1]!=2 or 2 in ids[:-1] or y["finish_reason"]!="stop":
        raise ValueError("Incomplete generation")
    return parse(y["text"].rstrip().removesuffix("<|im_end|>")) or []

def solve(q,g):
    if not slots.acquire(False):
        return 503,dict(verified=False,error="busy")
    try:
        first=calls(q)
        want=[dict(name="calculate_math",arguments=dict(expression=e)) for e in g]
        plan="".join(str(want.index(c)+1) if c in want else "X" for c in first) or "-"
        missing=[(e,c) for e,c in zip(g,want) if c not in first]
        for attempt,(e,c) in enumerate(missing,1):
            if calls("请计算"+e)!=[c]:
                return 502,dict(verified=False,error="incomplete",plan=plan,retries=attempt)
        answer="\n".join(str(calc(ast.parse(e,mode="eval").body)) for e in g)
        return 200,dict(verified=True,plan=plan,retries=len(missing),answer=answer)
    finally:
        slots.release()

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
        if self.path=="/live": return self.reply(200,dict(live=True))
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
        print("Solve",status,"plan",result.get("plan","-"),"retries",result.get("retries",0))
        self.reply(status,result)


if __name__=="__main__":
    host=os.getenv("VLLM_HOST","minimind-vllm")
    port=int(os.getenv("VLLM_PORT","8000"))
    key=os.environ["VLLM_API_KEY"]
    token=os.environ["AGENT_API_KEY"]
    assert token!=key and min(len(token),len(key))>=32
    auth="Bearer "+token
    template=json.loads(Path("/etc/minimind/prompt.json").read_text())
    with ThreadingHTTPServer(("0.0.0.0",8001),Handler) as server:
        server.serve_forever()
