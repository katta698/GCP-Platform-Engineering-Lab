variable "project_id" {
  description = "Project that holds the load balancer, the Cloud Armor policy and the backend."
  type        = string
}

variable "region" {
  description = "Region for the instance group. The load balancer itself is global."
  type        = string
  default     = "us-central1"
}

variable "network" {
  description = "VPC for the backend VM. Week 04's hub network."
  type        = string
  default     = "hub"
}

variable "subnetwork" {
  description = "Subnet for the backend VM."
  type        = string
  default     = "dev-us-central1"
}

variable "http_source_ranges" {
  description = "Who may reach port 80 on the backend directly. Open at first so the bypass can be measured; close-bypass.sh narrows it to Google's load balancer and health check ranges, 130.211.0.0/22 and 35.191.0.0/16, and puts it back."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}
