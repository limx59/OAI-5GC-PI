#!/usr/bin/env bash
set -euo pipefail
cd "$HOME/minimind-runs/ppo_b1_01"
date -Is
session=ABSENT
if tmux has-session -t '=mm-ppo-b1-01' 2>/dev/null; then session=ACTIVE; fi
rc=pending
if [[ -s exit.code ]]; then rc=$(cat exit.code); fi
echo "tmux=$session exit.code=$rc"
if [[ -f DONE ]]; then stat -c 'DONE %y' DONE; else echo "No DONE marker"; fi
if [[ -s metrics.jsonl ]]; then tail -n 1 metrics.jsonl; fi
tail -n 8 train.log

if [[ "$rc" == 0 && -f DONE ]]; then
  echo "PPO TRAINING COMPLETE"
  exec 9<../train.lock
  flock -sn 9 || { echo "Lock busy. Verification deferred."; exit 0; }
  for file in out/ppo_p16v_b1_01_768.pth checkpoints/ppo_p16v_b1_01_768_resume.pth; do
    test -s "$file" || { echo "Missing $file"; exit 1; }
    awk -v f="$file" -v a="$PWD/$file" '$2==f || $2=="./" f || $2==a' SHA256SUMS | sha256sum -c -
  done
  echo "PPO ARTIFACT SHA256 PASS"
elif [[ "$rc" != pending && "$rc" != 0 ]]; then
  echo "PPO FAILED"
elif [[ "$session" == ACTIVE && "$rc" == pending ]]; then
  echo "PPO SESSION ACTIVE"
else
  echo "PPO COMPLETION UNCONFIRMED"
fi
