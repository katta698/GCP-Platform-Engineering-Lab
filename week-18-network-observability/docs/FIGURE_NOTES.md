# Figure notes — Week 18

One entry per figure: **What** the screen is, **Why** the step exists, and the
thing a reader would otherwise miss. Captions come from this file, so the two
cannot drift.

Written with the plan, before capture. Entries marked **[confirm at capture]**
state a question to read off the screen rather than a claim — a note is not a
place to assert a default nobody has looked at.

## 01 — Nothing anywhere is logging

- **What:** the VPC Flow Logs page: the hierarchy the feature can attach to, and two empty configuration tables.
- **Why:** the week is about defaults, and this is the first of three switches that are all off.
- **Worth knowing:** confirmed at capture — the subnet details page does not show a flow-logs field **at all** when logging is off, so "Off" is not something the console says anywhere. The setting is absent rather than displayed. This page also separates **Subnets** from **Subnets (Compute Engine API)** as different tabs, which is the first visible sign that one feature has two configuration paths.

## 02 — The second switch, also off

- **What:** the `wk18-deny` firewall rule, Logs showing Off.
- **Why:** firewall logging is a different switch from the subnet's, on a different object, and nothing turns it on for you.
- **Worth knowing:** perishable. This is the rule the whole week asks about, and at this point it is recording nothing.

## 03 — What the firewall actually does

- **What:** `probe.py pair` from the client: port 8080 connects, 8443 times out.
- **Why:** establishes the behaviour both logs will later be asked to explain.
- **Worth knowing:** the server listens on BOTH ports, so the timeout is the firewall and not a closed port. A refusal would arrive immediately; a drop has to wait for the timeout. A terminal is used because no console screen shows whether a TCP connect from one VM to another returned.

## 04 — The question nobody can answer yet

- **What:** Logs Explorer with the flow-log query, no entries.
- **Why:** this is the state a team is in when the ticket arrives.
- **Worth knowing:** perishable, and the most important before-state in the week. Compare it directly with slot 10 — same query, same traffic, different switch. An empty result here is not "nothing happened"; it is "nothing was recorded".

## 05 — RETIRED

Retired 2026-12-22. The subnet edit form no longer carries a flow-logs section,
and the console's own "Add VPC Flow Logs configuration" wizard is an in-page
panel the capture tooling cannot open — the same limitation that cost Week 16
three slots. Reason and substitute recorded in `docs/UNUSED.txt`.

## 06 — The applies that built this

- **What:** the HCP Terraform run list for the `gcp-week-18` workspace.
- **Why:** everything from slot 07 onward exists because of these runs, and the deploy is the one step a reader cannot infer from a console screen.
- **Worth knowing:** three applies, not one. The flags `enable_flow_logs` and `enable_firewall_logs` exist so the states slots 01–04 and 11 measure are reachable at all. A single apply would turn everything on together and the week would have no before picture and no gap to show.

## 07 — Logging on, and the rate it actually got

- **What:** the subnet details page again, flow logs On, sampling rate visible.
- **Why:** the number the lab quotes from here on has to come from the deployment, not from a page.
- **Worth knowing:** compare with slot 01 — the same screen, one switch apart. **[confirm at capture]** whether the console reports the rate as a fraction or a percentage.

## 08 — The traffic did not change

- **What:** `probe.py pair` again: 8080 ok, 8443 timeout.
- **Why:** the control. If the results moved between slots 03 and 08, the comparison of the logs would be comparing two different things.
- **Worth knowing:** identical to slot 03 by design. The only variable in this week is which switches are on.

## 09 — What a flow record contains

- **What:** Logs Explorer, the allowed connection, payload expanded.
- **Why:** shows the shape of the evidence before asking what is missing from it.
- **Worth knowing:** **[confirm at capture]** which fields are present — five-tuple, bytes, packets, start and end time, and whatever metadata annotation adds. The record describes a flow, not a decision.

## 10 — The denial is visible in flow logs

- **What:** the drop record: `disposition=DROPPED`, `drop_reason=FIREWALL_DENY`.
- **Why:** this is new. Dropped-traffic records reached GA on 2026-08-27 and drop reasons on 2026-10-19; before that, flow logs recorded flows that happened and a denial left nothing here at all.
- **Worth knowing:** the drop record is generated separately from the standard record, and for the destination side only. **[confirm at capture]** whether a corresponding source-side record exists for the same attempt.

## 11 — It says denied, not denied by what

- **What:** the same drop record, scrolled through its full payload, with no rule identifier anywhere in it.
- **Why:** the gap the next stage fills, and the reason firewall logging still exists as a separate switch.
- **Worth knowing:** perishable in an unusual way. Once firewall logging is on, a reader cannot tell which log a rule name came from, so this has to be captured while flow logs are the only thing recording. **[confirm at capture]** that no rule reference appears — if one does, the week's third stage is unnecessary and the post says so instead.

## 12 — The third switch

- **What:** the deny rule's logging toggle and its metadata choice.
- **Why:** a separate object, a separate setting, separately billed.
- **Worth knowing:** this is per rule, not per network. Turning it on for one rule says nothing about the others, which is how a firewall ends up partially audited without anyone deciding that.

## 13 — The rule that did it

- **What:** Logs Explorer, the firewall log entry naming `wk18-deny`.
- **Why:** the answer slot 11 could not give.
- **Worth knowing:** compare the two records for the same connection. One knows a flow was dropped and why in general terms; the other knows which rule evaluated it. Neither is a superset of the other, which is why both switches exist.

## 14 — Attempts against records

- **What:** `probe.py burst`, a known number of connections, against the number of records the same window produced.
- **Why:** a log is only an audit trail if it records everything, and sampling is a configuration choice most people never look at.
- **Worth knowing:** **[confirm at capture]** whether the counts match at the configured rate. A terminal is used because the measurement is two counts, and a screenshot of a log list establishes neither.

## 15 — The same data without SQL

- **What:** Flow Analyzer showing the drops.
- **Why:** the managed view over flow logs, which gained packet-drop display on 2026-10-05.
- **Worth knowing:** it reads the same records as slots 09–11. **[confirm at capture]** whether it surfaces the drop reason, and whether it needs its own enablement or just works once flow logs exist.

## 16 — What it flags that nobody asked

- **What:** Network Analyzer findings for this VPC.
- **Why:** the half of Network Intelligence Center that volunteers information rather than answering a query.
- **Worth knowing:** **[confirm at capture]** what it actually says about a two-VM VPC with one allow and one deny rule. If it finds nothing, that is the result and the figure is retired with the reason — a figure of an empty findings list taken hoping for content is not evidence of anything.

## 17 — Gone, asked of the service

- **What:** the VPC list after teardown, empty.
- **Why:** teardown verified against the cloud rather than inferred from a destroy that exited 0.
- **Worth knowing:** a `terraform destroy` reporting success is a claim about its own state file. The org-wide sweep is the second, independent answer.

## 18 — What it cost

- **What:** the billing export for the usage day.
- **Why:** the only honest source for a cost claim.
- **Worth knowing:** read a day after teardown, with the neighbouring days queried too so the Cloud Monitoring baseline is subtracted rather than assumed — and that baseline is not a constant, it tracks time-series volume and has fallen to zero on days with nothing deployed. The query must not filter `cost > 0`: free-tier discount rows are negative and that filter drops the rows that cancel a charge.
