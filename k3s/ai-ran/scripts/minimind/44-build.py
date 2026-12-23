from pathlib import Path
import re
import subprocess
import sys

src = (Path(__import__("os").environ["MINIMIND_LEGACY_SOURCE_ROOT"]) / 'ppo43_LidrriJ6/43-ppo-pilot64-g256.sh')
dst = Path(sys.argv[1])

assert src.is_file() and not src.is_symlink()

s = src.read_text()

def change(a,b):
    global s
    if s.count(a) != 1:
        raise SystemExit("Review step 43: "+a)
    s = s.replace(a,b)

print("=== Configure PPO G384 ===")

s = s.replace("ppo_g256_pilot64","ppo_g384_pilot64")
s = s.replace("G256","G384")

change("--max_gen_len 256","--max_gen_len 384")

print("=== Configure Identical Training Samples ===")

i = s.index('"$py" -IB - "$data/train.jsonl"')
j = s.index("nvidia-smi --query-gpu",i)

s = s[:i]+r'''old="$runs/ppo_g256_pilot64_disgcgBJ"

echo "Previous pilot: $old"

(
  cd "$old"

  sha256sum --strict -c SHA256SUMS

  grep -Eq '  pilot\.jsonl$' SHA256SUMS
  grep -Eq '  indices\.json$' SHA256SUMS
)

cp "$old"/{pilot.jsonl,indices.json} .

cmp "$old/pilot.jsonl" pilot.jsonl
cmp "$old/indices.json" indices.json

test "$(wc -l < pilot.jsonl)" -eq 64

echo "Same 64 samples and order as G256: PASS"

'''+s[j:]

print("=== Configure Repetition Monitoring ===")

change(
    "_observe(step,",
    "_observe(resp_labels[0].tolist(), step,"
)

change(
    "def observe(*values):",
    "def observe(tokens, *values):"
)

change("rows.append(row)",'''assert 0 < row["length"] <= len(tokens)

    n = int(row["length"]) - int(row["eos"])

    seen = set()
    dup = total = 0

    for end in range(4,n+1):

        gram = tuple(tokens[end-4:end])

        if end > 256:
            total += 1
            dup += int(gram in seen)

        seen.add(gram)

    row.update(tail_dup=dup,tail_total=total)

    rows.append(row)''')

print("=== Configure Response Length Analysis ===")

i = s.index('print("Completed with EOS:')
j = s.index('print("KL stop steps:',i)

s = s[:i]+'''early = sum(
        bool(x["eos"]) and x["length"]<=256
        for x in rows
    )

    late = sum(
        bool(x["eos"]) and x["length"]>256
        for x in rows
    )

    cap = sum(
        not x["eos"] and x["length"]==384
        for x in rows
    )

    print("Completed with EOS:",early+late)
    print("EOS by 256:",early,"EOS 257-384:",late)
    print("384 without EOS:",cap,"/64",format(cap/64,".2%"))
    print("Short without EOS:",64-early-late-cap)

    dup = sum(x["tail_dup"] for x in rows)
    total = sum(x["tail_total"] for x in rows)

    print("Repeat4 ending at 257-384:",dup,"/",total,
          format(dup/total,".2%") if total else "N/A")

    print("=== PPO Update Statistics ===")

    '''+s[j:]

print("=== Configure Checkpoint Validation ===")

i = s.index("<<'VERIFY'")

tail,k = re.subn(
    r'(<=\s*)256\b',
    r'\g<1>384',
    s[i:]
)

assert k == 1, "Check length validation"

s = s[:i]+tail

for flag in (
    "--from_weight dpo_p16v_b2_01",
    "--from_resume 0",
    "--save_weight ppo_g384_pilot64",
    "--max_gen_len 384",
    "--ppo_update_iters 2",
    "--save_interval 64"
):
    assert flag in s,flag

assert s.count("ppo_g256_pilot64") == 1

print("=== Validate Generated Script ===")

remote = s.split("<<'P16V'",1)[1].split("\n",1)[1].rsplit("\nP16V",1)[0]

for code in (s,remote):
    subprocess.run(
        ["bash","-n"],
        input=code,
        text=True,
        check=True
    )

for key in ("TRAIN","VERIFY"):

    block = remote.split("<<'"+key+"'",1)[1].split("\n",1)[1].split("\n"+key,1)[0]

    compile(block,key,"exec")

    print("Python syntax PASS:",key)

with dst.open("x") as f:
    f.write(s)

dst.chmod(0o700)

print("Bash syntax: PASS")
print("Script:",dst)
print("PPO G384 script generation: PASS")
