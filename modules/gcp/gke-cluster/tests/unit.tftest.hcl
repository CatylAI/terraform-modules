mock_provider "google" {
  mock_resource "google_container_cluster" {
    override_during = plan
    defaults = {
      id = "projects/acme-uat/locations/us-east1/clusters/acme-uat-orders-main"
    }
  }
}

variables {
  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "orders"
    repo        = "orders-service"
  }
  name       = "main"
  project_id = "acme-uat"
  region     = "us-east1"
  network = {
    id                  = "projects/acme-uat/global/networks/acme-uat-orders-main"
    subnet_id           = "projects/acme-uat/regions/us-east1/subnetworks/acme-uat-orders-main-gke"
    pods_range_name     = "pods"
    services_range_name = "services"
  }
  node_service_account = "acme-uat-orders-nodes@acme-uat.iam.gserviceaccount.com"
}

run "autopilot_secure_defaults" {
  command = plan

  assert {
    condition     = google_container_cluster.this[0].name == "acme-uat-orders-main" && google_container_cluster.this[0].project == "acme-uat" && google_container_cluster.this[0].location == "us-east1"
    error_message = "cluster name must follow <tenant>-<environment>-<component>-<name>, regional in project_id."
  }
  assert {
    condition     = google_container_cluster.this[0].enable_autopilot == true
    error_message = "the cluster must be Autopilot."
  }
  assert {
    condition     = google_container_cluster.this[0].deletion_protection == true
    error_message = "the cluster must be deletion-protected by default."
  }
  assert {
    condition     = google_container_cluster.this[0].private_cluster_config[0].enable_private_nodes == true
    error_message = "nodes must have no public address."
  }
  assert {
    condition     = google_container_cluster.this[0].release_channel[0].channel == "STABLE"
    error_message = "the cluster follows the STABLE channel by default."
  }
  assert {
    condition     = toset(google_container_cluster.this[0].logging_config[0].enable_components) == toset(["SYSTEM_COMPONENTS", "APISERVER", "WORKLOADS"])
    error_message = "system, API server and workload logging must be on."
  }
  assert {
    condition     = google_container_cluster.this[0].binary_authorization[0].evaluation_mode == "PROJECT_SINGLETON_POLICY_ENFORCE" && google_container_cluster.this[0].binary_authorization[0].enabled == null
    error_message = "the cluster must enforce the project's Binary Authorization policy by default, through evaluation_mode, not the deprecated enabled flag (MS-5.6)."
  }
  assert {
    condition     = google_container_cluster.this[0].security_posture_config[0].mode == "BASIC" && google_container_cluster.this[0].security_posture_config[0].vulnerability_mode == "VULNERABILITY_DISABLED"
    error_message = "security posture must be pinned to BASIC, with GKE's deprecated workload vulnerability scanning off."
  }
  assert {
    condition     = google_container_cluster.this[0].cluster_autoscaling[0].auto_provisioning_defaults[0].service_account == "acme-uat-orders-nodes@acme-uat.iam.gserviceaccount.com"
    error_message = "nodes must run as node_service_account, never the Compute Engine default account."
  }
  assert {
    condition     = length(google_container_cluster.this[0].database_encryption) == 0
    error_message = "application-layer secrets encryption is off unless a key is given."
  }
}

run "network_placement" {
  command = plan

  assert {
    condition     = google_container_cluster.this[0].network == "projects/acme-uat/global/networks/acme-uat-orders-main" && google_container_cluster.this[0].subnetwork == "projects/acme-uat/regions/us-east1/subnetworks/acme-uat-orders-main-gke"
    error_message = "the cluster must use network.id and network.subnet_id."
  }
  assert {
    condition     = google_container_cluster.this[0].ip_allocation_policy[0].cluster_secondary_range_name == "pods" && google_container_cluster.this[0].ip_allocation_policy[0].services_secondary_range_name == "services"
    error_message = "pods and services must use the named secondary ranges."
  }
}

run "control_plane_dns_endpoint_only" {
  command = plan

  assert {
    condition     = google_container_cluster.this[0].control_plane_endpoints_config[0].ip_endpoints_config[0].enabled == false
    error_message = "the IP endpoints must be off: the DNS-based endpoint is the only way in."
  }
  assert {
    condition     = google_container_cluster.this[0].control_plane_endpoints_config[0].dns_endpoint_config[0].allow_external_traffic == true
    error_message = "the DNS-based endpoint must accept user traffic by default, so the cluster is reachable through IAM (ADR-0024)."
  }
  assert {
    condition     = google_container_cluster.this[0].control_plane_endpoints_config[0].dns_endpoint_config[0].enable_k8s_tokens_via_dns == null && google_container_cluster.this[0].control_plane_endpoints_config[0].dns_endpoint_config[0].enable_k8s_certs_via_dns == null
    error_message = "the DNS-based endpoint must leave Kubernetes token and certificate auth at their off default: IAM credentials only."
  }
}

run "control_plane_dns_access_off" {
  command = plan
  variables {
    control_plane = { dns_access = { enabled = false } }
  }

  assert {
    condition     = google_container_cluster.this[0].control_plane_endpoints_config[0].dns_endpoint_config[0].allow_external_traffic == false
    error_message = "dns_access.enabled = false must refuse user traffic on the DNS-based endpoint."
  }
  assert {
    condition     = google_container_cluster.this[0].control_plane_endpoints_config[0].ip_endpoints_config[0].enabled == false
    error_message = "turning DNS access off must not turn the IP endpoints on."
  }
}

run "binary_authorization_off" {
  command = plan
  variables {
    binary_authorization = { enabled = false }
  }

  assert {
    condition     = google_container_cluster.this[0].binary_authorization[0].evaluation_mode == "DISABLED"
    error_message = "binary_authorization.enabled = false must set evaluation_mode DISABLED."
  }
}

run "maintenance_window_default" {
  command = plan

  assert {
    condition     = google_container_cluster.this[0].maintenance_policy[0].recurring_window[0].recurrence == "FREQ=WEEKLY;BYDAY=SA,SU" && google_container_cluster.this[0].maintenance_policy[0].recurring_window[0].start_time == "2026-01-03T04:00:00Z" && google_container_cluster.this[0].maintenance_policy[0].recurring_window[0].end_time == "2026-01-03T12:00:00Z"
    error_message = "maintenance runs on weekends, 04:00 to 12:00 UTC, by default."
  }
}

run "labels" {
  command = plan
  variables {
    context = { tenant = "acme", environment = "uat", component = "orders", repo = "orders-service", labels = { team = "platform" } }
  }

  assert {
    condition     = google_container_cluster.this[0].resource_labels["module"] == "gcp-gke-cluster" && google_container_cluster.this[0].resource_labels["managed-by"] == "terraform" && google_container_cluster.this[0].resource_labels["team"] == "platform"
    error_message = "labels must be applied to the cluster (MS-3.4)."
  }
}

run "outputs" {
  command = plan

  assert {
    condition     = output.name == "acme-uat-orders-main" && output.location == "us-east1" && output.id == "projects/acme-uat/locations/us-east1/clusters/acme-uat-orders-main"
    error_message = "name, location and id outputs must describe the cluster."
  }
  assert {
    condition     = output.workload_identity_pool == "acme-uat.svc.id.goog"
    error_message = "workload_identity_pool must be <project>.svc.id.goog."
  }
}

run "disabled_creates_nothing" {
  command = plan
  variables { enabled = false }

  assert {
    condition     = length(google_container_cluster.this) == 0
    error_message = "enabled = false must create nothing."
  }
  assert {
    condition     = output.name == null && output.location == null && output.id == null && output.dns_endpoint == null && output.ca_certificate == null && output.workload_identity_pool == null
    error_message = "every output must be null when disabled."
  }
}

run "adopts_existing_name" {
  command = plan
  variables { name_override = "legacy-gke" }

  assert {
    condition     = google_container_cluster.this[0].name == "legacy-gke"
    error_message = "name_override must be used verbatim."
  }
}

run "complete_configuration" {
  command = plan
  variables {
    release_channel     = "REGULAR"
    maintenance_window  = { start_time = "2026-01-05T02:00:00Z", end_time = "2026-01-05T06:00:00Z", recurrence = "FREQ=DAILY" }
    encryption          = { kms_key_name = "projects/acme-uat/locations/us-east1/keyRings/gke/cryptoKeys/secrets" }
    deletion_protection = { enabled = false }
  }

  assert {
    condition     = google_container_cluster.this[0].release_channel[0].channel == "REGULAR" && google_container_cluster.this[0].maintenance_policy[0].recurring_window[0].recurrence == "FREQ=DAILY"
    error_message = "release channel and maintenance window must be passed through."
  }
  assert {
    condition     = google_container_cluster.this[0].database_encryption[0].state == "ENCRYPTED" && google_container_cluster.this[0].database_encryption[0].key_name == "projects/acme-uat/locations/us-east1/keyRings/gke/cryptoKeys/secrets"
    error_message = "encryption.kms_key_name must turn on application-layer secrets encryption with that key."
  }
  assert {
    condition     = google_container_cluster.this[0].deletion_protection == false
    error_message = "deletion protection must be switchable off for scratch environments."
  }
}

run "rejects_invalid_project_id" {
  command = plan
  variables { project_id = "Bad_Project" }
  expect_failures = [var.project_id]
}

run "rejects_invalid_region" {
  command = plan
  variables { region = "us-east1-b" }
  expect_failures = [var.region]
}

run "rejects_invalid_network_ids" {
  command = plan
  variables {
    network = { id = "acme-uat-orders-main", subnet_id = "gke", pods_range_name = "pods", services_range_name = "services" }
  }
  expect_failures = [var.network]
}

run "rejects_same_range_for_pods_and_services" {
  command = plan
  variables {
    network = {
      id                  = "projects/acme-uat/global/networks/acme-uat-orders-main"
      subnet_id           = "projects/acme-uat/regions/us-east1/subnetworks/acme-uat-orders-main-gke"
      pods_range_name     = "pods"
      services_range_name = "pods"
    }
  }
  expect_failures = [var.network]
}

run "rejects_default_compute_service_account" {
  command = plan
  variables { node_service_account = "123456789-compute@developer.gserviceaccount.com" }
  expect_failures = [var.node_service_account]
}

run "rejects_invalid_release_channel" {
  command = plan
  variables { release_channel = "EXTENDED" }
  expect_failures = [var.release_channel]
}

run "rejects_maintenance_end_before_start" {
  command = plan
  variables { maintenance_window = { start_time = "2026-01-03T12:00:00Z", end_time = "2026-01-03T04:00:00Z" } }
  expect_failures = [var.maintenance_window]
}

run "rejects_invalid_recurrence" {
  command = plan
  variables { maintenance_window = { recurrence = "weekends" } }
  expect_failures = [var.maintenance_window]
}

run "rejects_invalid_kms_key" {
  command = plan
  variables { encryption = { kms_key_name = "gke-secrets" } }
  expect_failures = [var.encryption]
}

run "rejects_cluster_name_too_long" {
  command = plan
  variables { name = "a-cluster-name-much-too-long" }
  expect_failures = [google_container_cluster.this[0]]
}
