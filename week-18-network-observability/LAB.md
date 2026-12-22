# Week 18 — reproduce it

## Prerequisites

| Need | Why |
| --- | --- |
| A lab project with billing enabled | Network Telemetry has no free tier; the charge is small but real |
| `roles/compute.networkAdmin`, `compute.instanceAdmin.v1`, `compute.securityAdmin` | create the VPC, probes and rules |
| `roles/logging.viewer` on the project | read the records the week is about |
| IAP TCP forwarding permission | the probes have no external addresses |
| HCP Terraform workspace `gcp-week-18` in project **GCP Platform Lab** | created by `terraform init` |
| Terraform >= 1.9, `hashicorp/google` ~> 6.50 | `log_config` on subnet and firewall |

The CI identities need **both halves** of any capability, as Week 17 found the
hard way: plans run as `tf-plan`, applies as `tf-apply`. Everything this week
uses is already granted at the platform folder.

## Configuration

```hcl
# terraform.tfvars  (gitignored)
project_id = "your-lab-project"
```

| Variable | Default | What it does |
| --- | --- | --- |
| `enable_flow_logs` | `false` | stage 2 — VPC Flow Logs on the subnet |
| `enable_firewall_logs` | `false` | stage 3 — Firewall Rules Logging on the deny rule |
| `flow_sampling` | `1.0` | set explicitly; the docs give two different defaults |

## Deploy, in three stages

The stages exist so the before-states are reachable. Run them in order and
capture between them — a single apply skips straight past the week's subject.

```bash
cd terraform
terraform init

# Stage 1 - nothing is logged. Capture the subnet, the deny rule, the traffic
# and the empty Logs Explorer BEFORE going further; none of those views exists
# again afterwards.
terraform plan -out=s1.tfplan && terraform apply s1.tfplan

# Stage 2 - flow logs on the subnet.
# CHECK THE PLAN FOR `must be replaced` FIRST. Adding log_config should be an
# in-place update; if the subnet is replaced, the probes go with it and the
# stage 1 captures describe machines that no longer exist.
terraform plan -var enable_flow_logs=true -out=s2.tfplan
terraform show s2.tfplan | grep -c 'must be replaced'   # expect 0
terraform apply s2.tfplan

# Stage 3 - firewall rules logging on the deny rule.
terraform plan -var enable_flow_logs=true -var enable_firewall_logs=true -out=s3.tfplan
terraform apply s3.tfplan
```

## Validate

```bash
# Copy the probe to the client, then run it there.
gcloud compute scp scripts/probe.py wk18-client:/tmp/probe.py \
  --zone us-central1-a --tunnel-through-iap

gcloud compute ssh wk18-client --zone us-central1-a --tunnel-through-iap \
  --command 'python3 /tmp/probe.py pair'
```

Expected, at every stage — the traffic never changes, only the logging:

```
HH:MM:SS UTC 10.218.0.20:8080 ok      0.0Xs
HH:MM:SS UTC 10.218.0.20:8443 timeout 4.00s
```

A `refused` on 8443 means the listener did not start, not that the firewall
worked. Check the startup script before reading anything into the logs:

```bash
gcloud compute ssh wk18-server --zone us-central1-a --tunnel-through-iap \
  --command 'sudo ss -lnt | grep -E ":(8080|8443)"'
```

Both ports must be listening. A passing `terraform apply` says the instance was
created, never that its startup script ran.

### The log queries

```
# Flow records for the allowed connection
resource.type="gce_subnetwork"
log_id("compute.googleapis.com/vpc_flows")
jsonPayload.connection.dest_port=8080

# The drop record for the denied one
resource.type="gce_subnetwork"
log_id("compute.googleapis.com/vpc_flows")
jsonPayload.disposition="DROPPED"

# The firewall rule that did it (stage 3 only)
log_id("compute.googleapis.com/firewall")
jsonPayload.rule_details.reference=~"wk18-deny"
```

### Sampling

```bash
gcloud compute ssh wk18-client --zone us-central1-a --tunnel-through-iap \
  --command 'python3 /tmp/probe.py burst 20'
```

Then count the records the same window produced. Attempts and records are
different numbers; which way they differ, and by how much, is measured rather
than predicted.

## Cleanup

```bash
cd terraform && terraform plan -destroy -out=d.tfplan && terraform apply d.tfplan
```

Then verify against the cloud rather than the exit code:

```bash
gcloud compute networks list --filter="name=wk18-observed"   # expect nothing
python ../../scripts/check_nothing_running.py
```

## Known limitations

- **One subnet, one region.** Flow log volume and sampling behaviour at scale
  are not exercised here, and nothing in this lab establishes what either looks
  like under real traffic.
- **The listener is a toy.** It accepts, writes one line and closes. It is an
  instrument for producing connections, not a service.
- **Log retention is left at the project default.** Retention and export to
  BigQuery are their own cost decision and are not part of this week.
