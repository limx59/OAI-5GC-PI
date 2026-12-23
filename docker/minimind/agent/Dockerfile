ARG PYTHON_BASE=python:3.12-slim
FROM ${PYTHON_BASE}
WORKDIR /app
COPY --chown=10001:10001 --chmod=0444 agent.py /app/agent.py
USER 10001:10001
EXPOSE 8001
ENTRYPOINT ["python", "-IBu", "/app/agent.py"]
