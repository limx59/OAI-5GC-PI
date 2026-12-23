#!/usr/bin/env bash
set -euo pipefail
export CUDA_VISIBLE_DEVICES="" HF_HUB_OFFLINE=1 GIT_OPTIONAL_LOCKS=0
repo="$HOME/minimind"
runs="$HOME/minimind-runs"
run="$runs/ppo_b1_01"
data="$runs/grpo_split_01_m1yXFOWW"
base="$repo/out/dpo_p16v_b2_01_768.pth"
out=out/ppo_p16v_b1_01_768.pth
ck=checkpoints/ppo_p16v_b1_01_768_resume.pth
cd "$run"
exec 9<"$runs/train.lock"
flock -sn 9 || { echo "Training lock busy"; exit 1; }

echo "=== PPO verification ==="
test -f DONE
test "$(cat exit.code)" = 0
grep -Fx 'FULL PPO TRAINING PASS' train.log
test "$(cat source.commit)" = 96de8920ad12d888fb5c1c8ab4a42065f4c2ed98
test "$(git -C "$repo" rev-parse HEAD)" = "$(cat source.commit)"
git -C "$repo" diff --quiet HEAD -- model

for p in "$out" "$ck"; do
  sum=$(sha256sum "$p")
  echo "$sum"
  grep -Fxq "$sum" SHA256SUMS || { echo "Checksum mismatch: $p"; exit 1; }
done

echo '49b606d68b0fb5748245692c007908d6a7436354681c6cb79f1188236c5e5571  data.sha256' | sha256sum -c -

sha256sum metrics.jsonl
if grep -q '  metrics\.jsonl$' SHA256SUMS; then
  grep '  metrics\.jsonl$' SHA256SUMS | sha256sum -c -
fi

echo "33bd21c127388d32bc20c2071c9055d0d64a68b1bebfcc2e2d4a5dbb87249cc8  $base" | sha256sum -c -

(cd "$data" && sha256sum --strict -c "$run/data.sha256")

"$HOME/.venv-minimind-train/bin/python" -IBu - "$repo" "$base" "$out" "$ck" <<'PY'
import json, math, sys, torch
from statistics import mean
sys.path.insert(0, sys.argv[1])
from model.model_minimind import MiniMindConfig, MiniMindForCausalLM

torch.set_num_threads(4)

def check(ok, reason):
    if not ok:
        raise SystemExit("REVIEW: " + str(reason))

with open("metrics.jsonl") as f:
    rows = [json.loads(s) for s in f if s.strip()]

n = len(rows)
check(n == 18521, ("records", n))

for i, x in enumerate(rows, 1):
    check(x["step"] == i and x["updates"] in (0,1,2), ("step", i))
    check(1 <= x["length"] <= 256, ("length", i))
    check(all(math.isfinite(x[k]) for k in ("reward","kl","clip","critic","time")), ("metrics", i))

updates = sum(x["updates"] for x in rows)
eos = sum(x["eos"] for x in rows)
cap = sum(not x["eos"] and x["length"] == 256 for x in rows)

print("Steps", n, "Updates per model", updates, "KL stops", sum(x["stop"] for x in rows))
print("EOS", eos, "Capped without EOS", cap, f"({cap/n:.2%})", "Other non-EOS", n-eos-cap)

for k in ("reward","kl","clip","critic","length"):
    print(k, "mean", round(mean(x[k] for x in rows),6))

def load(path):
    return torch.load(path, map_location="cpu", weights_only=True, mmap=True)

base, out, ck = map(load, sys.argv[2:])

check(ck["epoch"] == 0 and ck["step"] == n, "checkpoint position")
check(base.keys() == out.keys() == ck["model"].keys(), "actor keys")

for prefix, size in [("",91), ("critic_",93)]:
    name = "Critic" if prefix else "Actor"
    weights = ck[prefix+"model"]
    state = ck[prefix+"optimizer"]["state"]
    sched = ck[prefix+"scheduler"]["last_epoch"]
    steps = {float(v["step"]) for v in state.values()}

    print(name, "tensors", len(weights), "optimizer", steps, "scheduler", sched)

    check(len(weights) == size and updates > 0 and steps == {updates} and sched == updates, name)

    for k, v in weights.items():
        check(torch.isfinite(v).all(), (name,k))

    for v in state.values():
        for k,t in v.items():
            if torch.is_tensor(t):
                check(torch.isfinite(t).all(), (name,"optimizer",k))

for k,v in out.items():
    check(v.dtype == torch.float16 and torch.isfinite(v).all(), k)
    check(torch.equal(v,ck["model"][k].half()), ("export",k))

changed = sum(not torch.equal(v,base[k]) for k,v in out.items())

print("Changed FP16 tensors vs DPO", changed)
check(changed > 0, "unchanged actor")

cfg = MiniMindConfig(hidden_size=768, num_hidden_layers=8, use_moe=False)
model = MiniMindForCausalLM(cfg).eval()
model.load_state_dict(out, strict=True)

with torch.inference_mode():
    z = model(torch.tensor([[1968,294]])).logits

print("CPU logits",tuple(z.shape))

check(tuple(z.shape) == (1,2,6400) and torch.isfinite(z).all(), "CPU inference")

print("STEP 46 PPO VERIFICATION PASS")
PY
