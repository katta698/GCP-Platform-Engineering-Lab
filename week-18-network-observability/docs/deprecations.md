# Week 18 service review

| Service | Page consulted | Checked | Status |
| --- | --- | --- | --- |
| VPC Flow Logs | https://docs.cloud.google.com/vpc/docs/release-notes | 2026-12-22 | Actively developed through 2026, nothing deprecated. Dropped-traffic records GA 2026-08-27; TCP connection logging GA 2026-10-07; Cloud NAT annotations and NAT drop reasons GA 2026-10-19; IPv6 encapsulation GA 2026-11-03. The week's premise depends on the August and October additions, so it could not have been written earlier. |
| VPC Flow Logs configuration | https://docs.cloud.google.com/vpc/docs/using-flow-logs | 2026-12-22 | Two APIs configure the same feature: the Compute Engine subnet field and the Network Management API config resource. The documentation recommends the Network Management API "for subnets". Neither is deprecated. See the finding below - the recommendation is not expressible in the GA Terraform provider. |
| Network Intelligence Center | https://docs.cloud.google.com/network-intelligence-center/docs/release-notes | 2026-12-22 | No deprecations in 2026. Flow Analyzer gained packet-drop display 2026-10-05. Network Services Monitoring entered Preview 2026-10-01 and is NOT used here - it covers GKE with ambient networking, which this week does not deploy. |
| Firewall Rules Logging | https://docs.cloud.google.com/vpc/docs/firewall-rules-logging | 2026-12-22 | No deprecation. Remains a per-rule setting, separate from VPC Flow Logs, and off by default. The week turns it on in a later stage precisely to show what it answers that flow logs do not. |
| Compute Engine | https://docs.cloud.google.com/compute/docs/deprecations | 2026-12-22 | e2-micro and the Debian 12 image family are not listed for retirement. |
| Cloud Logging | https://cloud.google.com/stackdriver/pricing | 2026-12-22 | Flow logs are Vended Logs and billed by Cloud Logging separately from Network Telemetry. Both charges are measured from the bill at the end of the week rather than quoted. |

## Read from the deployed provider, not from a page

**The recommended API cannot express the recommended use.** `terraform providers
schema` for `hashicorp/google` 6.50.0 shows
`google_network_management_vpc_flow_logs_config` accepting only
`interconnect_attachment` and `vpn_tunnel`. There is no `network` or `subnet`
argument, so the path the documentation recommends "for subnets" is not
available in the GA provider for subnets at all. This week therefore configures
flow logs through `google_compute_subnetwork.log_config`, and says so.

**The documented default sampling rate is inconsistent between pages.** One
states that the Network Management API keeps 100% of entries by default;
another gives a secondary sampling default of 0.5. The lab reads the value off
the console form and off the deployed subnet rather than quoting either.
