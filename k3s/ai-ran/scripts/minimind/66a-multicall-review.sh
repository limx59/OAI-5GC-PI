#!/usr/bin/env bash
set -euo pipefail
umask 077
: "${MINIMIND_REPLAY_ROOT:?Set MINIMIND_REPLAY_ROOT to an external replay directory}"
test -d "$MINIMIND_REPLAY_ROOT"
test ! -L "$MINIMIND_REPLAY_ROOT"
MM_REPLAY_STAGE_DIR="$(realpath "$MINIMIND_REPLAY_ROOT")/agent66a_BY0reHIz"
test -d "$MM_REPLAY_STAGE_DIR"
test ! -L "$MM_REPLAY_STAGE_DIR"
export MM_REPLAY_STAGE_DIR
cd "$MM_REPLAY_STAGE_DIR"
echo "Historical replay: inputs and checkpoints must be prepared separately"
set -euo pipefail
umask 077
cd "$MM_REPLAY_STAGE_DIR"
sha=29859b1f57eeedf0e81a85496625f58a1a53058f7413fe0f96eae41898f55738

if [[ ! -s answers.jsonl || ! -s dev.meta.jsonl ]]; then
  bash -c \
    "bash -s -- $sha" <<'P16V' > batch.tmp
set -euo pipefail
cd "$HOME/minimind-runs"
for a in tool_eval66_*/answers.jsonl; do
  [[ -f "$a" && ! -L "$a" ]] || continue
  [[ $(sha256sum "$a" | cut -c1-64) == "$1" ]] || continue
  echo "Verified source: $PWD/$a" >&2
  cat "$a" tool_sft_data_01_Hgc4M6KY/dev.meta.jsonl
  exit 0
done
echo "No matching Step 66 archive" >&2
exit 1
P16V
  head -n 504 batch.tmp > answers.jsonl
  tail -n +505 batch.tmp > dev.meta.jsonl
  rm -f batch.tmp
fi
sha256sum --strict -c - <<SUMS
$sha  answers.jsonl
2a0bf030de77f306617aa1bc19c8b71faa2a55264f22a1bd44a74b901ec010cc  dev.meta.jsonl
SUMS

python3 -IBu - <<'PY'
import json,re
from collections import Counter
rows=list(map(json.loads,open("answers.jsonl")))
meta=list(map(json.loads,open("dev.meta.jsonl")))
F,N="Full3072","MultiCall640"
M,U="calculate_math","unit_converter"
assert len(rows)==504 and len(meta)==320 and all(set(a)=={F,N} for c,a in rows)

def question(c):
    return c[3]["messages"][-1]["content"]

c,a=rows[57]
print("=== Case 58 ===",question(c),c[3]["gt"])
for k in (F,N):
    b=a[k]
    print(k,"EOS",b["eos"],"trace",repr(b["trace"]))
    print("Turns",repr(b["turns"]))

print("=== MultiCall640 | call order vs target coverage ===")
for cat in ("multi1","multi2","multi3"):
    patterns,hits,gaps,flags=Counter(),Counter(),Counter(),Counter()
    example=None
    for i,(c,a) in enumerate(rows[384:],385):
        if c[0]!=cat: continue
        b=a[N]
        z=b["math63"]
        es=re.findall(r"[0-9()+*/-]+",question(c))
        assert len(es)==len(z["observed"])==int(cat[-1])
        seq=[]
        for t in b["trace"]:
            e=t["args"].get("expression")
            if t["name"]!=M: seq.append("T")
            elif not isinstance(e,str) or re.search(r"\d\s+\d",e): seq.append("X")
            else:
                e="".join(e.split())
                seq.append(str(es.index(e)+1) if e in es else "X")
        patterns["".join(seq) or "-"]+=1
        hits["".join(str(int(v)) for v in z["observed"])]+=1
        nums=[v for v in seq if v.isdigit()]
        flags["repeat_target"]+=len(nums)>len(set(nums))
        flags["off_target"]+="X" in seq
        flags["other_tool"]+="T" in seq
        flags["too_few_calls"]+=len(seq)<len(es)
        flags["extra_calls"]+=len(seq)>len(es)
        flags["missing_eos"]+=not all(b["eos"])
        flags["malformed"]+=b["malformed"]
        if not z["strict"]:
            if not all(z["observed"]): reason="incomplete"
            elif z["reward"]==0: reason="final"
            else: reason="call_or_eos"
            gaps[reason]+=1
            if example is None or (reason=="final" and example[1]!="final"):
                example=(i,reason,es,b["trace"],b["turns"][-1][:100])
    assert sum(patterns.values())==40
    print(cat,"calls",patterns.most_common(12),"observed",dict(hits))
    print("Exclusive misses",dict(gaps),"overlapping flags",dict(flags))
    print("Example",repr(example)[:650])

def passed(z):
    return z.get("strict",z.get("copy_pass"))

print("=== Previously correct cases lost by MultiCall640 ===")
for task in (M,U,"copy"):
    first,why=Counter(),Counter()
    example=None
    for m,(c,a) in zip(meta,rows[64:384],strict=True):
        assert c[1]==m["id"] and question(c)==m["prompt"]
        if (m["call"] or {}).get("name","copy")!=task: continue
        b=a[N]
        z=b["score"]
        if not passed(a[F]["score"]) or passed(z): continue
        tr=b["trace"]
        name=tr[0]["name"] if tr else ("tag_only" if b["attempt"] else "no_tag")
        first[name]+=1
        if not tr: reason=name
        elif task=="copy": reason="parsed_call"
        elif name!=task: reason="wrong_tool"
        elif len(tr)!=1: reason="extra_calls"
        elif b["malformed"]: reason="format"
        elif not z["args"]: reason="arguments"
        elif not z["result"]: reason="execution"
        else: reason="final_or_eos"
        why[reason]+=1
        if example is None: example=(m["prompt"],m["call"],tr[:1],b["turns"][-1][:80])
    print(task,"lost",sum(first.values()),"first",dict(first),"reason",dict(why))
    print("Example",repr(example)[:460])
print("STEP 66a REVIEW COMPLETE")
PY
