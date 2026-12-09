module "context" {
  source = "../../_internal/context"

  context       = var.context
  name          = var.name
  module        = "gcp-gke-cluster"
  name_override = var.name_override
}

# Autopilot: Google manages nodes, Workload Identity is always on, and gVisor (GKE Sandbox) is
# available to any pod that sets runtimeClassName: gvisor, so the module takes no sandbox input.

resource "google_container_cluster" "this" {
  count = var.enabled ? 1 : 0

  project             = var.project_id
  name                = module.context.name
  location            = var.region
  enable_autopilot    = true
  network             = var.network.id
  subnetwork          = var.network.subnet_id
  resource_labels     = module.context.labels
  deletion_protection = var.deletion_protection.enabled

  ip_allocation_policy {
    cluster_secondary_range_name  = var.network.pods_range_name
    services_secondary_range_name = var.network.services_range_name
  }

  # Nodes have no public address; private nodes reach the internet through the network's NAT.
  private_cluster_config {
    enable_private_nodes = true
  }

  # Only the DNS-based endpoint (ADR-0024): IAM authorizes every request, no IP allowlists to keep
  # current. allow_external_traffic is the switch for user traffic over that endpoint; off, with the
  # IP endpoints off too, no user could reach the control plane at all.
  control_plane_endpoints_config {
    dns_endpoint_config {
      allow_external_traffic = var.control_plane.dns_access.enabled
    }
    ip_endpoints_config {
      enabled = false
    }
  }

  release_channel {
    channel = var.release_channel
  }

  maintenance_policy {
    recurring_window {
      start_time = var.maintenance_window.start_time
      end_time   = var.maintenance_window.end_time
      recurrence = var.maintenance_window.recurrence
    }
  }

  logging_config {
    enable_components = ["SYSTEM_COMPONENTS", "APISERVER", "WORKLOADS"]
  }

  # Enforce the project's Binary Authorization policy (ADR-0022). The policy lives in the project's
  # root; the deprecated enabled attribute is not used.
  binary_authorization {
    evaluation_mode = var.binary_authorization.enabled ? "PROJECT_SINGLETON_POLICY_ENFORCE" : "DISABLED"
  }

  # Kubernetes security posture: configuration auditing of workloads, findings in the security
  # posture dashboard. Pinned rather than left to the API default. GKE's workload vulnerability
  # scanning is pinned off: Google deprecated its standard tier in July 2024 (shutdown scheduled
  # for July 2025) and its advanced tier in June 2025. Image scanning belongs on the registry
  # (Artifact Analysis), before an image reaches the cluster.
  security_posture_config {
    mode               = "BASIC"
    vulnerability_mode = "VULNERABILITY_DISABLED"
  }

  cluster_autoscaling {
    auto_provisioning_defaults {
      service_account = var.node_service_account
      oauth_scopes    = ["https://www.googleapis.com/auth/cloud-platform"]
    }
  }

  dynamic "database_encryption" {
    for_each = var.encryption.kms_key_name == null ? [] : [var.encryption.kms_key_name]
    content {
      state    = "ENCRYPTED"
      key_name = database_encryption.value
    }
  }

  lifecycle {
    precondition {
      condition     = can(regex("^[a-z]([-a-z0-9]{0,38}[a-z0-9])?$", module.context.name))
      error_message = "The cluster name must be at most 40 characters of lowercase letters, digits and hyphens, starting with a letter and not ending with a hyphen. Shorten name or context.component, or set a shorter context.name_prefix. When adopting an existing cluster, set name_override to its name (ADR-0013)."
    }
  }
}
