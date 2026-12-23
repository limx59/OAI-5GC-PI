#!/usr/bin/env bash
set -euo pipefail
umask 077

cd "$(dirname "$(realpath "$0")")/.."

test -d model
test ! -L model
test -d model/payload
test ! -L model/payload

f=model/Dockerfile

if [[ -e "$f" || -L "$f" ]]; then
    echo "STOP | Existing Dockerfile preserved"
    exit 1
fi

(
    cd model/payload
    echo "2c7f3afce22ef6ab832ba64654fb6874efca7cd897d558be359c8a3a15e59080  SHA256SUMS" | sha256sum --strict -c -
    sha256sum --strict -c SHA256SUMS
)

set -o noclobber

cat > "$f" <<'DOCKERFILE'
ARG BUSYBOX_BASE=docker.io/library/busybox:1.37
FROM ${BUSYBOX_BASE}

LABEL ai.minimind.component="model"
LABEL ai.minimind.weights="none"
LABEL ai.minimind.format="huggingface-config-tokenizer"

COPY --chown=2000:0 --chmod=0440 payload/config.json /payload/
COPY --chown=2000:0 --chmod=0440 payload/generation_config.json /payload/
COPY --chown=2000:0 --chmod=0440 payload/tokenizer.json /payload/
COPY --chown=2000:0 --chmod=0440 payload/tokenizer_config.json /payload/
COPY --chown=2000:0 --chmod=0440 payload/special_tokens_map.json /payload/
COPY --chown=2000:0 --chmod=0440 payload/chat_template.jinja /payload/
COPY --chown=2000:0 --chmod=0440 payload/SHA256SUMS /payload/

USER 2000:0

RUN cd /payload && sha256sum -c SHA256SUMS

ENTRYPOINT ["/bin/sh", "-ec", "cd /payload; sha256sum -c SHA256SUMS; test -d /model; for f in config.json generation_config.json tokenizer.json tokenizer_config.json special_tokens_map.json chat_template.jinja; do if [ -e /model/$f ] || [ -L /model/$f ]; then cmp -s /payload/$f /model/$f || exit 1; fi; done; for f in config.json generation_config.json tokenizer.json tokenizer_config.json special_tokens_map.json chat_template.jinja; do if [ ! -e /model/$f ]; then cp /payload/$f /model/$f; fi; done; echo MODEL_METADATA_READY"]
DOCKERFILE

sha256sum "$f"
echo "STEP 118b.3 PASS | weightless Model Dockerfile created"
