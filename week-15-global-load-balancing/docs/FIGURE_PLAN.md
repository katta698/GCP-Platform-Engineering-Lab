# Figure plan — Week 15

**Goal in one sentence:** put a global load balancer with a WAF and a cache in
front of a service, then show that the WAF protects nothing until the service
stops answering its own front door.

**What this gives app teams**

| Capability | Who consumes it | What it replaces | What it costs them |
| --- | --- | --- | --- |
| A global address, caching and a WAF in front of their service | Any team shipping an external endpoint | Designing edge protection per team, and a ticket for every rule | Nothing to configure; the platform owns the LB and the policy |
| Evidence the protection cannot be walked around | Security review, audit | "The WAF is in front of it" on an architecture slide | One command, re-runnable |

**Prerequisites:** the federated pipeline (Week 02). No VPC is required - the
backend is serverless and the load balancer is global.

Slots are numbered in the order a reader performs the steps, and the deploy
comes before anything it produced. Written before any Terraform.

| # | File | Method | Shows | Stated check |
| --- | --- | --- | --- | --- |
| 01 | `01-hcp-apply.png` | HCP Terraform | the run list for the apply that created the stack | the deploy, before any evidence it produced |
| 02 | `02-blocked-via-lb.png` | terminal card | a request with an attack signature through the load balancer, refused 403 by Cloud Armor | the WAF works on the path it guards |
| 03 | `03-bypass-direct.png` | terminal card | **the same request** sent straight to the Cloud Run URL, answered 200 | **perishable** - this is the gap, and slot 05 closes it |
| 04 | `04-cache-hit.png` | terminal card | a repeated request served from Cloud CDN, visible in the response headers | the cache is on and measurable, not asserted |
| 05 | `05-bypass-closed.png` | terminal card | ingress restricted; the direct request now fails while the load-balanced path is unchanged | **the post** - one setting, and the WAF becomes load-bearing |
| 06 | `06-cost.png` | BigQuery billing export | what the stack actually cost | **cost slot - exempt**; charges settle about a day later |

## Perishable

**Slot 03 is perishable.** It is the only view of the bypass working, and slot
05 closes it deliberately. Capture it at the apply, with the real command teed
into `docs/evidence/03-bypass-direct.txt` and a `# captured <UTC>` first line.
Write `docs/evidence/_deployed.txt` at the apply so captures can be timed.

## Why these six

**05 is the post.** Everything before it is setup. The claim an app team cares
about is "the WAF in front of my service actually protects it". The claim the
platform has to get right underneath is that a serverless backend answers its
own URL regardless of what sits in front, and Cloud Armor only sees traffic
"routed through a load balancer". 03 and 05 are the same request before and
after one ingress setting.

**02 exists so 03 means something.** A 403 on the guarded path is what makes
the 200 on the unguarded one a bypass rather than a broken deployment.

**04 is cheap and honest.** A cache either serves a hit or it does not, and the
response headers say which. Asserting "CDN enabled" from a Terraform flag
proves only that the flag is set.

## No figure for

- The URL map, target proxy and forwarding rule. The Terraform run proves they
  exist and a console list of them shows no idea.
- The Cloud Run service itself. It is the thing being protected, not the
  subject.
- The security policy in the console. A rule list is a screenshot of config;
  slot 02 is the same information as behaviour.

---

## Addendum, written at the deploy — the backend changed, the slots did not

Everything above was written before any Terraform, and names Cloud Run as the
backend. The build could not use it: a serverless NEG needs `allUsers` as an
invoker, and Week 03's `iam.allowedPolicyMemberDomains` refuses that binding
org-wide. With the service requiring authentication both paths return 403 and
the measurement cannot distinguish them.

The backend became a one-instance managed instance group. Read the slots with
these two substitutions:

| Plan says | Built as |
| --- | --- |
| "the Cloud Run URL" (slot 03) | the backend VM's own external IP |
| "ingress restricted" (slot 05) | the firewall rule narrowed to `130.211.0.0/22` and `35.191.0.0/16` |

The claim each slot checks is unchanged: the same request, through the load
balancer and around it, before and after one setting closes the second door.
Slot 04's answer came back "no" and the slot is kept — see `UNUSED.txt`.
