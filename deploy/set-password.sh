#!/usr/bin/env bash
# deploy/set-password.sh - give a cloned lab server its own student password.
# Usage: sudo ./deploy/set-password.sh 'NewPassword'
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
NEW="${1:?Usage: $0 NEW_PASSWORD}"
[[ -f .env ]] || cp .env.example .env
sed -i "s#^STUDENT_PASSWORD=.*#STUDENT_PASSWORD=${NEW}#" .env
chmod 600 .env
# Recreate only the two containers that read the password; the model stays loaded.
docker compose up -d --force-recreate workbench mailpit
echo "Password updated for VS Code and the Mailpit inbox."
