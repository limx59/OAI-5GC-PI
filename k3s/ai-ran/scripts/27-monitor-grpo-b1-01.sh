#!/usr/bin/env bash
set -euo pipefail
umask 077
export PATH="$HOME/.local/bin:$PATH"
unset PYTHONOPTIMIZE
export LC_ALL=C

cd "$HOME/minimind-runs/grpo_b1_01"

ck="$HOME/minimind/checkpoints/grpo_p16v_b1_01_768_resume.pth"

while true; do
  printf '\033[H\033[2J'

  date '+GRPO G256    %F %T %Z    Ctrl+C to exit'

  state=ABSENT

  if tmux has-session -t '=mm-grpo-b1-01' 2>/dev/null; then
    state=ACTIVE
  fi

  echo "tmux: $state"
  echo "Log age: $(( $(date +%s) - $(stat -c %Y train.log) )) s"

  awk -F '[()]' '/^Epoch:/ {p=$2}
    END {
      if (split(p,a,"/")==2 && a[2]>0)
        printf "Progress: %s (%.2f%%)    Remaining: %d\n",p,100*a[1]/a[2],a[2]-a[1]
    }' train.log

  tail -n 3 train.log

  echo
  echo "GPU samples"

  if [[ -s gpu.csv ]]; then
    head -n 1 gpu.csv
    tail -n 2 gpu.csv
  fi

  echo

  if [[ -s "$ck" ]]; then
    stat -c 'Checkpoint: %s bytes    Modified: %y' "$ck"
  else
    echo "No checkpoint yet. First scheduled at step 256."
  fi

  if [[ -s exit.code ]]; then
    rc=$(cat exit.code)

    if [[ "$rc" == 0 && -s DONE ]]; then
      echo "GRPO COMPLETE: $(cat DONE)"
      exit 0
    fi

    echo "Check training log. Exit code: $rc"

    tail -n 15 train.log

    exit 1
  fi

  if [[ "$state" == ABSENT ]]; then
    echo "No tmux session or exit code. Check before restarting."
    exit 1
  fi

  sleep 10
done
