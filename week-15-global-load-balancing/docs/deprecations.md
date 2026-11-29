# Week 15 — deprecation status of every service used

Read from the deprecation, release-note and pricing pages before any Terraform
was written. Checked 2026-11-28.

| Service | Deprecation page consulted | Checked | Status |
| --- | --- | --- | --- |
| Application Load Balancer (global external) | https://docs.cloud.google.com/load-balancing/docs/application-load-balancer | 2026-11-28 | current, and the recommended mode. The CLASSIC mode is the one being moved away from: Google "recommend that you migrate your existing EXTERNAL resources to EXTERNAL_MANAGED". This week uses EXTERNAL_MANAGED from the start |
| Cloud Armor | https://docs.cloud.google.com/armor/docs/release-notes | 2026-11-28 | current and actively developed - releases in Oct and Nov 2026 added ASN match conditions and request-body inspection. The tier formerly called Managed Protection Plus is now Cloud Armor Enterprise; a tier rename, not a deprecation |
| Cloud CDN | https://docs.cloud.google.com/load-balancing/docs/application-load-balancer | 2026-11-28 | current, enabled as a flag on a backend service. No deprecation notice |
| Cloud Run | https://docs.cloud.google.com/run/docs/release-notes | 2026-11-28 | current. Planned as the backend and **not deployed** - see below; Week 28 is the Cloud Run week |
| Compute Engine (MIG, instance template, health check, firewall rule) | https://docs.cloud.google.com/compute/docs/deprecations | 2026-11-29 | current. The deprecation schedule covers GPU accelerators, CSEKs, the usage report, the container startup agent, serial console features, OS Login POSIX groups, disk throttling metrics, legacy API methods and activity logs. Nothing this week uses appears on it. Checked on the build day, after the backend changed |
| Cloud Load Balancing pricing | https://cloud.google.com/load-balancing/pricing-announce | 2026-11-28 | the only pricing-change announcement on file is the outbound data processing charge effective 2022-10-01, long in effect. Nothing upcoming |

## What the pages settled that shapes the week

**The backend is Compute Engine, not Cloud Run.** A serverless NEG needs
`allUsers` as a Cloud Run invoker so the load balancer's requests are served,
and Week 03's `iam.allowedPolicyMemberDomains` refuses that binding org-wide.
The Cloud Run rows above are kept because they were the basis for the design;
the Compute Engine row was checked the day the backend changed.

**Legacy health checks are not deprecated, and that is the trap.** Checked
2026-11-29 on the health-check concepts page: legacy `httpHealthChecks` are
"not recommended but are sometimes supported" for external Application Load
Balancers with instance-group backends - which is exactly this week's shape,
so a legacy check would have worked and quietly locked the design in. "Only
target pool-based regional external passthrough Network Load Balancers require
legacy health checks. For all other products, you'll use regular health
checks", and "you cannot convert a legacy health check to a health check".
This week uses `google_compute_health_check`.


**The classic/global distinction is a live migration, not history.** Both modes
exist today and differ by `load_balancing_scheme`: `EXTERNAL` is classic,
`EXTERNAL_MANAGED` is the global external Application Load Balancer. An
`EXTERNAL_MANAGED` backend service can attach to an `EXTERNAL` forwarding rule
but not the reverse, which is a one-way door worth not walking through
backwards.

**Cloud Armor attaches to backend SERVICES, not backend buckets.** "Only edge
security policies can be applied to backend buckets", and edge policies match
on a restricted set - origin.asn, origin.ip, origin.region_code,
request.headers, request.method, request.path, request.query, request.scheme -
with no preconfigured WAF rulesets. A bucket backend would have been the
cheapest design and cannot carry the week's claim.

**The caveat that becomes the week's finding.** Cloud Armor "protects
serverless NEGs when traffic is routed through a load balancer". A Cloud Run
service also has its own public URL. Unless ingress is restricted, the WAF
guards one door of a building with two.

## Cost shape, read the same day

| Item | Rate |
| --- | --- |
| Forwarding rule | $0.025/hr for the first five |
| Data processed by the load balancer | $0.008/GiB inbound and outbound |
| Cloud Armor policy | $0.006849315/hr (~$5/month) |
| Cloud Armor rule | $0.001369863/hr (~$1/month each) |
| Cloud Armor requests, global policy | $0.75 per million |
| Cloud Run | free tier covers a lab's request volume |

A three-hour run with one policy and three rules is roughly $0.10. Rates, not
a bill - the measured figure comes from the billing export the day after.
