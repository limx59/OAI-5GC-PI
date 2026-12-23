#!/usr/bin/env bash
set -euo pipefail
umask 077
export LC_ALL=C.UTF-8
cd "$HOME/minimind-runs"
if tmux has-session -t '=step108' 2>/dev/null; then
  j=$(tmux display-message -p -t step108: '#{pane_current_path}')
else
  p="$PWD/vllm107_hcICX9FX"
  sha256sum --strict -c - <<SUMS
7a118b1e0dd7e852c5b7614451ea39b1084cfbdc5c7c1609ebadb1ffb386cf5b  $p/client.py
695ebee04ef0203b5c362ab241a5fa270adc4f881314f77caf68f10d68551fdf  $p/work.sh
SUMS
  j=$(mktemp -d "$PWD/vllm108_XXXXXXXX")
  cd "$j"
  cp "$p/work.sh" work.sh
  sed '/^tests=/,$d' "$p/client.py" > client.py
  cat >> client.py <<'PY'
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
PY
  cat > start.sh <<'START'
set -o pipefail
umask 077
bash work.sh 2>&1 | tee console.log
rc=$?
if ((rc==0)); then
  (set -e
   sha256sum client.py work.sh start.sh results.jsonl summary.txt console.log > SHA256SUMS
   sha256sum --strict -c SHA256SUMS
   echo "STEP 108 COMPLETE | 180 prompts | 0 updates" | tee DONE)
  rc=$?
fi
echo "$rc" > exit.code
echo "Worker exit: $rc | $PWD"
read -r -p "Press Enter to close Step 108. " reply
exit "$rc"
START
  bash -n work.sh
  bash -n start.sh
  python3 -IB -c 'compile(open("client.py").read(),"client.py","exec")'
  tmux new-session -d -s step108 -c "$j" 'exec bash start.sh'
fi
tmux attach-session -t step108
echo "P16v run: $j"
if [[ -s "$j/exit.code" ]]; then
  if [[ -s "$j/DONE" ]]; then cat "$j/summary.txt" "$j/DONE"; else tail -15 "$j/console.log"; fi
  exit "$(cat "$j/exit.code")"
fi
echo "Detached | run the same script to attach"
