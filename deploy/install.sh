#!/usr/bin/env bash
# deploy/install.sh - build one agentic AI lab server (Ubuntu + NVIDIA T4).
#
# Usage, from the cloned repo, as root or with sudo:
#   sudo ./deploy/install.sh                 # random student password
#   sudo ./deploy/install.sh 'MyPassw0rd'    # choose the student password
#
# What it does, and why:
#   * Checks the NVIDIA driver, then installs Docker and the NVIDIA Container
#     Toolkit if they are missing, so containers can use the T4.
#   * Creates .env with the student password (code-server + Mailpit inbox).
#   * Gives the lab folder to uid 1000, the "coder" user inside code-server,
#     so students can edit files even if you cloned the repo as root.
#   * Builds and starts the three containers, pulls the model, runs checks.
# Safe to re-run: every step checks before it changes anything.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_DIR"

say()  { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
warn() { printf '\033[1;33mWARNING: %s\033[0m\n' "$*"; }
die()  { printf '\033[1;31mERROR: %s\033[0m\n' "$*"; exit 1; }

[[ $EUID -eq 0 ]] || die "Please run with sudo:  sudo $0 $*"

say "1/6 Checking the NVIDIA driver"
if command -v nvidia-smi >/dev/null && nvidia-smi >/dev/null 2>&1; then
  nvidia-smi --query-gpu=name,memory.total,driver_version --format=csv,noheader
  DRV_MAJOR=$(nvidia-smi --query-gpu=driver_version --format=csv,noheader | head -1 | cut -d. -f1)
  # Current Ollama refuses drivers older than 550 and silently runs on the CPU instead.
  if (( DRV_MAJOR < 550 )); then
    die "NVIDIA driver ${DRV_MAJOR} is too old; Ollama needs 550 or newer. Upgrade it first (docs/DEPLOYMENT.md, Phase 1)."
  fi
else
  die "nvidia-smi failed. Install the NVIDIA driver for the T4 first (see docs/DEPLOYMENT.md, Phase 1)."
fi

say "2/6 Docker"
if ! command -v docker >/dev/null; then
  apt-get update
  apt-get install -y docker.io docker-compose-v2
  systemctl enable --now docker
else
  echo "Docker already installed: $(docker --version)"
fi
docker compose version >/dev/null 2>&1 || die "'docker compose' (v2) is missing. Install docker-compose-v2."

say "3/6 NVIDIA Container Toolkit (lets containers use the GPU)"
if ! command -v nvidia-ctk >/dev/null; then
  apt-get install -y curl gnupg
  curl -fsSL https://nvidia.github.io/libnvidia-container/gpgkey \
    | gpg --dearmor --yes -o /usr/share/keyrings/nvidia-container-toolkit-keyring.gpg
  curl -fsSL https://nvidia.github.io/libnvidia-container/stable/deb/nvidia-container-toolkit.list \
    | sed 's#deb https://#deb [signed-by=/usr/share/keyrings/nvidia-container-toolkit-keyring.gpg] https://#g' \
    > /etc/apt/sources.list.d/nvidia-container-toolkit.list
  apt-get update
  apt-get install -y nvidia-container-toolkit
fi
if ! docker info 2>/dev/null | grep -qi nvidia; then
  nvidia-ctk runtime configure --runtime=docker
  systemctl restart docker
fi
echo "NVIDIA runtime registered with Docker."

# Docker's default (systemd) cgroup driver can silently take the GPU away from running
# containers whenever systemd reloads (e.g. "systemctl daemon-reload", package installs).
# Ollama then falls back to the CPU with no error. The cgroupfs driver avoids it.
python3 - <<'PY'
import json, os
p = "/etc/docker/daemon.json"
cfg = json.load(open(p)) if os.path.exists(p) and os.path.getsize(p) else {}
opts = [o for o in cfg.get("exec-opts", []) if not o.startswith("native.cgroupdriver")]
cfg["exec-opts"] = opts + ["native.cgroupdriver=cgroupfs"]
json.dump(cfg, open(p, "w"), indent=2)
PY
if ! docker info 2>/dev/null | grep -q "Cgroup Driver: cgroupfs"; then
  systemctl restart docker
fi
echo "Docker cgroup driver: $(docker info --format '{{.CgroupDriver}}')"

say "4/6 Student password (.env)"
if [[ -f .env && -z "${1:-}" ]]; then
  echo ".env already exists; keeping its password. Change it with deploy/set-password.sh"
else
  PASS="${1:-$(openssl rand -base64 12 | tr -d '/+=' )}"
  sed "s#^STUDENT_PASSWORD=.*#STUDENT_PASSWORD=${PASS}#" .env.example > .env
  chmod 600 .env
  echo "Student password set to: ${PASS}"
fi
# shellcheck disable=SC1091
source .env

say "5/6 Building and starting containers"
chown -R 1000:1000 lab            # uid 1000 = "coder" inside code-server
docker compose up -d --build

echo "Waiting for Ollama..."
for _ in $(seq 1 60); do
  docker compose exec -T ollama ollama list >/dev/null 2>&1 && break
  sleep 2
done
if docker compose exec -T ollama ollama list | grep -q "^${LAB_MODEL}"; then
  echo "Model ${LAB_MODEL} already present."
else
  echo "Pulling ${LAB_MODEL} (about 5 GB, first time only)..."
  docker compose exec -T ollama ollama pull "${LAB_MODEL}"
fi

say "Boot warm-up service"
# Loads the model at every boot, restarting Ollama once if the first load stalls.
cat > /etc/systemd/system/agentic-lab-warmup.service <<UNIT
[Unit]
Description=Agentic AI lab - load the model onto the GPU at boot
After=docker.service network-online.target
Wants=docker.service network-online.target

[Service]
Type=oneshot
WorkingDirectory=${REPO_DIR}
ExecStart=${REPO_DIR}/deploy/warmup.sh
TimeoutStartSec=2700

[Install]
WantedBy=multi-user.target
UNIT
# Watchdog: every 2 minutes, re-run the warm-up if the model isn't on the GPU.
cat > /etc/systemd/system/agentic-lab-watchdog.service <<UNIT
[Unit]
Description=Agentic AI lab - re-warm the model if it isn't on the GPU
After=docker.service

[Service]
Type=oneshot
WorkingDirectory=${REPO_DIR}
ExecStart=${REPO_DIR}/deploy/watchdog.sh
TimeoutStartSec=2700
UNIT
cat > /etc/systemd/system/agentic-lab-watchdog.timer <<UNIT
[Unit]
Description=Agentic AI lab - check the model every 2 minutes

[Timer]
OnBootSec=5min
OnUnitActiveSec=2min

[Install]
WantedBy=timers.target
UNIT
systemctl daemon-reload
systemctl enable agentic-lab-warmup.service >/dev/null 2>&1
systemctl enable --now agentic-lab-watchdog.timer >/dev/null 2>&1
echo "agentic-lab-warmup.service and agentic-lab-watchdog.timer enabled."
"$REPO_DIR/deploy/warmup.sh" || warn "Warm-up failed; see the checks below."

say "6/6 Checks"
"$REPO_DIR/deploy/check.sh"

cat <<MSG

Done. Students open (through UDF access methods):
  VS Code       port 8080   password: ${STUDENT_PASSWORD}
  Mailpit inbox port 8025   user: student   password: ${STUDENT_PASSWORD}
MSG
