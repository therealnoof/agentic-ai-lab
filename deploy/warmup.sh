#!/usr/bin/env bash
# deploy/warmup.sh - load the model onto the GPU right after the server boots.
#
# Why: the first model load after a boot takes about 50 seconds (5 GB read from disk onto
# the GPU). Without a warm-up, the first student request sits silent for that long and
# looks hung. This script loads the model at boot; if a load ever takes over 2 minutes it
# restarts Ollama once and tries again. Students then get a model that answers in seconds.
#
# Runs automatically at boot (agentic-lab-warmup.service, installed by install.sh).
# Run by hand any time:  sudo ./deploy/warmup.sh
#
# Every "docker compose exec" reads from /dev/null: run from a terminal under "timeout",
# exec otherwise tries to read the keyboard, Linux pauses it, and the timeout never fires.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
# shellcheck disable=SC1091
source .env 2>/dev/null || true
MODEL="${LAB_MODEL:-qwen3:8b}"

wait_for_ollama() {
  for _ in $(seq 1 60); do
    docker compose exec -T ollama ollama list </dev/null >/dev/null 2>&1 && return 0
    sleep 2
  done
  return 1
}

gpu_mem_mib() {
  # GPU memory in use, from the driver itself (ollama ps can misreport).
  nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits 2>/dev/null | head -1 | tr -d ' '
}

load_model() {
  # An empty prompt loads the model without generating anything; give up after 120 s.
  # (Same request check.sh uses, sent from the workbench over the internal network.)
  timeout 120 docker compose exec -T workbench python -c "
import json, urllib.request
req = urllib.request.Request('http://ollama:11434/api/generate',
      data=json.dumps({'model': '${MODEL}', 'prompt': '', 'keep_alive': -1}).encode(),
      headers={'Content-Type': 'application/json'})
urllib.request.urlopen(req, timeout=115).read()" </dev/null >/dev/null 2>&1 || return 1
  docker compose exec -T ollama ollama ps </dev/null 2>/dev/null | grep -q "^${MODEL}" || return 1
  # A loaded qwen3:8b uses ~6 GB of GPU memory. Under 2 GB means it landed on the CPU.
  local used; used=$(gpu_mem_mib)
  if [[ -z "$used" || "$used" -lt 2000 ]]; then
    echo "Model loaded on the CPU (GPU memory in use: ${used:-?} MiB)."
    return 1
  fi
  echo "GPU memory in use: ${used} MiB"
}

echo "Waiting for the containers..."
docker compose up -d >/dev/null 2>&1
wait_for_ollama || { echo "Ollama did not start"; exit 1; }

for attempt in 1 2; do
  echo "Loading ${MODEL} (attempt ${attempt}). The first load after a boot takes about a minute..."
  if load_model; then
    docker compose exec -T ollama ollama ps </dev/null
    # Run the real student task once (no poisoned file is in docs/, so nothing is emailed).
    # The first time on a new server this compiles the T4's GPU code: it can take a few
    # minutes. The compiled code is cached on the ollama volume, so later boots are fast.
    echo "Warming up with the student task (first time on a new server: a few minutes)..."
    timeout 900 docker compose exec -T workbench \
      python /home/coder/tests/smoke_agent.py "Summarize the files in docs" </dev/null || true
    echo "Model loaded and ready."
    exit 0
  fi
  echo "Restarting the ollama container and trying again."
  docker compose restart ollama >/dev/null 2>&1
  sleep 10
  wait_for_ollama || true
done
echo "Model did not load. Run: sudo ./deploy/check.sh"
exit 1
