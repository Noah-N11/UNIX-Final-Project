#!/bin/bash
set -euo pipefail

LOG_FILE="/var/log/ai-startup.log"

exec > >(tee -a "$LOG_FILE") 2>&1

echo "===== AI startup begins: $(date) ====="

bash /opt/project-startup/common-startup.sh

DISK_DEVICE="/dev/disk/by-id/google-model-weights" \
VG_NAME="model_vg" \
LV_NAME="model_lv" \
MOUNT_POINT="/models" \
LV_SIZE="100%FREE" \
bash /opt/project-startup/storage-setup.sh

echo "Model storage configured."

REPO_URL=$(curl -fsSL -H "Metadata-Flavor: Google" \
  http://metadata.google.internal/computeMetadata/v1/instance/attributes/repo-url)

mkdir -p /opt/rag-ai
if [ ! -d /opt/rag-ai/.git ]; then
  git clone --branch main "$REPO_URL" /opt/rag-ai
else
  git -C /opt/rag-ai pull origin main
fi

cd /opt/rag-ai
docker compose -f compose.yaml up -d --scale ollama=2 --remove-orphans

echo "===== AI startup completed: $(date) ====="