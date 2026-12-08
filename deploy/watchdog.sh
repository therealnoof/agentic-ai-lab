#!/usr/bin/env bash
# deploy/watchdog.sh - keep the model on the GPU without the instructor.
#
# Runs every 2 minutes (agentic-lab-watchdog.timer, installed by install.sh).
# If the model isn't in GPU memory and no warm-up is already running, it starts one.
# Students who see "still warming up" in preflight.py just wait; nobody needs to SSH in.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
LOCK=/run/agentic-lab-warmup.lock

# A warm-up is already running: leave it alone.
exec 8>"$LOCK"
flock -n 8 || exit 0
flock -u 8

used=$(nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits 2>/dev/null | head -1 | tr -d ' ')
if [[ -n "$used" && "$used" -ge 2000 ]]; then
  exit 0            # model is on the GPU: nothing to do
fi
echo "Model not on the GPU (${used:-?} MiB in use); starting a warm-up."
exec ./deploy/warmup.sh
