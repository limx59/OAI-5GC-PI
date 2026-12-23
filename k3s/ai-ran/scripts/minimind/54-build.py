from pathlib import Path
import sys,subprocess,hashlib

src=(Path(__import__("os").environ["MINIMIND_LEGACY_SOURCE_ROOT"]) / 'agent53_6hcItJ0k/53-tool-sft-smoke80.sh')
dst=Path(sys.argv[1])
assert src.is_file() and not src.is_symlink()
raw=src.read_bytes()
print("Step 53 SHA256",hashlib.sha256(raw).hexdigest())
s=raw.decode()

def change(a,b,n=1):
    global s
    if s.count(a)!=n:
        raise SystemExit(f"Review step 53: {a!r} expected {n}, found {s.count(a)}")
    s=s.replace(a,b)

change("tool_sft_smoke80","tool_sft_pilot640",4)
change("smoke.jsonl","pilot.jsonl",3)
change("range(8)","range(8,72)",2)
change("==80","==640",2)
change("==40","==320")
change("set(counts.values())=={16}","set(counts.values())=={128}")
change("80 rows | 40 pairs | 8 groups","640 rows | 320 pairs | 64 groups")
change("--save_interval 20","--save_interval 160")
change("range(80)","range(640)")
change('{"post":80,"eos":144}','{"post":640,"eos":1152}')
change("80 rows | 144 assistant EOS","640 rows | 1152 assistant EOS")
change(r"/20\)",r"/160\)")
change("range(1,21)","range(1,161)")
change("(0,20)","(0,160)")
change('for s in states}=={5}','for s in states}=={40}')
change("20 microbatches | 5 optimizer updates","160 microbatches | 40 optimizer updates")
change("STEP 53 TOOL SFT SMOKE PASS","STEP 54 TOOL SFT PILOT PASS")

change("sample=[meta[i] for i in ids]",'''sample=[meta[i] for i in ids]
old=json.loads((d.parent/"tool_sft_smoke80_PRTMp3wo/indices.json").read_text())
assert len(old)==80 and set(old)=={i for i,m in enumerate(meta) if m["group"] in range(8)}
assert not set(old).intersection(ids)
dev=list(map(json.loads,(d/"dev.meta.jsonl").open()))
assert len(dev)==320
for key in ("group","id"):
    assert not {m[key] for m in sample}.intersection(m[key] for m in dev)
print("Smoke index overlap 0 | Dev group and prompt overlap 0")''')

change('print("Mean loss",', '''for i in range(0,160,40):
    print(f"Steps {i+1}-{i+40} mean loss {sum(loss[i:i+40])/40:.6f}")
print("Mean loss",''')

change('sha256sum "$out" "$ck" pilot.jsonl',
       'sha256sum "$out" "$ck"\nsha256sum "$out" "$ck" pilot.jsonl')

for flag in [
    "--from_weight sft_p16v_b4_02 --from_resume 0",
    "--batch_size 4 --accumulation_steps 4 --max_seq_len 512",
    "--epochs 1 --learning_rate 5e-6 --seed 44 --num_workers 0",
    "remove_empty_think=False",
    'data="$runs/tool_sft_data_01_Hgc4M6KY"'
]:
    assert s.count(flag)==1,flag

def block(tag):
    return s.split("<<'"+tag+"'",1)[1].split("\n",1)[1].split("\n"+tag+"\n",1)[0]+"\n"

for code in (s,block("P16V")):
    subprocess.run(["bash","-n"],input=code,text=True,check=True)

for tag in ("TRAIN","VERIFY"):
    compile(block(tag),tag,"exec")
    print("Python syntax PASS",tag)

with dst.open("x") as f:
    f.write(s)

dst.chmod(0o700)

print("Bash syntax PASS")
print("Pilot script:",dst)
