# Week 18 — Turning on logging is not the same as answering the question

A connection times out. Three different logs could tell you why, each behind
its own switch, and a new subnet has all of them off.

## What this gives app teams

| Capability | Who consumes it | What it replaces | What it costs them |
| --- | --- | --- | --- |
| An answer to "was my connection blocked, and by what?" | Any team debugging a timeout | A ticket to the network team, and guesswork | Nothing — the switches are platform-owned |
| Evidence that a denial happened at all | Security, incident review | "The firewall is configured correctly" offered as proof | One log query they can run |

## Cost note

| What runs | Rate (read 2026-12-22) | Notes |
| --- | --- | --- |
| Network Telemetry (flow logs, firewall logs, NAT logs) | **$0.25/GiB**, tiered | **no free tier**; first tier runs to 10,240 GiB/month |
| Cloud Logging vended logs | billed separately | storage and retention, not generation |
| 2x e2-micro, no external IP | free tier | `us-central1` |

**Measured cost: pending.** Read from the billing export about a day after
teardown, with the neighbouring days checked so the Cloud Monitoring baseline
is subtracted rather than assumed.

Nothing is designed to stay running. `terraform destroy` removes all 10
resources; teardown is verified against the service and by the org-wide sweep
in `scripts/check_nothing_running.py`, not by the destroy's exit code.

## What it builds

| Resource | Count | Job |
| --- | --- | --- |
| `google_compute_network` | 1 | its own VPC — the hub's logging settings are not this week's to change |
| `google_compute_subnetwork` | 1 | flow logs **off** at stage 1, on at stage 2 |
| `google_compute_instance` | 2 | client and server, no external IPs |
| `google_compute_firewall` | 3 | IAP shell, one allow, one deny |
| `google_project_service` | 3 | compute, logging, networkmanagement |

10 resources, applied in **three stages** (`enable_flow_logs`,
`enable_firewall_logs`). The staging is not tidiness: the week's before-state
is a subnet with logging off and an empty Logs Explorer, and a single apply
would never pass through it.

**The server listens on both ports.** If it listened only on the permitted one,
a failure on the other could be a closed port rather than the firewall — and a
refusal and a drop are distinguishable from the client. With both bound, the
firewall is the only difference between the two results.

## Running it

See [LAB.md](./LAB.md).
