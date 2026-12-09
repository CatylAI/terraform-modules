# Every input exercised. In a root, these values live in envs/<env>.tfvars, not here.
module "app_installation" {
  source = "../.."

  context = {
    tenant      = "acme"
    environment = "prod"
    component   = "github"
    repo        = "platform-github"
    labels      = { team = "platform" } # validated, not applied: GitHub has no labels
  }
  name = "release-app"

  # One optional variable drives both: no installation id, nothing attached.
  enabled         = var.release_app_installation_id != null
  installation_id = var.release_app_installation_id

  # Keyed by stable names you choose; values are repository names verbatim, without the owner.
  # Names that are not kebab-case are accepted.
  repositories = {
    orders  = "orders-service"
    billing = "billing-api"
    profile = ".github"
  }

  # Off by default: attachments are additive. On, the map above becomes the installation's whole
  # repository list, and repositories attached anywhere else are removed (README).
  authoritative = { enabled = false }
}
