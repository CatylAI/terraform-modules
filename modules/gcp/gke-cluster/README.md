# gcp/gke-cluster

One private GKE Autopilot cluster, reached only through its IAM-authorized DNS-based endpoint, that
enforces the project's Binary Authorization policy. It follows
[the module standard](../../../docs/spec/module-standard.md).

## Prerequisites

Enable these APIs in the project's root (for example with `gcp/project-services`):

- `container.googleapis.com`
- `binaryauthorization.googleapis.com`, because the cluster enforces the project's Binary
  Authorization policy by default (ADR-0022)

```hcl
module "cluster" {
  source = "git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/gke-cluster?ref=gcp-gke-cluster-v0.1.0" # x-release-please-version

  context    = local.context # tenant, environment, component, repo from the root
  name       = "main"        # cluster: <tenant>-<environment>-<component>-main
  project_id = var.project_id
  region     = var.region

  network = {
    id                  = module.network.network_id
    subnet_id           = module.network.subnet_ids["gke"]
    pods_range_name     = "pods"
    services_range_name = "services"
  }

  node_service_account = module.node_sa.email # roles/container.defaultNodeServiceAccount only
}
```

## Defaults, and how to override them

| Setting | Default | Override (in the root's tfvars) |
|---|---|---|
| Mode | Autopilot: Google manages nodes; Workload Identity always on | none |
| Nodes | private: no public addresses; egress through the network's NAT | none |
| Node identity | `node_service_account` (required) | none; never the Compute Engine default account |
| Control plane | DNS-based endpoint only, accepting user traffic authorized by IAM (`container.clusters.connect`); IP endpoints off; Kubernetes tokens and certificates refused on it (ADR-0024) | `control_plane.dns_access = { enabled = false }` locks every user out; fence access with VPC Service Controls instead |
| Binary Authorization | enforces the project's singleton policy (`PROJECT_SINGLETON_POLICY_ENFORCE`, MS-5.6) | `binary_authorization = { enabled = false }` |
| Security posture | `BASIC` configuration auditing; GKE workload vulnerability scanning off (deprecated by Google) | none; scan images in Artifact Registry instead |
| Release channel | `STABLE` | `release_channel = "REGULAR"` or `"RAPID"` |
| Maintenance | Saturday and Sunday, 04:00 to 12:00 UTC | `maintenance_window = { start_time, end_time, recurrence }` |
| Logging | system, API server and workload logs | none |
| Secrets encryption | Google default at rest | `encryption = { kms_key_name = "projects/.../cryptoKeys/..." }` for application-layer encryption |
| Deletion | protected | `deletion_protection = { enabled = false }` for scratch environments |

## Sandboxed workloads

Autopilot supports GKE Sandbox (gVisor) on every cluster, so the module has no sandbox input. A pod
or Job opts in through its own spec:

```yaml
spec:
  template:
    spec:
      runtimeClassName: gvisor
```

## Reaching the control plane

The IP endpoints are off, so the DNS-based endpoint (`dns_endpoint` output) is the only way in
(ADR-0024). It resolves from any network that can reach Google Cloud APIs, including the internet,
and every request must carry IAM credentials whose identity holds `container.clusters.connect`
(`roles/container.developer` or `roles/container.viewer`, then Kubernetes RBAC). No IP allowlist or
bastion is needed. A deploy job, on GitHub-hosted runners or anywhere else, signs in through the
workload identity pool and calls
`gcloud container clusters get-credentials <name> --region <region> --dns-endpoint`.

To fence the endpoint to known networks and identities, put `container.googleapis.com` and
`kubernetesmetadata.googleapis.com` inside a VPC Service Controls perimeter; Google recommends the
DNS-based endpoint together with VPC Service Controls. That perimeter is an organisation-level
control, managed outside this module.

`control_plane.dns_access = { enabled = false }` refuses all user traffic on the DNS-based endpoint.
With the IP endpoints already off, nobody can then reach the control plane, which is useful only as
a deliberate lockdown.

## Binary Authorization

The cluster enforces the project's singleton Binary Authorization policy on every pod (MS-5.6,
ADR-0022). The policy is the project's, managed in its root, never by this module. A new project's
default policy allows every image, so the switch changes nothing until the root tightens the policy
(for example, to require an attestation from the build pipeline). `binary_authorization = { enabled
= false }` turns enforcement off.

## Security posture

The module pins Kubernetes security posture to `BASIC`: GKE audits workload configurations and shows
findings in the security posture dashboard at no charge. GKE's own workload vulnerability scanning
is pinned off, because Google deprecated it (the standard tier in July 2024, scheduled for shutdown
in July 2025; the advanced tier in June 2025). Scan images where they are stored, with Artifact
Analysis on the registry, before they reach the cluster.

## Using it with other modules

- **gcp/vpc-network:** pass `network_id`, `subnet_ids["gke"]` and the subnet's secondary range names.
  Turn on its NAT, since nodes are private.
- **gcp/service-account:** create the node account with `roles/container.defaultNodeServiceAccount`
  and pass its email; create workload accounts and grant `roles/iam.workloadIdentityUser` to
  `serviceAccount:<workload_identity_pool>[<namespace>/<ksa>]`.

## Naming

The cluster is `<prefix>-<name>`, where the prefix is `context.name_prefix` or
`<tenant>-<environment>-<component>`, capped at 40 characters by a precondition.

## Cost shape

Autopilot bills per pod resource request (vCPU, memory, ephemeral storage) while pods run, plus a
cluster management fee per hour that applies with zero pods; Google's free tier credits one zonal or
Autopilot cluster per billing account. Sandboxed pods bill the same. Logging bills per GB ingested
beyond the free allotment; API server logs are on by default and add to that volume. Security
posture `BASIC` and Binary Authorization enforcement have no charge of their own.

## Adopting an existing cluster

Set `name_override` to the cluster name, add an `import` block, and require a plan that shows no
changes (ADR-0013). A Standard-mode cluster cannot be adopted: Autopilot is fixed at creation.

```hcl
import {
  to = module.cluster.google_container_cluster.this[0]
  id = "projects/acme-prod/locations/us-east1/clusters/legacy-gke"
}
```

## Architecture Framework

| Pillar | Default | Trade-off |
|---|---|---|
| Security | Private nodes, dedicated node identity, IAM-authorized DNS-based endpoint only, Binary Authorization enforced, security posture auditing, API server logs, Workload Identity, gVisor available per pod, optional secrets CMEK | The DNS-based endpoint resolves from anywhere and relies on IAM (and VPC Service Controls, where the organisation has a perimeter) rather than network position |
| Reliability | Regional cluster: control plane and nodes spread across the region's zones (MS-5.5), STABLE channel, weekend maintenance window, deletion protection | Upgrades wait for the window; a tightened Binary Authorization policy can block a deploy until the image is attested |
| Cost optimization | Billing per pod request; no idle node pools | Requests must be sized per workload |
| Operational excellence | Google manages nodes; names and labels from context; system, API server and workload logs | No node-level customisation; API server logs add ingestion volume |
| Performance | Autopilot sizes nodes to pods | Specialised hardware needs ComputeClasses |
| Sustainability | Capacity follows pods | None |

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| terraform | >= 1.14, < 2.0 |
| google | >= 8.3, < 9.0 |

## Providers

| Name | Version |
| ---- | ------- |
| google | >= 8.3, < 9.0 |

## Modules

| Name | Source | Version |
| ---- | ------ | ------- |
| context | ../../_internal/context | n/a |

## Resources

| Name | Type |
| ---- | ---- |
| [google_container_cluster.this](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/container_cluster) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| context | Who and where, supplied by the calling root: tenant, environment, component, repo, optional labels, allowed_environments and name_prefix (module-standard MS-3). | ```object({ tenant = string environment = string component = string repo = string labels = optional(map(string), {}) allowed_environments = optional(list(string)) name_prefix = optional(string) })``` | n/a | yes |
| name | Logical name of this cluster, unique within the component. Kebab-case. The cluster is <prefix>-<name>, where prefix is context.name_prefix or <tenant>-<environment>-<component>. | `string` | n/a | yes |
| network | Where the nodes and pods live: the network and subnet ids, and the subnet's secondary range names for pods and services (gcp/vpc-network outputs network_id, subnet_ids and secondary_range_names). | ```object({ id = string subnet_id = string pods_range_name = string services_range_name = string })``` | n/a | yes |
| node_service_account | Email of the service account Autopilot nodes run as. Use a dedicated account with only roles/container.defaultNodeServiceAccount; without it, nodes run as the Compute Engine default account, which usually holds Editor. | `string` | n/a | yes |
| project_id | Project that owns the cluster. | `string` | n/a | yes |
| region | Region of the Autopilot cluster (Autopilot clusters are regional). | `string` | n/a | yes |
| binary_authorization | Binary Authorization (module-standard MS-5.6, ADR-0022). When enabled (the default), the cluster enforces the project's singleton Binary Authorization policy on every pod (evaluation mode PROJECT_SINGLETON_POLICY_ENFORCE). The policy belongs to the project and is managed in its root; a new project's default policy allows every image, so enabling this changes nothing until the root tightens the policy. Needs the binaryauthorization.googleapis.com API enabled in the project. | ```object({ enabled = optional(bool, true) })``` | `{}` | no |
| control_plane | How people and pipelines reach the control plane (ADR-0024). The IP endpoints are always off; the DNS-based endpoint is the only way in. dns_access.enabled (default true) lets user traffic through the DNS-based endpoint (the provider's allow_external_traffic, gcloud --enable-dns-access). The endpoint resolves from any network that can reach Google Cloud APIs, and every request must carry IAM credentials with container.clusters.connect (roles/container.developer or roles/container.viewer); Kubernetes tokens and client certificates are refused on it. Fence it further with VPC Service Controls around container.googleapis.com. Setting dns_access.enabled = false leaves no user-reachable control plane at all, only Google-managed services: a deliberate lockdown, not a hardening step. | ```object({ dns_access = optional(object({ enabled = optional(bool, true) }), {}) })``` | `{}` | no |
| deletion_protection | When enabled, Terraform refuses to destroy the cluster. | ```object({ enabled = optional(bool, true) })``` | `{}` | no |
| enabled | Set false to create nothing. Every output is then null or empty. | `bool` | `true` | no |
| encryption | Application-layer secrets encryption: the Cloud KMS key that encrypts Kubernetes Secrets in etcd, in the cluster's region. Null leaves Google's default encryption at rest. The GKE service agent needs encrypter/decrypter on the key first. | ```object({ kms_key_name = optional(string) })``` | `{}` | no |
| maintenance_window | When GKE may upgrade the cluster: a recurring window as RFC 3339 UTC start and end times (the date is the first occurrence, the difference the length) and an RFC 5545 recurrence. Default: Saturday and Sunday, 04:00 to 12:00 UTC (16 hours a week, above Autopilot's minimum). | ```object({ start_time = optional(string, "2026-01-03T04:00:00Z") end_time = optional(string, "2026-01-03T12:00:00Z") recurrence = optional(string, "FREQ = WEEKLY;BYDAY = SA,SU") })``` | `{}` | no |
| name_override | Verbatim cluster name, only for adopting a cluster that predates the naming convention (ADR-0013). Leave null for new clusters. | `string` | `null` | no |
| release_channel | GKE release channel: STABLE (default, the most tested versions), REGULAR or RAPID. | `string` | `"STABLE"` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| ca_certificate | Base64-encoded cluster CA certificate. The DNS endpoint does not need it, and this module turns the IP endpoints off; it is here for tools that ask for one. Null when the module is disabled. |
| dns_endpoint | The control plane's DNS-based endpoint, the only one the cluster has (gke-<id>.<region>.gke.goog). Clients authenticate with IAM; no CA certificate is needed. Null when the module is disabled. |
| id | Cluster id, projects/<project>/locations/<region>/clusters/<name>. Null when the module is disabled. |
| location | Cluster location (the region). Null when the module is disabled. |
| name | Cluster name. Null when the module is disabled. |
| workload_identity_pool | Workload Identity pool, <project>.svc.id.goog: grant a Google service account roles/iam.workloadIdentityUser for serviceAccount:<pool>[<namespace>/<ksa>]. Null when the module is disabled. |
<!-- END_TF_DOCS -->
