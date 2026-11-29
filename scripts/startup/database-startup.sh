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

(
    # This command disables Bash tracing so the password can stay out of the startup log.
    set +x

    # This portion checks for the persistent mount so PostgreSQL does not write to the VM boot disk.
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

    # This portion of the code starts up PostgreSQL using the "database.yml" script in the background.
    docker compose -f "$script_dir/database.yml" up -d || exit 1
    repo_dir="${RAG_REPO_DIR:?Set RAG_REPO_DIR to the deployed repo path}"

    # This portion passes the password to psycopg seperately from the connection string.
    export PGPASSWORD="$POSTGRES_PASSWORD"

    # Uses "rag-db" by default to allow for isolated ingestion tests.
    export DATABASE_URL="host=127.0.0.1 port=5432 dbname=${RAG_DB_NAME:-ragdb} user=raguser connect_timeout=5"

    "$repo_dir/.venv/bin/python" - "$repo_dir/scripts/ingest.py" <<'PY'

# This portion keeps trying until a connection with PostgreSQL is secured, and stops if the connection is broken.
import os, subprocess, sys, time, psycopg
deadline = time.monotonic() + 90

while True:
    try:
        with psycopg.connect(os.environ["DATABASE_URL"]) as connection:
            has_chunks = connection.execute("SELECT EXISTS (SELECT 1 FROM document_chunks)").fetchone()[0]
        break
    
    except (psycopg.OperationalError, psycopg.errors.UndefinedTable):
        if time.monotonic() >= deadline:
            raise
        time.sleep(2)

# This section checks if the preexisting chunks in the database match the exact chunks of the documents. If there are new or updated chunks, the database is updated
# to include the new chunks.
if has_chunks:
    print("Doccument chunks already exist in the database, skipping initial ingestion.", flush=True)

else:
    print("Database is empty, running initial ingestion to retrieve contents.", flush=True)
    subprocess.run([sys.executable, sys.argv[1]], check=True)
PY
) || exit 1

echo "===== Database startup and ingestion check succeeded: $(date) ====="