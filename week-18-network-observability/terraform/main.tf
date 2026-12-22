locals {
  labels = {
    week       = "18"
    env        = "dev"
    managed-by = "terraform"
  }

  probes = {
    client = "10.218.0.10"
    server = "10.218.0.20"
  }

  # The port the allow rule permits, and the port it does not. Both are reached
  # from the client in the same command, so the only difference between a
  # success and a timeout is the firewall.
  allowed_port = 8080
  denied_port  = 8443
}

resource "google_project_service" "compute" {
  project            = var.project_id
  service            = "compute.googleapis.com"
  disable_on_destroy = false
}

resource "google_project_service" "logging" {
  project            = var.project_id
  service            = "logging.googleapis.com"
  disable_on_destroy = false
}

resource "google_project_service" "networkmanagement" {
  project            = var.project_id
  service            = "networkmanagement.googleapis.com"
  disable_on_destroy = false
}

# ---------------------------------------------------------------------------
# Network. Its own VPC rather than the Week 04 hub: slot 01 needs a subnet with
# flow logs provably off, and the hub's logging settings are not this week's to
# change.
# ---------------------------------------------------------------------------

resource "google_compute_network" "lab" {
  name                    = "wk18-observed"
  auto_create_subnetworks = false
  depends_on              = [google_project_service.compute]
}

resource "google_compute_subnetwork" "lab" {
  name          = "wk18-observed"
  network       = google_compute_network.lab.id
  ip_cidr_range = "10.218.0.0/24"
  region        = var.region

  # Stage 2. Absent at stage 1, which is what makes slot 01 a real capture of
  # the default rather than a screenshot of something switched off on purpose.
  dynamic "log_config" {
    for_each = var.enable_flow_logs ? [1] : []
    content {
      aggregation_interval = "INTERVAL_5_SEC"
      flow_sampling        = var.flow_sampling
      metadata             = "INCLUDE_ALL_METADATA"
    }
  }
}

# ---------------------------------------------------------------------------
# Probes. No external addresses; reached through IAP.
# ---------------------------------------------------------------------------

resource "google_compute_instance" "probe" {
  for_each     = local.probes
  name         = "wk18-${each.key}"
  zone         = "${var.region}-a"
  machine_type = "e2-micro"
  labels       = local.labels
  tags         = ["wk18-${each.key}"]

  boot_disk {
    auto_delete = true
    initialize_params {
      image = "debian-cloud/debian-12"
      type  = "pd-standard"
      size  = 10
    }
  }

  network_interface {
    subnetwork = google_compute_subnetwork.lab.id
    network_ip = each.value
  }

  metadata = {
    enable-oslogin         = "TRUE"
    block-project-ssh-keys = "TRUE"
  }

  # The server listens on BOTH ports. That matters: if it listened only on the
  # allowed one, a failure on the other port could be a closed port rather than
  # the firewall, and the two are distinguishable from the client (refused
  # arrives at once, a firewall drop times out). With both bound, the firewall
  # is the only difference between the two results, which is what makes the log
  # comparison in slots 09 to 11 mean anything.
  metadata_startup_script = each.key == "server" ? file("${path.module}/listener.sh") : null
}

# ---------------------------------------------------------------------------
# Firewall. Three rules: IAP shell access, one allow, one deny.
# ---------------------------------------------------------------------------

resource "google_compute_firewall" "iap" {
  name          = "wk18-iap"
  network       = google_compute_network.lab.id
  source_ranges = ["35.235.240.0/20"]
  target_tags   = ["wk18-client", "wk18-server"]
  allow {
    protocol = "tcp"
    ports    = ["22"]
  }
}

resource "google_compute_firewall" "allow" {
  name          = "wk18-allow"
  network       = google_compute_network.lab.id
  priority      = 1000
  source_ranges = ["10.218.0.0/24"]
  target_tags   = ["wk18-server"]
  allow {
    protocol = "tcp"
    ports    = [tostring(local.allowed_port)]
  }
}

# The subject of the week. Logging is a SEPARATE switch from the subnet's, and
# off until stage 3 - which is how slot 11 can show a drop record that proves a
# denial happened and cannot say which rule did it.
resource "google_compute_firewall" "deny" {
  name          = "wk18-deny"
  network       = google_compute_network.lab.id
  priority      = 1100
  source_ranges = ["10.218.0.0/24"]
  target_tags   = ["wk18-server"]
  deny {
    protocol = "tcp"
    ports    = [tostring(local.denied_port)]
  }

  dynamic "log_config" {
    for_each = var.enable_firewall_logs ? [1] : []
    content {
      metadata = "INCLUDE_ALL_METADATA"
    }
  }
}
