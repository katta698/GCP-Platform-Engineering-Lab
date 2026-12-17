# Week 17 figure notes

Figures 01–21 come from the 13 December 2026 run. Console badges restart at 1 per image. The matching legend in each marks file explains the reading order. Terminal figures render sanitized run logs. Figure 22 awaits billing settlement.

## 01 — Terraform's first apply

- **What:** Terraform's first apply.
- **Why:** Eight resources cover two networks, two subnets, two VMs and two IAP firewall rules.
- **Worth knowing:** Cloud Shell uses the dedicated local state for this run.

## 02 — The two VM rows and their IP columns

- **What:** The two VM rows and their IP columns.
- **Why:** Verify both probes are private.
- **Worth knowing:** An empty external IP says nothing about DNS visibility.

## 03 — Both names queried from both VMs

- **What:** Both names queried from both VMs.
- **Why:** Both VMs received the same two public IPv4 addresses. Address order can change.
- **Worth knowing:** Keep the same resolver and record type throughout.

## 04 — Private visibility and example.com.

- **What:** Private visibility for the example.com suffix.
- **Why:** Identify the suffix that will affect every child name.
- **Worth knowing:** This is a walkthrough only. Leave Create untouched.

## 05 — The producer network selection

- **What:** The producer network selection.
- **Why:** Limit the experiment to the producer.
- **Worth knowing:** Selecting the shared hub would change unrelated workloads.

## 06 — The apex A record with a 30 second TTL

- **What:** The apex A record with a 30 second TTL.
- **Why:** Explain which name receives the override.
- **Worth knowing:** The apex record does not create www.

## 07 — The second apply added the zone and apex record

- **What:** The second apply added the zone and apex record.
- **Why:** Tie the DNS change to Terraform.
- **Worth knowing:** The shared hub is outside the private DNS zone.

## 08 — The producer zone and its record list

- **What:** The producer zone and its record list.
- **Why:** Check for the absent www name before repair.
- **Worth knowing:** Include the zone suffix and network.

## 09 — Same apex query in both VPCs

- **What:** Same apex query in both VPCs.
- **Why:** The producer received 10.217.1.10. The consumer still received public IPs.
- **Worth knowing:** A public result may contain several IPs.

## 10 — The www query on both VMs

- **What:** The www query on both VMs.
- **Why:** Distinguish NXDOMAIN from timeout and an empty A answer.
- **Worth knowing:** The consumer’s successful response three seconds later rules out a missing public record.

## 11 — The new www A record

- **What:** The new www A record.
- **Why:** Show the exact change.
- **Worth knowing:** An existing negative response may remain cached.

## 12 — The repeated www query

- **What:** The repeated www query.
- **Why:** Check that the producer recovers.
- **Worth knowing:** The first recorded probe succeeded 17 seconds after the apply. Cache expiry was not timed.

## 13 — Consumer visibility and producer target

- **What:** Consumer visibility and producer target.
- **Why:** Explain the direction of DNS peering.
- **Worth knowing:** There is no IP network peering in this lab.

## 14 — Consumer lookup after peering

- **What:** Consumer lookup after peering.
- **Why:** The consumer switched from the public IPs to the producer’s 10.217.1.10.
- **Worth knowing:** A resolved address does not establish reachability.

## 15 — The same TCP socket tested from both VMs

- **What:** The same TCP socket tested from both VMs.
- **Why:** A successful local connection proves the listener was running when the consumer failed.
- **Worth knowing:** Neither routing nor firewall access is provided across these VPCs.

## 16 — The corp.test. suffix and internal target

- **What:** The corp.test. suffix and internal target.
- **Why:** Show the boundary of conditional forwarding.
- **Worth knowing:** The target is a simulation in the producer VPC.

## 17 — The ingress source and both port 53 protocols

- **What:** The ingress source and both port 53 protocols.
- **Why:** Explain the path Cloud DNS needs.
- **Worth knowing:** The target tag limits the rule to the producer.

## 18 — Direct and forwarded queries for before.corp.test

- **What:** Direct and forwarded queries for before.corp.test.
- **Why:** Both direct and forwarded queries reached the private DNS responder.
- **Worth knowing:** A new name avoids a prior answer.

## 19 — The direct query succeeded while forwarding returned SERVFAIL

- **What:** The direct query succeeded while forwarding returned SERVFAIL.
- **Why:** Separate resolver failure from missing records.
- **Worth knowing:** After restoring ingress, a fresh name returned the correct IP through both paths.

## 20 — The retry removed the remaining four resources

- **What:** The second destroy removed two DNS zones and two VPCs.
- **Why:** Two DNS API connection failures interrupted the original 14-resource cleanup.
- **Worth knowing:** The first plan became stale. We generated a fresh plan against the remaining state.

## 21 — Cloud DNS zone inventory after teardown

- **What:** Cloud DNS zone inventory after teardown.
- **Why:** Confirm the temporary zones disappeared.
- **Worth knowing:** Check the VM, disk and address inventory separately.

## 22 — Lab charges grouped by service after settlement

- **What:** Lab charges grouped by service after settlement.
- **Why:** Compare actual charges with the estimate.
- **Worth knowing:** Include discounts and separate background usage.

## 23 — The HCP Terraform run list

- **What:** every run for the `gcp-week-17` workspace: the seven stage applies and the destroy.
- **Why:** the deploy is the one step a reader cannot infer from a console screen, and this is the only view that shows all of it at once.
- **Worth knowing:** the stages exist so the measurements are reachable. A single apply would create the private zone and its full record set together, and the NXDOMAIN this week is about could never have been observed. Captured after the destroy, so Resources reads 0 - the run history outlives what it built.
