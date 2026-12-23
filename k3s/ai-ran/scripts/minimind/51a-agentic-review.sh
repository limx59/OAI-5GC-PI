#!/usr/bin/env bash
set -euo pipefail
umask 077
: "${MINIMIND_REPLAY_ROOT:?Set MINIMIND_REPLAY_ROOT to an external replay directory}"
test -d "$MINIMIND_REPLAY_ROOT"
test ! -L "$MINIMIND_REPLAY_ROOT"
MM_REPLAY_STAGE_DIR="$(realpath "$MINIMIND_REPLAY_ROOT")/agent51a_rZvqF8rv"
test -d "$MM_REPLAY_STAGE_DIR"
test ! -L "$MM_REPLAY_STAGE_DIR"
export MM_REPLAY_STAGE_DIR
cd "$MM_REPLAY_STAGE_DIR"
echo "Historical replay: inputs and checkpoints must be prepared separately"
set -euo pipefail
umask 077
cd "$MM_REPLAY_STAGE_DIR"

sha=95f883eb461d057a0ab5b77a56c0a523ca48ed1b5d3da74c0c9174804a5fda43

if [[ ! -f answers.jsonl ]]; then
  bash -c \
    'cat "$HOME/minimind-runs/agent_eval51_f381a43eb87dc895_d87af6d316d6/answers.jsonl"' > answers.tmp

  echo "$sha  answers.tmp" | sha256sum -c -

  mv answers.tmp answers.jsonl
fi

echo "$sha  answers.jsonl" | sha256sum -c -

python3 -IBu - <<'PY'
import json,re
from collections import Counter,defaultdict
from pathlib import Path

rows=list(map(json.loads,Path("answers.jsonl").read_bytes().splitlines()))

assert len(rows)==len({c[1] for c,a in rows})==64

assert Counter(c[0] for c,a in rows)==dict(
    chat=16,main1=16,mainN=16,math1=8,mathN=8
)

expected=dict(
    SFT2=[29,29,10,10,12,40,0,0],
    DPO=[28,28,10,9,11,40,0,0],
    GRPO=[27,26,9,10,10,42,0,0],
    PPO=[8,8,4,2,2,39,1,1]
)

keys="attempt parsed ok fallback malformed closed hit chain".split()

for m,e in expected.items():
    assert [sum(a[m][k] for c,a in rows if c[0]!="chat") for k in keys]==e,m

print("Step 51 totals verified | 64 groups | 256 trajectories")

def match(text,gt):
    s=str(text)

    nums=[float(n) for n in re.findall(
        r"(?<![A-Za-z0-9_.])[-+]?\d+(?:\.\d+)?(?![A-Za-z0-9_]|\.\d)",
        s.replace(",","")
    )]

    found=set()

    for g in gt:
        v=g.strip()
        z=v.replace(",","")

        if re.fullmatch(r"[-+]?\d+(?:\.\d+)?",z):
            if any(abs(float(z)-n)<1e-6 for n in nums):
                found.add(g)
        elif v and v.lower() in s.lower():
            found.add(g)

    return found

fields=dict(
    calculate_math=["result"],
    unit_converter=["result"],
    get_current_weather=["temperature","humidity","condition"],
    get_current_time=["datetime"],
    get_exchange_rate=["rate"],
    translate_text=["translated_text"]
)

stats=defaultdict(Counter)
details=[]
examples={}

for j,((cat,group,line,x),answers) in enumerate(rows,1):

    if cat=="chat":
        continue

    gt=x["gt"]
    q=x["messages"][-1]["content"]

    for m,b in answers.items():
        tr=b["trace"]
        turns=b["turns"]
        eos=b["eos"]

        assert len(eos)==len(turns) and bool(tr)==b["parsed"]

        text=turns[-1].split("</think>",1)[-1].strip()

        clean=bool(text) and not re.search(r"</?(tool_|think)|<\|im_",text)

        final=match(text,gt) if clean else set()

        full=len(final)==len(gt)

        assert b["hit"]==(b["closed"] and full)

        assert b["chain"]==(b["hit"] and b["ok"] and len(tr)==len(gt))

        got=set()

        for t in tr:
            if t["fallback"] or "error" in t["result"]:
                continue

            if cat.startswith("math") and t["name"]!="calculate_math":
                continue

            for k in fields.get(t["name"],[]):
                if k in t["result"]:
                    got.update(match(t["result"][k],gt))

        if not b["attempt"]:
            state="no_tag"
        elif not tr:
            state="unparsed"
        elif b["malformed"]:
            state="format_or_args"
        elif any("error" in t["result"] for t in tr):
            state="tool_error"
        elif b["fallback"]:
            state="fallback"
        else:
            state="ok"

        assert b["ok"]==(state=="ok")

        c=stats[m]

        c[state]+=1

        c["hit_final_eos"]+=int(full and eos[-1])
        c["hit_no_eos_gate"]+=int(full)

        if b["ok"]:
            c["count_equal"]+=int(len(tr)==len(gt))

            c["result_all" if len(got)==len(gt)
              else "result_some" if got
              else "result_none"]+=1

            if len(got)==len(gt):
                c["result_all_closed"]+=int(b["closed"])
                c["result_all_hit"]+=int(b["hit"])

        item=dict(
            id=j,
            model=m,
            category=cat,
            line=line,
            question=q,
            gt=gt,
            state=state,
            trace=tr,
            tool_matches=sorted(got),
            final_matches=sorted(final),
            eos=eos,
            closed=b["closed"],
            chain=b["chain"],
            last=turns[-1]
        )

        details.append(item)

        if b["chain"]:
            examples["Chain hit"]=item

        if b["ok"] and not b["hit"]:
            label=cat+" "+(
                "result covers GT" if len(got)==len(gt)
                else "result misses GT"
            )
            examples.setdefault(label,item)

print("=== Exclusive outcomes, N=48 per model ===")

for m,c in stats.items():
    print(m,*(k+"="+str(c[k]) for k in
        "no_tag unparsed format_or_args tool_error fallback ok".split()))

print("=== Within OK trajectories ===")

for m,c in stats.items():
    print(m,*(k+"="+str(c[k]) for k in
        "ok count_equal result_all result_some result_none result_all_closed result_all_hit".split()))

print("=== Final GT coverage, N=48 per model ===")

for m,c in stats.items():
    print(m,"Step51",expected[m][6],
          "final EOS",c["hit_final_eos"],
          "ignore EOS",c["hit_no_eos_gate"])

print("=== Math1 calls passing Step 51 checks ===")

for a in details:
    if a["category"]=="math1" and a["state"]=="ok":
        calls=[
            (t["name"],t["args"],t["result"].get("result"))
            for t in a["trace"]
        ]

        print(a["id"],a["model"],repr(a["gt"]),
              repr(calls)[:140],repr(a["last"][-60:]))

for label,a in examples.items():
    print("\n",label,a["id"],a["model"],"EOS",a["eos"])
    print("Question",repr(a["question"][-220:]),"GT",repr(a["gt"]))
    print("Calls",repr(a["trace"])[:500])
    print("Final",repr(a["last"][-200:]))

assert len(details)==192

Path("review.jsonl").write_text(
    "".join(json.dumps(x,ensure_ascii=False)+"\n" for x in details)
)
PY

sha256sum answers.jsonl review.jsonl > SHA256SUMS

sha256sum -c SHA256SUMS

echo "STEP 51a REVIEW PASS"
