#!/usr/bin/env bash
set -euo pipefail
umask 077
: "${MINIMIND_REPLAY_ROOT:?Set MINIMIND_REPLAY_ROOT to an external replay directory}"
test -d "$MINIMIND_REPLAY_ROOT"
test ! -L "$MINIMIND_REPLAY_ROOT"
MM_REPLAY_STAGE_DIR="$(realpath "$MINIMIND_REPLAY_ROOT")/agent103a_jJhyTGbv"
test -d "$MM_REPLAY_STAGE_DIR"
test ! -L "$MM_REPLAY_STAGE_DIR"
export MM_REPLAY_STAGE_DIR
cd "$MM_REPLAY_STAGE_DIR"
echo "Historical replay: inputs and checkpoints must be prepared separately"
set -euo pipefail
umask 077
cd "$MM_REPLAY_STAGE_DIR"
bash -c 'bash -s' > smoke.log.tmp <<'P16V'
set -eu
if tmux has-session -t '=step103' 2>/dev/null; then
  {
    tmux set-option -t '=step103' mouse on
    tmux copy-mode -u -t '=step103:'
    tmux display-message -p -t '=step103:' 'prefix=#{prefix} mouse=#{mouse} mode=#{pane_mode} history=#{history_size}'
    tmux list-keys -T root WheelUpPane
  } >&2 || true
else
  echo "step103 closed, reading saved log" >&2
fi
cd "$HOME/minimind-runs/vllm103_ta5RWxD3"
test -s smoke.log
cat smoke.log
P16V
mv smoke.log.tmp smoke.log
python3 -IB - <<'PY'
import re
from pathlib import Path
s=Path("smoke.log").read_text(errors="replace")
lines=re.sub(r"\x1b\[[0-9;?]*[a-zA-Z]","",s).splitlines()
candidates=[i for i,t in enumerate(lines)
    if re.search(r"\b\w*(?:Error|Exception)(?::|$)|out of memory|undefined symbol|Killed|Segmentation fault|fatal error",t)
    and "Engine core initialization failed" not in t]
tb=[i for i,t in enumerate(lines) if "Traceback (most recent call last)" in t]
p=candidates[0] if candidates else (tb[-1]-1 if tb else len(lines)-1)
keep=set(range(max(0,p-5),min(len(lines),p+5)))
print("=== Step 103 | error context |",len(lines),"lines saved ===")
for i in sorted(keep|set(candidates[-4:])):
    print(i+1,lines[i][:360])
PY
