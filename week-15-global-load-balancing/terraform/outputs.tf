output "lb_ip" {
  description = "The load balancer's global address. Every guarded request goes here."
  value       = google_compute_global_address.lb.address
}

output "cloud_run_url" {
  description = "The backend's OWN url. Reaching this directly is the bypass the week closes."
  value       = google_cloud_run_v2_service.app.uri
}

output "security_policy" {
  description = "The Cloud Armor policy attached to the backend service."
  value       = google_compute_security_policy.waf.name
}

output "cloud_run_service" {
  description = "Service name, for the ingress flip in close-bypass.sh."
  value       = google_cloud_run_v2_service.app.name
}
