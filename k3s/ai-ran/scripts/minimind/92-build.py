from pathlib import Path
import hashlib,subprocess,sys

def checked(name):
    p=Path("local",name).absolute()
    assert p.is_file() and not p.is_symlink()
    assert not p.parent.is_symlink()
    raw=p.read_bytes()
    h=hashlib.sha256(raw).hexdigest()
    assert h+"  "+str(p) in (p.parent/"scripts.sha256").read_text().splitlines()
    print("Verified",p.name,h)
    return raw,h

raw,h=checked("agent88_XA5eI0hT/88-agentic-he-checkpoints.sh")
assert h.startswith("fd521921e8368f3a")
t=raw.decode()

train,h91=checked("agent91_BSkVK77J/91-agentic-mix1024.sh")
assert h91.startswith("618d72a8da2ea8fb")

dest=Path(sys.argv[1])

def change(a,b):
    global s
    assert s.count(a)==1,(a,s.count(a))
    s=s.replace(a,b)

s=t[:t.index("export OLD85=")]

s+=r'''
export MIX91="$runs/agent_mix91_618d72a8da2ea8fb"
export OLD88="$runs/agent_eval88_fd521921e8368f3a"

for dir in "$MIX91" "$OLD88"; do
  [[ -d "$dir" && ! -L "$dir" ]]
  test -s "$dir/DONE"
  test "$(cat "$dir/exit.code")" = 0
done

echo "=== Verify Step 91 completed training ==="

sha256sum --strict -c - <<SUMS
3192f005c9fa51c446823a5d7c937feb438a00b08a05b360c437803a502b2313  $OLD88/answers.jsonl
4cfc2b7293ec787ee2172d8cf99b50e1bb2387610d8620161c36dc016476fde1  $MIX91/out/mix_128_fp32.pth
78fdb21c00c7eb036af5047e3973c066a29fc4cb2000ba12a83daacc9e9471b9  $MIX91/out/mix_32_fp32.pth
d84ecf161947520e60d849c28ba6090768fd724e9c76d8f28c8b6dd19616d1da  $MIX91/out/mix_64_fp32.pth
a91b50d1a69f39c6a22ee4194a10a7b7f04bc47ad04624bdb5958a2115b30d5d  $MIX91/out/mix_8_fp32.pth
9cb7c67357505dc1a78443fee578f6e0faafb2fb08169495907cbad377f99077  $MIX91/out/mix_96_fp32.pth
f48eccc71289591d325a8f06401bc10a02094a812058b55dd11db65055475787  $MIX91/report.json
13f6d20f5d9fa0de2abc8b00ea7a923dd46938d446bdef59f13c43dbee6fb2ab  $MIX91/rollouts.jsonl
7a9ec35d8a7c728141b83b36ea901864d7a2e9b28b4e7036a452a1b0715b33d3  $MIX91/input.sha256
'''+t[t.index("  $v/cohort.jsonl")-64:t.index('run="$runs/agent_eval88_$1"')]+r'''
(
  cd "$MIX91"
  sha256sum --strict --quiet -c SHA256SUMS
  sha256sum --strict --quiet -c input.sha256
)

mixid=$(sha256sum "$MIX91/SHA256SUMS" | cut -c1-16)
echo "Step 91 verified | inference only"
echo "Step 92 | greedy evaluation of five checkpoints | $mixid"

run="$runs/agent_eval92_$1_$mixid"
'''+t[t.index('[[ ! -L "$run" ]]'):t.index('root=Path(os.environ["HE87"])')]+r'''
root=Path(os.environ["MIX91"])
archive=list(map(json.loads,(Path(os.environ["OLD88"])/"answers.jsonl").open()))

assert len(cases)==584
assert [c for c,a in archive]==cases
assert all(set(a)=={N,R,"on6","on12","on24","on30"} for c,a in archive)

base=("Replay1280","on30")
archive=[(c,{k:a[k] for k in base}) for c,a in archive]

rep=json.loads((root/"report.json").read_text())
assert rep["reference"]=="on30"
assert rep["updates"]==len(rep["steps"])==128

counts=rep["counts"]
assert counts["rl_steps"]==123
assert counts["aux_only"]==5
assert counts["strict"]==1886
assert counts["mixed"]==294

seen=set()
lines=set()
hist=Counter()
hits=0

with (root/"rollouts.jsonl").open() as stream:
    for i,z in enumerate(map(json.loads,stream)):
        assert z["policy_step"]==i//8
        assert z["line"] not in lines
        assert [b["seed"] for b in z["draws"]]==list(range(910000+i*4,910004+i*4))
        lines.add(z["line"])
        seen.update(z["gold"])
        hist[len(z["gold"])]+=1
        hits+=sum(b["reward"]==3 for b in z["draws"])

assert len(lines)==1024
assert hist=={1:256,2:512,3:256}
assert hits==counts["strict"]
assert len(seen)==2048
assert seen.isdisjoint(e for g in G.values() for e in g)

print("Step 91 verified | RL steps",counts["rl_steps"],
      "| auxiliary only",counts.get("aux_only",0),
      "| train strict",hits,"/4096 | exact math expression overlap 0")

paths={f"mix{n}":root/"out"/f"mix_{n}_fp32.pth"
       for n in (8,32,64,96,128)}

names=tuple(paths)
arms=(*base,*names)

'''+t[t.index('assert torch.cuda.is_bf16_supported()'):t.index('print("Answers SHA256",sha)')]+r'''
def subset(cat):
    return [j for j in G if cases[j][0]==cat]

unit=[j for j,m in enumerate(meta,64)
      if (m["call"] or {}).get("name")=="unit_converter"]

assert len(unit)==128

summary={}

for k in arms:
    def totals(ids,fn):
        return sum(int(fn(j,rows[j][1][k])) for j in ids)

    stats=dict(
        single=totals(subset("multi1"),strict),
        dual=totals(dual,strict),
        triple=totals(subset("multi3"),strict),
        triple_covered=totals(
            subset("multi3"),
            lambda j,b:all(b["math63"]["observed"])
        ),
        triple_short=totals(
            subset("multi3"),
            lambda j,b:len(b["trace"])<3
        ),
        old_dev=totals(range(64,384),passed),
        units=totals(unit,passed),
        chat_no_call=totals(range(16),lambda j,b:not b["attempt"]),
        both_orders=pairs(k)
    )

    if k in paths:
        stats["path"]=str(paths[k])
        with paths[k].open("rb") as fp:
            stats["sha256"]=hashlib.file_digest(fp,"sha256").hexdigest()

    summary[k]=stats

print("=== Step 92 checkpoint comparison ===")
print("Model | single/40 dual/120 triple/40 triple_covered/40 triple_short/40 old_dev/320 units/128 chat_no_call/16 both_orders/128")

for k,v in summary.items():
    print(k,*[a for a in v.values() if isinstance(a,int)])

print("=== Case 58 triple-target comparison ===")

for k in arms:
    b=rows[57][1][k]
    print("Case 58",k,
          "calls",len(b["trace"]),
          "strict",b["math63"]["strict"],
          "final",repr(b["turns"][-1][:100]))

print("=== Changes relative to on30 ===")

for k in names:
    v=summary[k]
    refstats=summary["on30"]
    print(k,{q:v[q]-refstats[q] for q in refstats if isinstance(refstats[q],int)})

(run/"summary.json").write_text(
    json.dumps(
        dict(
            baselines=list(base),
            results=summary,
            answers_sha256=sha
        ),
        allow_nan=False,
        indent=2
    )+"\n"
)

print("Answers SHA256",sha)
EVAL

(
  cd "$MIX91"
  sha256sum --strict --quiet -c SHA256SUMS
)

cd "$run"

sha256sum answers.jsonl summary.json eval.log | tee SHA256SUMS
sha256sum --strict -c SHA256SUMS

echo "STEP 92 COMPLETE | 584 inputs | 2920 new + 1168 reused | 0 updates" > DONE.tmp
echo 0 > exit.code
trap - EXIT
mv DONE.tmp DONE
cat DONE
echo "P16v results: $run"
P16V
'''

change("Step 85 inputs 584/584","Step 88 inputs 584/584")
change("  tail -60 eval.log","  tail -85 eval.log")

change(
    'here=$(cd "$(dirname "$0")" && pwd)',
    'here=$(cd "$(dirname "$0")" && pwd)\nsha256sum --strict --quiet -c "$here/scripts.sha256"'
)

body=s.split("<<'P16V'",1)[1].split("\n",1)[1].split("\nP16V\n",1)[0]

for script in (s,body):
    subprocess.run(
        ["bash","-n"],
        input=script,
        text=True,
        check=True
    )

code=body.split("<<'EVAL'",1)[1].split("\n",1)[1].split("\nEVAL\n",1)[0]

compile(code,"eval92","exec")

assert all(x not in code for x in (
    "torch.save(",
    ".half()",
    "do_sample=True",
    "opt.step(",
    "optimizer.step(",
    ".backward("
))

assert s.count("exec 9<")==1

with dest.open("x") as f:
    f.write(s)

print("Bash and Python syntax PASS | evaluation only")
