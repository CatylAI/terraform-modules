# The smallest correct call: one topic, one pull subscription that never expires and keeps 7 days
# of backlog, and a dead-letter topic with its own subscription. Nobody may publish or subscribe.
# A consumer sources the module by tag:
#   source = "git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/pubsub-topic?ref=gcp-pubsub-topic-v0.2.1" # x-release-please-version
module "tasks" {
  source = "../.."

  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "orders"
    repo        = "orders-service"
  }
  name       = "tasks"
  project_id = "acme-uat"

  subscriptions = { workers = {} }
}
