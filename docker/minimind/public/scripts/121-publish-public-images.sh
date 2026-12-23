#!/usr/bin/env bash
set -euo pipefail
umask 077
ulimit -c 0

cd "$(dirname "$(realpath "$0")")/.."

unset DOCKER_CONTEXT DOCKER_TLS_VERIFY DOCKER_CERT_PATH
unset BUILDX_BUILDER BUILDKIT_HOST

export DOCKER_HOST=unix:///var/run/docker.sock
export LC_ALL=C.UTF-8

j=$(mktemp -d "$HOME/minimind-runs/public121_XXXXXXXX")

echo "Publish directory: $j"
echo "Publish log: $j/publish.log"

trap 'rc=$?; echo "$rc" > "$j/exit.code"; echo "Worker exit: $rc | $j"' EXIT

exec 9>>"$HOME/minimind-runs/.public121.lock"

flock -n 9 || {
    echo "STOP | Publish already running"
    exit 1
}

python3 -IBu - "$j" <<'PY' 2>&1 | tee -a "$j/publish.log"
import hashlib
import http.client
import json
import os
import subprocess
import sys
import time
import urllib.parse

from datetime import datetime, timezone
from pathlib import Path

WORK = Path(sys.argv[1])

LOCAL = "minimind-public-local"
REPO = "limx59/oai-ai-minimind-public"
PUBLIC = "docker.io/" + REPO

PINS = {
    "model-weightless-v1":
        "sha256:9debc02a582c818f1f89e5e341ae1bf6dd920d4963e97dd7b0b25c4997fd63d3",

    "agent-weightless-v1":
        "sha256:7be6e7a8751137183196a0043a52dea51f3b2d462026e1b11a90caa4abbc9dda",

    "inference-gpu-nvidia-cu132-weightless-v1":
        "sha256:9980c6827ddce39e8963c3471b4519478849a2426d4aaa073ae1b211defdb28b",
}

PRIVATE = {
    "limx59/minimind:agent-full1280":
        "sha256:fa73ff27139aa96eabb9dde9a6a42d1344de880b6641a8850f15580e696f53f9",

    "limx59/minimind:full1280-gpu-nvidia-cu132":
        "sha256:381c23b79b73821014c8ab06b15837edef71421b40191f223468a8401671fc6e",
}

ACCEPT = ", ".join((
    "application/vnd.oci.image.index.v1+json",
    "application/vnd.docker.distribution.manifest.list.v2+json",
    "application/vnd.oci.image.manifest.v1+json",
    "application/vnd.docker.distribution.manifest.v2+json",
))

HUB = "hub.docker.com"
REGISTRY = "registry-1.docker.io"
AUTH = "auth.docker.io"

E2E = (
    Path.home()
    / "minimind-runs/public120b_OBx0x1oX"
)

AUDIT = (
    Path.home()
    / "minimind-runs/public119a_H9sJLi6w/final-audit.json"
)

STATUS = {
    "repository": PUBLIC,
    "manual_release_authorization": True,
    "automated_audit_status": "HOLD",
    "historical_unresolved_findings": 3905,
    "hard_blocks": 0,
    "e2e_status": "PASS",
    "images": {},
    "release_complete": False,
}

def require(ok, msg):
    if not ok:
        raise RuntimeError(msg)

def digest(data):
    return hashlib.sha256(data).hexdigest()

def timestamp():
    return datetime.now(timezone.utc).isoformat()

def save_json(path, data):
    with path.open("x") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)
        f.write("\n")

def docker_output(*args):
    return subprocess.check_output(
        ["docker", *args],
        text=True,
    ).strip()

def image_id(ref):
    return docker_output(
        "image", "inspect",
        "--format", "{{.Id}}",
        ref,
    )

def local_tag(ref):
    return docker_output(
        "image", "ls",
        "--no-trunc", "--quiet",
        ref,
    )

def label(ref, name):
    return docker_output(
        "image", "inspect",
        "--format",
        '{{index .Config.Labels "' + name + '"}}',
        ref,
    )

def regular_file(path):
    require(
        path.is_file() and not path.is_symlink(),
        "Invalid file: " + str(path),
    )
    return path

def request(host, path, auth="", accept="application/json",
            allowed=(200,)):

    headers = {
        "Accept": accept,
        "User-Agent": "MiniMind-Public-Release/121",
    }

    if auth:
        headers["Authorization"] = auth

    conn = http.client.HTTPSConnection(host, timeout=60)

    try:
        conn.request("GET", path, headers=headers)

        response = conn.getresponse()

        status = response.status

        returned_headers = {
            k.lower(): v
            for k, v in response.getheaders()
        }

        data = response.read(16 * 1024 * 1024 + 1)

        require(
            len(data) <= 16 * 1024 * 1024,
            "Unexpected oversized API response",
        )

        require(
            status in allowed,
            host + " HTTP " + str(status),
        )

        return status, returned_headers, data

    finally:
        conn.close()

def anonymous_token():

    params = urllib.parse.urlencode({
        "service": "registry.docker.io",
        "scope": "repository:" + REPO + ":pull",
    })

    _, _, data = request(
        AUTH,
        "/token?" + params,
    )

    obj = json.loads(data)

    token = obj.get("token") or obj.get("access_token")

    require(
        isinstance(token, str) and bool(token),
        "Anonymous Registry Token unavailable",
    )

    return token

def public_repository():

    _, _, raw = request(
        HUB,
        "/v2/namespaces/limx59/repositories/oai-ai-minimind-public",
    )

    obj = json.loads(raw)

    require(
        obj.get("namespace") == "limx59",
        "Repository namespace mismatch",
    )

    require(
        obj.get("name") == "oai-ai-minimind-public",
        "Repository name mismatch",
    )

    require(
        obj.get("is_private") is False,
        "PUBLIC repository not confirmed",
    )

    print("PUBLIC repository verified:", PUBLIC)

def remote(reference, missing=False):

    token = anonymous_token()

    quoted = urllib.parse.quote(reference, safe=":")

    path = "/v2/" + REPO + "/manifests/" + quoted

    status, headers, data = request(
        REGISTRY,
        path,
        auth="Bearer " + token,
        accept=ACCEPT,
        allowed=(200, 404) if missing else (200,),
    )

    if status == 404:
        return None

    actual = "sha256:" + digest(data)

    require(
        headers.get("docker-content-digest") == actual,
        "Remote Digest header mismatch: " + reference,
    )

    return actual

def verify_remote(tag, expected):

    for attempt in range(6):

        actual = remote(tag, missing=True)

        if actual == expected:

            by_digest = remote(expected)

            require(
                by_digest == expected,
                "Anonymous Digest access mismatch",
            )

            print("Anonymous tag access PASS:", tag)
            print("Anonymous Digest access PASS:", expected)

            return

        if actual is not None:

            raise RuntimeError(
                "Remote Digest conflict: " + tag
            )

        if attempt < 5:

            print("Waiting for remote tag visibility:", tag)
            time.sleep(5)

    raise RuntimeError(
        "Remote tag verification timeout: " + tag
    )

def verify_images():

    for tag, expected in PINS.items():

        ref = LOCAL + ":" + tag

        require(
            image_id(ref) == expected,
            "Candidate image changed: " + tag,
        )

        require(
            label(ref, "ai.minimind.weights") == "none",
            "Unexpected weights label: " + tag,
        )

        platform = docker_output(
            "image", "inspect",
            "--format", "{{.Os}}/{{.Architecture}}",
            ref,
        )

        require(
            platform == "linux/amd64",
            "Unexpected platform: " + tag,
        )

        print("Public candidate verified:", tag, expected)

    for ref, expected in PRIVATE.items():

        require(
            image_id(ref) == expected,
            "Private image changed: " + ref,
        )

        print("Private image preserved:", ref)

def verify_e2e():

    code = regular_file(E2E / "exit.code")

    require(
        code.read_text().strip() == "0",
        "E2E exit code is not zero",
    )

    done = regular_file(E2E / "DONE")

    require(
        done.read_text().strip() == "STEP 120b E2E PASS",
        "E2E completion marker missing",
    )

    api = regular_file(E2E / "api-test.txt").read_text()

    require(
        "E2E_API_PASS" in api.splitlines()
        and "Verified: True" in api.splitlines()
        and "Real model inference PASS" in api.splitlines(),
        "E2E API verification evidence missing",
    )

    script = regular_file(
        Path("scripts/120b1-local-e2e-test-v2.sh")
    )

    require(
        digest(script.read_bytes()) ==
        "ae24b07936f0ba6f1cc403e79c1fd7ea8bba52115fe34331bdcee06310aa113c",
        "E2E script checksum mismatch",
    )

    for pin in PINS.values():
        require(
            pin in script.read_text(),
            "E2E candidate pin missing",
        )

    print("Successful E2E evidence verified")

def verify_audit():

    obj = json.loads(
        regular_file(AUDIT).read_text()
    )

    require(
        obj["hard_block_count"] == 0,
        "Unresolved audit hard blocks",
    )

    require(
        obj["audit_status"] == "HOLD",
        "Unexpected historical audit status",
    )

    require(
        obj["release_authorized"] is False,
        "Unexpected historical release authorization",
    )

    require(
        obj["pushed"] is False,
        "Unexpected historical push status",
    )

    approval = {
        "repository": PUBLIC,
        "approved_images": PINS,
        "authorization": "Manual user approval",
        "authorization_recorded_at": timestamp(),
        "automated_audit_status": "HOLD",
        "historical_unresolved_findings": 3905,
        "hard_blocks": 0,
        "e2e_status": "PASS",
        "automated_audit_report_sha256":
            digest(AUDIT.read_bytes()),
        "automated_audit_report_modified": False,
        "note": (
            "Manual release authorization is separate "
            "from automated audit clearance."
        ),
    }

    save_json(
        WORK / "release-authorization.json",
        approval,
    )

    print("Historical audit report preserved")
    print("Audit hard blocks: 0")
    print("Historical unresolved findings: 3905")
    print("Automated audit status: HOLD")
    print("Manual release authorization recorded")

def preflight():

    print("\n========== Environment ==========")

    require(
        sys.version_info[:3] == (3, 14, 4),
        "Unexpected Python version",
    )

    print("Python:", sys.version.split()[0])

    print(
        docker_output(
            "version",
            "--format",
            "Engine {{.Server.Version}} {{.Server.Os}}/{{.Server.Arch}}",
        )
    )

    print("\n========== E2E Evidence ==========")

    verify_e2e()

    print("\n========== Release Authorization ==========")

    verify_audit()

    print("\n========== Candidate Image Integrity ==========")

    verify_images()

    print("\n========== Public Repository Visibility ==========")

    public_repository()

    print("\n========== Remote Tag Conflict Check ==========")

    for tag, expected in PINS.items():

        dest = PUBLIC + ":" + tag

        current_local = local_tag(dest)

        require(
            current_local in ("", expected),
            "Existing local target tag conflict: " + dest,
        )

        current_remote = remote(tag, missing=True)

        require(
            current_remote in (None, expected),
            "Existing remote tag conflict: " + dest,
        )

        STATUS["images"][tag] = {
            "expected_digest": expected,
            "remote_before": current_remote,
            "push_executed": False,
            "remote_verified": False,
            "anonymous_verified": False,
        }

        if current_remote == expected:

            print("Already published:", dest)

        else:

            print("Remote tag available:", dest)

    print("All publish preflight checks PASS")

def publish():

    for tag, expected in PINS.items():

        dest = PUBLIC + ":" + tag

        print("\n========== Publish", tag, "==========")

        public_repository()

        require(
            image_id(LOCAL + ":" + tag) == expected,
            "Candidate identity changed before push",
        )

        current_remote = remote(tag, missing=True)

        require(
            current_remote in (None, expected),
            "Remote tag conflict before push",
        )

        current_local = local_tag(dest)

        require(
            current_local in ("", expected),
            "Local tag conflict before push",
        )

        if not current_local:

            subprocess.run(
                ["docker", "image", "tag", expected, dest],
                check=True,
            )

        require(
            image_id(dest) == expected,
            "Tagged image identity mismatch",
        )

        print("Local destination tag verified:", dest)

        if current_remote == expected:

            print("Matching remote image already present")

        else:

            public_repository()

            require(
                remote(tag, missing=True) is None,
                "Remote tag appeared before push",
            )

            print("Pushing:", dest, flush=True)

            subprocess.run(
                ["docker", "image", "push", dest],
                check=True,
            )

            STATUS["images"][tag]["push_executed"] = True

        verify_remote(tag, expected)

        STATUS["images"][tag]["remote_verified"] = True

        STATUS["images"][tag]["anonymous_verified"] = True

        STATUS["images"][tag]["verified_at"] = timestamp()

        print("PUBLISH VERIFIED:", dest)

def final_verify():

    print("\n========== Final Public Repository Verification ==========")

    public_repository()

    for tag, expected in PINS.items():

        verify_remote(tag, expected)

        print("REMOTE OK:", PUBLIC + ":" + tag, expected)

    print("\n========== Original Image Preservation ==========")

    verify_images()

    require(
        all(
            entry["remote_verified"]
            and entry["anonymous_verified"]
            for entry in STATUS["images"].values()
        ),
        "Incomplete release verification",
    )

    STATUS["release_complete"] = True

    print("\n========== FINAL RELEASE SUMMARY ==========")

    print("Repository:", PUBLIC)
    print("Visibility: PUBLIC")
    print("Remote digests verified: 3/3")
    print("Anonymous manifest access verified: 3/3")
    print("Original local images preserved: 5/5")
    print("Images rebuilt: 0")
    print("Images deleted: 0")
    print("Private repository modified: NO")

    print(
        "STEP 121 PUBLISH PASS | "
        "PUBLIC | 3/3 | DIGEST VERIFIED | ANONYMOUS ACCESS"
    )

def main():

    STATUS["started_at"] = timestamp()

    try:

        preflight()

        publish()

        final_verify()

    except Exception as exc:

        STATUS["failure_type"] = type(exc).__name__

        print("STOP |", type(exc).__name__, str(exc))

        print("STEP 121 NOT COMPLETE")

        print(
            "Previously successful uploads are not rolled back."
        )

        return 1

    finally:

        STATUS["finished_at"] = timestamp()

        save_json(
            WORK / "publish-report.json",
            STATUS,
        )

    return 0

if __name__ == "__main__":

    sys.exit(main())

PY

test -s "$j/publish-report.json"

(
    cd "$j"

    sha256sum \
        release-authorization.json \
        publish-report.json \
        publish.log \
        > SHA256SUMS

    sha256sum --strict -c SHA256SUMS
)

echo "STEP 121 PUBLISH PASS" > "$j/DONE"

echo "STEP 121 COMPLETE | $j"

