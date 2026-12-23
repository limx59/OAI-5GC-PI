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

turns,eos,data=[],[],[]
print("Step 108 | 60 dual + 120 triple | minimind | greedy")
with open("results.jsonl","x") as out:
    for i,group in enumerate(sets,1):
        for g in itertools.permutations(group):
            for a in links:
                for k in (a,a+"L",a+"S"):
                    z=trial(i,g[:len(k)+1],k)
                    data.append(z)
                    print(json.dumps(z,ensure_ascii=False),file=out,flush=True)
                if len(data)%18==0: print("Progress",len(data),"/180")
assert len(data)==len({z["q"] for z in data})==180
dual={z["q"]:z for z in data if len(z["expr"])==2}
tri=[z for z in data if len(z["expr"])==3]
assert (len(dual),len(tri))==(60,120)
paired=[z for z in tri if dual[z["q"].rsplit("，",1)[0]]["seq"]=="12"]
def stats(name,S):
    hits=[sum(n in t for t in S) for n in "123"]
    print(name,len(S),"hits",*hits,"| 12/13/23/123",*[S.count(v) for v in ("12","13","23","123")])
with open("summary.txt","x") as out,contextlib.redirect_stdout(out):
    print("=== Step 108 | first turn | L=另外 S=顺便 ===")
    print("Dual",len(dual),"ordered",len(paired)//2,"strict",sum(z["strict"] for z in dual.values()))
    stats("Step104",old)
    seq=[z["seq"] for z in tri]
    stats("Triple",seq)
    stats("Dual12->triple",[z["seq"] for z in paired])
    for k in ("LL","LS","SL","SS"):
        stats(k,[z["seq"] for z in tri if z["links"]==k])
    for i in range(1,6):
        stats("Set"+str(i),[z["seq"] for z in tri if z["group"]==i])
    print("Top patterns",Counter(seq).most_common(10))
    print("Two calls",sum(len(t)==2 for t in seq),"repeat",sum(any(t.count(n)>1 for n in "123") for t in seq),
          "off-target",sum("X" in t for t in seq),"no-call",seq.count("-"),"malformed",seq.count("?"),"no-EOS",seq.count("!"))
    good=sum(z["strict"] for z in tri)
    print("Triple strict",good,"/120 | ordered but final failed",seq.count("123")-good)
    print("Client or generation errors",sum(bool(z["error"]) for z in data),"/180")
print(Path("summary.txt").read_text(),end="")
