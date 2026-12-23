from pathlib import Path
import hashlib,subprocess,sys

p=(Path(__import__("os").environ["MINIMIND_LEGACY_SOURCE_ROOT"]) / 'agent65_4BLAv4gq/65-tool-sft-multicall640.sh').absolute()
assert p.is_file() and not p.is_symlink()
raw=p.read_bytes()
h=hashlib.sha256(raw).hexdigest()
assert h+"  "+str(p) in (p.parent/"scripts.sha256").read_text().splitlines()
print("Step 65 verified",h)
s=raw.decode()

def change(a,b,n=1):
    global s
    assert s.count(a)==n,(a,s.count(a))
    s=s.replace(a,b)

change("tool_sft_multicall640","tool_sft_replay1280",4)
change('git rev-parse HEAD > "$run/source.commit"',r'''(
  cd "$full"
  for x in full.jsonl full.meta.jsonl; do
    grep -Fx "$(sha256sum "$x")" SHA256SUMS || { echo "Check Step 60: $x" >&2; exit 1; }
  done
) > "$run/replay.sha256"
(cd "$full" && sha256sum --strict -c "$run/replay.sha256")
ref="$runs/tool_eval66_0302a05867e31897_ae5bed16a102/answers.jsonl"
echo "29859b1f57eeedf0e81a85496625f58a1a53058f7413fe0f96eae41898f55738  $ref" | sha256sum -c -
git rev-parse HEAD > "$run/source.commit"''')
change(' - "$data" <<',' - "$data" "$full" "$ref" <<')

change('Path("../multicall.jsonl").write_bytes(data)',r'''
import random,hashlib
full=Path(sys.argv[2])
held=[json.loads(line)[0][1] for line in open(sys.argv[3])]
assert len(held)==504 and len(set(held))==344
rng=random.Random(67)
groups={g for k in range(16) for g in rng.sample(range(k,256,16),5)}
rows=(full/"full.jsonl").read_bytes().splitlines()
meta=list(map(json.loads,(full/"full.meta.jsonl").open()))
assert len(rows)==len(meta)==3072
batch=list(zip(data.splitlines(),sample,strict=True))
cells=Counter()
for j,m in enumerate(meta):
    if m["group"] not in groups: continue
    if m["call"]:
        if m["call"]["name"]!="unit_converter": continue
        kind=m["call"]["arguments"]["from_unit"]
    else:
        a=m["answer"]
        kind=a.split()[-1] if " " in a else ("brackets" if a.startswith("(") else "other_math")
    cells[m["mode"],kind,m["prompt"].isascii(),tuple(m["order"])]+=1
    batch.append((rows[j],dict(m,full_row=j)))

for mode,size,count in (("copy",16,20),("tool",8,40)):
    vals=[v for k,v in cells.items() if k[0]==mode]
    assert len(vals)==size and set(vals)=={count},cells
assert Counter(m["group"] for _,m in batch[640:])=={g:8 for g in groups}
rng.shuffle(batch)
sample=[m for _,m in batch]
ids={m["id"] for m in sample}
assert len(sample)==1280 and len(ids)==960 and ids.isdisjoint(held)
assert len({(m["id"],tuple(m["order"])) for m in sample})==1280
with open("../mix.jsonl","xb") as f,open("../mix.meta.jsonl","x") as g:
    for row,m in batch:
        f.write(row+b"\n")
        print(json.dumps(m,ensure_ascii=False),file=g)
with open("../mix.sha256","x") as f:
    for name in ("mix.jsonl","mix.meta.jsonl"):
        h=hashlib.sha256((Path("..")/name).read_bytes()).hexdigest()
        print(h+"  "+name,file=f)
print("Replay1280 | math 640 | unit 320 | copy 320 | Step 66 ID overlap 0")
tokens=Counter()
''')

i=s.index("    assert len(spans)==2")
j=s.index('    stats["calls"]',i)
s=s[:i]+'''    m=sample[i]
    n=len(m["gold"]) if "gold" in m else int(bool(m["call"]))
    assert len(spans)==1+bool(n) and len(chat)==(4+n if n else 3),i
    assert spans[0][1].count("<tool_call>")==n,i
    assert all(t["role"]=="tool" for t in chat[3:-1]),i
    if "gold" not in m: assert chat[-1]["content"]==m["answer"],i
'''+s[j:]
change("    seen[i]+=1",'''    task="math"+str(n) if "gold" in m else ("unit" if n else "copy")
    tokens[task]+=768-gold.count(-100)
    seen[i]+=1''')
change("--data_path ../multicall.jsonl","--data_path ../mix.jsonl")
change("--accumulation_steps 4","--accumulation_steps 8")
change("--save_interval 160","--save_interval 320")
change("Counter(range(640))","Counter(range(1280))")
change('{"post":640,"eos":1280,"calls":1360}','{"post":1280,"eos":2240,"calls":1680}')
change("640 rows | 1280 assistant EOS | 1360 calls","1280 rows | 2240 assistant EOS | 1680 calls")
change('print("Peak allocated MiB"','print("Supervised tokens",dict(tokens))\nprint("Peak allocated MiB"')
change(r"/160\)",r"/320\)")
change("range(1,161)","range(1,321)")
change("range(0,160,40)","range(0,320,40)")
change("(0,160)","(0,320)")
change("160 microbatches","320 microbatches")
change("multicall.jsonl base.sha256","mix.jsonl mix.meta.jsonl mix.sha256 replay.sha256 base.sha256")
change('cmp "$data/train.jsonl" multicall.jsonl','''sha256sum --strict -c mix.sha256
(cd "$full" && sha256sum --strict -c "$run/replay.sha256")''')
change("STEP 65 MULTICALL640 SFT PASS","STEP 67 REPLAY1280 SFT PASS")
assert "--from_weight tool_sft_full3072 --from_resume 0" in s
assert "--batch_size 4 --accumulation_steps 8 --max_seq_len 768" in s
assert "--epochs 1 --learning_rate 5e-6 --seed 44" in s

def block(t):
    return s.split("<<'"+t+"'",1)[1].split("\n",1)[1].split("\n"+t+"\n",1)[0]
for code in (s,block("P16V")):
    subprocess.run(["bash","-n"],input=code,text=True,check=True)
for t in ("TRAIN","VERIFY"):
    compile(block(t),t,"exec")
with open(sys.argv[1],"x") as f: f.write(s)
print("Bash and Python syntax PASS")
