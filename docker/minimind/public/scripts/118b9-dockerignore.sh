#!/usr/bin/env bash
set -euo pipefail
umask 077

cd "$(dirname "$(realpath "$0")")/.."

python3 -IBu - <<'PY'
import hashlib
from pathlib import Path

contexts = {
    "model": [
        "Dockerfile",
        ".dockerignore",
        "payload/",
        "payload/config.json",
        "payload/generation_config.json",
        "payload/tokenizer.json",
        "payload/tokenizer_config.json",
        "payload/special_tokens_map.json",
        "payload/chat_template.jinja",
        "payload/SHA256SUMS",
    ],
    "inference": [
        "Dockerfile",
        ".dockerignore",
        "requirements.txt",
        "serve.py",
    ],
    "agent": [
        "Dockerfile",
        ".dockerignore",
        "agent.py",
        "prompt.json",
    ],
}

def require(ok, msg):
    if not ok:
        raise SystemExit("STOP | " + msg)

for name, entries in contexts.items():
    root = Path(name)
    dst = root / ".dockerignore"

    require(root.is_dir() and not root.is_symlink(),
            "Invalid context " + name)

    require(not dst.exists() and not dst.is_symlink(),
            "Existing file preserved " + str(dst))

    for entry in entries:
        if entry == ".dockerignore":
            continue

        p = root / entry

        require(not p.is_symlink(),
                "Symbolic link rejected " + str(p))

        if entry.endswith("/"):
            require(p.is_dir(), "Missing directory " + str(p))
        else:
            require(p.is_file(), "Missing file " + str(p))

    if name == "model":
        require(
            {p.name for p in (root / "payload").iterdir()} ==
            {Path(e).name for e in entries
             if e.startswith("payload/") and not e.endswith("/")},
            "Unexpected model payload contents"
        )

for name, entries in contexts.items():
    dst = Path(name) / ".dockerignore"

    lines = ["**"]

    for entry in entries:
        lines.append("!" + entry)

        if entry.endswith("/"):
            lines.append(entry + "**")

    data = "\n".join(lines) + "\n"

    with dst.open("x") as out:
        out.write(data)

    require(dst.read_text() == data,
            "Write mismatch " + str(dst))

    print("\n==========", dst, "==========")
    print(data, end="")
    print("SHA256:", hashlib.sha256(dst.read_bytes()).hexdigest())
    print("Allowlist PASS", name)

print("\nSTEP 118b.9 PASS | 3 isolated build context allowlists")
PY
