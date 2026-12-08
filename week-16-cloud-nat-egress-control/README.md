# Week 16 — A NAT gateway is not an egress control

Give a workload with no external IP a way out to the internet, then show that
giving it a way out is not the same as deciding where it may go.

## What this gives app teams

| Capability | Who consumes it | What it replaces | What it costs them |
| --- | --- | --- | --- |
| Outbound internet for workloads with no public address | Any team running private-only VMs | A public IP per VM, or a hand-built proxy box | Nothing — the gateway is platform-owned |
| An allow-list for where workloads may actually go | Security, compliance | "It's behind NAT" offered as a control | One policy they can read |

## Cost note

| What runs | Rate (pricing export, 2026-12-06) | Notes |
| --- | --- | --- |
| Cloud NAT gateway | $0.0014/hr | per VM using the gateway |
| Cloud NAT data processing | $0.045/GiB | |
| **Secure Web Proxy gateway** | **$1.25/hr** | ~893× the NAT gateway; ~$900/month if left up |
| SWP data processing | $0.0193/GiB | |
| e2-micro probe, no external IP | free tier | `us-central1` |

**Measured cost: $0.26** (net $0.256611), from the billing export for usage
day 2026-12-08. Full breakdown in `docs/evidence/20-cost.txt`.

| What it actually cost | Net |
| --- | --- |
| Secure Web Proxy gateway | $0.251736 |
| Cloud NAT IP usage | $0.003809 |
| Cloud NAT gateway uptime | $0.001066 |
| e2-micro probe | charged $0.0076, free-tier discounted → $0 |
| Network Intelligence Center | charged $0.006, credited → $0 |

**The proxy is 98% of the bill.** Everything else this week - the gateway, the
router, the probe, the measurements - comes to under half a cent.

**A daily baseline is NOT this week.** The usage day totals $0.46, but
`Time series billed count` (Cloud Monitoring) bills ~$0.24 every day whether
or not anything is deployed: $0.240865 on 2026-12-06 and $0.244304 on
2026-12-07, both days with nothing running. Subtracting it is the difference
between reporting $0.46 and reporting the truth.

**The bill corrected an estimate.** $0.251736 at $1.25/hour is 0.20 hours -
about **12 minutes** of proxy, not the "~25 minutes" first written here from
memory of the session. The SKU is the authority, not the recollection.

`terraform destroy` removed all 11 resources. The hub VPC and its subnets
belong to Week 04 and were not touched.

**The sweep was taught to see the expensive one first.**
`scripts/check_nothing_running.py` did not track
`networkservices.googleapis.com/Gateway` until this week; a forgotten Secure
Web Proxy would have been invisible to the check that proves nothing is
running. That was fixed before anything was deployed.

## What it builds

| Resource | Count | Job |
| --- | --- | --- |
| `google_compute_instance` | 1 | e2-micro probe, **no external IP** — the subject |
| `google_compute_firewall` | 1 | IAP range only, so the probe is reachable without a public address |
| `google_compute_router` | 1 | the object a NAT gateway attaches to; runs no BGP |
| `google_compute_router_nat` | 1 | Public NAT, logging on, mapped to named subnets |
| `google_compute_subnetwork` | 1 | `REGIONAL_MANAGED_PROXY` — Secure Web Proxy cannot exist without one |
| `google_network_security_gateway_security_policy` | 1 | the policy object |
| `google_network_security_gateway_security_policy_rule` | 1 | **the actual control** — allow exactly one host |
| `google_network_services_gateway` | 1 | the Secure Web Proxy itself |
| `google_project_service` | 3 | compute, networkservices, networksecurity |

11 resources, applied in **three stages** (`enable_nat`, `enable_proxy`).
The staging is not tidiness: the measurement needs a state where the NAT
exists and the proxy does not, and another where neither does.

## The finding

One probe, two hosts, three network arrangements. `example.com` is the host
the policy allows; `neverssl.com` is one nobody approved.

| Stage | approved host | unapproved host |
| --- | --- | --- |
| no NAT | 000 | 000 |
| Cloud NAT on | **200** | **200** |
| through the proxy, policy enforcing | **200** | **403** |

`000` is curl reporting a connection that never opened. `403` is the proxy
refusing by policy.

**The middle row is the point.** A NAT gateway is a connectivity device. It
gave the workload the entire internet, including a destination nobody had
approved, and it made no decision about any of it. The control is the policy.

Measurements in `docs/evidence/`, captured by
`scripts/screenshots/capture_terminal.py`, which scans the output as text
before any window opens.

## Three things this week found that the documentation does not say

**A proxy with no route out can refuse but not fulfil.** The first measurement
through the proxy returned `403` for the unapproved host and `000` for the
**approved** one. The proxy-only subnet was not in the NAT gateway's subnet
list, so the proxy could generate a refusal locally and could not complete an
allowed request. A control that can only say no looks like it is working right
up until the allow rule is tested.

**The announced TCP `TIME_WAIT` default has not taken effect.** Google's
release notes say the Cloud NAT default decreases from 120s to 30s for
gateways created after 2026-09-30. A gateway created in `us-central1` on
2026-12-08 reports:

    tcpTimeWaitTimeoutSec: 120

The console create form shows `120 (Default)` too. `docs/deprecations.md` had
already recorded the 30-second figure as fact, from the release note, before
the deployment contradicted it.

**Secure Web Proxy rejects full self-links.** Passing
`https://www.googleapis.com/compute/v1/projects/.../networks/hub` to the
gateway's `network` and `subnetwork` fields fails with:

    provided subnetwork .../dev-us-central1 is not part of network .../hub

The subnet *is* in that network — `gcloud` returns a byte-identical
self-link. The fields want the relative form,
`projects/<project>/global/networks/<name>`. The message blames the topology;
the problem is the shape of the identifier.

## Things worth knowing before you build this

- **Logging is off by default**, and it lives inside an **Advanced
  configurations** section that is collapsed. Egress goes unaudited by nobody
  ever opening it, not by anyone deciding.
- **Public is the pre-selected NAT type.** Private NAT is the same radio group
  and a 32× price difference, for a different job entirely.
- **"Which subnets does this gateway serve" is not a formality.** It is the
  gateway's blast radius, and it is also what decides whether your proxy can
  reach anything.
- **Secure Web Proxy denies by default** — "blocks all outbound traffic until
  you explicitly allow it". The allow rule opens a closed proxy; it does not
  harden an open one.
- **Certificates are conditional.** Required only when clients reach the proxy
  over HTTPS. This lab uses plain HTTP, and the console's Certificate column
  is empty as a result.

## Running it

See [LAB.md](./LAB.md).
