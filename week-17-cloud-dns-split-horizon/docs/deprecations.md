# Week 17 service review

| Service | Page consulted | Checked | Status |
| --- | --- | --- | --- |
| Cloud DNS | https://docs.cloud.google.com/dns/docs/release-notes | 2026-12-13 | Reviewed the release history including the October CNAME resolution update. Use direct private A records. No retirement of private, peering or forwarding zones identified in those notes. |
| Compute Engine | https://docs.cloud.google.com/compute/docs/deprecations | 2026-12-13 | The deprecations list does not flag the proposed E2 micro VMs or standard persistent disks for retirement. |
| Cloud DNS peering | https://docs.cloud.google.com/dns/docs/zones/peering-zones | 2026-12-13 | The consumer points to the producer network. No records belong in the peering zone. |
| Cloud DNS forwarding | https://docs.cloud.google.com/dns/docs/zones/zones-overview | 2026-12-13 | Conventional private IP forwarding uses 35.199.192.0/19. Skip preview outbound endpoints. |
