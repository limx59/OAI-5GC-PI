#!/usr/bin/env bash
set -euo pipefail
umask 077
cd "$HOME/docker/minimind"
unset DOCKER_CONTEXT BUILDX_BUILDER BUILDKIT_HOST
export DOCKER_HOST=unix:///var/run/docker.sock LC_ALL=C.UTF-8
r="$HOME/minimind-runs/images116e_JG1fgpfk"
j=$(mktemp -d "$HOME/minimind-runs/images116i_XXXXXXXX")
trap 'rc=$?; echo "$rc" > "$j/exit.code"; echo "Exit $rc | $j/build.log"' EXIT
exec > >(tee -a "$j/build.log") 2>&1
echo "P16v build: $j"
tag=limx59/oai-ai-ran-minimind:agent-full1280
docker version --format 'Engine {{.Server.Version}} {{.Server.Os}}/{{.Server.Arch}}'
[[ -d agent && ! -L agent && ! -L agent/full1280 ]]
sha256sum --strict -c - <<'SUMS'
9b088a204af9b38a8d331765d206e330c8b821d86e83ebbdd773f5ec8200414f  agent/Dockerfile
e2e4f89f4285106523a00411a324005aa1f039819594a435acf916308abd1518  agent/agent.py
SUMS
(cd "$r" && test -s DONE && test "$(cat exit.code)" = 0 && sha256sum --strict -c SHA256SUMS)
c="$j/context"
mkdir "$c"
cp "$r/prompt.json" "$c/"
python3 -IB - "$r/release.json" "$c/prompt.json" <<'PY'
import json,hashlib,sys
from pathlib import Path
m=json.loads(Path(sys.argv[1]).read_bytes())
p=Path(sys.argv[2]).read_bytes()
assert m["checkpoint"]=="full1280"
assert m["model"]["manifestSHA256"]=="91de0a21c57d15a342c1b9c9127737fb7ec555ea8c832f9ae6fd519f1c82cff5"
assert hashlib.sha256(p).hexdigest()==m["promptSHA256"]
print("Prompt verified",m["promptSHA256"])
PY
sed -e 's/result\["plan"\]/result.get("plan","-")/' \
    -e 's/for e,c in missing:/for attempt,(e,c) in enumerate(missing,1):/' \
    -e 's/error="incomplete",plan=plan)/error="incomplete",plan=plan,retries=attempt)/' \
    agent/agent.py > "$c/agent.py"
echo "39899457520f884044e6a01181e74c739d7fab32a8552a9bc2ec5002170193c1  $c/agent.py" | sha256sum --strict -c -
sed '/^USER /,$d' agent/Dockerfile > "$c/Dockerfile"
cat >> "$c/Dockerfile" <<'DOCKER'
RUN mkdir -p /etc/minimind && chmod 0755 /etc/minimind
COPY --chown=10001:10001 --chmod=0444 prompt.json /etc/minimind/prompt.json
LABEL ai.minimind.component="agent" ai.minimind.checkpoint="full1280"
USER 10001:10001
RUN python -IBc "import os,json,runpy; a=runpy.run_path('/app/agent.py'); p=json.load(open('/etc/minimind/prompt.json')); assert os.getuid()==10001 and a['route']=='/v1/solve' and set(p)=={'prefix','suffix'} and all(p.values())"
EXPOSE 8001
ENTRYPOINT ["python","-IBu","/app/agent.py"]
DOCKER
printf '%s\n' '**' '!agent.py' '!prompt.json' '!Dockerfile' '!.dockerignore' > "$c/.dockerignore"
mkdir -p agent/full1280
for n in Dockerfile .dockerignore agent.py prompt.json; do
  f="agent/full1280/$n"
  if [[ ! -e "$f" && ! -L "$f" ]]; then install -m 600 "$c/$n" "$f"; fi
  [[ -f "$f" && ! -L "$f" ]] && cmp -s "$c/$n" "$f" || { echo "Preserved $f"; exit 1; }
done
echo "Building $tag"
docker build --platform linux/amd64 --load --progress=plain --metadata-file "$j/build.json" -t "$tag" "$c"
docker image inspect -f '{{.Id}} {{.Os}}/{{.Architecture}} {{.Config.User}}' "$tag" | tee "$j/image.txt"
grep -Eq '^sha256:[0-9a-f]{64} linux/amd64 10001:10001$' "$j/image.txt"
cd "$j"
sha256sum context/{Dockerfile,.dockerignore,agent.py,prompt.json} build.json image.txt > SHA256SUMS
sha256sum --strict -c SHA256SUMS
echo "STEP 116i AGENT BUILD PASS | $tag | no push" | tee DONE
