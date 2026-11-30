# Week 15 — A WAF guards one door; the backend has two

A global external Application Load Balancer, a Cloud Armor policy and Cloud CDN
in front of a service. Then the same request is sent around the load balancer,
straight at the backend, to find out what the WAF was actually worth.

## What this gives app teams

| Capability | Who consumes it | What it replaces | What it costs them |
| --- | --- | --- | --- |
| A global anycast address, a cache and a WAF in front of their service | Any team shipping an external endpoint | Designing edge protection per team, and a ticket for every rule | Nothing to configure — the LB and the policy are platform-owned |
| Evidence the protection cannot be walked around | Security review, audit | "The WAF is in front of it" on an architecture slide | One re-runnable command |

## Cost note

| What runs continuously | Rate (read 2026-11-28) | Notes |
| --- | --- | --- |
| 1 global forwarding rule | $0.025/hr | first five rules |
| 1 Cloud Armor policy | $0.006849/hr | ~$5/month |
| 2 Cloud Armor rules | $0.001370/hr each | ~$1/month each |
| Cloud Armor requests | $0.75/million | a lab's volume rounds to nothing |
| Load balancer data processing | $0.008/GiB | in and out |
| 1 e2-micro backend VM | free tier | `us-central1`, within the monthly allowance |
| Cloud CDN | no charge when nothing is cached | and nothing was — see the finding |

The stack ran about 25 minutes. **Measured cost: $0.01** (net $0.012604), read
from the billing export on 2026-11-30, the day after the deploy. Full SKU
breakdown in `docs/evidence/06-cost.txt`.

| What it actually cost | Net |
| --- | --- |
| Cloud Load Balancer forwarding rule, minimum global | $0.008181 |
| Cloud Armor policy | $0.003093 |
| Cloud Armor rule | $0.001237 |
| Vended logs storage, networking telemetry, Armor requests | $0.000077 |
| Cloud CDN cache lookups | $0.000016 |
| e2-micro backend | $0.002214 charged, $0.002214 free-tier discount → $0 |
| Network Intelligence Center | $0.003 charged, fully credited → $0 |

**The forwarding rule is two-thirds of the bill, not the WAF.** Cloud Armor's
policy and rule together came to $0.0043; the load balancer's minimum global
forwarding-rule charge alone was $0.0082. A WAF is cheap; standing up a global
load balancer to put it in front of is what costs.

**Cloud CDN billed $0.000016 of cache lookups while caching nothing.** A lookup
is charged whether or not it finds anything, so "nothing was cached" and "the
CDN cost nothing" are not the same statement.

The day also carries $0.000023 of Cloud Run, fully credited — residue of the
abandoned backend design, not part of what this week deployed.

Note the query does **not** filter `cost > 0`. The e2-micro's free-tier
discount rows are negative; excluding them would report the VM as a cost and
drop the rows that cancel it.

`terraform destroy` removes all 11 resources. The VPC and subnet are Week 04's
and are deliberately left alone; nothing in this week creates a network.

## What it builds

| Resource | Count | Job |
| --- | --- | --- |
| `google_compute_security_policy` | 1 | Cloud Armor — one preconfigured SQLi rule at `deny(403)`, one default allow |
| `google_compute_instance_template` | 1 | e2-micro, Debian 12, a Python HTTP server on :80 |
| `google_compute_instance_group_manager` | 1 | one instance; gives the backend service a group to point at |
| `google_compute_health_check` | 1 | the current kind, not the legacy one |
| `google_compute_firewall` | 1 | **the week's one variable** — who may reach :80 directly |
| `google_compute_backend_service` | 1 | `EXTERNAL_MANAGED`, CDN on, the security policy attached here |
| `google_compute_url_map` | 1 | |
| `google_compute_target_http_proxy` | 1 | |
| `google_compute_global_address` | 1 | the one global anycast address |
| `google_compute_global_forwarding_rule` | 1 | `EXTERNAL_MANAGED`, port 80 |
| `google_project_service` | 1 | `compute.googleapis.com` |

11 resources.

## The finding

One request — `/?id=1' OR '1'='1` — sent three ways, with one firewall rule as
the only variable.

| Firewall source ranges | Through the LB, attack | Through the LB, normal | Straight at the backend |
| --- | --- | --- | --- |
| `0.0.0.0/0` | **403** | 200 | **200** |
| `130.211.0.0/22`, `35.191.0.0/16` | 403 | 200 | **000** |
| `0.0.0.0/0` restored | 403 | 200 | 200 |

The same request was refused at the load balancer and served by the backend's
own address, in the same second. Cloud Armor is attached to the backend
**service**, so it sees traffic that arrives through the load balancer and
nothing else. The WAF is not weak here — it is not in the path.

Narrowing the firewall to the ranges Google's load balancer and health checks
come from left both load-balanced paths untouched and closed the direct one.
`000` is curl reporting the connection never opened.

Measurement in `docs/bypass.json`, produced by `scripts/close-bypass.sh`, which
widens the rule again in a trap on every exit path including Ctrl-C.

## Two more things this week found

**Cloud CDN was enabled and cached nothing.** `CACHE_ALL_STATIC` caches CSS,
JavaScript, fonts, images, video, audio and PDF; "other content types, such as
HTML (text/html) and JSON (application/json), are not cached by default for
successful responses". The backend serves `text/html` with no `Cache-Control`,
so no response was eligible. The headers say so — no `age`, no `cache-control`.
Turning Cloud CDN on is not the same as caching your content.

**An org policy from Week 03 ruled out the obvious design.** The standard
pattern here is Cloud Run behind a serverless NEG, which needs `allUsers` as an
invoker. `iam.allowedPolicyMemberDomains` refuses that binding:

    Error 400: One or more users named in the policy do not belong to a
    permitted customer, perhaps due to an organization policy.

With the service requiring authentication, both the guarded and the unguarded
path return 403 and the measurement cannot tell them apart. Weakening a
domain-restriction control to make a lab work is the wrong trade, so the
backend became a VM — where reachability is a firewall rule, which is the one
variable this week needed anyway.

## Running it

See [LAB.md](./LAB.md).

## Things worth knowing before you build this

- **Cloud Armor attaches to backend SERVICES, not backend buckets.** A bucket
  backend would have been cheaper and cannot carry the claim: "only edge
  security policies can be applied to backend buckets", and an edge policy
  cannot use the preconfigured WAF rulesets.
- **`EXTERNAL_MANAGED` is a one-way door.** It is what makes the load balancer
  the global external Application Load Balancer rather than the classic one.
  An `EXTERNAL_MANAGED` backend service can attach to an `EXTERNAL` forwarding
  rule; the reverse does not work.
- **Legacy health checks are not deprecated**, and would have worked here —
  they are "sometimes supported" for external Application Load Balancers with
  instance-group backends. They also cannot be converted later. Start with
  `google_compute_health_check`.
- **`curl -w '%{http_code}'` already prints `000` when the connection never
  opens.** A `|| echo 000` fallback yields `000000`, which compares unequal to
  `200` and therefore passes while being wrong.
