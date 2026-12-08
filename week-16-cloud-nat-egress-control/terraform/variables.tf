variable "project_id" {
  description = "Project that holds the router, the NAT gateway, the probe and the proxy."
  type        = string
}

variable "region" {
  description = "Region for everything in this week. The probe, the NAT gateway and the proxy must agree."
  type        = string
  default     = "us-central1"
}

variable "network" {
  description = "VPC name. Week 04's hub network."
  type        = string
  default     = "hub"
}

variable "network_self_link" {
  description = "Full self-link of the VPC. Secure Web Proxy takes the self-link, not the name."
  type        = string
}

variable "subnetwork" {
  description = "Subnet name for the probe."
  type        = string
  default     = "dev-us-central1"
}

variable "subnetwork_self_link" {
  description = "Full self-link of the probe's subnet. Both the NAT subnetwork block and the proxy take the self-link."
  type        = string
}

variable "proxy_only_cidr" {
  description = "Range for the REGIONAL_MANAGED_PROXY subnet. Must not overlap the hub's 10.20.x ranges, and its purpose cannot be changed after creation."
  type        = string
  default     = "10.60.0.0/26"
}

variable "approved_host" {
  description = "The one destination the egress policy allows. Everything else is refused by the default deny."
  type        = string
  default     = "example.com"
}

variable "unapproved_host" {
  description = "A destination nobody approved, used only by the measurement script. Not referenced by any resource."
  type        = string
  default     = "neverssl.com"
}

variable "enable_nat" {
  description = "FALSE for apply 1 (probe only), TRUE from apply 2. Separate from enable_proxy because the 'egress fails' measurement needs the probe to exist while the NAT does not - a state that cannot exist if one apply creates both."
  type        = bool
  default     = false
}

variable "enable_proxy" {
  description = "FALSE until the NAT figures are captured, TRUE for apply 3. The 'egress is open' measurement needs the NAT to exist while the proxy does not. The gateway bills at $1.25/hour while this is true."
  type        = bool
  default     = false
}
