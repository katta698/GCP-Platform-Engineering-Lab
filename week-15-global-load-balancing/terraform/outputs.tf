output "lb_ip" {
  description = "The load balancer's global address. Every guarded request goes here."
  value       = google_compute_global_address.lb.address
}

output "security_policy" {
  description = "The Cloud Armor policy attached to the backend service."
  value       = google_compute_security_policy.waf.name
}

output "firewall_rule" {
  description = "The rule whose source ranges are the week's one variable."
  value       = google_compute_firewall.http.name
}

output "instance_group" {
  description = "Backend MIG. Its instance's external IP is the second door."
  value       = google_compute_instance_group_manager.app.name
}
