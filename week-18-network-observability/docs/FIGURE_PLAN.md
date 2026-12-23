# Figure plan — Week 18

**Written 2026-12-22, before any Terraform.** Third week under
[console-first figures](../../docs/CONSOLE_FIRST_FIGURES.md).

**Goal in one sentence:** turn on the logging a platform team is told to turn
on, and find out which questions it can actually answer.

**The claim the week tests:** a packet that never arrives can leave three
different traces — a flow record, a drop record carrying a reason, and a
firewall log naming the rule. **The default configuration records none of
them**, each is a separate switch, and they answer different questions. Flow
logs can tell you a connection was denied; only firewall logging tells you
*which rule* denied it.

**Prerequisites:** the federated pipeline (Week 02). This week builds its own
VPC rather than using the Week 04 hub, because stage 1 needs a subnet with flow
logs provably off and the hub's settings are not this week's to change.

---

## What this gives app teams

| Capability | Who consumes it | What it replaces | What it costs them |
| --- | --- | --- | --- |
| An answer to "was my connection blocked, and by what?" | Any team debugging a timeout | A ticket to the network team, and guesswork | Nothing — the switches are platform-owned |
| Evidence that a denial happened at all | Security, incident review | "The firewall is configured correctly" offered as proof | One log query they can run |

---

## Slots

Numbered in the order a reader performs them. **Console unless the Method
column says otherwise**, and every terminal slot carries its one-sentence
reason.

| # | File | Method | Shows | Stated check |
| --- | --- | --- | --- | --- |
| 01 | `01-no-flow-logs.png` | console | the VPC Flow Logs page: both scopes, **no configurations at all** | **perishable** — the default nobody chose |
| 02 | `02-firewall-logs-off.png` | console | the deny rule, **Logs: Off** | **perishable** — the second switch, also off |
| 03 | `03-traffic-before.png` | terminal | allowed port succeeds, denied port times out | the behaviour both logs will be asked about |
| 04 | `04-logs-empty.png` | console | Logs Explorer, the flow query, **no entries** | **perishable** — the question is unanswerable before stage 2 |
| ~~05~~ | ~~`05-flow-log-form.png`~~ | - | the console no longer offers flow logs on the subnet form, and its own wizard is an in-page panel the tooling cannot open | retired; see UNUSED.txt |
| 06 | `06-hcp-apply.png` | HCP Terraform | the run list for this week's applies | the deploy that produced everything from 07 on |
| 07 | `07-subnet-logs-on.png` | terminal | the deployed `logConfig`: interval, sampling, metadata, filterExpr | read the values off the deployment, never quote a page |
| 08 | `08-traffic-after.png` | terminal | the same two connections, unchanged | the traffic is the control; only the logging changed |
| 09 | `09-flow-record.png` | console | Logs Explorer: the allowed flow, payload expanded | what a flow record contains |
| 10 | `10-drop-record.png` | console | Logs Explorer: `disposition=DROPPED`, `drop_reason=FIREWALL_DENY` | **the finding** — the denial is now visible in flow logs |
| 11 | `11-no-rule-name.png` | console | the same drop record with no rule identifier anywhere in it | **the gap** — it says denied, not denied *by what* |
| 12 | `12-firewall-log-form.png` | console | the deny rule's logging toggle and metadata choice | the third switch |
| 13 | `13-firewall-record.png` | console | Logs Explorer: the firewall log naming the rule | what the second log answers that the first cannot |
| 14 | `14-sampling.png` | terminal | N connections sent, M records returned | whether a flow log is a count or a sample |
| ~~15~~ | ~~`15-flow-analyzer.png`~~ | - | Flow Analyzer shows example data until the log bucket is upgraded to Observability Analytics | retired; see UNUSED.txt |
| 16 | `16-network-analyzer.png` | console | Network Analyzer findings for this VPC | what it flags that nobody asked it about |
| 17 | `17-torn-down.png` | console | the VPC gone, asked of the service | teardown verified against the cloud, not the exit code |
| 18 | `18-cost.png` | billing export | telemetry and vended-log charges | **cost slot — exempt**; charges settle about a day later |

---

## Ordering that cannot be swapped

Asked of every adjacent pair: *if these were photographed the other way round,
could the first still be taken?*

**01, 02 and 04 before 05.** All three are the before state. Once flow logs are
on there is no console view of a subnet with them off, no empty Logs Explorer
for that query, and the figure would have to be staged.

**04 before 10.** The empty query and the drop record are the same query at two
different times. That is the whole argument, and it only works if the empty one
is real.

**11 before 12.** Slot 11 is the absence of a rule name in the flow record.
Once firewall logging is on, a reader can no longer tell which log the rule name
came from. Capture 11 before the third switch is touched.

**14 after 07.** The sampling measurement needs the rate the subnet actually
got, which is not known until it is deployed.

---

## Terminal slots, and why each is not a console figure

Three of eighteen:

- **03, 08** — a connection succeeding or timing out is a client-side result.
  No console screen shows whether a TCP connect from one VM to another
  returned.
- **14** — the measurement is a count of records against a count of attempts.
  A screenshot of a log list does not establish either number.

Everything else is a form with fields in it, or a log entry, and is a console
figure.

---

## Perishable, and when each is captured

| Slot | Captured |
| --- | --- |
| 01, 02 | before the logging apply |
| 03, 04 | before the logging apply, after the probes exist |
| 11 | after flow logs are on, before firewall logging is on |

`docs/evidence/_deployed.txt` is written at each apply so
`check_capture_timing.py` can time these against it.

---

## Stage boundaries

The staging is not tidiness. Each boundary exists because a figure above needs
a state that a single apply would skip straight past.

| Apply | Flag | Creates | Figures it makes possible |
| --- | --- | --- | --- |
| 1 | — | VPC, subnet, two probes, allow rule, deny rule, **no logging** | 01–04 |
| 2 | `enable_flow_logs` | flow logs on the subnet | 05–11, 14 |
| 3 | `enable_firewall_logs` | logging on the deny rule | 12, 13 |

**Verify at the stage 2 apply, before trusting it:** that adding `log_config`
to the subnet is an **in-place update, not a replacement**. If Terraform
proposes to replace the subnet, the probes go with it, and every stage 1
capture becomes evidence about machines that no longer exist. The plan output
is checked for `must be replaced` before the apply is run, not after.

Asked of this plan, as Week 16's correction taught: *does every slot's state
ever exist?* Slot 11 is the one at risk — it needs flow logs on and firewall
logging off, which is exactly what the stage 2/3 boundary provides. Without
that boundary slot 11 would be unreachable and the week would lose the point
of stage 3.

## Not a figure

- **The Terraform.** It builds the environment and a reader can run it
  unchanged; it is not what the lab teaches. Linked, not screenshotted.
- **The VM list.** Nothing in this week turns on which machines exist.


## Correction, 2026-12-22 — slot 01 was pointed at the wrong screen

The plan asked for the **subnet details page** showing "VPC flow logs: Off".
Captured at stage 1, that page does not show a flow-logs field **at all** when
logging is off - it lists network, region, IP range, gateway, Private Google
Access, Hybrid Subnets and tags, and stops. There is nothing to put a callout
on, and a caption claiming the screen says "Off" would have been describing a
row that is not there.

The dedicated **VPC Flow Logs** page is the honest screen for this slot, and a
better one. It shows the whole hierarchy the feature can attach to -
organization, VPC network, subnet, VLAN attachment, Cloud VPN tunnel - and two
empty tables, one for organization-level configurations and one for
project-level. Nothing anywhere is logging.

It also shows, in the UI, the thing the provider schema implied: the
project-level section has separate tabs for **Subnets** and **Subnets (Compute
Engine API)**. Google surfaces the two configuration paths as different places,
which is worth a figure in its own right at stage 2 - the configuration this
week creates appears under the Compute Engine tab, not the one the
documentation steers you to.

Renamed `01-subnet-logs-off.png` -> `01-no-flow-logs.png`. The old name was
never captured, so no number is retired; the slot simply points somewhere
else.


## Correction, 2026-12-23 — slot 07 became a terminal card

Planned as the subnet details page showing flow logs On. That page shows no
flow-logs field at all (see the slot 01 correction), so the console equivalent
is the "Subnets (Compute Engine API)" tab on the VPC Flow Logs page. The
capture tooling could not land on that tab: the URL parameter does not select
it and the tab click does not register, the same in-page component limitation
that retired slot 05.

Made a terminal card instead, from `gcloud compute networks subnets describe`.
That is not a downgrade - the API output shows the four settings as deployed,
including `filterExpr`, which neither documentation page lists and which the
console tab would not have displayed either.
