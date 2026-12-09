# ADR-0024: GKE clusters are reached through the IAM-authorized DNS-based endpoint by default

Status: Accepted
Decided by: Shawn LoPresto, 2026-12-09, by delegation ("make the best long term decision that aligns
with our goals"; direction: "all modules enforce best practice security defaults")

## Context

`gcp/gke-cluster` turned the IP endpoints off (`ip_endpoints_config.enabled = false`) and set the
DNS-based endpoint's `allow_external_traffic = false`, unless a caller opened it with an MS-5.3
justification. Its README said that default accepted traffic "only from inside Google Cloud and the
VPC".

That reading was wrong. The GKE API describes `allowExternalTraffic` as the control over whether
user traffic is allowed over the DNS-based endpoint at all, with no exception for the VPC, and
`gcloud --enable-dns-access` is the same switch. The endpoint itself resolves from any network that
can reach Google Cloud APIs. With the IP endpoints off and `allow_external_traffic = false`, the
default cluster had no control plane a person or pipeline could reach: only Google-managed services
could use it. The default was not secure; it was unusable, and every caller would have had to
justify an "opening" that is in fact the only way in.

Google's documentation describes the DNS-based endpoint as authorized by IAM (the
`container.clusters.connect` permission, in `roles/container.developer` and `roles/container.viewer`)
and recommends pairing it with VPC Service Controls for defense in depth.

## Decision

- The DNS-based endpoint accepts user traffic by default:
  `control_plane.dns_access = { enabled = optional(bool, true) }`, mapped to
  `dns_endpoint_config.allow_external_traffic`.
- The IP endpoints stay off, with no knob. No IP allowlist (master authorized networks) exists to
  keep current.
- Kubernetes ServiceAccount tokens and X.509 client certificates stay at their off default on the
  DNS-based endpoint, so IAM credentials are the only way to authenticate.
- Network fencing of the endpoint is VPC Service Controls (`container.googleapis.com` and
  `kubernetesmetadata.googleapis.com` in a perimeter). That is an organisation-level control, so the
  module documents it rather than managing it.
- `dns_access.enabled = false` stays available as a deliberate lockdown. It is not described as
  hardening, because it removes every user path to the control plane.
- The MS-5.3 justification on `control_plane.external_access` is removed. MS-5.3 covers openings
  that let unauthenticated or public principals in (a public bucket, a public ingress); every request
  to this endpoint is authenticated and authorized by IAM.

## Consequences

- A cluster built from the minimal call is reachable by its operators and deploy pipelines with
  `gcloud container clusters get-credentials <name> --region <region> --dns-endpoint`, from Google
  Cloud, a GitHub-hosted runner or a workstation, provided the identity holds
  `container.clusters.connect`.
- Who can reach the control plane is decided by IAM bindings in the root, and, where the
  organisation has one, by its VPC Service Controls perimeter, not by network position.
- `control_plane.external_access` is replaced by `control_plane.dns_access`. The module is
  unreleased (0.x, no consumer), so no migration is needed.
- `.trivyignore.yaml`'s GCP-0061 suppression (master authorized networks) keeps applying, with its
  statement updated: the IP endpoints that rule protects are off.

## Alternatives

- **Keep `allow_external_traffic = false` and require a justification to open it.** Rejected: the
  default would be a cluster nobody can administer, and the justification would be required of
  every caller for the only supported access path.
- **Turn the private IP endpoint on, restricted by master authorized networks.** Rejected: it brings
  back IP allowlists to maintain and a bastion or VPN for anything outside the VPC, which the
  DNS-based endpoint exists to remove.
- **Manage a VPC Service Controls perimeter from the module.** Rejected: a perimeter spans projects
  and services and belongs to the organisation's root, not to one cluster.
