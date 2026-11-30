# Persistent disk for AI replica 1
resource "google_compute_disk" "ai_model_disk_1" {
  name = "ai-model-disk-1"
  type = "pd-balanced"
  zone = var.zone_ai_1
  size = 100

  labels = {
    project = "ai-infrastructure"
    role    = "ai-model-storage"
  }
}

# Persistent disk for AI replica 2
resource "google_compute_disk" "ai_model_disk_2" {
  name = "ai-model-disk-2"
  type = "pd-balanced"
  zone = var.zone_ai_2
  size = 100

  labels = {
    project = "ai-infrastructure"
    role    = "ai-model-storage"
  }
}

# Persistent disk for RAG database
resource "google_compute_disk" "database_disk" {
  name = "database-data-disk"
  type = "pd-balanced"
  zone = var.zone_db
  size = 50

  labels = {
    project = "ai-infrastructure"
    role    = "database-storage"
  }
}