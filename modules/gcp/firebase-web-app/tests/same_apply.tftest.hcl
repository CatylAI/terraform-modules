# Regression test: a domain created in the same apply (unknown at plan time) must not decide a
# count or key a for_each anywhere in the module (MS-2.6).
mock_provider "google" {}

run "plans_with_a_domain_created_in_the_same_apply" {
  command = plan

  module {
    source = "./tests/fixtures/same-apply"
  }

  assert {
    condition     = output.name == "acme-uat-web"
    error_message = "the module must plan with a service URL that is not known yet."
  }
}
