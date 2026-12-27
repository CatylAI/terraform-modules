# Regression test: an audience built from this module's own pool_name (unknown at plan time) must
# plan, without a cycle.
mock_provider "google" {}

run "plans_with_an_audience_built_from_the_pool_name" {
  command = plan

  module {
    source = "./tests/fixtures/same-apply"
  }
}
