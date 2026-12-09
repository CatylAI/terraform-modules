# Regression test: a repository created in the same apply (its name unknown at plan time) must not
# key a for_each or decide a count anywhere in the module (MS-2.6).
mock_provider "github" {}

run "plans_with_a_repository_created_in_the_same_apply" {
  command = plan

  module {
    source = "./tests/fixtures/same-apply"
  }
}
