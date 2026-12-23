#!/usr/bin/env bash
set -euo pipefail
umask 077
unset DOCKER_CONTEXT
export DOCKER_HOST=unix:///var/run/docker.sock
cd "$HOME/minimind-runs/images116j_PLA4KzNQ"
grep -Fx 'STEP 116j PASS | 50/50 | no push' DONE
test "$(cat exit.code)" = 0
sha256sum --strict --quiet -c SHA256SUMS
repo=limx59/oai-ai-ran-minimind
docker image inspect -f '{{.Id}} {{.Config.User}}' \
  "$repo:full1280-gpu-nvidia-cu132" "$repo:agent-full1280" | diff -u images.id -
echo "Verified both local tags against Step 116j"
docker login --username limx59 </dev/tty
echo "STEP 117a PASS | login only | no push"
