# Figure notes — Week 16

One entry per figure: **What** the screen is, **Why** the step exists, and the
thing a reader would otherwise miss. Captions come from this file, so the two
cannot drift.

Written with the plan, before capture. Entries marked **[confirm at capture]**
state a question to read off the screen rather than a claim — a note is not a
place to assert a default nobody has looked at.

## 01 — The workload has no way out

- **What:** VM Instances list, the probe's External IP column empty.
- **Why:** the whole week only matters for a machine with no public address; one with an external IP needs none of this.
- **Worth knowing:** no external IP is not the same as no internet access. That is what the next three figures establish.

## 02 — No Cloud NAT exists yet

- **What:** the Cloud NAT page, empty.
- **Why:** the before state, so "we turned it on" has something to be read against.
- **Worth knowing:** perishable. Once a gateway exists there is no console view of its absence.

## 03 — Egress fails

- **What:** `curl` from the probe to two external hosts; both return `000`.
- **Why:** proves the machine really is cut off before anything is created.
- **Worth knowing:** `000` is curl reporting that the connection never opened — a network-layer refusal, not an HTTP error. A terminal is used here because no console screen shows the result of a request to a named host.

## 04 — Create the Cloud Router

- **What:** the Cloud Router create form — name, network, region.
- **Why:** a NAT gateway is configuration *on* a router; the router has to exist first.
- **Worth knowing:** the router here does no BGP. Read off the form: Name, Network and Region carry a required asterisk and **Cloud Router ASN does not** — nor do BGP keepalive interval or BGP identifier. A router that exists only to hang a NAT gateway off never peers with anything, so every BGP field is left empty.

> **On the form figures (04-08).** They show the create forms unfilled, with
> several fields greyed out. That is the form's own behaviour - Region, Cloud
> Router and the whole mapping section stay disabled until a Network is chosen,
> which is itself worth seeing. The console's dropdowns are custom components
> that could not be driven reliably from the capture tooling, and the build is
> performed by Terraform in any case. What these figures teach is which choices
> exist and what each one defaults to; they are not a recording of someone
> filling the form in.

## 05 — Gateway name and NAT type

- **What:** the NAT gateway form: name, NAT type, the router it attaches to.
- **Why:** Public and Private NAT are different products on one form.
- **Worth knowing:** Public NAT reaches the internet; Private NAT translates to other private ranges. "A single Cloud NAT gateway provides either Public NAT or Private NAT" — one gateway cannot do both, and Private NAT costs $0.045/hr against Public's $0.0014.

## 06 — Which subnets the gateway serves

- **What:** the subnet mapping — all ranges, or named ones.
- **Why:** this single choice decides how much of the network gets internet access.
- **Worth knowing:** "all subnets, all ranges" is the easy click and the widest blast radius. Choosing one subnet is the difference between a gateway for a workload and a gateway for the VPC.

## 07 — NAT IP allocation

- **What:** automatic versus manual NAT IP addresses.
- **Why:** it decides whether the egress address is stable.
- **Worth knowing:** automatic is easier and gives you no address to give a third party for allow-listing. Anyone who has been asked "what IP will you call us from?" is choosing manual.

## 08 — Logging, ports and timeouts

- **What:** the advanced section — logging, minimum ports per VM, timeouts.
- **Why:** egress you cannot see is egress you cannot audit, and this is the only screen that offers it.
- **Worth knowing:** three things read off this screen rather than from documentation. **Logging defaults to "No logging"**, and the whole Advanced section is collapsed, so egress goes unaudited by nobody ever opening it. **Min ports per VM is 64 (Default)**. And **TCP time wait shows 120 (Default)** — which contradicts a release note announcing a decrease to 30 for gateways created after 2026-09-30. The gateway this lab created on 2026-12-08 reports `tcpTimeWaitTimeoutSec: 120` from the API, so the form is right and the note is not yet true here.

## 09 — The gateway is running

- **What:** the Cloud NAT list showing the new gateway.
- **Why:** the deploy landed and the next measurement is meaningful.
- **Worth knowing:** status Running means the gateway exists, not that any traffic has succeeded. Slot 10 is the test.

## 10 — Egress is now wide open

- **What:** the same two hosts as slot 03 — **both 200**.
- **Why:** this is the week's premise. One of those hosts is one nobody approved.
- **Worth knowing:** perishable, and the most important ordering constraint in the plan. Once a gateway security policy is enforcing, this state cannot be reproduced without deleting the control. Capture immediately after the NAT apply.

## 11 — Proxy-only subnets are their own category

- **What:** the hub VPC's Subnets tab. Ordinary subnets in one table, **Reserved proxy-only subnets** in a separate one below.
- **Why:** Secure Web Proxy cannot be created without a proxy-only subnet, and this is where you see that it is not just an ordinary subnet with a setting changed.
- **Worth knowing:** the plan asked for the create form showing `Purpose = Regional Managed Proxy`; that panel could not be opened from the capture tooling, and this view is what was taken instead. It makes the same point from the other side — the console files proxy-only subnets separately — but it does not show the Purpose field. Recorded in `UNUSED.txt`.

## 12 — Create the gateway security policy

- **What:** the gateway security policy create screen.
- **Why:** the policy is a separate object from the proxy and is created first.
- **Worth knowing:** the proxy refers to the policy, so the policy exists before the gateway. The split is why "the proxy is up" and "the proxy is enforcing anything" are different statements.

## 13 — The rule that is the actual control

- **What:** the rule form — priority, action, session matcher naming one host.
- **Why:** everything else this week is plumbing; this rule is the egress control.
- **Worth knowing:** Secure Web Proxy has "a default `deny-all` setting that blocks all outbound traffic until you explicitly allow it". The allow rule is not hardening an open proxy — it is opening a closed one.

## 14 — The Secure Web Proxy gateway

- **What:** the gateway form — network, subnet, proxy-only subnet, port, policy.
- **Why:** where the subnets, the policy and the proxy are joined.
- **Worth knowing:** this object bills at **$1.25/hour**, roughly 893 times the Cloud NAT gateway. It is the most expensive thing this lab has ever created and the reason the teardown sweep was taught to see it before this week was built.

## 15 — The proxy is live

- **What:** the gateway list with its address and status.
- **Why:** gives the client an address to send traffic to.
- **Worth knowing:** TLS certificates are "required for Secure Web Proxy only when clients connect to the proxy by using HTTPS". This lab uses plain HTTP, which is why no certificate appears anywhere.

## 16 — Same two requests, different answers

- **What:** the approved host succeeds; the unapproved one is refused by policy.
- **Why:** the finding. The control decides destinations; the NAT gateway never did.
- **Worth knowing:** compare with slot 10 directly — identical commands, and the only change is which thing the traffic leaves through. A terminal is used because the measurement is a request and its status code.

## 17 — The refusal is auditable

- **What:** Logs Explorer showing the denied request.
- **Why:** a control you cannot evidence is not much of a control.
- **Worth knowing:** the NAT path produced nothing comparable. A refusal that leaves a record is the difference between a policy and an intention.

## 18 — Cloud NAT is gone

- **What:** the Cloud NAT page, empty again.
- **Why:** teardown asked of the service rather than inferred from a destroy that exited 0.
- **Worth knowing:** a `terraform destroy` reporting success is a claim about Terraform's state file, not about the cloud.

## 19 — The expensive one is gone

- **What:** the Secure Web Proxy gateways list, empty.
- **Why:** at $1.25/hour this is the figure that matters most at teardown.
- **Worth knowing:** also verified org-wide by `check_nothing_running.py`, which now tracks this type. Two independent answers to the same question.

## 20 — What it cost

- **What:** the billing export for the usage day.
- **Why:** the only honest source for a cost claim.
- **Worth knowing:** read a day after teardown, and the query must not filter `cost > 0` — free-tier discount rows are negative and that filter drops the rows that cancel a charge.

## 21 — The applies that built this

- **What:** the HCP Terraform run list for the `gcp-week-16` workspace.
- **Why:** everything from slot 09 onward exists because of these runs, and the deploy is the one step a reader cannot infer from the console screens.
- **Worth knowing:** three applies, not one. The flags `enable_nat` and `enable_proxy` exist so that the states slots 03 and 10 measure are reachable at all — a single apply would have made the week's own before picture impossible to take.
