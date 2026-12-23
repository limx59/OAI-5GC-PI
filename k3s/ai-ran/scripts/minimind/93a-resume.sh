#!/usr/bin/env bash
set -euo pipefail
umask 077
: "${MINIMIND_REPLAY_ROOT:?Set MINIMIND_REPLAY_ROOT to an external replay directory}"
test -d "$MINIMIND_REPLAY_ROOT"
test ! -L "$MINIMIND_REPLAY_ROOT"
MM_REPLAY_STAGE_DIR="$(realpath "$MINIMIND_REPLAY_ROOT")/agent93a_DpuML3er"
test -d "$MM_REPLAY_STAGE_DIR"
test ! -L "$MM_REPLAY_STAGE_DIR"
export MM_REPLAY_STAGE_DIR
cd "$MM_REPLAY_STAGE_DIR"
echo "Historical replay: inputs and checkpoints must be prepared separately"
set -euo pipefail
umask 077
here=$MM_REPLAY_STAGE_DIR
src="$here/../agent93_N4ASyEDP/93-agentic-full-math.sh"
echo "38d11894032dfc1d08594de672d3e0e65c583450361731ce829766a74f91149d  $src" | sha256sum --strict -c -
remote=$(cat <<'WSL'
set -eu
umask 077
cd "$HOME/minimind-runs/agent_full93_38d11894032dfc1d"
job=$(mktemp -d "$PWD/resume_XXXXXXXX")
echo "P16v console: $job/console.log"
cat > "$job/train.sh"
echo "c9bfcfdfbac6fa23f32e333daeaa5ff0f826809a2c25563d428bfd91e989cf06  $job/train.sh" | sha256sum --strict -c -
bash -n "$job/train.sh"
if [ -s DONE ]; then
  cat DONE
  exit 0
fi
"$HOME/.venv-minimind-train/bin/python" -IB - <<'PY'
import hashlib,json
from pathlib import Path
z=json.loads(Path("resume.json").read_text())
n=z["step"]
assert 568<=n<=1487 and (n%8==0 or n==1487)
p=Path(f"state{(n+7)//8%2}.pth")
with p.open("rb") as f:
    assert hashlib.file_digest(f,"sha256").hexdigest()==z["sha"]
if n==568:
    assert z["sha"]=="cd69ce5b885dbae430c9c0d7f22c35c7c8772f4fa63848722ac35ed2f7c81c81"
print("Verified checkpoint",n,p)
PY
cd "$job"
cat > start.sh <<'RUN'
umask 077
exec </dev/null >>console.log 2>&1
echo "$$" > pid
bash train.sh 38d11894032dfc1d
rc=$?
echo "$rc" > status
echo "Worker exit: $rc"
exit "$rc"
RUN
if command -v tmux >/dev/null 2>&1; then
  tmux new-session -d -s step93 -c "$job" 'exec bash start.sh'
  echo "P16v tmux: step93"
else
  nohup setsid bash start.sh </dev/null >>console.log 2>&1 &
  echo "P16v nohup + setsid"
fi
for i in $(seq 1 50); do
  [ -s pid ] && break
  sleep 0.2
done
test -s pid || { cat console.log; exit 1; }
echo "P16v worker PID: $(cat pid)"
tail -n +1 -f --pid="$(cat pid)" console.log
exit "$(cat status)"
WSL
)
sed '1,7d;$d' "$src" | bash -c "$remote" 2>&1 | tee -a "$here/resume.log"
