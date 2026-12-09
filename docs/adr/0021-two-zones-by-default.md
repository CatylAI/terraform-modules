# ADR-0021: Redundancy across zones is a safety default; a second region is capacity

Status: Accepted
Decided by: Shawn LoPresto, 2026-12-09 ("prod is configured for well architected best practices by
default, with min 2 AZs for fault tolerance. No regional failover needed until we reach scale and
demand warrants it.")

## Context

ADR-0015 put "high-availability replicas" and "regional redundancy" on the capacity side of MS-14,
so they defaulted to the smallest value. That left `gcp/cloud-sql-postgres` defaulting to `ZONAL`:
one zone failure takes the database down until someone restores it. The phrase "regional
redundancy" also read two ways, because Google's `REGIONAL` means several zones of one region, not a
second region.

A module default is the production setting (MS-5.1), and modules cannot branch on the environment
(MS-3.5). So "production spans two zones" can only be delivered by the module default itself.

## Decision

- **Redundancy across zones within one region is safety, under MS-5 (new MS-5.5).** Every module
  whose resource can run in one zone or several defaults to at least two zones. A single-zone
  setting is an explicit override, normally in a non-production root's tfvars.
- **A second region is capacity, under MS-14.** Cross-region replicas, multi-region or dual-region
  storage and regional failover are not defaults. They are added as inputs when scale and demand
  warrant them, through a tfvars diff, never a module swap.
- MS-14.1 and MS-14.2 are amended to match. The zonal standby is the one reservation a module makes
  by default, and its README cost shape says so.
- MS-14.3 is clarified at the same time: bounded retention applies to accumulating history
  (versions, logs, backups, partitions), never to live current-state data such as a table.

## Consequences

- `gcp/cloud-sql-postgres` defaults to `availability_type = "REGIONAL"`. That roughly doubles its
  compute and disk cost; a non-production root sets `"ZONAL"`. HA also requires backups and
  point-in-time recovery, which the module now validates.
- Services that are already multi-zone by construction need no change: Cloud Run, Pub/Sub, regional
  GCS buckets, regional Artifact Registry, Secret Manager with automatic replication, Cloud NAT and
  Cloud Router, and GKE regional Autopilot clusters.
- Modules that default to a multi-region or dual-region location in examples or docs are reworded
  regional-first.
- `gcp/bigquery-dataset` stops expiring whole tables by default; partitions keep their bounded
  retention.

## Alternatives

- **No default, so every root must choose (MS-2.4).** Rejected: it is weaker than "production by
  default", and a forgotten value in a new root would fail the plan rather than land safely.
- **Keep ADR-0015 as written and set `REGIONAL` in every production root.** Rejected: production
  safety would then depend on every root remembering it, which is the failure mode MS-5.1 exists to
  prevent.
