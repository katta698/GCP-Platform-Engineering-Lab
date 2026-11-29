/*
 * Week 15 - A global external Application Load Balancer with Cloud CDN and a
 * Cloud Armor policy in front of a serverless backend.
 *
 * The backend is a one-instance managed instance group, and that was the
 * SECOND choice. The first was Cloud Run behind a serverless NEG, which needs
 * `allUsers` as an invoker so the load balancer's requests are served. This
 * organization enforces iam.allowedPolicyMemberDomains from Week 03, and it
 * refuses that binding:
 *
 *   Error 400: One or more users named in the policy do not belong to a
 *   permitted customer, perhaps due to an organization policy.
 *
 * With the service requiring authentication, both the guarded and unguarded
 * paths return 403 and the measurement cannot tell them apart. Weakening the
 * domain-restriction policy to make a lab work is the wrong trade, so the
 * backend moved to a VM, where reachability is governed by a firewall rule
 * rather than by IAM members - and a firewall rule is exactly the one
 * variable this week needs to change.
 *
 * A Cloud Storage backend was ruled out earlier: Cloud Armor attaches to
 * backend SERVICES, "only edge security policies can be applied to backend
 * buckets", and an edge policy cannot use the preconfigured WAF rulesets.
 *
 * The load balancer is EXTERNAL_MANAGED, not EXTERNAL. That is the difference
 * between the global external Application Load Balancer and the classic one,
 * and it is a one-way door: an EXTERNAL_MANAGED backend service can attach to
 * an EXTERNAL forwarding rule, but not the reverse.
 *
 * HTTP, not HTTPS. A managed certificate needs DNS validation on a real
 * domain, and the only domain available here serves a live site. LAB.md says
 * what production adds; this is a stated gap, not an oversight.
 */

locals {
  labels = {
    week       = "15"
    env        = "platform"
    managed-by = "terraform"
  }
}

resource "google_project_service" "compute" {
  project            = var.project_id
  service            = "compute.googleapis.com"
  disable_on_destroy = false
}

# ---------------------------------------------------------------------------
# Cloud Armor
#
# One preconfigured WAF ruleset, at its loosest sensitivity. sqli-v33-stable at
# sensitivity 1 matches obvious injection attempts and leaves ordinary traffic
# alone, which is what makes a single curl a fair test rather than a lucky one.
# ---------------------------------------------------------------------------

resource "google_compute_security_policy" "waf" {
  name    = "wk15-waf"
  project = var.project_id

  rule {
    action   = "deny(403)"
    priority = 1000
    match {
      expr {
        expression = "evaluatePreconfiguredExpr('sqli-v33-stable', ['owasp-crs-v030301-id942421-sqli'])"
      }
    }
    description = "Block obvious SQL injection signatures"
  }

  rule {
    action   = "allow"
    priority = 2147483647
    match {
      versioned_expr = "SRC_IPS_V1"
      config {
        src_ip_ranges = ["*"]
      }
    }
    description = "Default allow"
  }

  depends_on = [google_project_service.compute]
}

# ---------------------------------------------------------------------------
# The thing being protected: one small VM serving a page.
#
# It has an EXTERNAL IP on purpose. That address is the second door, and the
# week is about what a WAF in front of the first door is worth while the
# second one is open.
# ---------------------------------------------------------------------------

resource "google_compute_instance_template" "app" {
  name_prefix  = "wk15-app-"
  project      = var.project_id
  machine_type = "e2-micro"
  region       = var.region
  labels       = local.labels

  disk {
    source_image = "debian-cloud/debian-12"
    auto_delete  = true
    boot         = true
    disk_size_gb = 10
    disk_type    = "pd-standard"
  }

  network_interface {
    subnetwork = var.subnetwork
    access_config {}
  }

  # Week 03's constraints are enforced org-wide; a VM without these cannot be
  # created at all.
  metadata = {
    enable-oslogin         = "TRUE"
    block-project-ssh-keys = "TRUE"
    startup-script         = <<-EOT
      #!/bin/bash
      set -e
      printf 'week 15 backend
' > /srv/index.html
      nohup python3 -m http.server 80 --directory /srv >/dev/null 2>&1 &
    EOT
  }

  lifecycle {
    create_before_destroy = true
  }

  depends_on = [google_project_service.compute]
}

resource "google_compute_health_check" "app" {
  name    = "wk15-hc"
  project = var.project_id

  http_health_check {
    port = 80
  }
}

resource "google_compute_instance_group_manager" "app" {
  name               = "wk15-mig"
  project            = var.project_id
  zone               = "${var.region}-a"
  base_instance_name = "wk15-app"
  target_size        = 1

  version {
    instance_template = google_compute_instance_template.app.id
  }

  named_port {
    name = "http"
    port = 80
  }
}

# The bypass, as a firewall rule. Open to the world at first; close-bypass.sh
# narrows it to Google's load balancer and health check ranges, which is the
# one variable the measurement changes.
resource "google_compute_firewall" "http" {
  name    = "wk15-allow-http"
  project = var.project_id
  network = var.network

  source_ranges = var.http_source_ranges

  allow {
    protocol = "tcp"
    ports    = ["80"]
  }
}

# ---------------------------------------------------------------------------
# The load balancer
# ---------------------------------------------------------------------------

resource "google_compute_backend_service" "app" {
  name                  = "wk15-backend"
  project               = var.project_id
  load_balancing_scheme = "EXTERNAL_MANAGED"
  protocol              = "HTTP"
  security_policy       = google_compute_security_policy.waf.id

  # Cloud CDN is one flag. CACHE_ALL_STATIC caches what is safely cacheable
  # without the config having to enumerate it.
  enable_cdn = true
  cdn_policy {
    cache_mode = "CACHE_ALL_STATIC"

    # The provider rejects a cdn_policy block that sets neither a cache key
    # nor signed_url_cache_max_age_sec. Spelling the key out is better than
    # satisfying it with a placeholder: it says exactly what makes two
    # requests "the same request" for caching purposes.
    cache_key_policy {
      include_host         = true
      include_protocol     = true
      include_query_string = true
    }
  }

  health_checks = [google_compute_health_check.app.id]
  port_name     = "http"

  backend {
    group           = google_compute_instance_group_manager.app.instance_group
    balancing_mode  = "UTILIZATION"
    max_utilization = 0.8
  }
}

resource "google_compute_url_map" "app" {
  name            = "wk15-urlmap"
  project         = var.project_id
  default_service = google_compute_backend_service.app.id
}

resource "google_compute_target_http_proxy" "app" {
  name    = "wk15-proxy"
  project = var.project_id
  url_map = google_compute_url_map.app.id
}

resource "google_compute_global_address" "lb" {
  name    = "wk15-lb-ip"
  project = var.project_id
}

resource "google_compute_global_forwarding_rule" "app" {
  name                  = "wk15-fr"
  project               = var.project_id
  load_balancing_scheme = "EXTERNAL_MANAGED"
  port_range            = "80"
  target                = google_compute_target_http_proxy.app.id
  ip_address            = google_compute_global_address.lb.id
  labels                = local.labels
}
