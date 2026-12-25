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
  description = "Logical name of this job, unique within the component. Kebab-case. The job is <prefix>-<name>, where prefix is context.name_prefix or <tenant>-<environment>-<component>."
  type        = string
}

variable "enabled" {
  description = "Set false to create nothing. Every output is then null or empty."
  type        = bool
  default     = true
  nullable    = false
}

variable "name_override" {
  description = "Verbatim job name, only for adopting a job that predates the naming convention (ADR-0013). Leave null for new jobs."
  type        = string
  default     = null
}

variable "project_id" {
  description = "Project that runs the job."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", var.project_id))
    error_message = "project_id must be a GCP project id: 6-30 characters, lowercase letters, digits and hyphens, starting with a letter."
  }
}

variable "region" {
  description = "Region the job and its schedule run in, e.g. us-east1."
  type        = string

  validation {
    condition     = can(regex("^[a-z]+-[a-z]+[0-9]+$", var.region))
    error_message = "region must be a region name, e.g. us-east1."
  }
}

variable "image" {
  description = "Image the job is created with, pinned by digest (<registry>/<repo>/<image>@sha256:<digest>) or by tag. After creation the deploy pipeline owns the image (gcloud run jobs update --image) and changes here are ignored, as for gcp/cloud-run-service (ADR-0019)."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9.-]+(:[0-9]+)?/[^@:\\s]+(:[A-Za-z0-9_.-]+|@sha256:[0-9a-f]{64})$", var.image))
    error_message = "image must be a full image reference with a tag or digest, e.g. us-east1-docker.pkg.dev/acme/apps/orders@sha256:<digest>."
  }
}

variable "service_account" {
  description = "Email of the service account the job runs as. Use a dedicated account with only the roles the job needs; without it, Cloud Run uses the Compute Engine default account, which usually holds Editor."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]@[a-z][a-z0-9-]{4,28}[a-z0-9]\\.iam\\.gserviceaccount\\.com$", var.service_account))
    error_message = "service_account must be a user-managed service account email, <name>@<project>.iam.gserviceaccount.com."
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

variable "env" {
  description = "Plain environment variables, by name. Never put secret values here: use secret_env."
  type        = map(string)
  default     = {}
  nullable    = false

  validation {
    condition     = alltrue([for k in keys(var.env) : can(regex("^[A-Za-z_][A-Za-z0-9_]*$", k))])
    error_message = "env names must be environment variable names."
  }
}

variable "secret_env" {
  description = "Environment variables, each a Secret Manager reference read when a task starts, by name: secret is the secret's ID or id (gcp/secret's secret_id output), version a version number or latest. The service account needs roles/secretmanager.secretAccessor on each secret (gcp/secret's access input)."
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
  description = "Files mounted read-only, each from a Secret Manager reference, keyed by a volume name: secret as in secret_env, directory the absolute path to mount at, file the file's name in it. This is also how Cloud Run mounts a config file that isn't secret. The mount hides whatever the image has at directory."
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

variable "resources" {
  description = "CPU and memory limits of each task."
  type = object({
    cpu    = optional(string, "1")
    memory = optional(string, "512Mi")
  })
  default  = {}
  nullable = false

  validation {
    condition     = contains(["1", "2", "4", "6", "8"], var.resources.cpu) && can(regex("^[0-9]+(Mi|Gi)$", var.resources.memory))
    error_message = "resources.cpu must be 1, 2, 4, 6 or 8, and resources.memory a size such as 512Mi or 2Gi."
  }
}

variable "tasks" {
  description = "How one execution runs: count tasks, at most parallelism at a time (null: as many as possible), each allowed timeout_seconds and retried max_retries times when it fails. Each task reads CLOUD_RUN_TASK_INDEX to pick its share of the work. A retry runs the task again from the start, so set max_retries = 0 for work that must not repeat."
  type = object({
    count           = optional(number, 1)
    parallelism     = optional(number)
    max_retries     = optional(number, 1)
    timeout_seconds = optional(number, 600)
  })
  default  = {}
  nullable = false

  validation {
    condition     = try(var.tasks.count >= 1 && var.tasks.count <= 10000 && var.tasks.max_retries >= 0 && var.tasks.max_retries <= 10 && floor(var.tasks.count) == var.tasks.count && floor(var.tasks.max_retries) == var.tasks.max_retries, false)
    error_message = "tasks.count must be a whole number from 1 to 10000, and tasks.max_retries from 0 to 10."
  }

  validation {
    condition     = var.tasks.parallelism == null || try(var.tasks.parallelism >= 1 && var.tasks.parallelism <= var.tasks.count, false)
    error_message = "tasks.parallelism must be from 1 up to tasks.count, or null."
  }

  validation {
    condition     = try(var.tasks.timeout_seconds >= 1 && var.tasks.timeout_seconds <= 86400 && floor(var.tasks.timeout_seconds) == var.tasks.timeout_seconds, false)
    error_message = "tasks.timeout_seconds must be a whole number from 1 to 86400 (24 hours)."
  }
}

variable "schedule" {
  description = "Run the job on a schedule through Cloud Scheduler: cron in unix-cron format, read in time_zone. service_account is the email Scheduler starts the job as; it must live in project_id, and the module grants it roles/run.invoker on this job only. paused keeps the schedule but stops it firing. retry_count retries a failed start, not a failed execution (tasks.max_retries does that). Null: no schedule. Needs cloudscheduler.googleapis.com."
  type = object({
    cron            = string
    service_account = string
    time_zone       = optional(string, "Etc/UTC")
    paused          = optional(bool, false)
    retry_count     = optional(number, 3)
  })
  default = null

  validation {
    condition     = var.schedule == null || can(regex("^\\S+( \\S+){4}$", var.schedule.cron))
    error_message = "schedule.cron must have five fields separated by single spaces, e.g. 0 3 * * *."
  }

  validation {
    condition     = var.schedule == null || can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]@${var.project_id}\\.iam\\.gserviceaccount\\.com$", var.schedule.service_account))
    error_message = "schedule.service_account must be a user-managed service account email in project_id: Cloud Scheduler only uses accounts of its own project."
  }

  validation {
    condition     = var.schedule == null || try(var.schedule.retry_count >= 0 && var.schedule.retry_count <= 5, false)
    error_message = "schedule.retry_count must be from 0 to 5."
  }
}

variable "invokers" {
  description = "Principals granted roles/run.invoker on this job, keyed by a stable name (MS-2.6), so a principal created in the same apply can be granted. They can start it as configured; overriding its arguments or environment needs a stronger role, granted elsewhere. The schedule's own account is granted automatically."
  type        = map(string)
  default     = {}
  nullable    = false

  validation {
    condition     = length(setintersection(values(var.invokers), ["allUsers", "allAuthenticatedUsers"])) == 0
    error_message = "invokers must not name allUsers or allAuthenticatedUsers (module-standard MS-6.4)."
  }
}

variable "vpc_access" {
  description = "Direct VPC egress: route the job's outbound traffic to private ranges (or all traffic) through a subnet, to reach private Cloud SQL or internal services. Null: no VPC access."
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

variable "encryption" {
  description = "Customer-managed encryption of the container image at rest: a Cloud KMS key in the job's region. Null uses Google-managed keys."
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
  description = "Binary Authorization enforcement (module-standard MS-5.6, ADR-0022). Enabled by default: Cloud Run runs an execution only if the job's image satisfies the project's default policy, or the named Cloud Run platform policy when policy is set (projects/<p>/platforms/cloudRun/<policy>). The policy belongs to the project's root; a new project's default policy allows every image, so enabling this changes nothing until the root tightens it. Needs binaryauthorization.googleapis.com enabled in the project. enabled = false turns enforcement off."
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
  description = "When enabled, Terraform refuses to destroy the job."
  type = object({
    enabled = optional(bool, true)
  })
  default  = {}
  nullable = false
}
