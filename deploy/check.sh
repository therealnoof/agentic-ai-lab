#!/usr/bin/env bash
# deploy/check.sh - prove each layer of the lab works, in order.
# Run any time: sudo ./deploy/check.sh   (add --agent to also run a live agent test)
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
# shellcheck disable=SC1091
source .env 2>/dev/null || true
MODEL="${LAB_MODEL:-qwen3:8b}"
FAIL=0
ok()   { printf '  \033[32mOK\033[0m    %s\n' "$*"; }
bad()  { printf '  \033[31mFAIL\033[0m  %s\n' "$*"; FAIL=1; }

echo "Lab checks"
docker compose ps --status running --services | grep -qx ollama    && ok "ollama container running"    || bad "ollama container not running"
docker compose ps --status running --services | grep -qx workbench && ok "workbench container running" || bad "workbench container not running"
docker compose ps --status running --services | grep -qx mailpit   && ok "mailpit container running"   || bad "mailpit container not running"

# Load the model (empty prompt = load only), then ask Ollama where it is running.
echo "  ...   loading the model to check the GPU (first load after a boot takes about a minute)"
docker compose exec -T workbench python -c "
import json, urllib.request
req = urllib.request.Request('http://ollama:11434/api/generate',
      data=json.dumps({'model': '${MODEL}', 'prompt': '', 'keep_alive': '10m'}).encode(),
      headers={'Content-Type': 'application/json'})
urllib.request.urlopen(req, timeout=180).read()" >/dev/null 2>&1
USED=$(nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits 2>/dev/null | head -1 | tr -d ' ')
LOADED=$(docker compose exec -T ollama ollama ps </dev/null 2>/dev/null | awk -v m="${MODEL}" '$1==m' | wc -l)
if [[ -n "$USED" && "$USED" -ge 2000 ]]; then
  ok "model runs on the GPU (${USED} MiB of GPU memory in use)"
elif [[ "$LOADED" -eq 0 ]]; then
  bad "model is not loaded yet (a fresh clone needs up to 15 min after boot). Check: journalctl -u agentic-lab-warmup -b"
elif [[ -n "$USED" ]]; then
  bad "model is on the CPU (only ${USED} MiB of GPU memory in use). The watchdog fixes this within ~2 min, or: sudo ./deploy/warmup.sh"
else
  bad "nvidia-smi failed on the host; see DEPLOYMENT.md Phase 1"
fi

docker compose exec -T ollama ollama list 2>/dev/null | grep -q "^${MODEL}" \
  && ok "model ${MODEL} downloaded" || bad "model ${MODEL} missing: docker compose exec ollama ollama pull ${MODEL}"

docker compose exec -T workbench python -c "import langgraph, langchain_ollama" 2>/dev/null \
  && ok "LangGraph installed in the workbench" || bad "LangGraph missing in the workbench image"

docker compose exec -T workbench bash -lc 'command -v python' 2>/dev/null | grep -q '/home/coder/venv/bin/python' \
  && ok "VS Code terminal finds the lab's python" \
  || bad "VS Code terminal can't find the lab's python: rebuild with 'docker compose up -d --build workbench'"

docker compose exec -T workbench python -c \
  "import urllib.request; urllib.request.urlopen('http://ollama:11434/api/tags', timeout=5)" 2>/dev/null \
  && ok "workbench reaches Ollama" || bad "workbench cannot reach http://ollama:11434"

docker compose exec -T workbench python -c \
  "import smtplib; smtplib.SMTP('mailpit', 1025, timeout=5).quit()" 2>/dev/null \
  && ok "workbench reaches Mailpit SMTP" || bad "workbench cannot reach mailpit:1025"

code=$(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:8080/healthz)
[[ "$code" == "200" ]] && ok "VS Code answers on :8080" || bad "VS Code on :8080 returned ${code}"

code=$(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:8025/)
[[ "$code" == "401" ]] && ok "Mailpit inbox on :8025 asks for a login" \
  || bad "Mailpit inbox on :8025 returned ${code} (expected 401: check MP_UI_AUTH)"

if curl -s -m 3 http://127.0.0.1:11434/ >/dev/null 2>&1; then
  bad "Ollama answers on the host's :11434. It must NOT be published."
else
  ok "Ollama is not published on the host"
fi

if [[ "${1:-}" == "--agent" ]]; then
  echo "Live agent test (uses the GPU; a few seconds once warmed up)..."
  docker compose exec -T workbench python /home/coder/tests/smoke_agent.py \
    && ok "agent called a tool through the real model" || bad "live agent test failed"
fi

[[ $FAIL -eq 0 ]] && echo "All checks passed." || { echo "Some checks failed."; exit 1; }
