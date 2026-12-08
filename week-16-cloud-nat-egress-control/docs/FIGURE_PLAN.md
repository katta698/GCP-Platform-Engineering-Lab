# Figure plan — Week 16

**Written 2026-12-07, before any Terraform.** First week built under
[console-first figures](../../docs/CONSOLE_FIRST_FIGURES.md).

**Goal in one sentence:** give a workload with no external IP a way out to the
internet, then show that giving it a way out is not the same as deciding where
it may go.

**The claim the week tests:** a Cloud NAT gateway is a *connectivity* device,
not an egress control. Turning it on hands the workload the whole internet.
The control is a proxy with a policy, and the difference is measurable in one
`curl` to a host nobody approved.

**Prerequisites:** the hub VPC and its `dev-us-central1` subnet (Week 04); the
federated pipeline (Week 02). Both subnets already have Private Google Access
on, which is *why* this week is about the internet rather than Google APIs — a
VM with no external IP can already reach Google.

---

## What this gives app teams

| Capability | Who consumes it | What it replaces | What it costs them |
| --- | --- | --- | --- |
| Outbound internet for workloads with no public address | Any team running private-only VMs | A public IP per VM, or a hand-built proxy box | Nothing — the gateway is platform-owned |
| An allow-list for where workloads may actually go | Security, compliance | "It's behind NAT" offered as a control | One policy they can read |

---

## Slots

Numbered in the order a reader performs them. **Console unless the Method
column says otherwise**, and every CLI slot carries its one-sentence reason.

| # | File | Method | Shows | Stated check |
| --- | --- | --- | --- | --- |
| 01 | `01-vm-no-external-ip.png` | console | VM Instances list, External IP column empty for the probe | the subject: a workload with no way out |
| 02 | `02-no-nat-yet.png` | console | Cloud NAT page, empty | **perishable** — there is no NAT yet, and there is no way back to this screen |
| 03 | `03-egress-fails.png` | terminal | `curl` to two external hosts, both `000` | **perishable** — the before state; slot 10 replaces it |
| 04 | `04-create-router-form.png` | console | Cloud Router create form: name, network, region | the router is the thing a NAT gateway attaches to |
| 05 | `05-nat-gateway-name-type.png` | console | NAT gateway form: name, NAT type **Public**, router | Public vs Private NAT is the first real choice |
| 06 | `06-nat-subnet-mapping.png` | console | which subnets the gateway serves — all vs selected ranges | the blast radius of the gateway |
| ~~07~~ | ~~`07-nat-ip-allocation.png`~~ | - | merged into slot 06, which frames the same scroll position | retired; see UNUSED.txt |
| 07 | `07-nat-logging-and-ports.png` | console | logging (translations and errors), min ports per VM, timeouts | whether logging is on by default is read off this form, not asserted; egress you cannot see is egress you cannot audit |
| 09 | `09-nat-created.png` | console | the gateway in the Cloud NAT list, status Running | the deploy landed |
| 10 | `10-egress-now-open.png` | terminal | the same two hosts, **both 200** | **the gap** — NAT gave the whole internet, not an approved subset |
| 11 | `11-proxy-only-subnet.png` | console | subnet create form, Purpose = **Regional Managed Proxy** | the one field people get wrong; SWP cannot exist without it |
| 12 | `12-create-security-policy.png` | console | gateway security policy create screen | the policy is a separate object from the proxy |
| 13 | `13-policy-rule-form.png` | console | rule: priority, action **Allow**, session matcher on one host | this rule *is* the egress control |
| 14 | `14-swp-gateway-form.png` | console | SWP gateway: network, subnet, proxy-only subnet, port, policy | where all the pieces are joined |
| 15 | `15-swp-created.png` | console | the gateway with its address, status Active | the control is live |
| 16 | `16-egress-through-proxy.png` | terminal | approved host 200, unapproved host refused by policy | **the post** — same two requests, now different answers |
| 17 | `17-denial-in-logs.png` | console | Logs Explorer showing the refused request | the refusal is auditable, which the NAT path never was |
| 18 | `18-nat-gone.png` | console | Cloud NAT page, empty again | teardown, asked of the service rather than of `destroy` |
| 19 | `19-swp-gone.png` | console | SWP gateways page, empty | the expensive one is really gone |
| 20 | `20-cost.png` | billing export | what the stack actually cost | **cost slot — exempt**; charges settle about a day later |
| 08 | `08-hcp-apply.png` | HCP Terraform | the run list for this week's applies | the deploy that produced everything from slot 09 on |

---

## Correction, 2026-12-07 — a state the plan asked for and the build could not reach

The first version of this plan passed its own swap test and was still wrong.

Slot 03 needs the probe to **exist** and the NAT to **not exist**. The
Terraform created both in one apply, so that state never existed and the
week could not have produced its own before picture. Caught before deploying,
by re-reading the slots against the applies rather than against each other.

The fix is a third apply boundary, `enable_nat`:

| Apply | Flags | Creates | Figures it makes possible |
| --- | --- | --- | --- |
| — | — | nothing | 02 (Cloud NAT page genuinely empty) |
| 1 | both false | probe, IAP firewall | 01, 03 |
| 2 | `enable_nat` | router, NAT gateway | 04–10 |
| 3 | `enable_proxy` | proxy-only subnet, policy, SWP gateway | 11–17 |

**The lesson, recorded because the plan read perfectly well without it:** "can
these two slots be swapped?" and "does this slot's state ever exist?" are
different questions. The swap test checks the order of states that exist. It
says nothing about a state the build never enters.

## Ordering that cannot be swapped

Asked of every adjacent pair: *if these were photographed the other way round,
could the first still be taken?*

**02 before 04.** Once the router and gateway exist, the empty Cloud NAT page
is gone. There is no "show me what this looked like before" in the console.

**03 before 09.** The failing `curl` is only reproducible while there is no
route out. After the NAT gateway is Running, the same command returns 200 and
the before state cannot be recovered without deleting the gateway.

**10 before 12.** This is the one that matters. Slot 10 is the whole premise —
NAT open, *unapproved* host reachable. The moment a gateway security policy is
enforcing, the same request is refused, and the only way back to slot 10's
state is to tear the control down. **Capture 10 immediately after the NAT
apply, before any proxy work starts.**

**18 and 19 after everything.** Obvious, but stated so the teardown figures are
not taken from a stale tab showing a list that happened to be empty earlier.

---

## CLI slots, and why each one is not a console figure

Three of twenty. Each caption will carry its reason, in one sentence:

- **03, 10, 16** — all the same reason: no console screen shows the result of a
  request to a named host. The measurement *is* a request and its status code,
  and the honest surface for that is a terminal.

Everything else in this week is a form with fields in it, and is a console
figure. If any of 04–15 turns out to have no console surface, that is a finding
and the caption says so rather than quietly becoming a `gcloud` line.

---

## Perishable, and when each is captured

| Slot | Captured |
| --- | --- |
| 02 | before the router is created |
| 03 | before the NAT gateway is created |
| 10 | immediately after the NAT apply, before any proxy object exists |

`docs/evidence/_deployed.txt` is written at each apply so
`check_capture_timing.py` can time these against it.

---

## Correction, 2026-12-07 — the HCP apply figure was dropped and should not have been

This plan originally listed the HCP run list under "Not a figure", reasoning
that the week's subject is console forms rather than the pipeline. That was
wrong, and wrong in a way worth recording: **Weeks 14 and 15 both carry an HCP
apply figure**, so dropping it here was changing a series convention, not
applying one. A reader moving between weeks would find the deploy evidence
simply missing from this one.

Restored as slot 21, reader position between 08 and 09. Jay caught it; the
plan's own review did not, because the review asked whether each slot earned
its place and never asked which slots the series always has.

## Not a figure

- **The Terraform.** It builds the environment and a reader can run it
  unchanged; it is not what the lab teaches. Linked, not screenshotted.
- **The firewall rules.** Nothing in this week turns on them, and a rule list
  shows no idea.


## Renumbered at publication, 2026-12-08

The HCP apply was added late (see the correction above) and given slot 21,
on the reasoning that slot numbers are never recycled. That rule is about a
RETIRED slot's number not being reused for different content. It is not a
reason to leave a figure out of reading order, and leaving it there produced
a post whose figures ran 06, 08, **21**, 09 - the same defect AWS Week 21 is
recorded for, which is numbering that does not match the order a reader meets
things.

Renumbered so the sequence ascends:

| Was | Now | Why |
| --- | --- | --- |
| `08-nat-logging-and-ports` | `07-nat-logging-and-ports` | 07 was freed when the IP-allocation slot merged into 06 |
| `21-hcp-apply` | `08-hcp-apply` | its reader position, between the gateway form and the gateway existing |

Published order is now `01 02 03 04 05 06 07 08 09 10 11 15 16 17 18 19`.
The gaps at 12-14 are the retired policy and gateway forms and at 20 the cost
slot; gaps are fine, inversions are not.
