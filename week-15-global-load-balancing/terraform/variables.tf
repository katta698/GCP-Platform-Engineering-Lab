variable "project_id" {
  description = "Project that holds the load balancer, the Cloud Armor policy and the Cloud Run backend."
  type        = string
}

variable "region" {
  description = "Region for the Cloud Run service and its serverless NEG. The load balancer itself is global."
  type        = string
  default     = "us-central1"
}

variable "container_image" {
  description = "Backend image. Google's public hello container keeps the week about the load balancer rather than about building something to put behind it."
  type        = string
  default     = "us-docker.pkg.dev/cloudrun/container/hello"
}

variable "cloud_run_ingress" {
  description = "Starts as INGRESS_TRAFFIC_ALL so the bypass can be demonstrated. scripts/close-bypass.sh flips it to INGRESS_TRAFFIC_INTERNAL_LOAD_BALANCER and back; that one setting is the week's finding."
  type        = string
  default     = "INGRESS_TRAFFIC_ALL"
}
