# The context call validates the shared inputs (MS-3.1). Its name and labels are not used: GitHub
# resources carry no labels, and repositories are named verbatim (ADR-0016).
module "context" {
  source = "../../_internal/context"

  context = var.context
  name    = var.name
  module  = "github-app-installation"
}

# One additive attachment per repository. github_app_installation_repositories (plural) is not
# used: its selected_repositories is authoritative, so it would remove the App from every
# repository attached outside this module (in the GitHub UI, or by another root).
#
# Keyed by the caller's name for each repository, never the repository name itself: a repository
# created in the same apply has a name that is unknown at plan time (MS-2.6).
# tests/same_apply.tftest.hcl holds this.
resource "github_app_installation_repository" "this" {
  for_each = var.enabled ? var.repositories : {}

  # The provider types the id as a string; the input is a number so validation can check it.
  installation_id = tostring(var.installation_id)
  repository      = each.value
}
