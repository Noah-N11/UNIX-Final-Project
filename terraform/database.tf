locals {
  db_repo_root = "${path.module}/.."
  db_startup_files = [
    "common-startup.sh",
    "storage-setup.sh",
    "database-startup.sh",
    "database.yml",
    "database-init.sql",
  ]

  db_documents = sort(tolist(fileset("${local.db_repo_root}/docs", "*.md")))
}

resource "google_compute_disk" "database_data" {
  name = "rag-db-tf-data"
  zone = var.db_zone
  type = "pd-balanced"
  size = 20
}

resource "google_service_account" "database_vm" {
  account_id   = "rag-database-vm"
  display_name = "RAG Database VM"
}

resource "google_secret_manager_secret_iam_member" "database_password" {
  project   = var.project_id
  secret_id = "rag-db-password"
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${google_service_account.database_vm.email}"
}

resource "google_compute_instance" "database" {
  name         = "rag-db-tf-01"
  zone         = var.db_zone
  machine_type = "e2-medium"
  tags         = ["allow-iap-ssh"]

  boot_disk {
    initialize_params {
      image = "ubuntu-os-cloud/ubuntu-2404-lts-amd64"
      size  = 25
    }
  }

  attached_disk {
    source      = google_compute_disk.database_data.id
    device_name = "db-storage"
  }

  network_interface {
    subnetwork = google_compute_subnetwork.project_subnet.id
  }

  service_account {
    email  = google_service_account.database_vm.email
    scopes = ["cloud-platform"]
  }

  metadata = {
    startup-script = <<-BOOTSTRAP
            #!/bin/bash
            set -euo pipefail

            export DEBIAN_FRONTEND=noninteractive
            export GCP_PROJECT_ID='${var.project_id}'
            export RAG_REPO_DIR=/opt/rag-project

            apt-get update
            apt-get install -y ca-certificates curl gnupg python3-venv

            if ! command -v gcloud >/dev/null 2>&1; then
                curl -fsSL https://packages.cloud.google.com/apt/doc/apt-key.gpg \
                    | gpg --batch --yes --dearmor -o /usr/share/keyrings/cloud.google.gpg

                printf '%s\n' \
                    'deb [signed-by=/usr/share/keyrings/cloud.google.gpg] https://packages.cloud.google.com/apt cloud-sdk main' \
                    > /etc/apt/sources.list.d/google-cloud-sdk.list

                apt-get update
                apt-get install -y google-cloud-cli
            fi

            install -d /opt/project-startup "$RAG_REPO_DIR/scripts" "$RAG_REPO_DIR/docs"
            %{for filename in local.db_startup_files~}
                printf '%s' '${base64encode(replace(file("${local.db_repo_root}/scripts/startup/${filename}"), "\r\n", "\n"))}' \
                | base64 --decode > '/opt/project-startup/${filename}'
            %{endfor~}

            printf '%s' '${filebase64("${local.db_repo_root}/scripts/ingest.py")}' \
                | base64 --decode > "$RAG_REPO_DIR/scripts/ingest.py"

            %{for filename in local.db_documents~}
                printf '%s' '${filebase64("${local.db_repo_root}/docs/${filename}")}' \
                    | base64 --decode > "$RAG_REPO_DIR/docs/"'${filename}'
            %{endfor~}

            python3 -m venv "$RAG_REPO_DIR/.venv"
            "$RAG_REPO_DIR/.venv/bin/python" -m pip install \
                --index-url https://download.pytorch.org/whl/cpu torch
            "$RAG_REPO_DIR/.venv/bin/python" -m pip install \
                sentence-transformers 'psycopg[binary]' pgvector

            cd "$RAG_REPO_DIR"
            bash /opt/project-startup/database-startup.sh
        BOOTSTRAP
  }

  depends_on = [google_secret_manager_secret_iam_member.database_password]
}