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
