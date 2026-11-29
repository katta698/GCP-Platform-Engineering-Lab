# Week 15 — reproduce it

Put a global external Application Load Balancer, a Cloud Armor policy and
Cloud CDN in front of a VM, measure what the WAF protects, close the gap, and
tear it down. The finding is in [README.md](./README.md).

## Prerequisites

| | |
| --- | --- |
| **Week 01** | The network hub project, with `compute.googleapis.com` enabled |
| **Week 02** | The federated pipeline — `tf-apply` through Workload Identity Federation, no key |
| **Week 04** | The `hub` VPC and its `dev-us-central1` subnet. This week creates no network |
| **Budget alert** | One exists on the billing account. It alerts; it does not cap. See `docs/COST-GUARDRAILS.md` |

No permissions were added this week. Week 13's grants
(`compute.securityAdmin`, `compute.instanceAdmin.v1` on the platform folder)
already cover the load balancer, the security policy and the instance group.

**Week 03's org policies constrain the build.** `iam.allowedPolicyMemberDomains`
rules out the Cloud Run design (below), and the VM metadata must carry
`enable-oslogin` and `block-project-ssh-keys` or creation is refused outright.

## Environment

| | |
| --- | --- |
| Terraform | `>= 1.9` (ran on 1.14.8) |
| `hashicorp/google` | `~> 6.0` |
| HCP workspace | `gcp-week-15`, organization `Katta`, project **GCP Platform Lab** |
| Execution | HCP Terraform, remote, WIF dynamic credentials |
| `gcloud` | Any current version. On Windows it emits CRLF — the script strips it |
| `curl` | For the measurement |

The `cloud {}` block pins `project = "GCP Platform Lab"`. Without it
`terraform init` creates the workspace in HCP's **Default Project**, which does
not inherit the `gcp-wif-credentials` variable set, and the run fails with a
Google application-default-credentials error that points nowhere near the
cause. This needs Terraform 1.6+.

## Configuration

`terraform/terraform.tfvars` is gitignored:

```hcl
project_id = "<your network hub project>"
```

| Variable | Default | Change it if |
| --- | --- | --- |
| `region` | `us-central1` | You want the backend outside the free tier |
| `network` | `hub` | Your VPC has another name |
| `subnetwork` | `dev-us-central1` | Likewise |
| `http_source_ranges` | `["0.0.0.0/0"]` | **Leave it open to deploy.** The measurement needs the bypass to exist before it can close it |

## Deploy

```bash
cd terraform
terraform init
terraform plan        # expect 11 to add
terraform apply
```

Then wait. A global forwarding rule takes a few minutes to start answering,
and the backend service reports no healthy backends until the MIG's instance
has booted and the health check has passed. A `502` from the load balancer in
the first few minutes is the backend not being ready, not a misconfiguration.

```bash
LB=$(terraform output -raw lb_ip)
until [ "$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 "http://$LB/")" = 200 ]; do sleep 15; done
```

## Measure

```bash
./scripts/close-bypass.sh --json docs/bypass.json
```

Three stages, one variable — the firewall rule's source ranges. It sends the
same SQL-injection-shaped request through the load balancer and straight at
the backend's own external address, narrows the rule to Google's load balancer
and health-check ranges, repeats, then widens it again.

Observed, 2026-11-29 (`docs/evidence/close-bypass.txt`):

```
[14:47:13] open:     LB+attack -> 403   LB normal -> 200   direct -> 200
[14:48:05] closed:   LB+attack -> 403   LB normal -> 200   direct -> 000
[14:48:45] reopened: LB+attack -> 403   LB normal -> 200   direct -> 200
```

The script **aborts** before changing anything if the load balancer does not
return 403 for the attack, or if the direct request does not return 200. A
deployment where Cloud Armor is not blocking, or where the backend is already
unreachable, cannot be written up as a finding. It widens the rule again in a
`trap` on EXIT, INT and TERM, so a Ctrl-C does not leave the backend closed.

The 25-second sleeps are for firewall-rule propagation. Shorter, and the
"closed" reading is a race.

## Verification, and what is missing

This week has **no `validate.sh`**. `close-bypass.sh` carries the assertions
that matter — it refuses to run against a stack where the WAF is not blocking
or the bypass is not open — and its full output is committed under
`docs/evidence/`. A separate resource-existence script was not written, and
writing one now, after teardown, would mean publishing expected output nobody
has run. It is a gap, recorded rather than papered over.

To check the cache claim yourself while the stack is up:

```bash
curl -sI "http://$LB/" ; curl -sI "http://$LB/"
```

Expect no `age` and no `cache-control` header on either. Cloud CDN is enabled;
`CACHE_ALL_STATIC` does not cache `text/html`.

## Teardown

```bash
cd terraform
terraform destroy     # 11 to destroy
```

No manual step. The VPC and subnet belong to Week 04 and are untouched. Verify
nothing survived:

```bash
python ../scripts/check_nothing_running.py
```

## Troubleshooting

| Symptom | Cause | Fix |
| --- | --- | --- |
| `Error 400: One or more users named in the policy do not belong to a permitted customer` | `iam.allowedPolicyMemberDomains` refuses the `allUsers` Cloud Run invoker a serverless NEG needs | Use a VM backend. Do not weaken the policy |
| `Error 403: Permission 'run.services.create' denied` | The federated identity had no Cloud Run role | Moot once the backend is a MIG |
| Apply fails with a Google ADC error on a brand-new workspace | The workspace is in HCP's Default Project and inherits no credentials | Set `project` in the `cloud {}` block, or move the workspace |
| `cdn_policy` rejected at plan time | The provider needs `cache_key_policy` or `signed_url_cache_max_age_sec` when `cdn_policy` is present | Spell the cache key out |
| Backend service refuses the instance group | The group must exist and expose a named port before the backend service references it | `named_port { name = "http" }` on the MIG, `port_name = "http"` on the backend service |
| `502` from the load balancer for the first few minutes | No healthy backend yet | Wait for the health check |
| Status codes read `000000` | `curl` already prints `000` on failure; an `echo 000` fallback doubles it | Take the last three characters |

## Known limitations and what production changes

- **HTTP, not HTTPS.** A Google-managed certificate needs DNS validation on a
  real domain, and the only domain here serves a live site. Production
  terminates TLS at the load balancer with a managed certificate and redirects
  :80 to :443. Nothing about the finding changes — Cloud Armor's position
  relative to the backend is the same on either port.
- **The backend keeps its external IP.** It is the subject of the week. A real
  backend behind a load balancer has no external address at all, which closes
  the second door by construction rather than by firewall rule. The firewall
  narrowing is the *demonstration*; removing the address is the fix.
- **One Cloud Armor rule, at its loosest sensitivity.** `sqli-v33-stable` with
  a single rule ID matches obvious injection and leaves ordinary traffic
  alone, which is what makes one curl a fair test. Production runs the full
  preconfigured rulesets, in preview first, and tunes from the logs.
- **No rate limiting, no adaptive protection, no logging to a sink.** Cloud
  Armor's request logs are where tuning actually happens and nothing here
  consumes them.
- **One backend in one zone.** A global load balancer in front of a
  single-zone MIG is global addressing without global availability.
- **Cloud CDN is on and caching nothing.** Deliberate, and the point of
  figure 04. Production sets `Cache-Control` on cacheable responses, or uses
  `USE_ORIGIN_HEADERS` and makes the origin responsible.
