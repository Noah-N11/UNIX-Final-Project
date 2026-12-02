resource "google_service_account" "ai_vm" {
  account_id   = "rag-ai-vm"
  display_name = "RAG AI Inference VM Service Account"
}

resource "google_compute_disk" "ai_models_disk" {
  name = "rag-ai-models-disk"
  type = "pd-ssd"
  zone = var.zone
  size = 50
}

resource "google_compute_instance" "ai_vm" {
  name         = "rag-ai-tf-01"
  machine_type = "e2-standard-4" # 4 vCPU, 16 GB RAM (CPU-only)
  zone         = var.zone
  tags         = ["ai-tier", "allow-health-check"]

  boot_disk {
    initialize_params {
      image = "debian-cloud/debian-12"
      size  = 30
    }
  }

  attached_disk {
    source      = google_compute_disk.ai_models_disk.id
    device_name = "models-disk"
  }

  network_interface {
    subnetwork = google_compute_subnetwork.project_subnet.id
    # Internal-only: no external IP
  }

  service_account {
    email  = google_service_account.ai_vm.email
    scopes = ["cloud-platform"]
  }

  metadata = {
    repo-url = var.repo_url
  }

  metadata_startup_script = file("${path.module}/../scripts/startup/ai-startup.sh")
}

resource "google_compute_instance_group" "ai_ig" {
  name      = "rag-ai-ig"
  zone      = var.zone
  instances = [google_compute_instance.ai_vm.id]

  named_port {
    name = "ollama"
    port = 11434
  }
}

resource "google_compute_health_check" "ai_hc" {
  name                = "rag-ai-hc"
  check_interval_sec  = 15
  timeout_sec         = 10
  healthy_threshold   = 2
  unhealthy_threshold = 3

  http_health_check {
    port         = 11434
    request_path = "/api/tags"
  }
}

resource "google_compute_region_backend_service" "ai_backend" {
  name                  = "rag-ai-internal-backend"
  region                = var.region
  protocol              = "TCP"
  load_balancing_scheme = "INTERNAL"
  health_checks         = [google_compute_health_check.ai_hc.id]

  backend {
    group = google_compute_instance_group.ai_ig.id
  }
}

resource "google_compute_forwarding_rule" "ai_internal_lb" {
  name                  = "rag-ai-internal-lb"
  region                = var.region
  load_balancing_scheme = "INTERNAL"
  backend_service       = google_compute_region_backend_service.ai_backend.id
  all_ports             = false
  ports                 = ["11434"]
  subnetwork            = google_compute_subnetwork.project_subnet.id
}