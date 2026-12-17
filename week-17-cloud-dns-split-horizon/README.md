# Week 17 — Why can a public name disappear inside a VPC?

**Draft for review.** Seven stages ran in Google Cloud Shell on 13 December 2026 with Terraform 1.14.8 and the signed Google provider 6.50.0. The cleanup checks passed. The detailed billing export has not settled.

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

The estimate was under $0.10. The first detailed export query returned no rows for the run window. The final cost and billing image are pending.

[Reproduce the lab](LAB.md) · [Evidence plan](docs/FIGURE_PLAN.md) · [Figure notes](docs/FIGURE_NOTES.md) · [Service review](docs/deprecations.md) · [Google's resolution order](https://docs.cloud.google.com/dns/docs/vpc-name-res-order)
