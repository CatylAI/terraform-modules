# Regression test: a key created in the same apply (its id unknown at plan time) must not decide a
# count or key a for_each anywhere in the module (MS-2.6).
mock_provider "google" {}

run "plans_with_a_key_created_in_the_same_apply" {
  command = plan

  module {
    source = "./tests/fixtures/same-apply"
  }

  assert {
    condition     = module.database.name == "acme-uat-orders-ledger"
    error_message = "the database must plan with an encryption key whose id is not known yet."
  }
}
