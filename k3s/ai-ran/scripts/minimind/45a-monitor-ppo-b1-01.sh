#!/usr/bin/env bash
set -euo pipefail
umask 077
: "${MINIMIND_REPLAY_ROOT:?Set MINIMIND_REPLAY_ROOT to an external replay directory}"
test -d "$MINIMIND_REPLAY_ROOT"
test ! -L "$MINIMIND_REPLAY_ROOT"
MM_REPLAY_STAGE_DIR="$(realpath "$MINIMIND_REPLAY_ROOT")/ppo45a_gX3wKnuc"
test -d "$MM_REPLAY_STAGE_DIR"
test ! -L "$MM_REPLAY_STAGE_DIR"
export MM_REPLAY_STAGE_DIR
cd "$MM_REPLAY_STAGE_DIR"
echo "Historical replay: inputs and checkpoints must be prepared separately"
set -euo pipefail
umask 077

here=$MM_REPLAY_STAGE_DIR

trap 'echo "Monitor: bash $here/45a-monitor-ppo-b1-01.sh"' EXIT

bash -c 'python3 -IBu -' <<'PY' |
import os
import json
import time
import subprocess as sp

from pathlib import Path
from collections import deque
from statistics import mean

os.chdir(Path.home()/"minimind-runs/ppo_b1_01")

ck = Path("checkpoints/ppo_p16v_b1_01_768_resume.pth")

total = 18521

rows = deque(maxlen=101)

step = updates = stops = pos = 0

def stamp(t):
    return time.strftime(
        "%Y-%m-%d %H:%M:%S %Z",
        time.localtime(t)
    )

def read(name):
    p = Path(name)
    return p.read_text().strip() if p.is_file() else ""

while True:

    active = sp.run(
        ["tmux","has-session","-t","=mm-ppo-b1-01"],
        stderr=sp.DEVNULL
    ).returncode == 0

    rc = read("exit.code")

    if Path("metrics.jsonl").is_file():

        with open("metrics.jsonl","rb") as fp:

            fp.seek(pos)

            while True:

                line = fp.readline()

                if not line.endswith(b"\n"):
                    break

                x = json.loads(line)

                if x["step"] != step+1:
                    raise SystemExit(
                        "Review metrics sequence after step "+str(step)
                    )

                rows.append(x)

                step = x["step"]
                updates += x["updates"]
                stops += int(x["stop"])

                pos = fp.tell()

    now = time.time()

    print("PPO G256 |",stamp(now),"| Ctrl+C to exit monitor")
    print("="*72)

    print("tmux:", "ACTIVE" if active else "ABSENT",
          "| Exit:",rc or "pending")

    print(f"Progress: {step}/{total} ({step/total:.2%}) | Remaining: {total-step}")

    print("Optimizer steps per model:",updates,
          "| KL stops:",stops)

    if rows:

        age = now-rows[-1]["time"]

        print(f"Last metric: {age:.0f}s ago")

        if step==total and not rc:

            print("Final step logged. Waiting for checkpoint and verification.")

        elif active and age>180:

            print("WARNING: no new metrics for over 180s")

        elif step<total and active and len(rows)>=21:

            sec = (
                rows[-1]["time"]-rows[0]["time"]
            )/(len(rows)-1)

            if sec>0:

                left = max(0,sec*(total-step)-age)

                print(f"Speed: {sec:.3f}s/step")
                print(f"Estimated remaining: {left/3600:.2f} hours")
                print("Estimated finish:",stamp(now+left))

        window = list(rows)[-100:]

        print()
        print("=== Rolling Training Statistics ===")
        print("Recent steps:",len(window))

        for key in ("reward","kl","clip","critic","length"):

            print(f"{key:12s} {mean(x[key] for x in window):.5f}")

        eos = sum(bool(x["eos"]) for x in window)

        cap = sum(
            not x["eos"] and x["length"]==256
            for x in window
        )

        print()
        print("=== Response Statistics ===")

        print(f"Completed EOS: {eos}/{len(window)} ({eos/len(window):.2%})")

        print(f"Truncated: {cap}/{len(window)} ({cap/len(window):.2%})")

    print()
    print("=== Checkpoint ===")

    if ck.is_file():

        st = ck.stat()

        print(f"Size: {st.st_size/2**20:.1f} MiB")
        print("Modified:",stamp(st.st_mtime))

    else:

        print(
            "First checkpoint scheduled at step 256"
            if step<256
            else "Checkpoint not visible yet"
        )

    if Path("gpu.csv").is_file():

        print()
        print("=== GPU Monitoring ===")
        print("Time, Memory, Utilization, Temperature, Power")

        sp.run(["tail","-n","2","gpu.csv"])

    print()
    print("=== Latest Training Logs ===")

    sp.run([
        "tail","-n",
        "10" if rc or not active else "2",
        "train.log"
    ])

    print("="*72)

    if rc or not active:

        done = read("DONE")

        if (
            rc=="0"
            and done
            and step==total
            and "FULL PPO TRAINING PASS" in read("train.log").splitlines()
        ):
            print("PPO COMPLETE:",done)
            break

        raise SystemExit(
            "REVIEW: missing completion evidence or nonzero exit. Check train.log."
        )

    time.sleep(15)
PY
tee -a "$here/monitor.log" | sed -u '/^PPO G256/s/^/\x1b[H\x1b[J/'
