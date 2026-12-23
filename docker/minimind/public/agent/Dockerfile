ARG PYTHON_BASE=docker.io/library/python:3.12-slim
FROM ${PYTHON_BASE}

WORKDIR /app

ENV PYTHONDONTWRITEBYTECODE=1
ENV PYTHONUNBUFFERED=1

COPY --chown=10001:10001 --chmod=0444 agent.py /app/agent.py

RUN mkdir -p /etc/minimind && chmod 0755 /etc/minimind

COPY --chown=10001:10001 --chmod=0444 prompt.json /etc/minimind/prompt.json

LABEL ai.minimind.component="agent"
LABEL ai.minimind.weights="none"
LABEL ai.minimind.api="/v1/solve"

USER 10001:10001

RUN python -IBc "import os,json,runpy; a=runpy.run_path('/app/agent.py'); p=json.load(open('/etc/minimind/prompt.json')); assert os.getuid()==10001 and os.getgid()==10001 and a['route']=='/v1/solve' and set(p)=={'prefix','suffix'} and all(isinstance(v,str) and v for v in p.values())"

EXPOSE 8001

ENTRYPOINT ["python","-IBu","/app/agent.py"]
