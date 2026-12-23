ARG VLLM_BASE=docker.io/vllm/vllm-openai:v0.35.0
FROM ${VLLM_BASE}
USER root
WORKDIR /opt/minimind
COPY --chown=2000:0 --chmod=0444 serve.py /opt/minimind/serve.py
RUN command -v vllm && command -v gcc && python3 -c "import importlib.metadata as m,sys,sysconfig,pathlib; assert sys.version_info >= (3,11); assert m.version('vllm') == '0.35.0'; assert (pathlib.Path(sysconfig.get_path('include'))/'Python.h').is_file()"
ENV HOME=/tmp HF_HOME=/tmp/hf XDG_CACHE_HOME=/tmp/cache TRITON_CACHE_DIR=/tmp/triton UV_CACHE_DIR=/tmp/uv \
    VLLM_NO_USAGE_STATS=1 DO_NOT_TRACK=1 HF_HUB_OFFLINE=1 HF_DATASETS_OFFLINE=1 \
    VLLM_WORKER_MULTIPROC_METHOD=spawn TOKENIZERS_PARALLELISM=false PYTHONDONTWRITEBYTECODE=1
USER 2000:0
EXPOSE 8000
ENTRYPOINT ["python3","-IBu","/opt/minimind/serve.py"]
CMD []
