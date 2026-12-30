# ADR-0038: Two inputs with a default keep accepting null, because null means something

Status: Proposed
Decided by: pending: the repository owner. Proposed 2026-12-30, with the gate check for MS-2.8

## Context

MS-2.8 sets `nullable = false` on every variable with a non-null default, so that passing `null` gives
the default. Two released inputs do not, and neither had a record:

| Module | Input | Default | What null does |
|---|---|---|---|
| `gcp/cloud-run-service` | `execution_environment` | gen2 | Leaves the choice to Cloud Run. A live service that never set it is adopted without a new revision (ADR-0013) |
| `gcp/secret` | `version_destroy_ttl` | one day | Destroys a version at once, with no delay |

Both descriptions say so, and both modules test it. With `nullable = false`, `null` would silently mean
the default instead: the first would roll out a revision on adoption, the second would add a delay the
caller asked not to have. Neither module says whether a caller passes `null` today, and this repository
does not record it.

## Decision

- The two inputs keep accepting null. This is a deviation from MS-2.8.
- `NULL_IS_A_VALUE` in `scripts/check_invariants.py` lists them with this ADR. The gate fails on any
  other input that has a default and accepts null, on a listed input this file does not name, and on a
  listed input that no longer needs its entry.
- A new input does not join the list. It uses a group with its own `enabled` (MS-2.5), or a named
  value, so that null never has two meanings.

## Consequences

- No module changes and nothing is released.
- A caller cannot pass `null` to these two to get the default. They leave the input out.
- While this record is `Proposed`, the gate accepts the two inputs. If it is refused, the fix is the
  second alternative below, as a breaking release of both modules.

## Alternatives

- **Set `nullable = false`.** A caller that passes null gets a different result with no error.
- **Replace null with a named value**, such as `"provider-default"`. It reads better, and it breaks
  every caller that passes null now. Worth doing if either module has another breaking release.
