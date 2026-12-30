# gcp/firebase-web-app

What a page that signs people in with Firebase needs from its project: the sign-in configuration and
a browser key held to that page. It follows
[the module standard](../../../docs/spec/module-standard.md).

```hcl
module "web_app" {
  source = "git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/firebase-web-app?ref=gcp-firebase-web-app-v0.1.0" # x-release-please-version

  context            = local.context # tenant, environment, component, repo from the root
  name               = "site"
  project_id         = var.project_id
  authorized_domains = var.authorized_domains # ["acme-uat.firebaseapp.com", "www.example.com"]
  browser_key        = var.browser_key        # { key_id, allowed_referrers }

  depends_on = [google_firebase_project.this]
}
```

It is one per project, because the sign-in configuration is.

## Defaults, and how to override them

| Setting | Default | Override (in the root's tfvars) |
|---|---|---|
| Email and phone sign-in | off | none; people sign in through an identity provider |
| Two accounts with one email address | refused | none |
| Anonymous users | deleted automatically by Google once they age out | none |
| Authorized domains | none added for you, `localhost` included | `authorized_domains`, the complete list |
| Key: pages | required; never empty, never `*`, `https://` except for localhost | `browser_key.allowed_referrers` |
| Key: APIs | sign-in and token refresh only | `browser_key.allowed_apis`, the complete list; add `firestore.googleapis.com`, `firebasestorage.googleapis.com`, `firebaseappcheck.googleapis.com` as the page needs them |
| Key deletion | Terraform refuses (`PREVENT`) | `deletion_protection = { enabled = false }` |

Referrer limits stop other sites, not a determined client: a script can send any `Referer`. The key
authorizes nothing by itself. Firestore and Storage rules decide who reads and writes.

## What stays in the root

- `google_firebase_project` and Firebase Hosting. They exist only in the `google-beta` provider and
  have no setting worth a default.
- The identity provider's OAuth client. Google has no API to create one; switch Google sign-in on in
  the Firebase console.
- API enablement, in `gcp/project-services`.

## Cost shape

Nothing is reserved. Sign-in is billed per monthly active user above the free tier. The key is free,
and its restrictions are what keep other sites from spending the quota of the APIs behind it.

## Adopting an existing project

Firebase creates the browser key itself, so the key is always adopted, never created here. The
sign-in configuration often exists too. Import what Terraform does not manage yet:

```hcl
import {
  to = module.web_app.google_apikeys_key.browser[0]
  id = "projects/<project>/locations/global/keys/<key_id>"
}

import {
  to = module.web_app.google_identity_platform_config.this[0]
  id = "projects/<project>/config"
}
```

For raw resources already in state, use `moved` blocks to the same two addresses, and point any
`import` block left in the root at the new address or remove it: one that names an address the
configuration no longer has is an error. Copy the live domains, referrers and APIs exactly, in the
same order. With `deletion_protection = { enabled = false }` the plan then shows moves only. Turning
protection on afterwards changes a Terraform setting only and calls no API.

## Architecture Framework

| Pillar | Default | Trade-off |
|---|---|---|
| Security | Provider sign-in only, one account per email address, a key held to named pages and the two APIs sign-in needs | A page that starts calling another API fails until the API is listed |
| Reliability | The key cannot be destroyed by a plan | Removing it on purpose takes two applies |
| Cost optimization | Other sites cannot spend the project's quota with its key; anonymous users expire | Referrers can be forged outside a browser |
| Operational excellence | Lists are complete and explicit, so review sees every domain, page and API | The project's own domains must be written out |
| Performance | None | None |
| Sustainability | None | None |

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| terraform | >= 1.14, < 2.0 |
| google | >= 8.3, < 9.0 |

## Providers

| Name | Version |
| ---- | ------- |
| google | >= 8.3, < 9.0 |

## Modules

| Name | Source | Version |
| ---- | ------ | ------- |
| context | ../../_internal/context | n/a |

## Resources

| Name | Type |
| ---- | ---- |
| [google_apikeys_key.browser](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/apikeys_key) | resource |
| [google_identity_platform_config.this](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/identity_platform_config) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| authorized_domains | Every domain a sign-in may start from or return to, in order, as bare host names. The list is complete: include the project's own <project>.firebaseapp.com, which serves the sign-in handler unless authDomain is another host. Leave localhost out of production. | `list(string)` | n/a | yes |
| browser_key | Restrictions on the API key the page's Firebase config carries. key_id is the id of the key Firebase created with the project (gcloud services api-keys list), adopted by import. allowed_referrers are the pages that may use it, e.g. https://www.example.com/*. allowed_apis are the APIs it may call: sign-in and token refresh by default; add Firestore, Storage or App Check when the page calls them. Required: null leaves the key unmanaged, which means unrestricted unless something else restricts it. | ```object({ key_id = string allowed_referrers = list(string) allowed_apis = optional(set(string), ["identitytoolkit.googleapis.com", "securetoken.googleapis.com"]) display_name = optional(string, "Browser key (auto created by Firebase)") })``` | n/a | yes |
| context | Who and where, supplied by the calling root: tenant, environment, component, repo, optional labels, allowed_environments and name_prefix (module-standard MS-3). Neither resource takes a label or a computed name, so it identifies the module instance only. | ```object({ tenant = string environment = string component = string repo = string labels = optional(map(string), {}) allowed_environments = optional(list(string)) name_prefix = optional(string) })``` | n/a | yes |
| name | Logical name of this web app, unique within the component. Kebab-case. The sign-in configuration is one per project and the key is named by Firebase, so it identifies the module instance only. | `string` | n/a | yes |
| project_id | Firebase project that signs people in. It must already have Firebase added and the Identity Toolkit and API Keys APIs enabled. | `string` | n/a | yes |
| deletion_protection | When enabled, Terraform refuses to destroy the browser key (deletion_policy PREVENT); without it the page cannot sign anyone in. The sign-in configuration needs no setting: Google cannot delete it, so a destroy only forgets it. | ```object({ enabled = optional(bool, true) })``` | `{}` | no |
| enabled | Set false to create nothing. Every output is then null. | `bool` | `true` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| auth_config_id | Id of the project's sign-in configuration, projects/<project>/config. Null when the module is disabled. |
| browser_key_id | Full resource name of the browser key, projects/<project>/locations/global/keys/<key>. Not the key string. Null when the module is disabled or the key is unmanaged. |
<!-- END_TF_DOCS -->
