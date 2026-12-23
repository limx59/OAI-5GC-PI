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
import re,io,contextlib,itertools
from collections import Counter
sets=[
 ("(362+189)*12","8731+1218","358+167*9"),
 ("(537+124)*13","7284+1659","471+238*6"),
 ("(298+473)*14","6842+2173","629+145*7"),
 ("(416+235)*16","5621+3897","813+216*4"),
 ("2351+4618","6127+2459","4038+3182")]
links={"L":"另外","S":"顺便"}
send=api
def api(path,body):
    res=send(path,body)
    y=res["choices"][0]
    ids=y["token_ids"]
    end=bool(ids and ids[-1]==2)
    turns.append(tok.decode(ids[:-1] if end else ids,skip_special_tokens=False))
    eos.append(end and y["finish_reason"]=="stop")
    return res

def code(g,t,end):
    if not end: return "!"
    if "<tool_call" not in t and "</tool_call" not in t: return "-"
    calls=helpers["parse"](t)
    if not calls: return "?"
    want=calc(*g)
    return "".join(str(want.index(c)+1) if c in want else "X" for c in calls)

old=[]
for c,a in rows:
    if c[0]!="multi3": continue
    g=re.findall(r"[0-9()+*/-]+",c[3]["messages"][-1]["content"])
    assert len(g)==len(set(g))==3
    b=a["vLLM1280"]
    old.append(code(g,b["turns"][0],b["eos"][0]))
assert len(old)==40

def trial(i,g,k):
    q="请计算"+g[0]+"".join("，"+links[z]+"请计算"+e for z,e in zip(k,g[1:],strict=True))
    w=[Decimal(execute(c)["result"]) for c in calc(*g)]
    assert len(set(w))==len(g)
    turns.clear()
    eos.clear()
    err=final=""
    try:
        with contextlib.redirect_stdout(io.StringIO()):
            _,final=ask(q)
    except (AssertionError,ValueError,KeyError,TypeError,ArithmeticError,SyntaxError) as e:
        err=type(e).__name__+" "+str(e)[:160]
    assert turns
    seq=code(g,turns[0],eos[0])
    ordered=seq==("12" if len(g)==2 else "123")
    try: ok=not err and ordered and list(map(Decimal,final.strip().splitlines()))==w
    except InvalidOperation: ok=False
    return dict(group=i,links=k,q=q,expr=g,expected=list(map(str,w)),turns=turns.copy(),
                eos=eos.copy(),seq=seq,error=err,final=final,strict=ok)

import random
src=Path("../vllm108_rWUZRfUj/results.jsonl")
base=list(map(json.loads,src.open()))
assert len(base)==len({z["q"] for z in base})==180
turns,eos,memo,data=[],[],{},[]
def splitq(q):
    e=r"([0-9()+*]{3,40})"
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

def score(t,w):
    if t is None: return False
    try: return list(map(Decimal,t.strip().splitlines()))==list(map(Decimal,w))
    except InvalidOperation: return False

rng=random.Random(109)
blocked={e for z in base for e in splitq(z["q"])}
for c,_ in rows:
    blocked.update(re.findall(r"[0-9()+*/-]+",c[3]["messages"][-1]["content"]))
def fresh():
    for k in ("LL","LS","SL","SS"):
        for order in itertools.permutations(range(3)):
            while True:
                a,b,c,d=rng.sample(range(100,999),4)
                u,v=rng.sample(range(1000,9999),2)
                m,n=rng.randint(10,24),rng.randint(3,9)
                es=[f"({a}+{b})*{m}",f"{u}+{v}",f"{c}+{d}*{n}"]
                vals=[(a+b)*m,u+v,c+d*n]
                if len(set(vals))==3 and blocked.isdisjoint(es): break
            blocked.update(es)
            z=trial(109,[es[i] for i in order],k)
            assert z["expected"]==[str(vals[i]) for i in order]
            yield z

print("Step 109 | archived 180 + fresh 24 | local minimind")
with open("results.jsonl","x") as out:
    for i,z in enumerate(itertools.chain(base,fresh()),1):
        q=z["q"]
        y=repair(q,z["turns"][0],z["eos"][0])
        g=splitq(q)
        assert g==list(z["expr"])
        assert code(g,z["turns"][0],z["eos"][0])==z["seq"]
        ordered=z["seq"]==("12" if len(g)==2 else "123")
        raw=ordered and not z["error"] and score(z["final"],z["expected"])
        assert raw==z["strict"]
        ok=score(y["answer"],z["expected"])
        tag="fresh3" if i>180 else "old"+str(len(g))
        row=dict(split=tag,raw=raw,render=ordered and ok,assisted=ok,repair=y,original=z)
        print(json.dumps(row,ensure_ascii=False),file=out,flush=True)
        data.append(row)
        if i%30==0 or i>180 and i%6==0: print("Progress",i,"/204 | retry requests",len(memo))
assert len(data)==len({z["original"]["q"] for z in data})==204
Path("retries.json").write_text(json.dumps(memo,ensure_ascii=False,indent=2))
with open("summary.txt","x") as out,contextlib.redirect_stdout(out):
    print("=== Step 109 | native | render only | assisted ===")
    for tag,n in (("old2",60),("old3",120),("fresh3",24)):
        a=[z for z in data if z["split"]==tag]
        assert len(a)==n
        miss=[e for z in a for e in z["repair"]["missing"]]
        print(tag,*[sum(z[k] for z in a) for k in ("raw","render","assisted")],"/",n,
              "gained",sum(z["assisted"] and not z["raw"] for z in a),
              "lost",sum(z["raw"] and not z["assisted"] for z in a))
        print("Missing slots",len(miss),"unique",len(set(miss)),
              "unresolved slots",sum(len(z["repair"]["failed"]) for z in a),
              "withheld answers",sum(z["repair"]["answer"] is None for z in a))
    print("Single retry requests",len(memo),"accepted",sum(v["calls"]==calc(e) for e,v in memo.items()))
    for z in [t for t in data if not t["assisted"]][:3]:
        print("Unresolved",z["original"]["q"],z["original"]["seq"],z["repair"]["failed"])
print(Path("summary.txt").read_text(),end="")
