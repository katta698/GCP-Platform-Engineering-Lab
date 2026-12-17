terraform {
  required_version = ">= 1.9, < 2.0"
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "= 6.50.0"
    }
  }
  # One isolated state in a private, persistent Cloud Shell home directory.
  backend "local" {
    path = "week17.tfstate"
  }
}

variable "project_id" {
  type     = string
  nullable = false
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", var.project_id))
    error_message = "Supply the verified lab project ID."
  }
}

variable "stage" {
  type    = number
  default = 1
  validation {
    condition     = contains([1, 2, 3, 4, 5, 6, 7], var.stage)
    error_message = "Choose a stage from 1 through 7."
  }
}

provider "google" {
  project = var.project_id
  region  = "us-central1"
}

locals {
  sides  = { producer = "10.217.1", consumer = "10.217.2" }
  server = "${local.sides.producer}.10"
}

resource "google_compute_network" "lab" {
  for_each                = local.sides
  name                    = "wk17-${each.key}"
  auto_create_subnetworks = false
}

resource "google_compute_subnetwork" "lab" {
  for_each      = local.sides
  name          = "wk17-${each.key}"
  network       = google_compute_network.lab[each.key].id
  ip_cidr_range = "${each.value}.0/24"
}

resource "google_compute_instance" "probe" {
  for_each     = local.sides
  name         = "wk17-${each.key}"
  zone         = "us-central1-a"
  machine_type = "e2-micro"
  labels       = { lab = "week-17" }
  tags         = ["wk17-${each.key}"]
  boot_disk {
    auto_delete = true
    initialize_params {
      image = "debian-cloud/debian-12"
      type  = "pd-standard"
      size  = 10
    }
  }
  network_interface {
    subnetwork = google_compute_subnetwork.lab[each.key].id
    network_ip = "${each.value}.10"
  }
  metadata = {
    enable-oslogin         = "TRUE"
    block-project-ssh-keys = "TRUE"
  }
  metadata_startup_script = each.key == "producer" ? file("${path.module}/server.py") : null
}

resource "google_compute_firewall" "iap" {
  for_each      = local.sides
  name          = "wk17-iap-${each.key}"
  network       = google_compute_network.lab[each.key].id
  source_ranges = ["35.235.240.0/20"]
  target_tags   = ["wk17-${each.key}"]
  allow {
    protocol = "tcp"
    ports    = ["22"]
  }
}

resource "google_dns_managed_zone" "private" {
  count      = var.stage >= 2 ? 1 : 0
  name       = "wk17-private"
  dns_name   = "example.com."
  visibility = "private"
  private_visibility_config {
    networks {
      network_url = google_compute_network.lab["producer"].self_link
    }
  }
}

resource "google_dns_record_set" "private" {
  for_each     = var.stage < 2 ? toset([]) : (var.stage == 2 ? toset(["example.com."]) : toset(["example.com.", "www.example.com."]))
  managed_zone = google_dns_managed_zone.private[0].name
  name         = each.value
  type         = "A"
  ttl          = 30
  rrdatas      = [local.server]
}

resource "google_dns_managed_zone" "peer" {
  count      = var.stage >= 4 ? 1 : 0
  name       = "wk17-peer"
  dns_name   = "example.com."
  visibility = "private"
  private_visibility_config {
    networks {
      network_url = google_compute_network.lab["consumer"].self_link
    }
  }
  peering_config {
    target_network {
      network_url = google_compute_network.lab["producer"].self_link
    }
  }
}

resource "google_compute_firewall" "forward" {
  count         = contains([5, 7], var.stage) ? 1 : 0
  name          = "wk17-forward"
  network       = google_compute_network.lab["producer"].id
  source_ranges = ["35.199.192.0/19"]
  target_tags   = ["wk17-producer"]
  allow {
    protocol = "udp"
    ports    = ["53"]
  }
  allow {
    protocol = "tcp"
    ports    = ["53"]
  }
}

resource "google_dns_managed_zone" "forward" {
  count      = var.stage >= 5 ? 1 : 0
  name       = "wk17-forward"
  dns_name   = "corp.test."
  visibility = "private"
  private_visibility_config {
    networks {
      network_url = google_compute_network.lab["producer"].self_link
    }
  }
  forwarding_config {
    target_name_servers {
      ipv4_address    = local.server
      forwarding_path = "private"
    }
  }
}
