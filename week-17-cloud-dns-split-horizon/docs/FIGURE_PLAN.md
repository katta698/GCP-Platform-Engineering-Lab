# Week 17 figure plan

Capture 09 and 10 immediately after stage 2. Never advance while an earlier before-state is missing. Record UTC times and sanitized artifacts within 90 minutes. All form pictures are walkthroughs. All changes use Terraform. Keep the source, numbered marks, caption and PDF together.

| # | File | Method | Shows | Stated check |
| --- | --- | --- | --- | --- |
| 01 | `01-baseline-apply.png` | terminal card | Terraform's first apply | **perishable** — Record the resource count before any zones exist |
| 02 | `02-private-probes.png` | console | The two VM rows and their IP columns | **perishable** — Verify both probes are private |
| 03 | `03-baseline.png` | terminal card | Both names queried from both VMs | **perishable** — Check that both public A lookups succeed |
| 04 | `04-zone-form.png` | console | Private visibility and example.com. | **perishable** — Identify the suffix that will affect every child name |
| 05 | `05-scope.png` | console | The producer network selection | **perishable** — Limit the experiment to the producer |
| 06 | `06-private-record.png` | console | The apex A record with a 30 second TTL | **perishable** — Explain which name receives the override |
| 07 | `07-zone-apply.png` | terminal card | Stage 2 apply summary | **perishable** — Tie the DNS change to Terraform |
| 08 | `08-deployed-zone.png` | console | The producer zone and its record list | **perishable** — Check for the absent www name before repair |
| 09 | `09-split.png` | terminal card | Same apex query in both VPCs | **perishable** — Compare addresses returned at the same stage |
| 10 | `10-missing.png` | terminal card | The www query on both VMs | **perishable** — Distinguish NXDOMAIN from timeout and an empty A answer |
| 11 | `11-repair.png` | console | The new www A record | **perishable** — Show the exact change |
| 12 | `12-retest.png` | terminal card | The repeated www query | **perishable** — Check that the producer recovers |
| 13 | `13-peering.png` | console | Consumer visibility and producer target | **perishable** — Explain the direction of DNS peering |
| 14 | `14-consumer.png` | terminal card | Consumer lookup after peering | **perishable** — Compare the consumer answer to stage 3 |
| 15 | `15-connectivity.png` | terminal card | The same TCP socket tested from both VMs | **perishable** — Prove the listener is running before interpreting failure |
| 16 | `16-forwarding.png` | console | The corp.test. suffix and internal target | **perishable** — Show the boundary of conditional forwarding |
| 17 | `17-firewall.png` | console | The ingress source and both port 53 protocols | **perishable** — Explain the path Cloud DNS needs |
| 18 | `18-forward-ok.png` | terminal card | Direct and forwarded queries for before.corp.test | **perishable** — Establish a working path |
| 19 | `19-forward-failure.png` | terminal card | Direct and forwarded blocked.corp.test and recovery on after.corp.test | **perishable** — Separate resolver failure from missing records |
| 20 | `20-destroy.png` | terminal card | Terraform destruction summary | Record the actual deleted count |
| 21 | `21-empty.png` | console | Cloud DNS zone inventory after teardown | Confirm the temporary zones disappeared |
| 22 | `22-cost.png` | console | Lab charges grouped by service after settlement | Compare actual charges with the estimate |
