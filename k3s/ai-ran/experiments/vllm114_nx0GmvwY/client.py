import http.client,json,math,re,statistics,sys,time
from pathlib import Path
p=Path("../vllm113_nvrx3did")
k=p/"agent.key"
assert k.is_file() and not k.is_symlink() and not k.stat().st_mode&0o077
assert not (p/"exit.code").exists(),"Step 113 stopped"
key=k.read_text().strip()
assert re.fullmatch("[0-9a-f]{64}",key)
def call(q=None,auth=True):
    c=http.client.HTTPConnection("127.0.0.1",8001,timeout=390)
    h={"Content-Type":"application/json"}
    if auth: h["Authorization"]="Bearer "+key
    start=time.monotonic()
    try:
        if q is None: c.request("GET","/health")
        else: c.request("POST","/v1/solve",json.dumps({"question":q}),h)
        r=c.getresponse()
        z=json.loads(r.read())
        return r.status,z,round((time.monotonic()-start)*1000,1)
    finally: c.close()

def valid(code,z,q):
    return (code==200 and z.get("verified") is True and
            isinstance(z.get("answer"),str) and z["answer"].count("\n")+1==q.count("请计算") and
            re.fullmatch(r"-?[0-9]+(?:\n-?[0-9]+){0,2}",z["answer"]) is not None)

if sys.argv[1:]==["--ask"]:
    q=sys.stdin.buffer.read().decode().strip()
    code,z,ms=call(q)
    if not valid(code,z,q):
        sys.exit(f"WITHHELD | HTTP {code}")
    print(z["answer"])
    sys.exit(0)

assert call()[:2]==(200,{"ready":True})
assert call("请计算12+34",False)[0]==401
assert call("请计算(552+399*6")[0]==400
print("Health, auth and syntax rejection PASS")
rows=list(map(json.loads,open("../vllm111_0u1bGu6d/results.jsonl")))
assert len(rows)==len({z["q"] for z in rows})==48
tests=[("请计算(741+138)*17","14943"),("请计算417+326*5，另外请计算919-77","2047\n842")]
for z in rows:
    expected="\n".join(map(str,z["expected"]))
    assert z["assisted"] and z["repair"]["answer"]==expected
    tests.append((z["q"],expected))
outcomes=[]
with open("results.jsonl","x") as f:
    for i,(q,w) in enumerate(tests,1):
        status,z,ms=call(q)
        ok=valid(status,z,q) and z["answer"]==w
        state="pass" if ok else "withheld" if z.get("answer") is None else "wrong"
        row=dict(id=i,status=status,state=state,ms=ms,plan=z.get("plan"),retries=z.get("retries"))
        outcomes.append(row)
        print(json.dumps(row),file=f,flush=True)
        if i<=2 or i%10==0 or not ok: print("Request",i,"/50",row)
triples=outcomes[2:]
times=sorted(t["ms"] for t in triples)
print("=== Step 114 | P16v loopback HTTP ===")
print("Single / dual",*[r["state"] for r in outcomes[:2]])
print("Triple /48", {k:sum(r["state"]==k for r in triples) for k in ("pass","withheld","wrong")})
print("Same plan /48",sum(r["plan"]==b["plan"] for r,b in zip(triples,rows)))
print("Triple retries",sum(r["retries"] or 0 for r in triples),"| Step 111 reference 50")
print("Triple latency ms p50/p95/max",round(statistics.median(times),1),times[math.ceil(.95*48)-1],times[-1])
assert all(r["state"]=="pass" for r in outcomes),"Review failed HTTP cases"
