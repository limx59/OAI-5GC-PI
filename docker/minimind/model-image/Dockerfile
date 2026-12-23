ARG BUSYBOX_BASE=docker.io/library/busybox:1.37
FROM ${BUSYBOX_BASE}
COPY --chown=2000:0 --chmod=0440 payload/* /payload/
RUN cd /payload && sha256sum -c SHA256SUMS
USER 2000:0
ENTRYPOINT ["/bin/sh", "-ec", "cp -f /payload/* /model/ && cd /model && sha256sum -c SHA256SUMS"]
