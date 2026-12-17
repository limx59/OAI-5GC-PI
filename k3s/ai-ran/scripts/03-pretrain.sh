#!/usr/bin/env bash
set -euo pipefail
umask 077
export PATH="$HOME/.local/bin:$PATH"
unset PYTHONOPTIMIZE
repo="$HOME/minimind"
runs="$HOME/minimind-runs"
py="$HOME/.venv-minimind-train/bin/python"

dir=$(cd "$(dirname "$0")" && pwd)

d="$runs/full_b4_01"

name=pretrain_p16v_b4_01

w="$repo/out/${name}_768.pth"

ck="$repo/checkpoints/${name}_768_resume.pth"

mkdir -p "$d"

if [[ ${1:-} != --worker ]]; then
    tmux new-session -d -s mm-b4-01 bash "$(realpath "$0")" --worker "$@"
    echo "$d/train.log"
    exit 0
fi

shift

exec >>"$d/train.log" 2>&1

exec 9>>"$runs/train.lock"

flock -n 9 || {
    echo "Training lock busy"
    exit 1
}

exec 8>>"$d/lock"

flock -n 8

test ! -e "$d/DONE"

gpu=
resume=0

if [[ ${1:-} == --resume ]]; then
    test -s "$ck"
    resume=1
else
    test "$#" = 0

    for p in "$w" "$ck" "$repo/checkpoints/${name}_768.pth"; do
        [[ ! -e "$p" && ! -L "$p" ]] || {
            echo "Exists: $p"
            exit 1
        }
    done
fi

trap 'echo $? > "$d/exit.code"; if [[ -n ${gpu:-} ]]; then kill "$gpu" 2>/dev/null || true; fi' EXIT

cd "$repo/trainer"

echo "6dd6716c84ab36897bdbfc7f88e04f4441c48c1ab7ecee88ce0b0e7d4685560c  ../dataset/pretrain_t2t_mini.jsonl" |
    sha256sum -c -

nvidia-smi \
    --query-gpu=timestamp,memory.used,utilization.gpu,temperature.gpu,power.draw \
    --format=csv \
    -l 10 >>"$d/gpu.csv" 8>&- 9>&- &

gpu=$!

"$py" -u train_pretrain.py \
    --data_path ../dataset/pretrain_t2t_mini.jsonl \
    --device cuda:0 \
    --dtype bfloat16 \
    --epochs 1 \
    --hidden_size 768 \
    --num_hidden_layers 8 \
    --use_moe 0 \
    --batch_size 4 \
    --accumulation_steps 4 \
    --max_seq_len 768 \
    --learning_rate 5e-4 \
    --num_workers 0 \
    --use_compile 0 \
    --from_weight none \
    --from_resume "$resume" \
    --save_dir ../out \
    --save_weight "$name" \
    --log_interval 100 \
    --save_interval 4096

flock -u 9

bash "$dir/05-verify-pretrain.sh"

sha256sum "$w" "$ck" > "$d/SHA256SUMS"

date -Is > "$d/DONE"

echo "PRETRAIN PASS"
