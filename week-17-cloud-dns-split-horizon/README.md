# Week 17 — Why can a public name disappear inside a VPC?

Published 17 December 2026: https://jayanthkatta.com/blog/week-17-cloud-dns-split-horizon/

Seven stages ran in Google Cloud Shell on 13 December 2026 with Terraform 1.14.8
and the signed Google provider 6.50.0. Everything was destroyed the same night
and the cleanup checks passed.

## Cost note

| What runs | Rate | Notes |
| --- | --- | --- |
| Cloud DNS managed zone | $0.20/zone/month | three zones here: private, peering, forwarding |
| Cloud DNS queries | $0.40/million | rounds to zero at this volume; no query row appears in the bill |
| 2x e2-micro, no external IP | free tier | `us-central1` |

**Measured cost: $0.000537** - five hundredths of a cent, from the billing
export for usage day 2026-12-13, read on 2026-12-17 once charges settled. Full
query and SKU table in [docs/evidence/22-cost.txt](docs/evidence/22-cost.txt).

`terraform destroy` removed all resources; the teardown took two passes (see
below). Nothing is left running - verified by `scripts/verify-cleanup.sh` and by
the org-wide sweep in `scripts/check_nothing_running.py`.

**If left up**, the only standing charge is the three zones: about **$0.60 a
month**. Cloud DNS bills for the existence of a zone, not for answering, so a
forgotten private zone costs money even when nothing resolves against it.

### Re-applied through HCP Terraform, 17 December 2026

First built in Cloud Shell on local state as an Owner identity. Since re-applied
through HCP Terraform with the lab's federated identities, like every other
week, and the Terraform now carries a `cloud {}` block, `week`/`env`/`managed-by`
labels, explicit service enablement and a `~> 6.50` provider pin.

Running it through the pipeline found three things a hand-built run could not,
all of them invisible to a green `terraform apply`:

- **The CI identity had no Cloud DNS permission at all.** Every managed zone was
  refused with `Error 403: Forbidden, forbidden` and an empty detail field. It
  held compute admin roles at the platform folder and nothing for DNS - which is
  almost certainly why the week was built by hand in the first place.
- **A capability granted to one identity works exactly once.** Plans run as
  `tf-plan` and applies as `tf-apply`. Adding `roles/dns.admin` fixed the create
  and the next plan died refreshing the zone with the same 403. DNS needed both
  halves, matching the existing `compute.viewer` / compute-admin split.
- **The VM startup script had never run outside Cloud Shell.** `server.py` is
  embedded with `file()`, and a Windows checkout gave its shebang a trailing
  carriage return, so the DNS responder never started and the producer refused
  its own connection to port 53. The repository always stored LF; the checkout
  introduced the CR. Fixed with `.gitattributes` at the repo root.

Grants are declared in `week-02-keyless-ci/terraform/main.tf`, not hand-applied.
Per-stage output from the pipeline run is in `docs/evidence/stage-N.out`; the
published figures are from the original run, which it reproduces exactly.

A team wants to override one address. It creates a private zone for the whole domain. What happens to the other names? Two isolated VPCs in the network hub project let us compare the same A queries while changing only the producer's view. The existing hub VPC stays outside the experiment.

![Producer, consumer and query paths](../docs/diagram-style/week-17.svg)

## What it builds

| Component | Decision under test |
| --- | --- |
| Compute Engine | Two private probes, one also running a minimal DNS test responder |
| Cloud DNS | A private zone, a consumer peering zone and a conditional forwarding zone |
| VPC firewall | IAP SSH to tagged probes and TCP/UDP 53 from the forwarding range to one target |

## What changed

| Test | Observed result | Evidence |
| --- | --- | --- |
| Private zone with only an apex record | Producer got NXDOMAIN for www, consumer got two public IPs | [Same query](docs/evidence/10-missing.txt) |
| Add the missing record | Producer got 10.217.1.10, consumer kept both public IPs | [Repair](docs/evidence/12-retest.txt) |
| Peer DNS | Both resolved 10.217.1.10, only the producer connected to TCP 53 | [Lookup](docs/evidence/14-consumer.txt) and [connection](docs/evidence/15-connectivity.txt) |
| Remove and restore forwarding ingress | Direct answer stayed healthy. Forwarding returned SERVFAIL and recovered on a fresh name. | [Failure and recovery](docs/evidence/19-forward-failure.txt) |

## Cleanup and cost

Two DNS API calls failed during destruction. The first pass left two zones and two networks. A new reviewed plan removed just those four at 23:48:55 UTC. Terraform state was empty, the original hub remained and the independent checks found no Week 17 resources. [Cleanup evidence](docs/evidence/21-empty.txt)

The estimate was under $0.10. The settled figure is **$0.000537** - inside that
bound by a factor of 186, which is why the estimate is reported here as an
estimate and the bill is reported as the cost. The first export query returned
no rows because it ran before the charges posted.

[Reproduce the lab](LAB.md) · [Evidence plan](docs/FIGURE_PLAN.md) · [Figure notes](docs/FIGURE_NOTES.md) · [Service review](docs/deprecations.md) · [Google's resolution order](https://docs.cloud.google.com/dns/docs/vpc-name-res-order)
