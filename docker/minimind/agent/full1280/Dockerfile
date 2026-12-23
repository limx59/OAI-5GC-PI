ARG PYTHON_BASE=python:3.12-slim
FROM ${PYTHON_BASE}
WORKDIR /app
COPY --chown=10001:10001 --chmod=0444 agent.py /app/agent.py
RUN mkdir -p /etc/minimind && chmod 0755 /etc/minimind
COPY --chown=10001:10001 --chmod=0444 prompt.json /etc/minimind/prompt.json
LABEL ai.minimind.component="agent" ai.minimind.checkpoint="full1280"
USER 10001:10001
RUN python -IBc "import os,json,runpy; a=runpy.run_path('/app/agent.py'); p=json.load(open('/etc/minimind/prompt.json')); assert os.getuid()==10001 and a['route']=='/v1/solve' and set(p)=={'prefix','suffix'} and all(p.values())"
EXPOSE 8001
ENTRYPOINT ["python","-IBu","/app/agent.py"]
