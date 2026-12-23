#!/usr/bin/env bash
set -euo pipefail
umask 077
export LC_ALL=C.UTF-8
cd "$HOME/minimind-runs"
if tmux has-session -t '=step111' 2>/dev/null; then
  j=$(tmux display-message -p -t step111: '#{pane_current_path}')
else
  p="$PWD/vllm110_nxz85349"
  (
    cd "$p"
    grep -Fx 'STEP 110 CLOSED | 0 updates' DONE
    test "$(cat exit.code)" = 0
    sha256sum --strict -c SHA256SUMS
    grep -Fxq "$(sha256sum events.jsonl)" SHA256SUMS
    grep -Fxq "$(sha256sum profile.json)" SHA256SUMS
    sha256sum --strict -c - <<'SUMS'
698854a15a01ca0bcb60f1650ded72717f58f8439fe4a32826567c7de3deec48  client.py
5cc12b19d80968ec281bfceee042703241069513211a13994da8dc06970df0ab  work.sh
SUMS
  )
  j=$(mktemp -d "$PWD/vllm111_XXXXXXXX")
  cd "$j"
  sha256sum "$p"/{events.jsonl,client.py,work.sh,profile.json} > input.sha256
  cp "$p"/{profile.json,work.sh} .
  sed '/^with open("events.jsonl"/,$d' "$p/client.py" > client.py
  cat >> client.py <<'PY'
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
PY
  cat > start.sh <<'START'
set -o pipefail
umask 077
bash work.sh 2>&1 | tee console.log
rc=$?
if ((rc==0)); then
  sha256sum --strict --quiet -c input.sha256 &&
  sha256sum input.sha256 work.sh start.sh client.py profile.json results.jsonl summary.txt console.log > SHA256SUMS &&
  sha256sum --strict -c SHA256SUMS &&
  echo "STEP 111 COMPLETE | 24 pairs | 0 updates" | tee DONE
  rc=$?
fi
echo "$rc" > exit.code
echo "Worker exit: $rc | $PWD"
read -r -p "Press Enter to close Step 111. " reply
exit "$rc"
START
  bash -n start.sh
  python3 -IB -c 'compile(open("client.py").read(),"client.py","exec")'
  tmux new-session -d -s step111 -c "$j" 'exec bash start.sh'
fi
tmux attach-session -t step111
echo "P16v run: $j"
if [[ -s "$j/exit.code" ]]; then
  if [[ -s "$j/DONE" ]]; then cat "$j/summary.txt" "$j/DONE"; else tail -15 "$j/console.log"; fi
  exit "$(cat "$j/exit.code")"
fi
echo "Detached | run the same script to attach"
