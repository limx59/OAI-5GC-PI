FROM docker.io/library/python:3.14-slim@sha256:6d1ef73b35eb9aa9e2e268517bc82e2e8ec7a74dbac397b46c70b020331084d0

LABEL ai.minimind.component="operator"
LABEL ai.minimind.version="v3"
LABEL ai.minimind.hardware="cpu"
LABEL ai.minimind.weights="none"

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

WORKDIR /operator

COPY --chown=2000:0 --chmod=0440 minimind_operator.py /operator/minimind_operator.py
COPY --chown=2000:0 --chmod=0440 job.json /operator/job.json
COPY --chown=2000:0 --chmod=0440 inference-deployment.json /operator/inference-deployment.json
COPY --chown=2000:0 --chmod=0440 inference-service.json /operator/inference-service.json

COPY --chown=2000:0 --chmod=0440 agent-deployment.json /operator/agent-deployment.json
COPY --chown=2000:0 --chmod=0440 agent-service.json /operator/agent-service.json

USER 2000:0

ENTRYPOINT ["python3", "-IBu", "/operator/minimind_operator.py"]
