output "probe" {
  description = "The VM with no external IP. Reach it with: gcloud compute ssh wk16-probe --tunnel-through-iap"
  value       = google_compute_instance.probe.name
}

output "nat_gateway" {
  description = "The Cloud NAT gateway. Its existence is what opens egress. Empty before apply 2."
  value       = var.enable_nat ? google_compute_router_nat.nat[0].name : ""
}

output "swp_address" {
  description = "The Secure Web Proxy address, once enable_proxy is true. Empty on apply 1."
  value       = var.enable_proxy ? try(google_network_services_gateway.swp[0].addresses[0], "pending") : ""
}

output "approved_host" {
  description = "The one host the egress policy allows."
  value       = var.approved_host
}
