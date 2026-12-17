mock_provider "google" {}
variables {
  project_id = "offline-lab"
}

run "baseline" {
  command = plan
  variables {
    stage = 1
  }
  assert {
    condition = (
      length(google_dns_managed_zone.private) == 0 &&
      length(google_dns_record_set.private) == 0 &&
      length(google_dns_managed_zone.peer) == 0 &&
      length(google_dns_managed_zone.forward) == 0 &&
      length(google_compute_firewall.forward) == 0 &&
      length(google_compute_instance.probe) == 2 &&
      alltrue([for vm in google_compute_instance.probe : length(vm.network_interface[0].access_config) == 0])
    )
    error_message = "Unexpected baseline topology or public VM."
  }
}

run "shadow" {
  command = plan
  variables {
    stage = 2
  }
  assert {
    condition = (
      length(google_dns_managed_zone.private) == 1 &&
      length(google_dns_record_set.private) == 1 &&
      length(google_dns_managed_zone.peer) == 0 &&
      length(google_dns_managed_zone.forward) == 0 &&
      length(google_compute_firewall.forward) == 0 &&
      length(google_compute_instance.probe) == 2 &&
      alltrue([for vm in google_compute_instance.probe : length(vm.network_interface[0].access_config) == 0])
    )
    error_message = "Unexpected shadow topology or public VM."
  }
}

run "repair" {
  command = plan
  variables {
    stage = 3
  }
  assert {
    condition = (
      length(google_dns_managed_zone.private) == 1 &&
      length(google_dns_record_set.private) == 2 &&
      length(google_dns_managed_zone.peer) == 0 &&
      length(google_dns_managed_zone.forward) == 0 &&
      length(google_compute_firewall.forward) == 0 &&
      length(google_compute_instance.probe) == 2 &&
      alltrue([for vm in google_compute_instance.probe : length(vm.network_interface[0].access_config) == 0])
    )
    error_message = "Unexpected repair topology or public VM."
  }
}

run "peer" {
  command = plan
  variables {
    stage = 4
  }
  assert {
    condition = (
      length(google_dns_managed_zone.private) == 1 &&
      length(google_dns_record_set.private) == 2 &&
      length(google_dns_managed_zone.peer) == 1 &&
      length(google_dns_managed_zone.forward) == 0 &&
      length(google_compute_firewall.forward) == 0 &&
      length(google_compute_instance.probe) == 2 &&
      alltrue([for vm in google_compute_instance.probe : length(vm.network_interface[0].access_config) == 0])
    )
    error_message = "Unexpected peer topology or public VM."
  }
}

run "forward" {
  command = plan
  variables {
    stage = 5
  }
  assert {
    condition = (
      length(google_dns_managed_zone.private) == 1 &&
      length(google_dns_record_set.private) == 2 &&
      length(google_dns_managed_zone.peer) == 1 &&
      length(google_dns_managed_zone.forward) == 1 &&
      length(google_compute_firewall.forward) == 1 &&
      length(google_compute_instance.probe) == 2 &&
      alltrue([for vm in google_compute_instance.probe : length(vm.network_interface[0].access_config) == 0])
    )
    error_message = "Unexpected forward topology or public VM."
  }
}

run "blocked" {
  command = plan
  variables {
    stage = 6
  }
  assert {
    condition = (
      length(google_dns_managed_zone.private) == 1 &&
      length(google_dns_record_set.private) == 2 &&
      length(google_dns_managed_zone.peer) == 1 &&
      length(google_dns_managed_zone.forward) == 1 &&
      length(google_compute_firewall.forward) == 0 &&
      length(google_compute_instance.probe) == 2 &&
      alltrue([for vm in google_compute_instance.probe : length(vm.network_interface[0].access_config) == 0])
    )
    error_message = "Unexpected blocked topology or public VM."
  }
}

run "recovered" {
  command = plan
  variables {
    stage = 7
  }
  assert {
    condition = (
      length(google_dns_managed_zone.private) == 1 &&
      length(google_dns_record_set.private) == 2 &&
      length(google_dns_managed_zone.peer) == 1 &&
      length(google_dns_managed_zone.forward) == 1 &&
      length(google_compute_firewall.forward) == 1 &&
      length(google_compute_instance.probe) == 2 &&
      alltrue([for vm in google_compute_instance.probe : length(vm.network_interface[0].access_config) == 0])
    )
    error_message = "Unexpected recovered topology or public VM."
  }
}
run "reject_unknown_stage" {
  command = plan
  variables {
    stage = 8
  }
  expect_failures = [var.stage]
}
