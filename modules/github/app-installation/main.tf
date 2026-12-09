# The context call validates the shared inputs (MS-3.1). Its name and labels are not used: GitHub
# resources carry no labels, and repositories are named verbatim (ADR-0016).
module "context" {
  source = "../../_internal/context"

  context = var.context
  name    = var.name
  module  = "github-app-installation"
}

locals {
  additive      = var.enabled && !var.authoritative.enabled
  authoritative = var.enabled && var.authoritative.enabled
}

# Default: one additive attachment per repository. The plural github_app_installation_repositories
# is used only in the opt-in authoritative mode below: its selected_repositories is the
# installation's whole list, so it removes the App from every repository attached outside this
# module (in the GitHub UI, or by another root).
#
# Keyed by the caller's name for each repository, never the repository name itself: a repository
# created in the same apply has a name that is unknown at plan time (MS-2.6).
# tests/same_apply.tftest.hcl holds this.
resource "github_app_installation_repository" "this" {
  for_each = local.additive ? var.repositories : {}

  # The provider types the id as a string; the input is a number so validation can check it.
  installation_id = tostring(var.installation_id)
  repository      = each.value
}

# Opt-in authoritative mode: the installation's repository list is exactly var.repositories. The
# count comes from two booleans the caller sets, never from a repository name (MS-2.6).
resource "github_app_installation_repositories" "this" {
  count = local.authoritative ? 1 : 0

  installation_id       = tostring(var.installation_id)
  selected_repositories = toset(values(var.repositories))
}
