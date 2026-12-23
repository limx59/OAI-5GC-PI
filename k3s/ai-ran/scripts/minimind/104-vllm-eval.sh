#!/usr/bin/env bash
set -euo pipefail
umask 077
: "${MINIMIND_REPLAY_ROOT:?Set MINIMIND_REPLAY_ROOT to an external replay directory}"
test -d "$MINIMIND_REPLAY_ROOT"
test ! -L "$MINIMIND_REPLAY_ROOT"
MM_REPLAY_STAGE_DIR="$(realpath "$MINIMIND_REPLAY_ROOT")/agent104_KVhGJtY5"
test -d "$MM_REPLAY_STAGE_DIR"
test ! -L "$MM_REPLAY_STAGE_DIR"
export MM_REPLAY_STAGE_DIR
cd "$MM_REPLAY_STAGE_DIR"
echo "Historical replay: inputs and checkpoints must be prepared separately"
set -euo pipefail
umask 077
cd "$MM_REPLAY_STAGE_DIR"
sha256sum --strict -c scripts.sha256
h=$(sha256sum eval.sh | cut -c1-64)
remote=$(cat <<'REMOTE'
set -euo pipefail
umask 077
tag=${1:0:16}
s="step104_$tag"
j="$HOME/minimind-runs/vllm104_job_$tag"
[[ ! -L "$j" ]]
mkdir -p "$j"
cd "$j"
t=$(mktemp)
cat > "$t"
echo "$1  $t" | sha256sum --strict --quiet -c -
mv "$t" eval.sh
echo "P16v job: $j" >&2
if ! tmux has-session -t "=$s" 2>/dev/null; then
  cat > start.sh <<'RUN'
umask 077
bash eval.sh "$1" > console.log 2>&1
echo "$?" > status
RUN
  : > status
  tmux new-session -d -s "$s" -c "$j" "exec bash start.sh $tag"
fi
last=
while tmux has-session -t "=$s" 2>/dev/null; do
  line=$(grep -E '^(P16v run:|Step 97 inputs|Engine ready|Progress )' console.log 2>/dev/null | tail -1 || :)
  if [[ -n "$line" && "$line" != "$last" ]]; then echo "$line" >&2; last=$line; fi
  sleep 10
done
cat console.log
test -s status
exit "$(cat status)"
REMOTE
)
rc=0
bash -c \
  "bash -c $(printf '%q' "$remote") -- $h" < eval.sh > console.tmp || rc=$?
if [[ -s console.tmp ]]; then
  mv console.tmp console.log
  sha256sum console.log > console.sha256
  if ((rc)); then
    grep -Ei 'Error:|Exception:|failed|out of memory' console.log | head -8 | cut -c1-320 || true
    tail -12 console.log
  else
    grep -E '^(=== Step 104|HF1280 |vLLM1280 |Same turns|Changed |single gained|dual gained|triple gained|old gained|Answers SHA256|STEP 104|P16v results:)' console.log
  fi
fi
echo "Worker/SSH exit: $rc | Pi: $PWD"
exit "$rc"
