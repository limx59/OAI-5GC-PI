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
import random
events=list(map(json.loads,open("../vllm110_nxz85349/events.jsonl")))
checks=[t for t in events if t["stage"]=="test"]
for t,(q,w,a) in zip(checks,tests,strict=True):
    z=t["result"]
    assert t["q"]==q and z.get("accepted",z.get("calls"))==w and z["answer"].strip()==a
q="请计算(426+174)*15，另外请计算327-915，顺便请计算218+134*6"
u={t["q"]:t["result"] for t in events if t["stage"]=="interactive"}
a,b=u[q],u["/raw "+q]
g=splitq(q)
assert b["calls"]==helpers["parse"](a["first"])==calc(g[0],g[2])
assert a["plan"]=="13" and a["missing"]==[g[1]] and not a["failed"]
assert a["retries"][g[1]]["calls"]==calc(g[1]) and a["accepted"]==calc(*g)
assert b["answer"].strip()=="9000\n1022" and a["answer"]=="9000\n-588\n1022"
print("Step 110 archive PASS | checks 5/5 | manual raw 13 -> assisted 123")
for bad in (None,[],calc(g[0]),calc(g[1],g[1])):
    memo[g[1]]=dict(calls=bad)
    z=repair(q,a["first"],True)
    assert z["failed"]==[g[1]] and z["answer"] is None
memo.clear()
print("Simulated invalid retries withheld 4/4")
rng=random.Random(111)
def cases():
    for l,s in itertools.product(("另外","顺便"),repeat=2):
        for order in itertools.permutations(range(3)):
            a,b,c,d=rng.sample(range(300,700),4)
            lo,hi=rng.randrange(100,400),rng.randrange(700,1000)
            for u,v in ((hi,lo),(lo,hi)):
                e=[f"({a}+{b})*15",f"{u}-{v}",f"{c}+{d}*6"]
                val=[(a+b)*15,u-v,c+d*6]
                i,j,k=order
                q=f"请计算{e[i]}，{l}请计算{e[j]}，{s}请计算{e[k]}"
                yield q,[val[n] for n in order],order.index(1)+1,u<v

original=generate
def generate(p):
    ids,t=original(p)
    turns.append(t)
    return ids,t

def correct(t,w):
    try: return bool(t) and list(map(Decimal,t.strip().splitlines()))==w
    except InvalidOperation: return False

rows=[]
with open("results.jsonl","x") as out:
    for q,w,pos,neg in cases():
        turns=[]
        memo.clear()
        g=splitq(q)
        raw=err=None
        try:
            with contextlib.redirect_stdout(io.StringIO()):
                calls,raw=ask(q)
        except (AssertionError,ValueError,KeyError,TypeError,ArithmeticError,SyntaxError) as exc:
            err=type(exc).__name__
        first=turns[0] if turns else None
        plan=code(g,first,bool(turns))
        y=repair(q,first,True) if first is not None else None
        ok=not err and plan=="123" and correct(raw,w)
        held=y is None or y["answer"] is None
        fixed=not held and y["accepted"]==calc(*g) and correct(y["answer"],w)
        row=dict(q=q,expected=w,pos=pos,neg=neg,plan=plan,first=first,raw=raw,error=err,
                 repair=y,retries=memo.copy(),native=ok,assisted=fixed,held=held)
        print(json.dumps(row,ensure_ascii=False),file=out,flush=True)
        rows.append(row)
        if len(rows)%12==0: print("Progress",len(rows),"/48")
assert len(rows)==len({z["q"] for z in rows})==48
with open("summary.txt","x") as out,contextlib.redirect_stdout(out):
    print("=== Step 111 | same first turn | strict calls and values ===")
    for label,sub in [("positive",rows[::2]),("negative",rows[1::2]),("total",rows)]:
        print(label,len(sub),"raw",sum(z["native"] for z in sub),"assisted",sum(z["assisted"] for z in sub),
              "withheld",sum(z["held"] for z in sub),"wrong sent",sum(not z["held"] and not z["assisted"] for z in sub))
        if label!="total":
            print("First turn subtraction missed by position /8",
                  [sum(z["pos"]==i and str(i) not in z["plan"] for z in sub) for i in (1,2,3)])
    for k in ("native","assisted"):
        print(k,"positive only / negative only",
              sum(a[k] and not b[k] for a,b in zip(rows[::2],rows[1::2])),
              sum(b[k] and not a[k] for a,b in zip(rows[::2],rows[1::2])))
    print("Raw errors",sum(bool(z["error"]) for z in rows),"retry requests",sum(len(z["retries"]) for z in rows))
print(Path("summary.txt").read_text(),end="")
