from pathlib import Path
import subprocess
import sys

src = (Path(__import__("os").environ["MINIMIND_LEGACY_SOURCE_ROOT"]) / 'ppo42_6fL3Dr5p/42-ppo-smoke4.sh')
dst = Path(sys.argv[1])

assert src.is_file() and not src.is_symlink()

s = src.read_text()

def change(a,b):
    global s
    if s.count(a) != 1:
        raise SystemExit("Check step 42 script: "+a)
    s = s.replace(a,b)

print("=== Generate PPO Pilot Dataset Selection ===")

i = s.index("sed -n '1p;1001p;")
j = s.index("nvidia-smi --query-gpu", i)

s = s[:i]+r'''
"$py" -IB - "$data/train.jsonl" <<'SAMPLE'
import random
import sys
import json
from pathlib import Path

rows = Path(sys.argv[1]).read_bytes().splitlines()

assert len(rows) == 18521

pool = [
    i for i in range(len(rows))
    if i not in (0,1000,5000,15000)
]

idx = random.Random(43).sample(pool,64)

assert len(set(idx)) == 64

Path("indices.json").write_text(json.dumps(idx))

Path("pilot.jsonl").write_bytes(
    b"\n".join(rows[i] for i in idx)+b"\n"
)

print("Original training prompts:",len(rows))
print("Training prompts:",len(idx))
print("Random seed: 43")
print("Smoke sample exclusion: PASS")
print("Dataset selection: PASS")
SAMPLE
'''+s[j:]

print("=== Configure PPO Pilot Parameters ===")

s = s.replace("ppo_smoke4","ppo_g256_pilot64")

s = s.replace("smoke.jsonl","pilot.jsonl")
s = s.replace("smoke.log","pilot.log")

s = s.replace("Smoke Test 4","Pilot 64 G256")
s = s.replace("Smoke Training","Pilot Training")
s = s.replace("Select Four","Select 64")
s = s.replace("PPO SMOKE 4 PASS","PPO PILOT 64 G256 PASS")

change("--max_gen_len 128","--max_gen_len 256")

change("--save_interval 4","--save_interval 64")

change("== (0, 4)","== (0, 64)")

change(
    "steps == {8} and epoch == 8",
    "steps == {128} and epoch == 128"
)

change(
    '"$ck" > SHA256SUMS',
    '"$ck" indices.json metrics.json > SHA256SUMS'
)

print("=== Configure PPO Training Metrics ===")

change("torch.cuda.reset_peak_memory_stats()",r'''from pathlib import Path
import json
import statistics

p = Path("train_ppo.py")

lines = p.read_text().splitlines(True)

matches = [
    i for i,x in enumerate(lines)
    if "Logger(" in x and "Epoch:[" in x
]

if len(matches) != 1:
    raise SystemExit("Review PPO logger")

for k in (
    "has_eos",
    "resp_lengths",
    "stop_ppo",
    "log_count",
    "reward_val",
    "approx_kl_val",
    "clipfrac_val",
    "critic_loss_val"
):
    assert k in p.read_text(), "Review PPO metric: "+k

i = matches[0]

indent = lines[i][:len(lines[i])-len(lines[i].lstrip())]

lines.insert(
    i,
    indent+"_observe(step, has_eos.item(), resp_lengths.item(), stop_ppo, log_count, reward_val, approx_kl_val, clipfrac_val, critic_loss_val)\n"
)

code = compile("".join(lines),str(p),"exec")

fields = (
    "step","eos","length","stop","updates",
    "reward","kl","clip","critic"
)

rows = []

def observe(*values):
    torch.cuda.synchronize()
    row = dict(zip(fields,values))
    row["time"] = time.monotonic()-t
    rows.append(row)

torch.cuda.reset_peak_memory_stats()''')

change('runpy.run_path(sys.argv[0], run_name="__main__")','''exec(code,dict(__name__="__main__",__file__=str(p.resolve()),_observe=observe))

    assert [r["step"] for r in rows] == list(range(1,65))

    Path("../metrics.json").write_text(
        json.dumps(rows,allow_nan=False,indent=2)
    )

    sec = (rows[-1]["time"]-rows[7]["time"])/56

    print("==========================================")
    print("       PPO G256 Performance")
    print("==========================================")

    print("Training prompts:",len(rows))
    print("Seconds/prompt (9-64):",round(sec,3))
    print("18521 prompts compute hours:",round(sec*18521/3600,2))

    print("=== Training Statistics ===")

    for k in ("reward","kl","clip","critic","length"):
        a = [r[k] for r in rows]
        print(k,"mean / max:",
              round(statistics.mean(a),5),
              round(max(a),5))

    print("=== Response Length Statistics ===")

    print("Completed with EOS:",
          sum(bool(r["eos"]) for r in rows))

    print("EOS at 256:",
          sum(r["eos"] and r["length"]==256 for r in rows))

    cut = sum(
        not r["eos"] and r["length"]==256
        for r in rows
    )

    print("256 without EOS:",cut,"/64",format(cut/64,".2%"))

    print("Short without EOS:",
          sum(not r["eos"] and r["length"]<256 for r in rows))

    print("=== PPO Update Statistics ===")

    print("KL stop steps:",
          [r["step"] for r in rows if r["stop"]])

    print("PPO minibatches:",
          sum(r["updates"] for r in rows))''')

print("=== Configure PPO Checkpoint Validation ===")

change('print("Actor and Critic checks PASS")','''import json

rows = json.loads(Path("metrics.json").read_text())

assert len(rows)==64

assert all(
    0<r["length"]<=256
    for r in rows
)

assert not any(
    r["stop"] for r in rows
), "Review KL stop steps"

assert all(
    r["updates"]==2 for r in rows
), "Review PPO iterations"

print("Actor and Critic checks PASS")''')

for key in (
    "--from_weight dpo_p16v_b2_01",
    "--from_resume 0",
    "--ppo_update_iters 2",
    "--save_weight ppo_g256_pilot64",
    "--data_path ../pilot.jsonl",
    "--max_gen_len 256",
    "--save_interval 64"
):
    assert key in s,key

assert "ppo_smoke4" not in s
assert "smoke.jsonl" not in s

print("=== Validate Generated Script ===")

remote = s.split("<<'P16V'",1)[1].split("\n",1)[1].rsplit("\nP16V",1)[0]

for code in (s,remote):
    subprocess.run(
        ["bash","-n"],
        input=code,
        text=True,
        check=True
    )

for name in ("SAMPLE","TRAIN","VERIFY"):
    code = remote.split(
        "<<'"+name+"'",1
    )[1].split(
        "\n",1
    )[1].split(
        "\n"+name,1
    )[0]

    compile(code,name,"exec")

    print("Python syntax PASS:",name)

with dst.open("x") as f:
    f.write(s)

dst.chmod(0o700)

print("Bash syntax: PASS")
print("Script:",dst)
print("PPO Pilot script generation: PASS")
