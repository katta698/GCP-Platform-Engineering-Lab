/*
 * Week 16 — Cloud NAT, and then an actual egress control in front of it.
 *
 * The week's claim: a NAT gateway is a CONNECTIVITY device, not an egress
 * control. It gives a workload with no external IP a way out; it does not
 * decide where that workload may go. The control is a proxy with a policy.
 *
 * TWO APPLIES, ON PURPOSE. `enable_proxy` defaults to false.
 *
 *   apply 1  (enable_proxy = false)  router + NAT + probe
 *   apply 2  (enable_proxy = true)   proxy-only subnet, policy, SWP gateway
 *
 * This is not tidiness. The measurement that carries the week — NAT open, an
 * UNAPPROVED host reachable — stops being reproducible the moment a gateway
 * security policy is enforcing. Capturing it requires a state in which the
 * NAT exists and the proxy does not, so the configuration has to be able to
 * express that state. A single apply would make the week's own evidence
 * impossible to collect, which is the figure-plan constraint expressed as
 * code rather than as a comment nobody reads.
 *
 * COST. The Secure Web Proxy gateway bills at $1.25/hour — about 893x the
 * Cloud NAT gateway, and the most expensive resource this lab has created.
 * It exists only while `enable_proxy = true`. Set it back to false, or
 * destroy, the moment the proxy figures are captured.
 *
 * Plain HTTP between the client and the proxy, so no certificate is needed:
 * "TLS certificates are required for Secure Web Proxy only when clients
 * connect to the proxy by using HTTPS". TLS inspection is a different lab and
 * would reintroduce Week 15's real-domain problem. LAB.md says what
 * production adds.
 *
 * All three Secure Web Proxy resources are in the GA `google` provider;
 * google-beta is not needed. Confirmed against the provider schema rather
 * than from memory.
 */

locals {
  labels = {
    week       = "16"
    env        = "platform"
    managed-by = "terraform"
  }
  proxy = var.enable_proxy ? 1 : 0
}

resource "google_project_service" "compute" {
  project            = var.project_id
  service            = "compute.googleapis.com"
  disable_on_destroy = false
}

resource "google_project_service" "networkservices" {
  project            = var.project_id
  service            = "networkservices.googleapis.com"
  disable_on_destroy = false
}

resource "google_project_service" "networksecurity" {
  project            = var.project_id
  service            = "networksecurity.googleapis.com"
  disable_on_destroy = false
}

# ---------------------------------------------------------------------------
# The subject: one VM with no external IP.
#
# Week 04's subnets already have Private Google Access on, so this machine can
# already reach Google APIs. That is precisely why the week is about the
# INTERNET - the interesting question is everything that is not Google.
# ---------------------------------------------------------------------------

resource "google_compute_instance" "probe" {
  name         = "wk16-probe"
  project      = var.project_id
  zone         = "${var.region}-a"
  machine_type = "e2-micro"
  labels       = local.labels

  boot_disk {
    initialize_params {
      image = "debian-cloud/debian-12"
      size  = 10
      type  = "pd-standard"
    }
  }

  # No access_config block: no external IP. That is the whole premise.
  network_interface {
    subnetwork = var.subnetwork
  }

  # Week 03's org policies are enforced org-wide; a VM without these cannot be
  # created at all.
  metadata = {
    enable-oslogin         = "TRUE"
    block-project-ssh-keys = "TRUE"
  }

  depends_on = [google_project_service.compute]
}

# SSH without a public address, so the probe needs no bastion and no NAT in
# order to be reachable for the measurement.
resource "google_compute_firewall" "iap_ssh" {
  name    = "wk16-allow-iap-ssh"
  project = var.project_id
  network = var.network

  # IAP's TCP forwarding range. Not the world.
  source_ranges = ["35.235.240.0/20"]

  allow {
    protocol = "tcp"
    ports    = ["22"]
  }
}

# ---------------------------------------------------------------------------
# Apply 1 — Cloud NAT
#
# A NAT gateway is configuration ON a router, so the router comes first. It
# runs no BGP here; it is the object the gateway attaches to.
# ---------------------------------------------------------------------------

resource "google_compute_router" "nat" {
  name    = "wk16-router"
  project = var.project_id
  region  = var.region
  network = var.network

  depends_on = [google_project_service.compute]
}

resource "google_compute_router_nat" "nat" {
  name    = "wk16-nat"
  project = var.project_id
  region  = var.region
  router  = google_compute_router.nat.name

  # Public NAT. The other value on this field is Private NAT, which is a
  # different product at $0.045/hr against this one's $0.0014 - a 32x
  # difference decided by one radio button.
  type = "PUBLIC"

  nat_ip_allocate_option = "AUTO_ONLY"

  # One subnet, not "all ranges in this VPC". The easy click is the wide one,
  # and the choice is the blast radius of the gateway.
  source_subnetwork_ip_ranges_to_nat = "LIST_OF_SUBNETWORKS"
  subnetwork {
    name                    = var.subnetwork_self_link
    source_ip_ranges_to_nat = ["ALL_IP_RANGES"]
  }

  # Egress you cannot see is egress you cannot audit. Both kinds of event.
  log_config {
    enable = true
    filter = "ALL"
  }
}

# ---------------------------------------------------------------------------
# Apply 2 — the control
#
# Everything below exists only when enable_proxy = true.
# ---------------------------------------------------------------------------

# Secure Web Proxy requires TWO subnets: an ordinary PRIVATE one (Week 04's,
# where the probe sits) and a proxy-only subnet whose purpose cannot be
# changed after creation.
resource "google_compute_subnetwork" "proxy_only" {
  count         = local.proxy
  name          = "wk16-proxy-only"
  project       = var.project_id
  region        = var.region
  network       = var.network
  ip_cidr_range = var.proxy_only_cidr
  purpose       = "REGIONAL_MANAGED_PROXY"
  role          = "ACTIVE"
}

resource "google_network_security_gateway_security_policy" "egress" {
  count    = local.proxy
  name     = "wk16-egress-policy"
  project  = var.project_id
  location = var.region

  depends_on = [google_project_service.networksecurity]
}

# The rule that IS the egress control. Everything else this week is plumbing.
#
# Secure Web Proxy denies by default - the service "blocks all outbound
# traffic until you explicitly allow it" - so this is not hardening an open
# proxy, it is opening a closed one by exactly one host.
resource "google_network_security_gateway_security_policy_rule" "allow_one" {
  count                   = local.proxy
  name                    = "wk16-allow-approved-host"
  project                 = var.project_id
  location                = var.region
  gateway_security_policy = google_network_security_gateway_security_policy.egress[0].name
  enabled                 = true
  priority                = 1000
  basic_profile           = "ALLOW"
  session_matcher         = "host() == '${var.approved_host}'"
  description             = "The only destination this workload may reach"
}

resource "google_network_services_gateway" "swp" {
  count      = local.proxy
  name       = "wk16-swp"
  project    = var.project_id
  location   = var.region
  type       = "SECURE_WEB_GATEWAY"
  ports      = [443]
  scope      = "wk16"
  network    = var.network_self_link
  subnetwork = var.subnetwork_self_link

  gateway_security_policy = google_network_security_gateway_security_policy.egress[0].id

  # Secure Web Proxy creates a router of its own behind the scenes. Without
  # this, that router outlives `terraform destroy` and the proxy-only subnet
  # cannot be deleted while it exists - the same shape of teardown trap as
  # Week 14's hand-restored default route.
  delete_swg_autogen_router_on_destroy = true

  labels = local.labels

  depends_on = [
    google_compute_subnetwork.proxy_only,
    google_project_service.networkservices,
  ]
}
