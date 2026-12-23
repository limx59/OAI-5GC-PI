#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C.UTF-8 CUDA_VISIBLE_DEVICES="" GIT_OPTIONAL_LOCKS=0
export HF_HUB_OFFLINE=1 HF_DATASETS_OFFLINE=1 GIT_NO_LAZY_FETCH=1
export PATH="$HOME/.local/bin:/usr/lib/wsl/lib:$PATH"
cd "$HOME/minimind"
runs="$HOME/minimind-runs"
prev="$runs/ppo_eval47_b6572d35d41e5782/reuse_973c5b2aad3c"
deps="$runs/reward_test_cOhZVVVG/deps"
py="$HOME/.venv-minimind-train/bin/python"
exec 9<"$runs/train.lock"
flock -sn 9 || { echo "Training lock busy"; exit 1; }

echo "=== Step 47 archive ==="
echo "18d7489052e5a548b710cc833b579f21b54ac25e9488b2224b1d4938f8c472a2  $prev/answers.jsonl" | sha256sum -c -
test "$(wc -l < "$prev/answers.jsonl")" -eq 975

echo "=== MiniMind source ==="
git log -1 --oneline
test "$(git rev-parse HEAD)" = 96de8920ad12d888fb5c1c8ab4a42065f4c2ed98
git ls-files -- '*agent*.py' '*tool*.py'
git diff --exit-code --name-only HEAD -- trainer model dataset/lm_dataset.py
git ls-files --error-unmatch trainer/train_agent.py
sha256sum trainer/train_agent.py dataset/lm_dataset.py

"$py" -IBu - "$deps" <<'PY'
import ast,sys,json,hashlib,re
from pathlib import Path
from importlib.util import find_spec
from importlib.metadata import version

sys.path[:0]=[sys.argv[1],str(Path.cwd()),str(Path.cwd()/"trainer")]
print("Python",sys.version.split()[0])
for pkg in ("torch","transformers","datasets"):
    print(pkg,version(pkg))

p=Path("trainer/train_agent.py")
s=p.read_text()
tree=ast.parse(s)
compile(tree,str(p),"exec")

print("=== Imports and entry points ===")
mods=set()

for x in ast.walk(tree):
    if isinstance(x,ast.Import):
        mods.update(y.name.split(".")[0] for y in x.names)
    if isinstance(x,ast.ImportFrom) and x.module and not x.level:
        mods.add(x.module.split(".")[0])

print("Imports",sorted(mods))
print("Not found, possibly optional",sorted(k for k in mods if find_spec(k) is None))
print("Definitions",[x.name for x in tree.body if hasattr(x,"name")])

print("=== CLI defaults ===")

for x in ast.walk(tree):
    if isinstance(x,ast.Call) and getattr(x.func,"attr","")=="add_argument" and x.args:
        opts={k.arg:ast.unparse(k.value) for k in x.keywords}
        print(ast.unparse(x.args[0]),opts.get("default",opts.get("action","-")),opts.get("choices",""))

print("=== Training paths and reward logic ===")

for i,line in enumerate(s.splitlines(),1):
    if re.search(r"Dataset\(|init_model\(|LMForRewardModel\(|lm_checkpoint\(|args\.from_weight|args\.data_path|calculate_rewards\(|parse_tool_calls\(",line):
        print(i,line.strip()[:180])

print("=== Local Agentic RL datasets ===")

for name in ("agent_rl.jsonl","agent_rl_math.jsonl"):
    p=Path("dataset")/name
    if not p.is_file():
        print(p,"MISSING")
        continue
    raw=p.read_bytes()
    lines=[v for v in raw.splitlines() if v.strip()]
    print(p,"rows",len(lines),"SHA256",hashlib.sha256(raw).hexdigest())
    if lines:
        print("First row fields",sorted(json.loads(lines[0]).keys()))

print("=== Chat template ===")

t=json.loads(Path("model/tokenizer_config.json").read_text()).get("chat_template","")
print({k:k in str(t) for k in ("tools","tool_calls","<tool_call>","<tool_response>")})
PY

echo "=== GPU and disk ==="
nvidia-smi --query-gpu=name,memory.total,memory.free,utilization.gpu --format=csv
df -h "$runs"
echo "STEP 48 STATIC INSPECTION COMPLETE"
