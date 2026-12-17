"""Read terraform show -json on stdin. Never log plan values or state."""
import json
import os
import sys


def inventory(stage):
    items = set()
    if stage >= 1:
        for side in ("producer", "consumer"):
            for resource in ("network.lab", "subnetwork.lab", "instance.probe", "firewall.iap"):
                items.add(f'google_compute_{resource}["{side}"]')
    if stage >= 2:
        items.update(('google_dns_managed_zone.private[0]', 'google_dns_record_set.private["example.com."]'))
    if stage >= 3:
        items.add('google_dns_record_set.private["www.example.com."]')
    if stage >= 4:
        items.add("google_dns_managed_zone.peer[0]")
    if stage >= 5:
        items.add("google_dns_managed_zone.forward[0]")
    if stage in (5, 7):
        items.add("google_compute_firewall.forward[0]")
    return items


def require(ok, message):
    if not ok:
        raise ValueError(message)


def same_attributes(old, new):
    """The Google provider reads some unset collections back as empty."""
    if old is None or new is None:
        return old in (None, [], {}) and new in (None, [], {})
    if type(old) is not type(new):
        return False
    if isinstance(old, dict):
        return old.keys() == new.keys() and all(same_attributes(old[k], new[k]) for k in old)
    if isinstance(old, list):
        return len(old) == len(new) and all(same_attributes(a, b) for a, b in zip(old, new))
    return old == new


def check(plan, project, stage, destroy=False):
    require(project and plan["variables"]["project_id"]["value"] == project, "Project mismatch")
    # CLI -var inputs can retain their string representation in saved plan JSON.
    require(stage in range(1, 8) and str(plan["variables"]["stage"]["value"]) == str(stage), "Stage mismatch")
    require(not plan.get("errored"), "Plan errors")
    before = inventory(stage if destroy else stage - 1)
    for drift in plan.get("resource_drift", []):
        delta = drift["change"]
        require(drift["address"] in before and delta["actions"] == ["update"]
                and same_attributes(delta["before"], delta["after"]), "Unexpected resource drift")
    after = set() if destroy else inventory(stage)
    expected = {key: ["create"] if key not in before else ["delete"] if key not in after
                else ["no-op"] for key in before | after}
    changes = plan["resource_changes"]
    require(len(changes) == len(expected), "Unexpected resource count")
    for row in changes:
        action = row["change"]
        require(action["actions"] == expected.pop(row["address"], None), "Unexpected action or address")
        data = action["after"] if action["after"] is not None else action["before"]
        require(data.get("project") == project, "Unexpected resource project")
        if row["type"] == "google_dns_record_set":
            require(data["managed_zone"] == "wk17-private" and data["name"] in
                    ("example.com.", "www.example.com."), "Unrelated record")
            require(data["type"] == "A" and data["rrdatas"] == ["10.217.1.10"], "Wrong answer")
        else:
            require(data["name"].startswith("wk17-"), "Unexpected resource name")
        if row["type"] == "google_dns_managed_zone":
            require(data["visibility"] == "private", "Public zone")
            for net in data["private_visibility_config"][0]["networks"]:
                target = net.get("network_url")
                side = "consumer" if data["name"] == "wk17-peer" else "producer"
                require(target and target.endswith("/networks/wk17-" + side), "Wrong DNS network")
        if row["type"] == "google_compute_instance":
            require(data["machine_type"] == "e2-micro" and len(data["network_interface"]) == 1,
                    "Unexpected VM size or network count")
            nic = data["network_interface"][0]
            require(not nic.get("access_config") and not nic.get("ipv6_access_config"), "Public VM")
        if row["type"] == "google_compute_firewall":
            forward = data["name"] == "wk17-forward"
            expected_source = "35.199.192.0/19" if forward else "35.235.240.0/20"
            require(data["source_ranges"] == [expected_source], "Unexpected ingress source")
            rules = {(a["protocol"], tuple(a["ports"])) for a in data["allow"]}
            require(rules == ({("udp", ("53",)), ("tcp", ("53",))} if forward else
                              {("tcp", ("22",))}), "Unexpected ingress ports")
    return len(after - before), len(before - after)


if __name__ == "__main__":
    if len(sys.argv) != 3 or sys.argv[2] not in ("apply", "destroy"):
        sys.exit("Expected STAGE apply|destroy")
    created, deleted = check(json.load(sys.stdin), os.environ["TF_VAR_project_id"],
                             int(sys.argv[1]), sys.argv[2] == "destroy")
    print(f"Scope matches stage {sys.argv[1]}: {created} create, {deleted} delete.")
