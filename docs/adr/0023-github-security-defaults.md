# ADR-0023: GitHub modules default to the strict values; bypasses are MS-5.3 openings

Status: Accepted, amended by ADR-0036
Decided by: lead, 2026-12-09 (from the GitHub module audit of 2026-12-09); the mechanisms were
chosen in the implementing change

## Context

The module audit of 2026-12-09 found GitHub module defaults looser than MS-5.1 asks for. The
default-branch ruleset of `github/repository` and the rules of `github/org-ruleset` did not
require linear history, signed commits or approval of the most recent push, and an organisation
ruleset had no pull request rule unless the caller added one. `github/org-settings` gave members
read on every repository, allowed every verified Marketplace creator's actions and left web commit
sign-off off. A bypass actor with `bypass_mode = "always"`, an organisation ruleset that is not
enforced, and environment admin bypass were all accepted without a word of justification, although
each one switches every protection off for someone.

Two further gaps can't be closed by a module default:

- An organisation can enforce a code security configuration (secret scanning, push protection,
  Dependabot alerts and security updates, private vulnerability reporting). GitHub then rejects
  per-repository changes to those features with HTTP 422.
- `can_admins_bypass` on an environment can't be read by a GitHub App installation token, which
  always sees `true`, and an update sent with one writes `true` back.

## Decision

- **Repository security features stay with the organisation's enforced security configuration.**
  Secret scanning, push protection, Dependabot alerts and security updates, and private
  vulnerability reporting belong to that configuration. `github/repository` manages only what the
  configuration doesn't cover, so it adds no Dependabot security-updates resource. Its existing
  `security` switches stay as they are. Making secret scanning and push protection a tri-state
  (on, off, or not managed) so they can be left to the configuration entirely is a future major
  change of `github/repository`, not part of this one.
- **Module defaults are the strict values (MS-5.1).** A consumer that needs the old behavior sets it
  explicitly in its tfvars, where review sees it.
  - `github/repository` default-branch ruleset: `required_linear_history = true`,
    `required_signatures = true`, `require_last_push_approval = true`.
  - `github/org-ruleset`: `required_linear_history = true`, `required_signatures = true`, and a
    `pull_request` rule present by default on branch rulesets (one approval, code-owner review,
    stale reviews dismissed, last push approval). A tag ruleset never carries it. The module can
    also target repositories by `repository_id`.
  - `github/org-settings`: `default_repository_permission = "none"`, `verified_allowed = false`,
    `web_commit_signoff_required = true`.
- **Admin bypass and `always` bypass are MS-5.3 openings.** Each is accepted only with a
  justification of at least 20 characters, enforced by validation:
  - a ruleset bypass actor with `bypass_mode = "always"` (`github/repository`,
    `github/org-ruleset`), through the actor's `justification`
  - an organisation ruleset with `enforcement` other than `active`, through
    `enforcement_justification`
  - environment admin bypass (`github/repository-environment`), through
    `admin_bypass.justification`

  Rulesets and environments have no description field and GitHub has no labels, so the
  justification stays in the root's tfvars. The actor or setting itself is visible in GitHub's
  settings and audit log. MS-5.3 is amended to list these cases.
- **The `can_admins_bypass` caveat is documented, not solved.** `github/repository-environment`
  keeps `lifecycle { ignore_changes = [can_admins_bypass] }`: the value is sent when the
  environment is created and never planned again. On a private repository on GitHub Pro or Team,
  GitHub refuses it and the apply still succeeds, so a new environment starts with bypass on
  (found 2026-12-30). An App-token update also resets it to `true`. The module's README states that
  the value must be verified with a user token after the environment is created, and after any
  apply that changed it.
- **Two-factor authentication is checked, not set.** The github provider can't set the
  organisation's two-factor requirement. `github/org-settings` reads it through a scoped
  `data "github_organization"` in a `check` block and warns while it is off; the plan still
  succeeds. `summary_only = true` is not used, because the provider (6.13) fills
  `two_factor_requirement_enabled` only on the full read.
- **`sha_pinning_required` stays null (not managed).** Turning it on is one-way through Terraform:
  the provider never sends `false`. It also fails every workflow that references an action by tag.
  It waits until every workflow in the organisation pins actions by full commit SHA.
- **`github/app-installation` states its requirement and offers an authoritative mode.** The
  installation must use "Only select repositories". An opt-in `authoritative = { enabled = true }`
  manages the installation's whole repository list through `github_app_installation_repositories`.
  It is off by default, because it removes access granted anywhere else.

## Consequences

- Every changed default is a breaking change for its module (`feat!`). A consumer that relied on the
  looser value sees a plan diff until it sets that value explicitly. Each module's README lists the
  lines that restore the old behavior.
- A consumer that already sets an `always` bypass actor, a non-active enforcement or
  `admin_bypass.enabled = true` fails validation until it adds a justification.
- Signed commits and last push approval add friction for people who push unsigned commits and for
  repositories with one maintainer. Both are explicit off switches.
- `default_repository_permission = "none"` hides repositories from members outside the owning
  teams. An organisation adopting it grants teams their repositories first.
- The two-factor check reads the organisation's repositories and members on every plan, and warns
  when the token is not an owner's, because GitHub hides the setting from everyone else.

## Alternatives

- **Keep the loose defaults and tighten each root.** Rejected: production safety would then depend
  on every root remembering, which is the failure MS-5.1 exists to prevent (ADR-0021 rejects the
  same alternative).
- **Manage secret scanning and Dependabot per repository anyway.** Rejected: under an enforced
  security configuration the API rejects the change, so the module would fail where the
  organisation is strictest.
- **Fail the plan when two-factor authentication is off (a postcondition).** Rejected: the module
  can't fix it, and a token that can't see the setting would block every plan.
- **Drop `ignore_changes` on `can_admins_bypass` and manage it on every apply.** Rejected: an App
  token reads `true`, so every plan would show a change, and applying it would still not hold the
  value.
