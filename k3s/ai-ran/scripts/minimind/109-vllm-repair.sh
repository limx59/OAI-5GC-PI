#!/usr/bin/env bash
set -euo pipefail
umask 077
export LC_ALL=C.UTF-8
cd "$HOME/minimind-runs"
if tmux has-session -t '=step109' 2>/dev/null; then
  j=$(tmux display-message -p -t step109: '#{pane_current_path}')
else
  p="$PWD/vllm108_rWUZRfUj"
  (cd "$p"
   test -s DONE
   test "$(cat exit.code)" = 0
   sha256sum --strict -c SHA256SUMS
   grep -Fxq "$(sha256sum results.jsonl)" SHA256SUMS)
  sha256sum --strict -c - <<SUMS
0d1391ad7e3ba44e6def7213c543f201563c31a2a6adf219bf8a4ee99458efe4  $p/client.py
695ebee04ef0203b5c362ab241a5fa270adc4f881314f77caf68f10d68551fdf  $p/work.sh
SUMS
  j=$(mktemp -d "$PWD/vllm109_XXXXXXXX")
  cd "$j"
  cp "$p/work.sh" work.sh
  sha256sum "$p/results.jsonl" "$p/client.py" "$p/work.sh" > input.sha256
  sed '/^turns,eos,data=/,$d' "$p/client.py" > client.py
  cat >> client.py <<'PY'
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
PY
  cat > start.sh <<'START'
set -o pipefail
umask 077
bash work.sh 2>&1 | tee console.log
rc=$?
if ((rc==0)); then
  (set -e
   sha256sum --strict --quiet -c input.sha256
   sha256sum input.sha256 client.py work.sh start.sh results.jsonl retries.json summary.txt console.log > SHA256SUMS
   sha256sum --strict -c SHA256SUMS
   echo "STEP 109 COMPLETE | 204 prompts | 0 updates" | tee DONE)
  rc=$?
fi
echo "$rc" > exit.code
echo "Worker exit: $rc | $PWD"
read -r -p "Press Enter to close Step 109. " reply
exit "$rc"
START
  bash -n work.sh
  bash -n start.sh
  python3 -IB -c 'compile(open("client.py").read(),"client.py","exec")'
  tmux new-session -d -s step109 -c "$j" 'exec bash start.sh'
fi
tmux attach-session -t step109
echo "P16v run: $j"
if [[ -s "$j/exit.code" ]]; then
  if [[ -s "$j/DONE" ]]; then cat "$j/summary.txt" "$j/DONE"; else tail -15 "$j/console.log"; fi
  exit "$(cat "$j/exit.code")"
fi
echo "Detached | run the same script to attach"
