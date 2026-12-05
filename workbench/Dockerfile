# VS Code in the browser, with Python and LangGraph preinstalled.
FROM codercom/code-server:latest

USER root
RUN apt-get update \
    && apt-get install -y --no-install-recommends python3 python3-pip python3-venv \
    && rm -rf /var/lib/apt/lists/*

USER coder
# A virtual environment keeps lab packages separate from the system Python.
COPY --chown=coder:coder requirements.txt /home/coder/requirements.txt
RUN python3 -m venv /home/coder/venv \
    && /home/coder/venv/bin/pip install --no-cache-dir -r /home/coder/requirements.txt

# Every VS Code terminal uses the lab's Python first.
ENV PATH="/home/coder/venv/bin:$PATH"

# Python extension for syntax colouring (Open VSX). Ignore failures offline.
RUN code-server --install-extension ms-python.python || true
