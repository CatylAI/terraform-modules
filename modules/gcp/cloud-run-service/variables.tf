variable "context" {
  description = "Who and where, supplied by the calling root: tenant, environment, component, repo, optional labels, allowed_environments and name_prefix (module-standard MS-3)."
  type = object({
    tenant               = string
    environment          = string
    component            = string
    repo                 = string
    labels               = optional(map(string), {})
    allowed_environments = optional(list(string))
    name_prefix          = optional(string)
  })
  nullable = false
}

variable "name" {
  description = "Logical name of this service, unique within the component. Kebab-case. The service is <prefix>-<name>, where prefix is context.name_prefix or <tenant>-<environment>-<component>."
  type        = string
}

variable "enabled" {
  description = "Set false to create nothing. Every output is then null or empty."
  type        = bool
  default     = true
  nullable    = false
}

variable "name_override" {
  description = "Verbatim service name, only for adopting a service that predates the naming convention (ADR-0013). Leave null for new services."
  type        = string
  default     = null
}

variable "project_id" {
  description = "Project that runs the service."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", var.project_id))
    error_message = "project_id must be a GCP project id: 6-30 characters, lowercase letters, digits and hyphens, starting with a letter."
  }
}


variable "region" {
  description = "Region the service runs in, e.g. us-east1."
  type        = string

  validation {
    condition     = can(regex("^[a-z]+-[a-z]+[0-9]+$", var.region))
    error_message = "region must be a region name, e.g. us-east1."
  }
}

variable "image" {
  description = "Image the service is created with, pinned by digest (<registry>/<repo>/<image>@sha256:<digest>) or by tag. By default the deploy pipeline owns the image after that (gcloud run deploy) and changes here are ignored (ADR-0019); with image_owner = terraform, a change here is a rollout."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9.-]+(:[0-9]+)?/[^@:\\s]+(:[A-Za-z0-9_.-]+|@sha256:[0-9a-f]{64})$", var.image))
    error_message = "image must be a full image reference with a tag or digest, e.g. us-east1-docker.pkg.dev/acme/apps/orders@sha256:<digest>."
  }
}

variable "image_owner" {
  description = "Who changes the running image. pipeline (default): the deploy workflow does, with gcloud run deploy, and Terraform ignores it after creation (ADR-0019). terraform: image is the running image, so changing it here deploys a revision, for a root whose image tag is committed or computed in code (ADR-0035). Changing the owner of an existing service moves it to another resource address: add the moved block from the README, or the plan destroys the service and creates it again."
  type        = string
  default     = "pipeline"
  nullable    = false

  validation {
    condition     = contains(["pipeline", "terraform"], var.image_owner)
    error_message = "image_owner must be pipeline or terraform."
  }
}

variable "description" {
  description = "What the service does, shown in the console. At most 512 characters. Null leaves it unset."
  type        = string
  default     = null

  validation {
    condition     = var.description == null || try(length(var.description) <= 512, false)
    error_message = "description must be at most 512 characters."
  }
}

variable "revision_labels" {
  description = "Labels on the revision template, apart from the service's own. Null (default): the module's standard labels. A map replaces them exactly, and {} sets none: for adopting a service without a new revision, because any change to the template, labels included, rolls one out (ADR-0035). The service itself always carries the standard labels."
  type        = map(string)
  default     = null

  validation {
    condition     = alltrue([for k, v in coalesce(var.revision_labels, {}) : can(regex("^[a-z][a-z0-9_-]{0,62}$", k)) && can(regex("^[a-z0-9_-]{0,63}$", v))])
    error_message = "revision_labels keys must start with a lowercase letter, and keys and values contain only lowercase letters, digits, '_' and '-' (at most 63 characters)."
  }
}

variable "service_account" {
  description = "Email of the service account the service runs as. Use a dedicated account with only the roles the service needs; without it, Cloud Run uses the Compute Engine default account, which usually holds Editor."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]@[a-z][a-z0-9-]{4,28}[a-z0-9]\\.iam\\.gserviceaccount\\.com$", var.service_account))
    error_message = "service_account must be a user-managed service account email, <name>@<project>.iam.gserviceaccount.com."
  }
}

variable "port" {
  description = "Port the container listens on; Cloud Run passes it as PORT."
  type        = number
  default     = 8080
  nullable    = false

  validation {
    condition     = var.port >= 1 && var.port <= 65535 && floor(var.port) == var.port
    error_message = "port must be a whole number from 1 to 65535."
  }
}

variable "command" {
  description = "Entrypoint, replacing the image's ENTRYPOINT. Empty: the image's own."
  type        = list(string)
  default     = []
  nullable    = false
}

variable "args" {
  description = "Arguments to the entrypoint, replacing the image's CMD. Empty: the image's own. Never put secret values here: use secret_env or secret_files."
  type        = list(string)
  default     = []
  nullable    = false
}

variable "resources" {
  description = "Per-instance CPU and memory limits. cpu_idle true bills CPU only while a request is in flight; startup_cpu_boost adds CPU while an instance starts."
  type = object({
    cpu               = optional(string, "1")
    memory            = optional(string, "512Mi")
    cpu_idle          = optional(bool, true)
    startup_cpu_boost = optional(bool, true)
  })
  default  = {}
  nullable = false

  validation {
    condition     = contains(["1", "2", "4", "6", "8"], var.resources.cpu) && can(regex("^[0-9]+(Mi|Gi)$", var.resources.memory))
    error_message = "resources.cpu must be 1, 2, 4, 6 or 8, and resources.memory a size such as 512Mi or 2Gi."
  }
}

variable "scaling" {
  description = "Instance scaling. min_instances defaults to 0 (MS-14.2): nothing runs, or bills, while idle, at the cost of a cold start. max_instances bounds spend; concurrency is requests per instance."
  type = object({
    min_instances = optional(number, 0)
    max_instances = optional(number, 10)
    concurrency   = optional(number, 80)
  })
  default  = {}
  nullable = false

  validation {
    condition     = try(var.scaling.min_instances >= 0 && var.scaling.max_instances >= 1 && var.scaling.min_instances <= var.scaling.max_instances && var.scaling.concurrency >= 1 && var.scaling.concurrency <= 1000, false)
    error_message = "scaling needs 0 <= min_instances <= max_instances, max_instances >= 1, and concurrency from 1 to 1000."
  }
}

variable "env" {
  description = "Plain environment variables, by name. Never put secret values here: use secret_env."
  type        = map(string)
  default     = {}
  nullable    = false

  validation {
    condition     = alltrue([for k in keys(var.env) : can(regex("^[A-Za-z_][A-Za-z0-9_]*$", k)) && k != "PORT"])
    error_message = "env names must be environment variable names, and PORT is set by Cloud Run."
  }
}

variable "secret_env" {
  description = "Environment variables, each a Secret Manager reference read at instance start, by name: secret is the secret's ID or id (gcp/secret's secret_id output), version a version number or latest. The service account needs roles/secretmanager.secretAccessor on each secret (gcp/secret's access input)."
  type = map(object({
    secret  = string
    version = optional(string, "latest")
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for k, v in var.secret_env : can(regex("^[A-Za-z_][A-Za-z0-9_]*$", k)) && (v.version == "latest" || can(regex("^[0-9]+$", v.version)))])
    error_message = "secret_env names must be environment variable names, and version latest or a version number."
  }
}

variable "secret_files" {
  description = "Files mounted read-only, each from a Secret Manager reference, keyed by a volume name: secret as in secret_env, directory the absolute path to mount at, file the file's name in it. This is also how Cloud Run mounts a config file that isn't secret. The mount hides whatever the image has at directory. A program that reads its file only at start keeps the old content until a new revision rolls out, even with version latest."
  type = map(object({
    secret    = string
    version   = optional(string, "latest")
    directory = string
    file      = string
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for k, v in var.secret_files : can(regex("^[a-z]([-a-z0-9]{0,61}[a-z0-9])?$", k)) && (v.version == "latest" || can(regex("^[0-9]+$", v.version)))])
    error_message = "secret_files keys must be volume names (lowercase letters, digits and hyphens), and version latest or a version number."
  }

  validation {
    condition     = alltrue([for v in values(var.secret_files) : can(regex("^(/[A-Za-z0-9._-]+)+$", v.directory)) && can(regex("^[A-Za-z0-9._-]+$", v.file))])
    error_message = "secret_files directory must be an absolute path other than /, without a trailing slash, and file a plain file name."
  }

  validation {
    condition     = length(distinct([for v in values(var.secret_files) : v.directory])) == length(var.secret_files)
    error_message = "secret_files entries must each use their own directory: Cloud Run mounts one volume per path."
  }
}

variable "probes" {
  description = "Health checks. Startup waits for path_deep (dependencies reachable) before the instance takes traffic; liveness polls path and restarts an instance that stops answering. Both are on by default (12-factor IX); timings are per probe. startup.type is http (default), tcp (only that the port accepts connections; path_deep is unused) or none (the module sets no startup probe). none is for adopting a service that never set one: Cloud Run then runs its own TCP check, and Terraform leaves whatever probe the service already has. To replace an HTTP probe with Cloud Run's own check, use tcp with period_seconds = 240, timeout_seconds = 240, failure_threshold = 1."
  type = object({
    path      = optional(string, "/health")
    path_deep = optional(string, "/health?deep=true")
    startup = optional(object({
      type              = optional(string, "http")
      period_seconds    = optional(number, 5)
      timeout_seconds   = optional(number, 3)
      failure_threshold = optional(number, 24)
    }), {})
    liveness = optional(object({
      enabled           = optional(bool, true)
      period_seconds    = optional(number, 30)
      timeout_seconds   = optional(number, 5)
      failure_threshold = optional(number, 3)
    }), {})
  })
  default  = {}
  nullable = false

  validation {
    condition     = startswith(var.probes.path, "/") && startswith(var.probes.path_deep, "/")
    error_message = "probes paths must start with /."
  }

  validation {
    condition     = contains(["http", "tcp", "none"], var.probes.startup.type)
    error_message = "probes.startup.type must be http, tcp or none."
  }

  validation {
    condition = alltrue([for p in [var.probes.startup, var.probes.liveness] :
      p.period_seconds >= 1 && p.period_seconds <= 240 && p.timeout_seconds >= 1 && p.timeout_seconds <= p.period_seconds && p.failure_threshold >= 1
    ])
    error_message = "probe period_seconds must be 1 to 240, timeout_seconds from 1 up to period_seconds, and failure_threshold at least 1."
  }
}

variable "custom_audiences" {
  description = "Extra audiences an identity token may carry besides the service URL, e.g. a stable audience for Pub/Sub push that survives a URL change. Empty: the service URL only."
  type        = list(string)
  default     = []
  nullable    = false

  validation {
    condition     = alltrue([for a in var.custom_audiences : length(trimspace(a)) > 0])
    error_message = "custom_audiences entries must not be empty."
  }
}

variable "execution_environment" {
  description = "Cloud Run execution environment. Gen2 (default) gives full Linux compatibility and faster CPU and network; null leaves the choice to Cloud Run, for adopting a service that never set it."
  type        = string
  default     = "EXECUTION_ENVIRONMENT_GEN2"

  validation {
    condition     = var.execution_environment == null || contains(["EXECUTION_ENVIRONMENT_GEN1", "EXECUTION_ENVIRONMENT_GEN2"], coalesce(var.execution_environment, "x"))
    error_message = "execution_environment must be EXECUTION_ENVIRONMENT_GEN1, EXECUTION_ENVIRONMENT_GEN2 or null."
  }
}

variable "ingress" {
  description = "Where requests may come from. Default: internal traffic and Google Cloud load balancers only. internal_only drops the load balancers too, for a service only the project's own workloads call. public opens the service to the internet: an MS-5.3 opening, so enabled = true requires a justification of at least 20 characters."
  type = object({
    public = optional(object({
      enabled       = optional(bool, false)
      justification = optional(string)
    }), {})
    internal_only = optional(bool, false)
  })
  default  = {}
  nullable = false

  validation {
    condition     = !(var.ingress.public.enabled && var.ingress.internal_only)
    error_message = "ingress.public and ingress.internal_only contradict each other; set one."
  }

  validation {
    condition     = !var.ingress.public.enabled || try(length(trimspace(var.ingress.public.justification)), 0) >= 20
    error_message = "ingress.public.enabled = true needs a justification of at least 20 characters (module-standard MS-5.3)."
  }
}

variable "invokers" {
  description = "Principals granted roles/run.invoker, keyed by a stable name (MS-2.6), so a principal created in the same apply can be granted. allUsers is rejected here: use unauthenticated."
  type        = map(string)
  default     = {}
  nullable    = false

  validation {
    condition     = length(setintersection(values(var.invokers), ["allUsers", "allAuthenticatedUsers"])) == 0
    error_message = "invokers must not name allUsers or allAuthenticatedUsers; use unauthenticated with a justification (module-standard MS-6.4)."
  }
}

variable "unauthenticated" {
  description = "Let anyone invoke the service without an identity token, for a service that authenticates requests itself (a webhook that verifies a signature, a site backend called from the browser, an internal gateway with its own keys). Turns the service's invoker IAM check off (invoker_iam_disabled) rather than granting allUsers, which domain-restricted sharing forbids (ADR-0020). An MS-5.3 opening: enabled = true requires a justification of at least 20 characters, and needs ingress.public or ingress.internal_only (ADR-0025)."
  type = object({
    enabled       = optional(bool, false)
    justification = optional(string)
  })
  default  = {}
  nullable = false

  validation {
    condition     = !var.unauthenticated.enabled || try(length(trimspace(var.unauthenticated.justification)), 0) >= 20
    error_message = "unauthenticated.enabled = true needs a justification of at least 20 characters (module-standard MS-5.3)."
  }
}

variable "session_affinity" {
  description = "Send a client's requests to the same instance while it lives. Best effort: an instance can still go away, so keep durable state elsewhere."
  type        = bool
  default     = false
  nullable    = false
}

variable "sandboxes" {
  description = "Let the container launch Cloud Run sandboxes: isolated environments inside the instance for running untrusted code. A Google Preview feature, so enabling it sets the service's launch stage to BETA. Sandboxes share the instance's CPU and memory: size resources for the service plus every sandbox running at once, and lower scaling.concurrency to match. Needs the gen2 execution environment."
  type = object({
    enabled = optional(bool, false)
  })
  default  = {}
  nullable = false

  validation {
    condition     = !var.sandboxes.enabled || var.execution_environment == "EXECUTION_ENVIRONMENT_GEN2"
    error_message = "sandboxes.enabled needs execution_environment EXECUTION_ENVIRONMENT_GEN2."
  }
}

variable "vpc_access" {
  description = "Direct VPC egress: route the service's outbound traffic to private ranges (or all traffic) through a subnet, to reach private Cloud SQL or internal services. Null: no VPC access."
  type = object({
    network    = string
    subnetwork = string
    egress     = optional(string, "PRIVATE_RANGES_ONLY")
  })
  default = null

  validation {
    condition     = var.vpc_access == null || try(contains(["PRIVATE_RANGES_ONLY", "ALL_TRAFFIC"], var.vpc_access.egress), false)
    error_message = "vpc_access.egress must be PRIVATE_RANGES_ONLY or ALL_TRAFFIC."
  }
}

variable "request_timeout_seconds" {
  description = "Longest a request may run, 1 to 3600 seconds."
  type        = number
  default     = 60
  nullable    = false

  validation {
    condition     = var.request_timeout_seconds >= 1 && var.request_timeout_seconds <= 3600 && floor(var.request_timeout_seconds) == var.request_timeout_seconds
    error_message = "request_timeout_seconds must be a whole number from 1 to 3600."
  }
}

variable "encryption" {
  description = "Customer-managed encryption of the container image at rest: a Cloud KMS key in the service's region. Null uses Google-managed keys."
  type = object({
    kms_key_name = optional(string)
  })
  default  = {}
  nullable = false

  validation {
    condition     = var.encryption.kms_key_name == null || can(regex("^projects/[^/]+/locations/[^/]+/keyRings/[^/]+/cryptoKeys/[^/]+$", var.encryption.kms_key_name))
    error_message = "encryption.kms_key_name must be projects/<p>/locations/<l>/keyRings/<r>/cryptoKeys/<k>."
  }
}

variable "binary_authorization" {
  description = "Binary Authorization enforcement (module-standard MS-5.6, ADR-0022). Enabled by default: Cloud Run admits a revision only if its image satisfies the project's default policy, or the named Cloud Run platform policy when policy is set (projects/<p>/platforms/cloudRun/<policy>). The policy belongs to the project's root; a new project's default policy allows every image, so enabling this changes nothing until the root tightens it. Needs binaryauthorization.googleapis.com enabled in the project. enabled = false turns enforcement off."
  type = object({
    enabled = optional(bool, true)
    policy  = optional(string)
  })
  default  = {}
  nullable = false

  validation {
    condition     = var.binary_authorization.policy == null || can(regex("^projects/[^/]+/platforms/cloudRun/\\S+$", coalesce(var.binary_authorization.policy, "x")))
    error_message = "binary_authorization.policy must be a Cloud Run platform policy path, projects/<p>/platforms/cloudRun/<policy>, or null for the project's default policy."
  }

  validation {
    condition     = var.binary_authorization.enabled || var.binary_authorization.policy == null
    error_message = "binary_authorization.policy has no effect with enabled = false; remove it or enable enforcement."
  }
}

variable "deletion_protection" {
  description = "When enabled, Terraform refuses to destroy the service."
  type = object({
    enabled = optional(bool, true)
  })
  default  = {}
  nullable = false
}
