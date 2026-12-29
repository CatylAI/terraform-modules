# ADR-0036: github/repository can manage Dependabot security updates; unmanaged by default

Status: Accepted
Decided by: the maintainer, 2026-12-29, who asked for the setting and for this change to be merged
once green; drafted by the agent session that added the input. Amends ADR-0023

## Context

- ADR-0023 left Dependabot security updates to the organisation's enforced security configuration,
  so `github/repository` has no resource for them. GitHub rejects per-repository changes to that
  feature with HTTP 422 while a configuration enforces it.
- An organisation that does not enforce a configuration still needs a per-repository switch. One
  case: another tool (Renovate, for example) opens dependency pull requests, and Dependabot's
  security-update pull requests duplicate them. The organisation turns updates off on every
  existing repository and keeps Dependabot alerts on, because the other tool reads the alerts.
- An organisation's setting for new repositories (`github/org-settings`) does not reach
  repositories that already exist.
- The github provider has `github_repository_dependabot_security_updates` (`repository`,
  `enabled`, both required). GitHub refuses to turn updates on while vulnerability alerts are off.

## Decision

- `security.dependabot_security_updates` is a new `optional(bool)` in the existing `security`
  group. Null (the default) creates no resource and leaves the repository's current setting alone.
  `true` or `false` creates one `github_repository_dependabot_security_updates` with that value.
- `true` requires `security.vulnerability_alerts = true`, enforced by validation. `false` is
  accepted with alerts off.
- The resource depends on `github_repository_vulnerability_alerts`, so alerts are on before
  updates are turned on.
- The default is null, not a value. This is not a looser default under MS-5.1:
  - Security updates are a choice of who opens dependency pull requests, which differs between
    organisations. The security signal is the alert, and alerts stay on by default.
  - Under an enforced security configuration, any value fails the apply, so a non-null default
    would break the module where the organisation is strictest (the reason ADR-0023 gave).
  - Every current caller sees no plan change, so the input is additive and not breaking (MS-10.6).

  `security.advanced_security` already uses null for "not sent".

## Consequences

- A caller adopting a repository that already has the setting gets a create on the first apply,
  which writes the value it asked for. An `import` of the resource by repository name shows no
  change when the value matches.
- Setting the value on a repository that an enforced configuration covers fails with HTTP 422.
  The README says to leave it null there.
- Going back to null destroys the resource, and the provider's destroy turns security updates
  off (it sends the same request as `false`). To stop managing the setting and keep it on, a root
  removes the resource from state before the change. The README says so.

## Alternatives

- **Keep the setting out of the module (ADR-0023 as written).** Rejected: an organisation without
  an enforced configuration would manage the feature with a raw resource beside every module call.
- **Default to `true` or `false`.** Rejected for the reasons above: either value changes every
  existing caller's plan and fails under an enforced configuration.
- **A separate `dependabot` group.** Rejected: alerts and secret scanning already live in
  `security`, and the validation between alerts and updates is simplest within one variable.
