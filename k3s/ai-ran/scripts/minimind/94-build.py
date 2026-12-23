from pathlib import Path
import sys,hashlib,subprocess
p=(Path(__import__("os").environ["MINIMIND_LEGACY_SOURCE_ROOT"]) / 'agent88_XA5eI0hT/88-agentic-he-checkpoints.sh').absolute()
assert p.is_file() and not p.is_symlink() and not p.parent.is_symlink()
raw=p.read_bytes()
h=hashlib.sha256(raw).hexdigest()
assert h=="fd521921e8368f3a50d53056a7d304ed7a2022b46e40236895420f5aced66b69"
assert h+"  "+str(p) in (p.parent/"scripts.sha256").read_text().splitlines()
t=raw.decode().split("<<'P16V'",1)[1].split("\n",1)[1]
s=t[:t.index("export OLD85=")]+r'''
export OLD92="$runs/agent_eval92_6b815762db7cf9ba_703222edb6f6d2af"
export FULL="$runs/agent_full93_38d11894032dfc1d"
for dir in "$OLD92" "$FULL"; do
  [[ -s "$dir/DONE" && ! -L "$dir" ]]
  test "$(cat "$dir/exit.code")" = 0
done
verify93() (
  cd "$FULL"
  files=(out/mix_{1024,1280,128,1487,256,512,64,768,8}_fp32.pth plan.jsonl report.json rollouts.jsonl)
  for x in "${files[@]}"; do [[ -f "$x" && ! -L "$x" ]]; done
  sig=$(sha256sum "${files[@]}" | sha256sum | cut -c1-64)
  echo "Step 93 input digest: $sig"
  test "$sig" = a00928750b4410e48a537b05f39cab22d3b13e1d878145a7ed9e5ad94e5ea3db
)
verify93
sha256sum --strict -c - <<SUMS
5634a0ef80f7f4dced1365dac277bde8b4cac9d56e4d1236c12c938f3df6bb77  $OLD92/answers.jsonl
a329ecce54393e6245837813d7447b965212aa61f4fa0dd6f486a09973185f5e  $OLD92/summary.json
'''+t[t.index("  $v/cohort.jsonl")-64:t.index('run="$runs/agent_eval88_')]+r'''
run="$runs/agent_eval94_$1"
'''+t[t.index('[[ ! -L "$run" ]]'):t.index('root=Path(os.environ["HE87"])')]+r'''
root=Path(os.environ["FULL"])
base=("Replay1280","mix96")
src=Path(os.environ["OLD92"])/"answers.jsonl"
archive=[(c,{k:a[k] for k in base}) for c,a in map(json.loads,src.open())]
assert len(cases)==584 and [c for c,a in archive]==cases
rep=json.loads((root/"report.json").read_text())
assert rep["reference"]=="mix96" and rep["updates"]==len(rep["steps"])==1487
hist=Counter()
held={e for g in G.values() for e in g}
hits=0
with (root/"plan.jsonl").open() as plan,(root/"rollouts.jsonl").open() as logs:
    for i,(p,z) in enumerate(zip(map(json.loads,plan),map(json.loads,logs),strict=True)):
        assert p["line"]==z["line"] and list(p["gold"].items())==list(z["gold"].items())
        assert z["policy_step"]==i//8 and held.isdisjoint(z["gold"])
        assert [b["seed"] for b in z["draws"]]==list(range(9300000+4*i,9300004+4*i))
        hist[len(z["gold"])]+=1
        hits+=sum(b["reward"]==3 for b in z["draws"])
assert hist=={1:3792,2:2996,3:5105} and hits==rep["counts"]["strict"]==22156
print("Step 93 verified | 11893 groups | exact math expression overlap 0")
paths={f"full{n}":root/"out"/f"mix_{n}_fp32.pth" for n in (8,64,128,256,512,768,1024,1280,1487)}
names=tuple(paths)
arms=(*base,*names)
'''+t[t.index('assert torch.cuda.is_bf16_supported()'):t.index('print("Answers SHA256",sha)')]+r'''
three=[j for j in G if cases[j][0]=="multi3"]
show("Triple valid chain",three,valid_chain)
show("Triple final errors",three,lambda j,b:valid_chain(j,b) and not strict(j,b))
def metrics(k):
    def total(ids,fn):
        return sum(int(fn(j,rows[j][1][k])) for j in ids)
    return dict(single=total([j for j in G if cases[j][0]=="multi1"],strict),
        dual=total(dual,strict),triple=total(three,strict),
        covered=total(three,lambda j,b:all(b["math63"]["observed"])),
        short=total(three,lambda j,b:len(b["trace"])<3),
        old_dev=total(range(64,384),passed),both_orders=pairs(k))
stats={k:metrics(k) for k in arms}
print("=== Step 94 | single/40 dual/120 triple/40 covered/40 short/40 old_dev/320 both_orders/128 ===")
for k,v in stats.items(): print(k,*v.values())
(run/"summary.json").write_text(json.dumps(dict(results=stats,answers_sha256=sha),indent=2)+"\n")
print("Answers SHA256",sha)
EVAL
verify93
cd "$run"
sha256sum answers.jsonl summary.json eval.log | tee SHA256SUMS
sha256sum --strict -c SHA256SUMS
echo "STEP 94 COMPLETE | 584 inputs | 5256 new + 1168 reused | 0 updates" > DONE.tmp
echo 0 > exit.code
trap - EXIT
mv DONE.tmp DONE
cat DONE
echo "P16v results: $run"
'''
s=s.replace("Step 85 inputs","Step 92 inputs").replace("tail -60","tail -90")
assert s.count("flock -n 9")==1 and "do_sample=False" in s
assert not any(k in s for k in ("torch.save(",".step()",".half()","do_sample=True"))
compile(s.split("<<'EVAL'",1)[1].split("\n",1)[1].split("\nEVAL\n",1)[0],"eval94","exec")
subprocess.run(["bash","-n"],input=s,text=True,check=True)
Path(sys.argv[1]).write_text(s)
print("Step 88 verified | Bash and Python syntax PASS | inference only")
