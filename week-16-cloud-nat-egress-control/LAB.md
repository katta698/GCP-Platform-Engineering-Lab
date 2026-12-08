# Week 16 — reproduce it

Give a private-only VM a way to the internet, prove that way is not a control,
put a real control in front of it, and tear it all down. The finding is in
[README.md](./README.md).

## Prerequisites

| | |
| --- | --- |
| **Week 01** | The network hub project with `compute.googleapis.com` enabled |
| **Week 02** | The federated pipeline — `tf-apply` through Workload Identity Federation, no key |
| **Week 04** | The `hub` VPC and its `dev-us-central1` subnet. This week creates no VPC |
| **IAP** | `gcloud compute ssh --tunnel-through-iap` must work; the probe has no public address |
| **Budget alert** | One exists on the billing account. It alerts; it does not cap. See `docs/COST-GUARDRAILS.md` |

**Before deploying**, make sure the teardown sweep can see a Secure Web Proxy
gateway:

```bash
python scripts/check_nothing_running.py --self-test
```

It must list `the Secure Web Proxy type is actually queried`. At $1.25/hour a
forgotten gateway costs more per day than every week of this lab has cost in
total, and until 2026-12-07 the sweep could not see one.

## Environment

| | |
| --- | --- |
| Terraform | `>= 1.9` (ran on 1.14.8) |
| `hashicorp/google` | `~> 6.0` — all three Secure Web Proxy resources are GA; `google-beta` is not needed |
| HCP workspace | `gcp-week-16`, organization `Katta`, project **GCP Platform Lab** |
| Execution | HCP Terraform, remote, WIF dynamic credentials |

## Configuration

`terraform/terraform.tfvars` is gitignored:

```hcl
project_id           = "<your network hub project>"
network_self_link    = "https://www.googleapis.com/compute/v1/projects/<project>/global/networks/hub"
subnetwork_self_link = "https://www.googleapis.com/compute/v1/projects/<project>/regions/us-central1/subnetworks/dev-us-central1"
```

| Variable | Default | Change it if |
| --- | --- | --- |
| `region` | `us-central1` | Everything must agree — probe, NAT and proxy are all regional |
| `proxy_only_cidr` | `10.60.0.0/26` | It would overlap your hub ranges. **The purpose cannot be changed after creation** |
| `approved_host` | `example.com` | You want a different allow rule |
| `unapproved_host` | `neverssl.com` | Used only by the measurement; no resource references it |
| `enable_nat` | `false` | Stage 2 |
| `enable_proxy` | `false` | Stage 3. **$1.25/hour while true** |

## Deploy — three stages, in this order

The staging exists so the measurements have states to happen in. A single
apply makes the week's own before-picture impossible to take.

```bash
cd terraform
terraform init

# stage 1 — probe only. "Egress fails" needs the VM to exist and the NAT not to.
terraform plan -out=s1 && terraform apply s1

# stage 2 — router + NAT gateway
terraform plan -var='enable_nat=true' -out=s2 && terraform apply s2

# stage 3 — proxy-only subnet, policy, rule, gateway.  METER STARTS HERE.
terraform plan -var='enable_nat=true' -var='enable_proxy=true' -out=s3
terraform apply s3
```

Write `docs/evidence/_deployed.txt` at the first apply and append each later
stage to `docs/evidence/_deploy_stages.txt`, so perishable captures can be
timed. `check_capture_timing.py` parses `_deployed.txt` as **one** timestamp —
keep the stage history in the sibling file.

## Measure

Observed, 2026-12-08, all from the probe (`docs/evidence/`):

```
no NAT          example.com -> 000    neverssl.com -> 000
Cloud NAT on    example.com -> 200    neverssl.com -> 200
via the proxy   example.com -> 200    neverssl.com -> 403
```

Run the staged script with the proxy up:

```bash
./scripts/egress-control.sh --json docs/bypass.json
```

It aborts rather than measuring a stack where the premise does not hold, and
restores the NAT gateway in a trap on every exit path.

## Troubleshooting

| Symptom | Cause | Fix |
| --- | --- | --- |
| `provided subnetwork ... is not part of network ...` when creating the gateway | The SWP gateway wants **relative** names, not `https://` self-links. The subnet really is in that network | Pass `projects/<p>/global/networks/<n>` and `projects/<p>/regions/<r>/subnetworks/<s>` |
| Approved host returns `000` through the proxy while the unapproved one returns `403` | The **proxy-only subnet is not in the NAT gateway's subnet list**, so the proxy has no route out. It can refuse locally and cannot fulfil | Add the proxy-only subnet to the NAT's `subnetwork` blocks |
| `terraform destroy` leaves the proxy-only subnet | SWP creates its own router behind the scenes | `delete_swg_autogen_router_on_destroy = true`, which this module sets |
| Console shows "You need additional access" on every page while `gcloud` says Owner | The browser is signed in as a different Google account | `check_capture_session.py` now compares the account **domain**, not just whether a session exists |
| "Couldn't sign you in / This browser or app may not be secure" | Google refuses OAuth in a browser started with `--remote-debugging-port` | `scripts/screenshots/signin-capture-chrome.bat` opens the same profile with the port off; sign in, close, reopen with the port |

## Teardown

```bash
python scripts/check_figures_before_destroy.py week-16-cloud-nat-egress-control
cd terraform
terraform plan -destroy -var='enable_nat=true' -var='enable_proxy=true' -out=d
terraform apply d          # 11 to destroy
```

Then **ask the services rather than trusting the destroy**:

```bash
gcloud network-services gateways list --location=us-central1
gcloud compute routers list
python ../scripts/check_nothing_running.py
```

All four returned zero on 2026-12-08.

## Known limitations and what production changes

- **Plain HTTP between client and proxy.** Certificates are required only when
  clients reach the proxy over HTTPS. Production terminates TLS at the proxy
  and inspects it, which needs Certificate Manager and a real trust anchor —
  a different lab.
- **The proxy sits beside an open NAT.** Both paths out exist at once, so the
  policy is advice rather than enforcement. Making it unavoidable means
  removing the direct path — exactly the second-door problem Week 15 measured
  on a load balancer.
- **One allow rule, one host.** Production uses URL lists and several rules,
  and `DENY_BY_DEFAULT` as an explicit authorization-policy action rather than
  relying on the implicit default.
- **No TLS inspection, no rate limiting, no logging sink for the proxy.**
  The refusals are visible in Cloud Logging; nothing here consumes them.
- **Single region.** The proxy, the NAT and the probe are all `us-central1`.
  A multi-region workload needs a gateway per region.
