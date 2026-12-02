#!/usr/bin/env bash
set -euo pipefail

LOG_FILE="/var/log/web-startup.log"
exec > >(tee -a "$LOG_FILE") 2>&1

echo "===== Web startup begins: $(date) ====="

if ! command -v docker >/dev/null 2>&1; then
  apt-get update
  apt-get install -y docker.io git curl
  systemctl enable --now docker
fi

if ! docker compose version >/dev/null 2>&1; then
  mkdir -p /usr/local/lib/docker/cli-plugins
  curl -fsSL "https://github.com/docker/compose/releases/download/v2.29.7/docker-compose-linux-$(uname -m)" \
    -o /usr/local/lib/docker/cli-plugins/docker-compose
  chmod +x /usr/local/lib/docker/cli-plugins/docker-compose
fi

META_URL="http://metadata.google.internal/computeMetadata/v1/instance/attributes"
REPO_URL=$(curl -fsSL -H "Metadata-Flavor: Google" "$META_URL/repo-url")
DB_HOST=$(curl -fsSL -H "Metadata-Flavor: Google" "$META_URL/db-host")
AI_LB_URL=$(curl -fsSL -H "Metadata-Flavor: Google" "$META_URL/ai-lb-url")
DB_PASSWORD=$(gcloud secrets versions access latest --secret="rag-db-password")

mkdir -p /opt/rag-app
if [ ! -d /opt/rag-app/.git ]; then
  git clone --branch main "$REPO_URL" /opt/rag-app
else
  git -C /opt/rag-app pull origin main
fi

cat << ENVEOF > /opt/rag-app/.env
DB_HOST=$DB_HOST
DB_PORT=5432
DB_NAME=ragdb
DB_USER=raguser
DB_PASSWORD=$DB_PASSWORD
AI_LB_URL=$AI_LB_URL
ENVEOF
chmod 600 /opt/rag-app/.env

cd /opt/rag-app
docker compose -f docker-compose.app.yml --env-file .env up -d --build --remove-orphans

echo "===== Web startup completed: $(date) ====="
