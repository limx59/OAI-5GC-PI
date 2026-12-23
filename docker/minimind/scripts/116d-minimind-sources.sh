python3 -IBu - <<'PY'
from pathlib import Path
import hashlib,json,os,tempfile,textwrap
os.umask(0o077)
base=Path.home()/"docker/minimind"
runs=Path.home()/"minimind-runs"
os.chdir(base)
def read(name):
    p=runs/name
    assert p.is_file() and not p.is_symlink()
    b=p.read_bytes()
    assert hashlib.sha256(b).hexdigest()+"  "+p.name in (p.parent/"SHA256SUMS").read_text().splitlines()
    print("Verified",name)
    return b.decode()
def part(s,a,b):
    i=s.index(a)
    return s[i:s.index(b,i)]
s=read("vllm113_nvrx3did/client.py")
m=read("vllm103c_KGTaXD3I/smoke.py")
v=read("vllm105_cYTyFmj5/serve.py")

a='''import ast,hmac,http.client,json,operator,os,re,threading
from pathlib import Path
from http.server import BaseHTTPRequestHandler,ThreadingHTTPServer
if not __debug__: raise RuntimeError("Assertions required")
route="/v1/solve"
slots=threading.BoundedSemaphore(2)
'''
a+=part(m,"def calc(n):","def execute(").replace(",ast.Div:operator.truediv","")
a+=part(m,"def parse(t):","def main():")
a+=part(s,"def api(","def enc(").replace('"127.0.0.1",8000,timeout=90','host,port,timeout=90 if body else 3')
a+=part(s,"def splitq(q):","def retry(")
a+=part(s,"multi=splitq","def solve(")
a+=r'''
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
        for e,c in missing:
            if calls("请计算"+e)!=[c]:
                return 502,dict(verified=False,error="incomplete",plan=plan)
        answer="\n".join(str(calc(ast.parse(e,mode="eval").body)) for e in g)
        return 200,dict(verified=True,plan=plan,retries=len(missing),answer=answer)
    finally:
        slots.release()

'''
a+=part(s,"class Handler(","def test(").replace('len(memo)','result.get("retries",0)').replace(
    'if self.path!="/health"', 'if self.path=="/live": return self.reply(200,dict(live=True))\n        if self.path!="/health"')
a+='''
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
'''

b='''import os,hashlib,shutil,subprocess
from pathlib import Path
WEIGHT="919751082a953870732928c1614d5313dd79c26c65febe9c4b15b6f69b3c37f2"
FILES="chat_template.jinja config.json generation_config.json model.safetensors special_tokens_map.json tokenizer.json tokenizer_config.json".split()
def digest(p):
    with p.open("rb") as f:
        return hashlib.file_digest(f,"sha256").hexdigest()
def verify(root):
    mf=root/"SHA256SUMS"
    if digest(mf)!=os.environ["MODEL_MANIFEST_SHA256"]:
        raise ValueError("Manifest mismatch")
    if {p.name for p in root.iterdir()}!=set(FILES+["SHA256SUMS"]):
        raise ValueError("Unexpected model contents")
    for n in FILES:
        p=root/n
        if p.is_symlink() or not p.is_file(): raise ValueError(n)
        h=digest(p)
        if h+"  "+n not in mf.read_text().splitlines() or (n=="model.safetensors" and h!=WEIGHT):
            raise ValueError(n)

if __name__=="__main__":
    hf="/model"
    verify(Path(hf))
    if len(os.environ["VLLM_API_KEY"])<32: raise ValueError("Invalid key")
    cli=shutil.which("vllm")
    os.environ["CC"]=shutil.which("gcc") or "gcc"
'''
b+=textwrap.indent(part(v,"flags=subprocess.","key=secrets.").replace("127.0.0.1","0.0.0.0"),"    ")
b+='    os.execv(cli,cmd)\n'

files={"agent/agent.py":a,"inference/serve.py":b,
       "agent/.dockerignore":"**\n!agent.py\n!Dockerfile\n!.dockerignore\n",
       "inference/.dockerignore":"*\n!serve.py\n!Dockerfile\n"}
ns={"__name__":"offline"}
exec(compile(a,"agent.py","exec"),ns)
compile(b,"serve.py","exec")
q="请计算(426+174)*15，另外请计算327-915，顺便请计算218+134*6"
g=ns["splitq"](q)
ns["template"]={"prefix":"","suffix":""}
def mock(path,body):
    ids=[0,2] if body["prompt"]==q else [retry]
    text="".join("<tool_call>"+json.dumps(dict(name="calculate_math",arguments=dict(expression=g[i])))+"</tool_call>" for i in ids)
    return dict(choices=[dict(text=text,token_ids=[11,2],finish_reason="stop")])
ns["api"]=mock
retry=1
assert ns["solve"](q,g)==(200,dict(verified=True,plan="13",retries=1,answer="9000\n-588\n1022"))
retry=0
code,z=ns["solve"](q,g)
assert code==502 and not z["verified"] and "answer" not in z
print("Offline repair and rejection PASS")
with tempfile.TemporaryDirectory(dir=base) as t:
    for name,data in files.items():
        p=Path(name)
        assert p.parent.is_dir() and not p.parent.is_symlink()
        if p.is_symlink() or (p.exists() and p.read_bytes()!=data.encode()):
            raise SystemExit("Preserved local file: "+name)
    for name,data in files.items():
        p=Path(name)
        if not p.exists():
            tmp=Path(t)/name.replace("/","_")
            tmp.write_bytes(data.encode())
            os.link(tmp,p)
        assert p.read_bytes()==data.encode()
        print(hashlib.sha256(p.read_bytes()).hexdigest(),name)
print("STEP 116d SOURCES PASS | no build or push")
PY
