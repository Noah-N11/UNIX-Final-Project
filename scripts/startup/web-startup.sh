#!/bin/bash
set -euo pipefail

LOG_FILE="/var/log/web-startup.log"
exec > >(tee -a "$LOG_FILE") 2>&1

echo "===== Web startup begins: $(date) ====="

# Run common VM configuration
bash /opt/project-startup/common-startup.sh

if ! docker compose version >/dev/null 2>&1; then
    apt-get update
    apt-get install -y docker-compose-plugin || apt-get install -y docker-compose
fi 

APP_DIR="/opt/rag-app"
REPO_URL="https://github.com/Noah-N11/UNIX-Final-Project.git"
BRANCH="app-deployment"
DB_SECRET_NAME="rag-db-password"
get_meta(){
    curl -sf -H "Metadata-Flavor: Google" "http://metadata.google.internal/computeMetadata/v1/instance/attributes/$1" || echo "$2"
}

# clone or update the repo
if [ -d "$APP_DIR/.git" ]; then
    git -C "$APP_DIR" fetch origin
    git -C "$APP_DIR" checkout "$BRANCH"
    git -C "$APP_DIR" pull origin "$BRANCH"
else
    git clone -b "$BRANCH" "$REPO_URL" "$APP_DIR"
fi

cd "$APP_DIR"

# pull runtime config from GCE
DB_HOST="$(get_meta db-host "10.10.0.10")"
DB_PORT="$(get_meta db-port "5432")"
DB_NAME="$(get_meta db-name "ragdb")"
DB_USER="$(get_meta db-user "raguser")"
AI_LB_URL="$(get_meta ai-lb-url "http://10.10.0.20:11434")"
LLM_MODEL="$(get_meta llm-model "llama3.2:1b")"
EMBED_MODEL="$(get_meta embed-model "sentence-transformers/all-MiniLM-L6-v2")"
DB_PASSWORD="$(gcloud secrets versions access latest --secret="$DB_SECRET_NAME")"

cat > "$APP_DIR/.env" <<EOF
DB_HOST=${DB_HOST}
DB_PORT=${DB_PORT}
DB_NAME=${DB_NAME}
DB_USER=${DB_USER}
DB_PASSWORD=${DB_PASSWORD}
AI_LB_URL=${AI_LB_URL}
LLM_MODEL=${LLM_MODEL}
EMBED_MODEL=${EMBED_MODEL}
EOF
chmod 600 "$APP_DIR/.env"

docker compose -f docker-compose.app.yml up -d --build

echo "===== Web startup completed: $(date) ====="