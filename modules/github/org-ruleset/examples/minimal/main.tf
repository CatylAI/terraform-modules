# The smallest correct call: every secure default applies. A consumer sources the module by tag:
#   source = "git::https://github.com/CatylAI/terraform-modules.git//modules/github/org-ruleset?ref=github-org-ruleset-v0.2.1" # x-release-please-version
#
# On the default branch of every repository in the organisation: blocks deletion and force
# pushes, requires linear history, signed commits and a reviewed pull request (one approval,
# code-owner review, last push approved by someone else). Nobody bypasses it.
module "ruleset" {
  source = "../.."

  context = {
    tenant      = "acme"
    environment = "prod"
    component   = "github"
    repo        = "platform-github"
  }
  name   = "protect-default-branch"
  target = "branch"

  conditions = {
    repository_name = { include = ["~ALL"] }
  }
}
