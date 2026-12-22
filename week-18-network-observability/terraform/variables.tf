variable "project_id" {
  description = "Lab project that owns the VPC and the probes."
  type        = string
  nullable    = false
}

variable "region" {
  description = "Region for the subnet and the probes."
  type        = string
  default     = "us-central1"
}

# Two flags, not one, and neither defaults to on.
#
# The week's argument is that logging is a set of SEPARATE switches that are all
# off until somebody throws them. Modelling that as a single `enable_logging`
# would make the Terraform disagree with the point the lab is making - and would
# make slot 11, the drop record with no rule name in it, unreachable, because
# flow logs and firewall logs would always arrive together.
variable "enable_flow_logs" {
  description = "Stage 2. Turns on VPC Flow Logs for the subnet."
  type        = bool
  default     = false
}

variable "enable_firewall_logs" {
  description = "Stage 3. Turns on Firewall Rules Logging for the deny rule."
  type        = bool
  default     = false
}

variable "flow_sampling" {
  description = <<-EOT
    Fraction of flows sampled, 0.0 to 1.0. Set explicitly rather than left to
    the provider default, because the documentation gives two different
    defaults on two different pages and the lab measures what it actually got
    instead of quoting either.
  EOT
  type        = number
  default     = 1.0
  validation {
    condition     = var.flow_sampling > 0 && var.flow_sampling <= 1
    error_message = "flow_sampling must be greater than 0 and at most 1."
  }
}
