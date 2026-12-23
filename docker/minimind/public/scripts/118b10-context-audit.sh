#!/usr/bin/env bash
set -euo pipefail
umask 077

cd "$(dirname "$(realpath "$0")")/.."

python3 -IBu - <<'PY'
import hashlib
import stat
from pathlib import Path

expected = {
    "model/Dockerfile": "46ad5171142e8022cb3f89a8d570d0c234e3fb399246b29450bbefadcd67cfdf",
    "model/.dockerignore": "0ea30e93121841f1a8fae82e00383d88725dd9e9d3169d7142e1334b2be0c22a",
    "model/payload/SHA256SUMS": "2c7f3afce22ef6ab832ba64654fb6874efca7cd897d558be359c8a3a15e59080",
    "model/payload/config.json": "ebe05015c8154ac7aa13d0bd9c11e9301252c6493133710753f7a9aea6c906ca",
    "model/payload/generation_config.json": "90a693be3b4d0a8e517b718d4379cf46321fdf0d8ecdbcf8b12955e395952330",
    "model/payload/tokenizer.json": "71f32c68cf63a15355a8fc171b7594b3d41870fe0ddb54fc6aefa55f73a4a668",
    "model/payload/tokenizer_config.json": "04ae7620b9cf93fd2d6fbf94936b0c3c4be65f30cd6ef6fa8741baac986525d1",
    "model/payload/special_tokens_map.json": "f85ecedc16cf0083242e21ac2ef23ac613153b71240c7d2ab61de24f085d2db9",
    "model/payload/chat_template.jinja": "97c6a9ef3f8d35044f435bb7773f1af160a7328ab6e8d2e9d67702941320a711",
    "inference/Dockerfile": "0ef26d9240ed943ab2537d85c9f4e19a7cd8c88ad629dcf932cb186802b3b60c",
    "inference/.dockerignore": "cf7476889f0de667a169dde9030ff71b24ab824bcd0f0172739942f4dc65e2cc",
    "inference/requirements.txt": "2f8415cd51cd20d161199f4e96e22d524fb2e83e4e4dfdafdd0aec8ece19e3d4",
    "inference/serve.py": "5716077d6f8f6f1712025b740efc78d8c7faa25a799f2061e48b9250ad43ce97",
    "agent/Dockerfile": "ec577a02d6714f253459dcc03a88de130097841b7f766a3cc7fc73dc37e931f3",
    "agent/.dockerignore": "832709827773a489371113f5784a3a2fb358f32a1659974a73214909d56c2d23",
    "agent/agent.py": "39899457520f884044e6a01181e74c739d7fab32a8552a9bc2ec5002170193c1",
    "agent/prompt.json": "ee6d0c42bec2a178215f425cfbf4b51026b154864ed3c03fc5ad0e30cb457f2a",
}

originals = {
    "../model-image/Dockerfile": "bfc474ba4909c414b30f790dccb25f5b346eaa5ea7446db45991ca34255fcbed",
    "../inference/Dockerfile.gpu": "14c28448c247754cfc67af3cb0a88f006f3f8df27e51cbe3e90cdd7f243548f7",
    "../inference/serve.py": "142e88c8dcc0fc12a3faa5ff9ff9f4c1f9ea1b419e2afdb87fe5c6b56997de2c",
    "../agent/agent.py": "e2e4f89f4285106523a00411a324005aa1f039819594a435acf916308abd1518",
    "../agent/full1280/agent.py": expected["agent/agent.py"],
    "../agent/full1280/prompt.json": expected["agent/prompt.json"],
}

def require(ok, msg):
    if not ok:
        raise SystemExit("STOP | " + msg)

def digest(p):
    with p.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()

actual = set()
directories = set()

for component in ("model", "inference", "agent"):
    root = Path(component)

    require(root.is_dir() and not root.is_symlink(),
            "Invalid context " + component)

    for p in root.rglob("*"):
        mode = p.lstat().st_mode

        require(not stat.S_ISLNK(mode),
                "Symbolic link rejected " + str(p))

        if stat.S_ISDIR(mode):
            directories.add(p.as_posix())
        elif stat.S_ISREG(mode):
            actual.add(p.as_posix())
        else:
            raise SystemExit("STOP | Special file " + str(p))

require(directories == {"model/payload"},
        "Unexpected directory structure")

require(actual == set(expected),
        "Context file mismatch: " + str(sorted(actual ^ set(expected))))

print("Exact context allowlist PASS | 17 files")

total = 0

for name, h in sorted(expected.items()):
    p = Path(name)

    require(digest(p) == h, "Checksum mismatch " + name)

    total += p.stat().st_size
    print("Verified", name)

print("Public context checksums PASS | 17/17")

for name, h in originals.items():
    p = Path(name)

    require(p.is_file() and not p.is_symlink(),
            "Invalid original " + name)

    require(digest(p) == h,
            "Original checksum mismatch " + name)

    print("Original preserved", name)

print("Original baseline checksums PASS | 6/6")

dst = Path("docs/build-context.SHA256SUMS")

require(dst.parent.is_dir() and not dst.parent.is_symlink(),
        "Invalid audit directory")

require(not dst.exists() and not dst.is_symlink(),
        "Existing audit manifest preserved")

data = "".join(
    h + "  " + name + "\n"
    for name, h in sorted(expected.items())
)

with dst.open("x") as f:
    f.write(data)

require(dst.read_text() == data, "Audit manifest mismatch")

print("Total context files:", len(actual))
print("Total context bytes:", total)
print("Audit manifest SHA256:", digest(dst))
print("STEP 118b.10 PASS | 3 contexts verified | no weight files")
PY

sha256sum --strict -c docs/build-context.SHA256SUMS

echo "STEP 118b PASS | all public build contexts ready"
