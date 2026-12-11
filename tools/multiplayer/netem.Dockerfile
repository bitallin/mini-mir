ARG PYTHON_BASE=python:3.12-slim-bookworm
FROM ${PYTHON_BASE}

RUN apt-get update && apt-get install -y --no-install-recommends iproute2 \
    && rm -rf /var/lib/apt/lists/*
COPY netem_proxy.py /usr/local/bin/netem_proxy.py
CMD ["sleep", "infinity"]
