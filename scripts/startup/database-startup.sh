#!/bin/bash
set -euo pipefail

LOG_FILE="/var/log/database-startup.log"

exec > >(tee -a "$LOG_FILE") 2>&1

echo "===== Database startup begins: $(date) ====="

bash /opt/project-startup/common-startup.sh

DISK_DEVICE="/dev/disk/by-id/google-db-storage" \
VG_NAME="rag-vg" \
LV_NAME="db-data" \
MOUNT_POINT="/data/db" \
LV_SIZE="12G" \
bash /opt/project-startup/storage-setup.sh

echo "Database storage configured."

echo "===== Database startup completed: $(date) ====="

(
    set +x

    if ! mountpoint -q /data/db; then
        echo "Mount /data/db before starting PostgreSQL." >&2
        exit 1
    fi

    script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)" || exit 1

    if ! POSTGRES_PASSWORD="$(gcloud secrets versions access latest \
            --secret=rag-db-password \
            --project="${GCP_PROJECT_ID:?Set GCP_PROJECT_ID before running this script.}")"; then
        echo "Could not fetch the database password from Secret Manager." >&2
        exit 1
    fi

    export POSTGRES_PASSWORD
    docker compose -f "$script_dir/database.yml" up -d
) || exit 1

echo "===== Database container launch succeeded: $(date) ====="