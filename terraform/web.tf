resource "google_service_account" "web_vm" {
  account_id   = "rag-web-vm"
  display_name = "RAG Web Tier VM Service Account"
}

resource "google_secret_manager_secret_iam_member" "web_db_password" {
  secret_id = "rag-db-password"
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${google_service_account.web_vm.email}"
}

resource "google_compute_instance_template" "web_template" {
  name_prefix  = "rag-web-tmpl-"
  machine_type = "e2-medium"
  tags         = ["web-tier", "allow-health-check"]

  disk {
    source_image = "debian-cloud/debian-12"
    auto_delete  = true
    boot         = true
    disk_size_gb = 30
  }

  network_interface {
    subnetwork = google_compute_subnetwork.project_subnet.id
    # No external IP: egress via Cloud NAT if needed, ingress via External LB only
  }

  service_account {
    email  = google_service_account.web_vm.email
    scopes = ["cloud-platform"]
  }

  metadata = {
    repo-url  = var.repo_url
    db-host   = google_compute_instance.database_vm.network_interface[0].network_ip
    ai-lb-url = "http://${google_compute_forwarding_rule.ai_internal_lb.ip_address}:11434"
  }

  metadata_startup_script = file("${path.module}/../scripts/startup/web-startup.sh")

  lifecycle {
    create_before_destroy = true
  }
}

resource "google_compute_health_check" "web_hc" {
  name                = "rag-web-hc"
  check_interval_sec  = 10
  timeout_sec         = 5
  healthy_threshold   = 2
  unhealthy_threshold = 3

  http_health_check {
    port         = 80
    request_path = "/health"
  }
}

resource "google_compute_region_instance_group_manager" "web_mig" {
  name               = "rag-web-mig"
  base_instance_name = "rag-web"
  region             = var.region

  version {
    instance_template = google_compute_instance_template.web_template.id
  }

  named_port {
    name = "http"
    port = 80
  }

  auto_healing_policies {
    health_check      = google_compute_health_check.web_hc.id
    initial_delay_sec = 180
  }
}

resource "google_compute_region_autoscaler" "web_autoscaler" {
  name   = "rag-web-autoscaler"
  region = var.region
  target = google_compute_region_instance_group_manager.web_mig.id

  autoscaling_policy {
    min_replicas    = 3
    max_replicas    = 6
    cooldown_period = 60

    cpu_utilization {
      target = 0.6
    }
  }
}

# External HTTP Load Balancer
resource "google_compute_backend_service" "web_backend" {
  name                  = "rag-web-backend"
  protocol              = "HTTP"
  port_name             = "http"
  timeout_sec           = 300
  health_checks         = [google_compute_health_check.web_hc.id]
  load_balancing_scheme = "EXTERNAL_MANAGED"

  backend {
    group           = google_compute_region_instance_group_manager.web_mig.instance_group
    balancing_mode  = "UTILIZATION"
    capacity_scaler = 1.0
  }
}

resource "google_compute_url_map" "web_url_map" {
  name            = "rag-web-url-map"
  default_service = google_compute_backend_service.web_backend.id
}

resource "google_compute_target_http_proxy" "web_http_proxy" {
  name    = "rag-web-http-proxy"
  url_map = google_compute_url_map.web_url_map.id
}

resource "google_compute_global_forwarding_rule" "web_forwarding_rule" {
  name                  = "rag-web-http-rule"
  target                = google_compute_target_http_proxy.web_http_proxy.id
  port_range            = "80"
  load_balancing_scheme = "EXTERNAL_MANAGED"
}