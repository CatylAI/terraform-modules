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
  description = "Logical name of this network, unique within the component. Kebab-case. The network is <prefix>-<name>, where prefix is context.name_prefix or <tenant>-<environment>-<component>; subnets are <network>-<key>."
  type        = string
}

variable "enabled" {
  description = "Set false to create nothing. Every output is then null or empty."
  type        = bool
  default     = true
  nullable    = false
}

variable "name_override" {
  description = "Verbatim network name, only for adopting a network that predates the naming convention (ADR-0013). Leave null for new networks."
  type        = string
  default     = null
}

variable "project_id" {
  description = "Project that owns the network."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", var.project_id))
    error_message = "project_id must be a GCP project id: 6-30 characters, lowercase letters, digits and hyphens, starting with a letter."
  }
}

variable "routing_mode" {
  description = "REGIONAL (routers advertise only their region's subnets) or GLOBAL (all regions)."
  type        = string
  default     = "REGIONAL"
  nullable    = false

  validation {
    condition     = contains(["REGIONAL", "GLOBAL"], var.routing_mode)
    error_message = "routing_mode must be REGIONAL or GLOBAL."
  }
}

variable "subnets" {
  description = "Subnets, keyed by a short kebab-case name: region, IPv4 cidr, and optional secondary ranges keyed by range name (for GKE pods and services). A cidr or secondary range is either a fixed block (10.10.0.0/20) or a size alone (/20): a size reserves a free block of that size from ip_allocation.pool through a Google internal range, so ranges never need hand-planning and never overlap within the network. Private Google Access is always on. Flow logs are on, sampled at flow_logs_sampling (0-1); set it to 0 to turn them off for that subnet."
  type = map(object({
    region             = string
    cidr               = string
    secondary_ranges   = optional(map(string), {})
    flow_logs_sampling = optional(number, 0.1)
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for key in keys(var.subnets) : can(regex("^[a-z][a-z0-9-]{0,22}[a-z0-9]$", key))])
    error_message = "subnets keys must be kebab-case, at most 24 characters."
  }

  validation {
    condition     = alltrue([for s in values(var.subnets) : can(regex("^[a-z]+-[a-z]+[0-9]+$", s.region))])
    error_message = "subnets region must be a region name, e.g. us-east1."
  }

  validation {
    condition = alltrue(flatten([for s in values(var.subnets) : [for r in concat([s.cidr], values(s.secondary_ranges)) :
      (can(cidrhost(r, 0)) && strcontains(r, ".")) || can(regex("^/(8|9|[12][0-9])$", r))
    ]]))
    error_message = "subnets cidr and secondary_ranges values must be an IPv4 CIDR block (10.0.0.0/20) or a size to allocate (/8 to /29)."
  }

  validation {
    condition     = alltrue(flatten([for s in values(var.subnets) : [for name in keys(s.secondary_ranges) : can(regex("^[a-z][a-z0-9-]{0,61}[a-z0-9]$", name))]]))
    error_message = "subnets secondary_ranges keys must be lowercase range names: letters, digits and hyphens, at most 63 characters."
  }

  validation {
    condition     = alltrue([for s in values(var.subnets) : try(s.flow_logs_sampling >= 0 && s.flow_logs_sampling <= 1, false)])
    error_message = "subnets flow_logs_sampling must be from 0 (flow logs off) to 1."
  }
}

variable "ip_allocation" {
  description = "Where sized ranges (\"/20\") in var.subnets are allocated from. pool is the address space to search (one block per network keeps peered networks apart: 10.0.0.0/12 here, 10.16.0.0/12 in the next). exclude lists blocks to skip, such as on-premises or another VPC's ranges. Fixed blocks in var.subnets are excluded automatically."
  type = object({
    pool    = optional(string, "10.0.0.0/8")
    exclude = optional(list(string), [])
  })
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for r in concat([var.ip_allocation.pool], var.ip_allocation.exclude) : can(cidrhost(r, 0)) && strcontains(r, ".")])
    error_message = "ip_allocation.pool and ip_allocation.exclude must be IPv4 CIDR blocks, e.g. 10.0.0.0/12."
  }
}

variable "nat" {
  description = "Cloud NAT for outbound traffic from private workloads in one region. Off by default, because a NAT gateway is billed by the hour (MS-14.2). When enabled, every subnet range in that region is translated through one reserved static address, so the egress path keeps a stable identity for allowlists; static_address = false lets Google allocate addresses instead. Only errors are logged. dynamic_port_allocation (on by default) gives each VM min_ports_per_vm ports and grows it on demand up to max_ports_per_vm, so a busy node does not exhaust its ports while idle ones hold few; with it on, both are powers of two, min at least 32 and max above min. Off, every VM gets a fixed min_ports_per_vm and max_ports_per_vm is not used. Dynamic allocation turns endpoint-independent mapping off, which it requires."
  type = object({
    enabled                 = optional(bool, false)
    region                  = optional(string)
    static_address          = optional(bool, true)
    dynamic_port_allocation = optional(bool, true)
    min_ports_per_vm        = optional(number, 64)
    max_ports_per_vm        = optional(number, 4096)
  })
  default  = {}
  nullable = false

  validation {
    condition     = !var.nat.enabled || can(regex("^[a-z]+-[a-z]+[0-9]+$", var.nat.region))
    error_message = "nat.region must be set to a region name, e.g. us-east1, when nat.enabled is true."
  }

  validation {
    condition     = try(var.nat.min_ports_per_vm >= 2 && var.nat.min_ports_per_vm <= 65536 && floor(var.nat.min_ports_per_vm) == var.nat.min_ports_per_vm, false)
    error_message = "nat.min_ports_per_vm must be a whole number from 2 to 65536."
  }

  validation {
    condition     = !var.nat.dynamic_port_allocation || try(contains([for i in range(5, 17) : pow(2, i)], var.nat.min_ports_per_vm) && contains([for i in range(6, 17) : pow(2, i)], var.nat.max_ports_per_vm) && var.nat.max_ports_per_vm > var.nat.min_ports_per_vm, false)
    error_message = "With nat.dynamic_port_allocation on, nat.min_ports_per_vm must be a power of two of at least 32, and nat.max_ports_per_vm a power of two above it, at most 65536."
  }
}

variable "private_services_access" {
  description = "Private services access, for managed services that sit in Google's network with a private address only (Cloud SQL, Memorystore). Off by default. When enabled, the module reserves an internal range of /prefix_length (16-24) and peers it with servicenetworking.googleapis.com."
  type = object({
    enabled       = optional(bool, false)
    prefix_length = optional(number, 20)
  })
  default  = {}
  nullable = false

  validation {
    condition     = try(var.private_services_access.prefix_length >= 16 && var.private_services_access.prefix_length <= 24 && floor(var.private_services_access.prefix_length) == var.private_services_access.prefix_length, false)
    error_message = "private_services_access.prefix_length must be a whole number from 16 to 24."
  }
}

variable "deletion_protection" {
  description = "When enabled, Terraform refuses to destroy the network, its subnets, the NAT address and the private services connection (deletion_policy PREVENT). Disabled, the private services peering is removed on destroy so the network can be deleted."
  type = object({
    enabled = optional(bool, true)
  })
  default  = {}
  nullable = false
}
