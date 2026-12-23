#!/usr/bin/env bash
set -euo pipefail
umask 077
a="$HOME/docker/minimind/scripts/117a2-privacy-audit.sh"
cd "$HOME/minimind-runs/privacy117a2_EQIr9ne9"
exec 9>night.lock
flock -n 9 || exit 0
trap 'echo "$?" > night.exit' EXIT
check() {
  echo "58f6ff0fffe00ce03c49ab1a4b74d384d04328f4718183e521210f816b0a953b  $a" | sha256sum --strict -c -
}
check
unset DOCKER_CONTEXT DOCKER_TLS_VERIFY DOCKER_CERT_PATH
export DOCKER_HOST=unix:///var/run/docker.sock
docker version --format 'Engine {{.Server.Version}}'
echo "WATCH READY | PID $$ | no push"
while [[ /proc/184875/cwd -ef . || /proc/184873/cwd -ef . ]]; do
  sleep 15
done
if [[ -s report.md && -s audit.json ]]; then
  echo "Original report saved | $PWD/report.md"
  tail -25 audit.log
  exit 0
fi
[[ ! -e NO_RETRY && $(cat exit.code 2>/dev/null || true) != 130 ]] || exit 0
check
mkdir retry.once || exit 0
echo "Original report missing | retry once from start"
bash "$a"
