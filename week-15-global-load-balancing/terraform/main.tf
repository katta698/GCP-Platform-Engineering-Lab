/*
 * Week 15 - A global external Application Load Balancer with Cloud CDN and a
 * Cloud Armor policy in front of a serverless backend.
 *
 * The backend is Cloud Run rather than a VM or a bucket, for two reasons that
 * are not convenience:
 *
 *   - Cloud Armor attaches to backend SERVICES. "Only edge security policies
 *     can be applied to backend buckets", and an edge policy cannot use the
 *     preconfigured WAF rulesets this week relies on. A bucket backend is the
 *     cheapest design and cannot carry the claim.
 *   - A serverless NEG needs no instance template, health check or VPC, which
 *     keeps the week about the load balancer rather than about compute.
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

resource "google_project_service" "run" {
  project            = var.project_id
  service            = "run.googleapis.com"
  disable_on_destroy = false
}

resource "google_project_service" "compute" {
  project            = var.project_id
  service            = "compute.googleapis.com"
  disable_on_destroy = false
}

# ---------------------------------------------------------------------------
# The thing being protected.
#
# ingress starts OPEN on purpose. The week's finding is that a WAF in front of
# a service reachable at its own URL protects nothing, and that cannot be shown
# if the door is shut before anyone looks at it. scripts/close-bypass.sh is
# what closes it, and the post shows both states.
# ---------------------------------------------------------------------------

resource "google_cloud_run_v2_service" "app" {
  name     = "wk15-app"
  project  = var.project_id
  location = var.region
  labels   = local.labels

  ingress             = var.cloud_run_ingress
  deletion_protection = false

  template {
    containers {
      image = var.container_image
    }
    scaling {
      min_instance_count = 0
      max_instance_count = 2
    }
  }

  depends_on = [google_project_service.run]
}

# Public so the bypass is demonstrable. A real service would authenticate;
# here the point is which NETWORK PATH reaches it, not who is calling.
resource "google_cloud_run_v2_service_iam_member" "public" {
  project  = var.project_id
  location = google_cloud_run_v2_service.app.location
  name     = google_cloud_run_v2_service.app.name
  role     = "roles/run.invoker"
  member   = "allUsers"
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
# The load balancer
# ---------------------------------------------------------------------------

resource "google_compute_region_network_endpoint_group" "app" {
  name                  = "wk15-neg"
  project               = var.project_id
  region                = var.region
  network_endpoint_type = "SERVERLESS"

  cloud_run {
    service = google_cloud_run_v2_service.app.name
  }
}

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
  }

  backend {
    group = google_compute_region_network_endpoint_group.app.id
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
