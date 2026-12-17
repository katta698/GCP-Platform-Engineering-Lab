# Week 17 — Reproduce the DNS experiment

## Before the clock starts

Use only the verified network hub project. The existing hub network is a read-only control. No shared VPC changes, public IPs, keys, role grants or public zone updates are required. Confirm no overlapping wk17- resources, DNS policies, competing operators or previous Week 17 state. Stop on any conflict.

- Verify the lab identity, billing alerts and a $0.50 stop threshold. Plan 90 minutes for evidence. Budget alerts cannot prevent overrun.
- Confirm Compute Engine, Cloud DNS, OS Login and IAP SSH access, sufficient quota for two E2 micro VMs, 20 GB standard disk, two networks and three zones. The operator needs only the sandbox network, VM, firewall and DNS operations, including dns.networks.targetWithPeeringZone, and IAP tunnel and OS Login access. Check before applying. Do not grant broad roles to fix an error.
- Use Terraform 1.9 or later within 1.x and the pinned Google provider 6.50.0. Run the CLI from the authorized Google Cloud Shell session in a fresh private persistent home directory. Keep one operator and one state. During the HCP outage use this isolated backend only. Never migrate an earlier workspace, export credentials or run a second copy.
- Confirm the screenshot session and private zone form controls. Read [the shot list](docs/FIGURE_PLAN.md) before starting. Document the run in UTC.

## Prepare Cloud Shell

Upload the sanitized Week 17 package to a fresh private directory. From the extracted week directory run the following in Bash. Confirm the selected project in the console before exporting it.

```bash
umask 077
export TF_VAR_project_id="$(gcloud config get-value project)"
bash scripts/verify-cleanup.sh
cd terraform
terraform init
terraform validate
terraform test
test ! -e week17.tfstate
```

On the first run there should be no existing state. Stop if the file already exists. Keep week17.tfstate, its backup and all plans private. Never upload the .terraform directory or any local variable files. Confirm that `terraform version` returns a version number. Some Cloud Shell environments provide an instruction message in place of an executable.

## One stage at a time

Set stage manually. Save and inspect each plan. Reject unrelated projects, unexpected IAM changes, external IPs, replacements or changes outside wk17-. The only expected deletion before cleanup is the forwarding firewall at stage 6.

```bash
stage=1
set -o pipefail
terraform plan -var="stage=$stage" -out=stage.tfplan
terraform show -json stage.tfplan | python3 ../scripts/check_plan.py "$stage" apply
terraform show stage.tfplan
# After reviewing the exact plan
terraform apply stage.tfplan
date -u +%FT%TZ
bash ../scripts/validate-dns.sh "$stage"
```

The scope check assumes consecutive stages. Stop on any error and reconcile state before retrying a partial apply. Review network references, zone suffixes and VM metadata in the human-readable plan as well. Do not save or publish raw JSON plans.

Record the first apply UTC timestamp alone in docs/evidence/_deployed.txt on the capture machine. Append later times to _deploy_stages.txt. For each perishable shot record its matching stem in docs/evidence with a .txt extension beginning with `# captured YYYY-MM-DDTHH:MM:SSZ`. Never reconstruct missed timestamps. Capture stages separately. Preserve failing output and retry after TTL expiry if needed.

| Stage | Change | Comparison | Figures |
| --- | --- | --- | --- |
| 1 | Create both VPCs and probes | Both public names must return A records in both networks. Check the producer's wk17-dns systemd service. | 01–06 |
| 2 | Private example.com. with only the apex A | Capture missing www and the public consumer control before any repair. | 07–10 |
| 3 | Add www A | Repeat the exact query until any negative cache expires. | 11–12 |
| 4 | Consumer peering zone | Compare DNS and TCP 53 to the producer's own listener. Neither IP routes nor cross-network ingress were added. | 13–15 |
| 5 | Forward corp.test. | Check before.corp.test directly and via the metadata resolver. | 16–18 |
| 6 | Remove only wk17-forward ingress | Check blocked.corp.test directly first. Expect SERVFAIL on forwarding. A client timeout is a distinct result. | 19, first half |
| 7 | Restore that rule | Repeat with after.corp.test. All three test names have identical replies at the target. | 19, recovery |

Run the test from both VMs via IAP. The probe uses the Python standard library and queries 169.254.169.254 explicitly. No package download is needed inside the isolated networks. If the VM is still starting, verify guest logs and repeat. Check the actual SOA negative TTL before inferring a failed repair. Do not change the public records.

## What happened during this run

Cloud Shell needed a private, user-level Terraform installation. The CLI ZIP matched the official SHA-256 and Terraform verified the provider signature. The saved plans stayed in Cloud Shell. Windows SSH prompted for host verification, so the actual measurements ran inside Cloud Shell. Require both the producer and consumer result blocks before advancing.

In the first two refreshes, unset collections came back as empty and the producer network ID came back as a full Compute API URL. Compare the complete project, resource type and network name before accepting a change. We reviewed refresh-only plans, confirmed that they described the same objects and switched DNS bindings to network self-links. The scope checker tolerates only empty collection defaults. It still stops for changed values.

## Capture and rollback

The DNS forms demonstrate choices only. Cancel every form. Use the lab capture helper's ordered --panel controls with the exact accessible names on screen. Verify all identifiers are masked before saving. Use numbered marks in whitespace, inspect arrow tips, and keep the approved source, notes and PDF together. Terminal evidence must come from the real session.

Run the following from the local repository before teardown.

```bash
python scripts/check_capture_timing.py week-17-cloud-dns-split-horizon
python scripts/check_console_first.py week-17-cloud-dns-split-horizon
python scripts/check_figures_before_destroy.py week-17-cloud-dns-split-horizon
```

Address missing shots within the approved window. If the cost limit is at risk, record the gap and prioritize cleanup. In the original Cloud Shell directory, set stage to the last applied value and review the destroy plan. Stop if anything outside the lab appears. Use the same state after any interrupted apply.

```bash
terraform plan -destroy -var="stage=$stage" -out=destroy.tfplan
terraform show -json destroy.tfplan | python3 ../scripts/check_plan.py "$stage" destroy
terraform show destroy.tfplan
terraform apply destroy.tfplan
terraform state list
bash ../scripts/verify-cleanup.sh
```

If a delete fails, discard the old plan. Inspect `terraform state list` and the live inventory. Replan destruction in the original directory. The full-stage checker intentionally rejects incomplete inventories. For a partial cleanup, verify each remaining name, project and delete action against the original reviewed inventory. Do not remove objects from state to make a check pass. Here two refused DNS API connections left only wk17-peer, wk17-forward, wk17-producer and wk17-consumer.

Capture 20–21, clear their pending entries after review and run the repository's check_nothing_running.py separately. Inspect disks and addresses even if state is empty. A DNS zone still accrues charges without a VM. Reconcile the detailed billing export by UTC run window, resource and SKU including credits and negative rows. Separate existing telemetry charges. Capture 22 only after settlement. Leave the draft unpublished.
