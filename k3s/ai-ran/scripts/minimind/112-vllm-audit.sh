#!/usr/bin/env bash
set -euo pipefail
umask 077
export LC_ALL=C.UTF-8
cd "$HOME/minimind-runs"
if tmux has-session -t '=step112' 2>/dev/null; then
  j=$(tmux display-message -p -t step112: '#{pane_current_path}')
else
  p="$PWD/vllm111_0u1bGu6d"
  s="$PWD/vllm103c_KGTaXD3I/smoke.py"
  (
    cd "$p"
    test -s DONE && test "$(cat exit.code)" = 0 || exit 1
    sha256sum --strict --quiet -c SHA256SUMS
    grep -Fx "$(sha256sum results.jsonl)" SHA256SUMS
    echo "9f605037d7b420585d3c7450f5bc5a91374f3d8d95621e7c07940b8541ad7242  $s" | sha256sum --strict -c -
  )
  j=$(mktemp -d "$PWD/vllm112_XXXXXXXX")
  cd "$j"
  sha256sum "$p/results.jsonl" "$s" > input.sha256
  cat > audit.py <<'PY'
import json,re,runpy
from collections import Counter
from decimal import Decimal,InvalidOperation
parse=runpy.run_path("../vllm103c_KGTaXD3I/smoke.py")["parse"]
rows=list(map(json.loads,open("../vllm111_0u1bGu6d/results.jsonl")))
assert len(rows)==len({z["q"] for z in rows})==48
plans,loss,flags,hist,miss=[Counter() for _ in range(5)]
def solve(e):
    a,b=map(int,re.findall(r"[0-9]+",e)[:2])
    if e==f"{a}-{b}": return "sub",a-b
    if e==f"({a}+{b})*15": return "sum*15",(a+b)*15
    assert e==f"{a}+{b}*6"
    return "add_mul",a+b*6

for i,z in enumerate(rows,1):
    g=re.split("，(?:另外|顺便)请计算",z["q"].removeprefix("请计算"))
    kinds,values=zip(*map(solve,g))
    assert sorted(kinds)==["add_mul","sub","sum*15"] and list(values)==z["expected"]
    want=[dict(name="calculate_math",arguments=dict(expression=e)) for e in g]
    first=z["first"]
    calls=parse(first) or []
    plan="".join(str(want.index(c)+1) if c in want else "X" for c in calls)
    assert (plan or ("?" if re.search(r"</?tool_call",first) else "-"))==z["plan"]
    plans[z["plan"]]+=1
    flags["parsed_lt3"]+=len(calls)<3
    flags["repeat"]+=any(plan.count(k)>1 for k in "123")
    flags["off_target"]+="X" in plan
    missing=[e for e,c in zip(g,want) if c not in calls]
    y=z["repair"]
    assert missing==y["missing"] and set(missing)==set(z["retries"])
    assert not y["failed"] and y["accepted"]==want and z["assisted"] and not z["held"]
    assert y["answer"]=="\n".join(map(str,values))
    hist[len(missing)]+=1
    for e in missing:
        n=g.index(e)
        v=z["retries"][e]
        assert parse(v["text"])==v["calls"]==[want[n]]
        miss[kinds[n],n+1]+=1
    if z["error"]:
        flags["raw_error"]+=1
        phase="call validation" if not 1<=len(calls)<=3 else "after first turn"
        print("Error row",i,z["error"],phase,"plan",z["plan"],g,repr(first[:420]))
    try: correct=list(map(Decimal,(z["raw"] or "").strip().splitlines()))==list(values)
    except InvalidOperation: correct=False
    flags["raw_values_correct"]+=correct
    reason=("missing" if missing else "order_or_extra" if plan!="123" else
            "raw_error" if z["error"] else "final" if not correct else "pass")
    assert (reason=="pass")==z["native"]
    loss[reason]+=1
    if reason=="final" and loss[reason]<=3:
        print("Final miss",i,values,repr(z["raw"][:100]))
print("Plans",plans.most_common())
print("Exclusive outcomes",dict(loss))
print("Overlapping flags",dict(flags))
print("Retries per question",dict(sorted(hist.items())))
print("Plan changed within pair",sum(a["plan"]!=b["plan"] for a,b in zip(rows[::2],rows[1::2])),"/24")
for kind in ("sub","sum*15","add_mul"):
    a=[miss[kind,n] for n in (1,2,3)]
    print(kind,"missing",sum(a),"/48 | positions 1,2,3",a)
assert sum(miss.values())==50 and sum(miss["sub",n] for n in (1,2,3))==9
assert loss["pass"]==0 and flags["raw_error"]==1
print("Verified 48 answers | 50 retries | 0 model requests")
PY
  cat > start.sh <<'START'
set -o pipefail
umask 077
python3 -IBu audit.py 2>&1 | tee audit.log &&
sha256sum --strict --quiet -c input.sha256 &&
sha256sum audit.py start.sh input.sha256 audit.log > SHA256SUMS &&
sha256sum --strict -c SHA256SUMS &&
echo "STEP 112 AUDIT PASS | 0 updates" | tee DONE
rc=$?
echo "$rc" > exit.code
echo "Worker exit: $rc | $PWD"
read -r -p "Press Enter to close Step 112. " reply
exit "$rc"
START
  bash -n start.sh
  python3 -IB -c 'compile(open("audit.py").read(),"audit.py","exec")'
  tmux new-session -d -s step112 -c "$j" 'exec bash start.sh'
fi
tmux attach-session -t step112
echo "P16v run: $j"
if [[ -s "$j/exit.code" ]]; then
  cat "$j/audit.log"
  if [[ -s "$j/DONE" ]]; then cat "$j/DONE"; fi
  exit "$(cat "$j/exit.code")"
fi
echo "Detached | run the same script to attach"
