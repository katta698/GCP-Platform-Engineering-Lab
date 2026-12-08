# Week 16 — deprecation status of every service used

Read from the deprecation, release-note and pricing sources before any
Terraform was written. Re-run `python scripts/check_deprecations.py
week-16-cloud-nat-egress-control` on publish day and set `verified` to that
date.

| Service | Page consulted | Checked | Status |
| --- | --- | --- | --- |
| Cloud NAT | https://docs.cloud.google.com/nat/docs/overview | 2026-12-06 | current. No deprecation notice, no rename, no successor and no migration path announced. Two kinds exist side by side: "A single Cloud NAT gateway provides either Public NAT or Private NAT" |
| Cloud NAT release notes | https://docs.cloud.google.com/nat/docs/release-notes | 2026-12-07 | current and actively developed — Private NAT gained IPv6-to-IPv4 translation (2026-10-02) and source-based NAT rules (2026-09-28). **One default changed**, see below |
| Cloud Router | https://docs.cloud.google.com/nat/docs/overview | 2026-12-06 | current. Used here only as the object a NAT gateway attaches to; no BGP session is created |
| Secure Web Proxy | https://docs.cloud.google.com/secure-web-proxy/docs/overview | 2026-12-06 | current, under that name. Not folded into Cloud NGFW or any other product. Now also framed for "outbound **agentic** traffic" |
| Secure Web Proxy release notes | https://docs.cloud.google.com/secure-web-proxy/docs/release-notes | 2026-12-07 | current and moving fast. `DENY_BY_DEFAULT` authorization policy action went GA 2026-11-25; Agent Gateway deployment is in Preview (2026-11-12); service rate limiting and global access are in Preview. **No deprecations, renames or breaking changes** |
| Secure Web Proxy setup | https://docs.cloud.google.com/secure-web-proxy/docs/initial-setup-steps | 2026-12-06 | current. Requires a `PRIVATE` subnet and a `REGIONAL_MANAGED_PROXY` proxy-only subnet |
| Compute Engine | https://docs.cloud.google.com/compute/docs/deprecations | 2026-11-29 | current. Nothing this week uses appears on the deprecation schedule (checked for Week 15; the probe VM, instance template and firewall rules are the same objects) |

## What the pages settled that shapes the week

**The announced TCP `TIME_WAIT` change has not taken effect, measured.** The
release notes say: "The default TCP `TIME_WAIT` timeout for Cloud NAT is
scheduled to decrease from 120 seconds to 30 seconds, across all regions",
applying to gateways **created after 2026-09-30**.

This lab created a gateway in `us-central1` on **2026-12-08**, more than two
months after that date, and asked the API what it got:

    tcpTimeWaitTimeoutSec: 120

The console create form agrees - it shows `120 (Default)` in the TCP time wait
field. So on this date, in this region, the old default is still the one you
get.

**This was nearly published as a fact in the other direction.** The first
version of this file reasoned from the release note that "the 30-second default
is what the console form will show". It does not. The release note describes an
intention with a date attached; the gateway describes what happened. Where they
disagree, the deployment wins, and the post says 120 with the API output next
to it.

Unresolved: whether the rollout is incomplete, staged by region, or whether the
note means something narrower than it reads.

**Secure Web Proxy denies by default.** The overview states the service
operates with "a default `deny-all` setting that blocks all outbound traffic
until you explicitly allow it", and `DENY_BY_DEFAULT` as an explicit
authorization-policy action reached GA on 2026-11-25. This matters for how the
week is written: the allow rule is not hardening an open proxy, it is opening a
closed one.

**Certificates are conditional, not required.** "TLS certificates are required
for Secure Web Proxy only when clients — the workloads, applications, or
devices within your network — connect to the proxy by using HTTPS." This lab
has the client reach the proxy over plain HTTP, so no certificate and no real
domain is needed. Week 15 lost its original design to exactly that
requirement; this week avoids it by construction and says so in LAB.md.

**Private NAT is a different product at a different price**, on the same form.
Choosing the wrong radio button on the NAT type field is a 32× price
difference, before any data is processed.

## Cost shape, from Google's pricing export (read 2026-12-06)

Taken from `katta698-gcp-logging.billing_pricing.cloud_pricing_export`, latest
`export_time`, commitment and reservation rows excluded.

| SKU | Unit | Rate |
| --- | --- | --- |
| Networking Cloud Nat Gateway Uptime | HOUR | $0.0014 |
| Networking Cloud Nat Data Processing | GIBIBYTE | $0.045 |
| Networking Private Nat Gateway Uptime | HOUR | $0.045 |
| Networking Private Nat Data Processing | GIBIBYTE | $0.045 |
| **Networking Cloud SWP Standard Gateway** | **HOUR** | **$1.25** |
| Networking Cloud SWP Standard Data Processing | GIBIBYTE | $0.0193 |

**The Secure Web Proxy gateway is the single most expensive resource this lab
has ever created** — about 893× the Cloud NAT gateway, and roughly $900/month
if left running. A ~1.5 hour run is about $1.90, comparable to Week 13's
$1.99 total.

These are rates, not a bill. The measured figure comes from the billing export
the day after teardown.
