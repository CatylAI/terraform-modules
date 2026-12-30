# The outputs are read at plan time, so the repository's computed attributes get realistic values
# during plan rather than the mock's random strings (or unknowns).
mock_provider "google" {
  mock_resource "google_artifact_registry_repository" {
    override_during = plan
    defaults = {
      id           = "projects/acme-uat/locations/us-east1/repositories/acme-uat-orders-images"
      name         = "acme-uat-orders-images"
      registry_uri = "us-east1-docker.pkg.dev/acme-uat/acme-uat-orders-images"
    }
  }
}

variables {
  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "orders"
    repo        = "orders-service"
  }
  name       = "images"
  project_id = "acme-uat"
  location   = "us-east1"
}

run "secure_defaults" {
  command = plan

  assert {
    condition     = google_artifact_registry_repository.this[0].repository_id == "acme-uat-orders-images"
    error_message = "repository id must follow <tenant>-<environment>-<component>-<name>."
  }
  assert {
    condition     = google_artifact_registry_repository.this[0].project == "acme-uat" && google_artifact_registry_repository.this[0].location == "us-east1"
    error_message = "the repository must be created in project_id and location."
  }
  assert {
    condition     = google_artifact_registry_repository.this[0].format == "DOCKER" && google_artifact_registry_repository.this[0].mode == "STANDARD_REPOSITORY"
    error_message = "the repository must be a standard Docker repository."
  }
  assert {
    condition     = length(google_artifact_registry_repository.this[0].remote_repository_config) == 0
    error_message = "the repository must not be a pull-through cache by default."
  }
  assert {
    condition     = google_artifact_registry_repository.this[0].docker_config[0].immutable_tags == true
    error_message = "tags must be immutable by default."
  }
  assert {
    condition     = google_artifact_registry_repository.this[0].deletion_policy == "PREVENT"
    error_message = "the repository must be deletion-protected by default."
  }
  assert {
    condition     = google_artifact_registry_repository.this[0].kms_key_name == null
    error_message = "Google-managed encryption by default."
  }
  assert {
    condition     = google_artifact_registry_repository.this[0].cleanup_policy_dry_run == false
    error_message = "cleanup must delete for real by default."
  }
  assert {
    condition     = google_artifact_registry_repository.this[0].vulnerability_scanning_config[0].enablement_config == "INHERITED"
    error_message = "vulnerability scanning must follow the project's setting (INHERITED) by default."
  }
  assert {
    condition     = length(google_artifact_registry_repository_iam_member.access) == 0
    error_message = "nobody may pull or push by default."
  }
}

run "bounded_retention_by_default" {
  command = plan

  assert {
    condition     = length(google_artifact_registry_repository.this[0].cleanup_policies) == 3
    error_message = "three cleanup policies by default: delete untagged, delete old tagged, keep most recent."
  }
  assert {
    condition     = length([for p in google_artifact_registry_repository.this[0].cleanup_policies : p if p.id == "delete-untagged" && p.action == "DELETE" && p.condition[0].tag_state == "UNTAGGED" && p.condition[0].older_than == "604800s"]) == 1
    error_message = "untagged images must be deleted after 7 days by default."
  }
  assert {
    condition     = length([for p in google_artifact_registry_repository.this[0].cleanup_policies : p if p.id == "delete-old-tagged" && p.action == "DELETE" && p.condition[0].tag_state == "TAGGED" && p.condition[0].older_than == "15552000s"]) == 1
    error_message = "tagged images must be deleted after 180 days by default."
  }
  assert {
    condition     = length([for p in google_artifact_registry_repository.this[0].cleanup_policies : p if p.id == "keep-most-recent" && p.action == "KEEP" && p.most_recent_versions[0].keep_count == 10]) == 1
    error_message = "the 10 newest versions of each image must always be kept by default."
  }
}

run "naming_and_labels" {
  command = plan
  variables {
    context = { tenant = "acme", environment = "uat", component = "orders", repo = "orders-service", labels = { team = "platform" } }
  }

  assert {
    condition     = google_artifact_registry_repository.this[0].labels["managed-by"] == "terraform" && google_artifact_registry_repository.this[0].labels["environment"] == "uat" && google_artifact_registry_repository.this[0].labels["module"] == "gcp-artifact-registry-repo"
    error_message = "reserved labels must be applied (MS-3.4)."
  }
  assert {
    condition     = google_artifact_registry_repository.this[0].labels["team"] == "platform"
    error_message = "caller labels must be applied alongside the reserved keys."
  }
}

run "outputs" {
  command = plan

  assert {
    condition     = output.id == "projects/acme-uat/locations/us-east1/repositories/acme-uat-orders-images"
    error_message = "id output must be the repository's full resource name."
  }
  assert {
    condition     = output.repository_id == "acme-uat-orders-images"
    error_message = "repository_id output must be the short id."
  }
  assert {
    condition     = output.registry_uri == "us-east1-docker.pkg.dev/acme-uat/acme-uat-orders-images"
    error_message = "registry_uri output must be the image reference prefix."
  }
}

run "disabled_creates_nothing" {
  command = plan
  variables {
    enabled = false
    access  = { ci = { role = "roles/artifactregistry.writer", members = { ci = "serviceAccount:ci@acme-uat.iam.gserviceaccount.com" } } }
  }

  assert {
    condition     = length(google_artifact_registry_repository.this) == 0 && length(google_artifact_registry_repository_iam_member.access) == 0
    error_message = "enabled = false must create nothing."
  }
  assert {
    condition     = output.id == null && output.repository_id == null && output.registry_uri == null
    error_message = "every output must be null when disabled."
  }
}

run "adopts_existing_name" {
  command = plan
  variables { name_override = "orders-legacy" }

  assert {
    condition     = google_artifact_registry_repository.this[0].repository_id == "orders-legacy" && google_artifact_registry_repository.this[0].labels["component"] == "orders"
    error_message = "name_override must be used verbatim, with labels still applied."
  }
}

run "complete_configuration" {
  command = plan
  variables {
    location               = "us"
    description            = "Orders service images."
    immutable_tags         = false
    deletion_protection    = { enabled = false }
    encryption             = { kms_key_name = "projects/acme-kms/locations/us/keyRings/images/cryptoKeys/orders" }
    vulnerability_scanning = { enabled = false }
    cleanup = {
      dry_run                  = true
      untagged_older_than_days = 2
      delete_old_tagged        = false
      keep_most_recent         = 25
    }
    access = {
      ci = {
        role    = "roles/artifactregistry.writer"
        members = { ci = "serviceAccount:ci@acme-uat.iam.gserviceaccount.com" }
      }
      runtime = {
        role    = "roles/artifactregistry.reader"
        members = { gke = "serviceAccount:gke-nodes@acme-uat.iam.gserviceaccount.com", run = "serviceAccount:run@acme-uat.iam.gserviceaccount.com" }
      }
    }
  }

  assert {
    condition     = google_artifact_registry_repository.this[0].location == "us" && google_artifact_registry_repository.this[0].description == "Orders service images."
    error_message = "location and description must be passed through."
  }
  assert {
    condition     = google_artifact_registry_repository.this[0].docker_config[0].immutable_tags == false && google_artifact_registry_repository.this[0].deletion_policy == "DELETE"
    error_message = "immutable tags and deletion protection must be switchable off."
  }
  assert {
    condition     = google_artifact_registry_repository.this[0].kms_key_name == "projects/acme-kms/locations/us/keyRings/images/cryptoKeys/orders"
    error_message = "encryption.kms_key_name must be passed through."
  }
  assert {
    condition     = google_artifact_registry_repository.this[0].vulnerability_scanning_config[0].enablement_config == "DISABLED"
    error_message = "vulnerability_scanning.enabled = false must opt the repository out (DISABLED)."
  }
  assert {
    condition     = google_artifact_registry_repository.this[0].cleanup_policy_dry_run == true
    error_message = "cleanup.dry_run must be passed through."
  }
  assert {
    condition     = length(google_artifact_registry_repository.this[0].cleanup_policies) == 2 && length([for p in google_artifact_registry_repository.this[0].cleanup_policies : p if p.id == "delete-old-tagged"]) == 0
    error_message = "delete_old_tagged = false must keep tagged images forever."
  }
  assert {
    condition     = length([for p in google_artifact_registry_repository.this[0].cleanup_policies : p if p.id == "delete-untagged" && p.condition[0].older_than == "172800s"]) == 1 && length([for p in google_artifact_registry_repository.this[0].cleanup_policies : p if p.id == "keep-most-recent" && p.most_recent_versions[0].keep_count == 25]) == 1
    error_message = "cleanup ages and counts must be passed through."
  }
  assert {
    condition     = length(google_artifact_registry_repository_iam_member.access) == 3 && google_artifact_registry_repository_iam_member.access["ci/ci"].role == "roles/artifactregistry.writer"
    error_message = "one additive IAM member per access member, keyed <binding>/<member name>, carrying its entry's role."
  }
  assert {
    condition     = alltrue([for b in google_artifact_registry_repository_iam_member.access : b.project == "acme-uat" && b.location == "us" && b.repository == "acme-uat-orders-images"])
    error_message = "access bindings must be on this repository."
  }
}

run "cleanup_can_be_switched_off" {
  command = plan
  variables { cleanup = { enabled = false } }

  assert {
    condition     = length(google_artifact_registry_repository.this[0].cleanup_policies) == 0
    error_message = "cleanup.enabled = false must remove every cleanup policy."
  }
}

# A live repository with one cleanup policy, untagged images after 30 days, and no scanning setting.
run "adopts_untagged_only_cleanup_and_unset_scanning" {
  command = plan
  variables {
    name_override          = "apps"
    description            = "Images by git SHA."
    cleanup                = { untagged_older_than_days = 30, delete_old_tagged = false, keep_most_recent = 0 }
    vulnerability_scanning = { managed = false }
  }

  assert {
    condition     = length(google_artifact_registry_repository.this[0].cleanup_policies) == 1 && one(google_artifact_registry_repository.this[0].cleanup_policies).id == "delete-untagged" && one(google_artifact_registry_repository.this[0].cleanup_policies).condition[0].tag_state == "UNTAGGED" && one(google_artifact_registry_repository.this[0].cleanup_policies).condition[0].older_than == "2592000s"
    error_message = "keep_most_recent = 0 with delete_old_tagged = false must leave the untagged rule alone."
  }
  assert {
    condition     = length(google_artifact_registry_repository.this[0].vulnerability_scanning_config) == 0
    error_message = "vulnerability_scanning.managed = false must not state a scanning setting."
  }
  assert {
    condition     = google_artifact_registry_repository.this[0].docker_config[0].immutable_tags == true && google_artifact_registry_repository.this[0].labels["module"] == "gcp-artifact-registry-repo"
    error_message = "immutable tags and the standard labels must stay."
  }
}

run "rejects_no_kept_versions_while_deleting_tagged_images" {
  command = plan
  variables { cleanup = { delete_old_tagged = true, keep_most_recent = 0 } }
  expect_failures = [var.cleanup]
}

run "rejects_negative_keep_most_recent" {
  command = plan
  variables { cleanup = { delete_old_tagged = false, keep_most_recent = -1 } }
  expect_failures = [var.cleanup]
}

run "rejects_unmanaged_scanning_switched_off" {
  command = plan
  variables { vulnerability_scanning = { managed = false, enabled = false } }
  expect_failures = [var.vulnerability_scanning]
}

run "rejects_basic_role" {
  command = plan
  variables { access = { admins = { role = "roles/owner", members = { admins = "group:admins@example.com" } } } }
  expect_failures = [var.access]
}

run "rejects_admin_role" {
  command = plan
  variables { access = { admins = { role = "roles/artifactregistry.repoAdmin", members = { admins = "group:admins@example.com" } } } }
  expect_failures = [var.access]
}

run "rejects_all_users" {
  command = plan
  variables { access = { everyone = { role = "roles/artifactregistry.reader", members = { everyone = "allUsers" } } } }
  expect_failures = [var.access]
}

run "rejects_all_authenticated_users" {
  command = plan
  variables { access = { everyone = { role = "roles/artifactregistry.reader", members = { ci = "serviceAccount:ci@acme-uat.iam.gserviceaccount.com", everyone = "allAuthenticatedUsers" } } } }
  expect_failures = [var.access]
}

run "rejects_empty_access_members" {
  command = plan
  variables { access = { nobody = { role = "roles/artifactregistry.reader", members = {} } } }
  expect_failures = [var.access]
}

run "rejects_invalid_project_id" {
  command = plan
  variables { project_id = "Bad_Project" }
  expect_failures = [var.project_id]
}

run "rejects_invalid_location" {
  command = plan
  variables { location = "US-EAST1" }
  expect_failures = [var.location]
}

run "rejects_short_kms_key_name" {
  command = plan
  variables { encryption = { kms_key_name = "orders" } }
  expect_failures = [var.encryption]
}

run "rejects_zero_untagged_age" {
  command = plan
  variables { cleanup = { untagged_older_than_days = 0 } }
  expect_failures = [var.cleanup]
}

run "rejects_fractional_tagged_age" {
  command = plan
  variables { cleanup = { tagged_older_than_days = 1.5 } }
  expect_failures = [var.cleanup]
}

run "rejects_zero_keep_most_recent" {
  command = plan
  variables { cleanup = { keep_most_recent = 0 } }
  expect_failures = [var.cleanup]
}

run "rejects_repository_id_too_long" {
  command = plan
  variables { name = "a-container-image-repository-name-that-is-far-too-long" }
  expect_failures = [google_artifact_registry_repository.this[0]]
}

run "rejects_invalid_name_override" {
  command = plan
  variables { name_override = "Orders_Images" }
  expect_failures = [google_artifact_registry_repository.this[0]]
}

run "docker_hub_cache" {
  command = plan
  variables {
    remote = { enabled = true, preset = "docker-hub" }
    access = { runtime = { role = "roles/artifactregistry.reader", members = { run = "serviceAccount:run@acme-uat.iam.gserviceaccount.com" } } }
  }

  assert {
    condition     = google_artifact_registry_repository.this[0].mode == "REMOTE_REPOSITORY" && google_artifact_registry_repository.this[0].format == "DOCKER"
    error_message = "remote.enabled must create a remote Docker repository."
  }
  assert {
    condition     = google_artifact_registry_repository.this[0].remote_repository_config[0].docker_repository[0].public_repository == "DOCKER_HUB" && length(google_artifact_registry_repository.this[0].remote_repository_config[0].docker_repository[0].custom_repository) == 0
    error_message = "preset docker-hub must use the public Docker Hub upstream."
  }
  assert {
    condition     = length(google_artifact_registry_repository.this[0].remote_repository_config[0].upstream_credentials) == 0
    error_message = "the upstream must be read anonymously unless credentials are set."
  }
  assert {
    condition     = length(google_artifact_registry_repository.this[0].docker_config) == 0
    error_message = "tag immutability must not be sent for a cache."
  }
  assert {
    condition     = length(google_artifact_registry_repository.this[0].cleanup_policies) == 3 && google_artifact_registry_repository.this[0].deletion_policy == "PREVENT"
    error_message = "a cache keeps bounded retention and deletion protection."
  }
}

run "custom_upstream_with_credentials" {
  command = plan
  variables {
    remote = {
      enabled = true
      uri     = "https://ghcr.io"
      credentials = {
        username                = "acme-bot"
        password_secret_version = "projects/acme-uat/secrets/ghcr-token/versions/1"
      }
    }
  }

  assert {
    condition     = google_artifact_registry_repository.this[0].remote_repository_config[0].docker_repository[0].custom_repository[0].uri == "https://ghcr.io" && google_artifact_registry_repository.this[0].remote_repository_config[0].docker_repository[0].public_repository == null
    error_message = "uri must become a custom upstream."
  }
  assert {
    condition     = google_artifact_registry_repository.this[0].remote_repository_config[0].upstream_credentials[0].username_password_credentials[0].username == "acme-bot" && google_artifact_registry_repository.this[0].remote_repository_config[0].upstream_credentials[0].username_password_credentials[0].password_secret_version == "projects/acme-uat/secrets/ghcr-token/versions/1"
    error_message = "credentials must be passed by Secret Manager reference."
  }
}

run "rejects_remote_without_upstream" {
  command = plan
  variables { remote = { enabled = true } }
  expect_failures = [var.remote]
}

run "rejects_remote_with_two_upstreams" {
  command = plan
  variables { remote = { enabled = true, preset = "docker-hub", uri = "https://ghcr.io" } }
  expect_failures = [var.remote]
}

run "rejects_remote_settings_when_disabled" {
  command = plan
  variables { remote = { preset = "docker-hub" } }
  expect_failures = [var.remote]
}

run "rejects_unknown_remote_preset" {
  command = plan
  variables { remote = { enabled = true, preset = "quay" } }
  expect_failures = [var.remote]
}

run "rejects_plain_http_remote" {
  command = plan
  variables { remote = { enabled = true, uri = "http://registry.example.com" } }
  expect_failures = [var.remote]
}

run "rejects_remote_password_value" {
  command = plan
  variables { remote = { enabled = true, preset = "docker-hub", credentials = { username = "acme-bot", password_secret_version = "hunter2" } } }
  expect_failures = [var.remote]
}

run "rejects_push_access_to_a_cache" {
  command = plan
  variables {
    remote = { enabled = true, preset = "docker-hub" }
    access = { ci = { role = "roles/artifactregistry.writer", members = { ci = "serviceAccount:ci@acme-uat.iam.gserviceaccount.com" } } }
  }
  expect_failures = [var.access]
}
