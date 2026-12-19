# -----------------------------------------------------------------------------
# OCI Authentication (supplied via GitHub Secrets; never committed)
# -----------------------------------------------------------------------------

variable "oci_tenancy_ocid" {
  type        = string
  sensitive   = true
  description = "OCI tenancy OCID."
}

variable "oci_user_ocid" {
  type        = string
  sensitive   = true
  description = "OCI API user OCID."
}

variable "oci_compartment_ocid" {
  type        = string
  sensitive   = true
  description = "OCI compartment OCID where lab resources are provisioned."
}

variable "oci_fingerprint" {
  type        = string
  sensitive   = true
  description = "OCI API signing key fingerprint."
}

variable "oci_private_key" {
  type        = string
  sensitive   = true
  description = "OCI API signing private key in PEM format."
}

variable "oci_region" {
  type        = string
  sensitive   = true
  description = "OCI region identifier (e.g., us-ashburn-1)."
}

# -----------------------------------------------------------------------------
# OpenTofu State Encryption
# -----------------------------------------------------------------------------

variable "state_encryption_passphrase" {
  type        = string
  sensitive   = true
  description = "Passphrase (minimum 16 chars) used for OpenTofu PBKDF2/AES-GCM state encryption."

  validation {
    condition     = length(var.state_encryption_passphrase) >= 16
    error_message = "state_encryption_passphrase must be at least 16 characters long."
  }
}

# -----------------------------------------------------------------------------
# Compute, Storage & Network Sizing (OCI Always Free ARM defaults)
# -----------------------------------------------------------------------------

variable "project_name" {
  type        = string
  default     = "ai-lab"
  description = "Short DNS-safe prefix for OCI resource display names."

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,20}$", var.project_name))
    error_message = "project_name must be 2-21 lowercase alphanumeric/hyphen characters starting with a letter."
  }
}

variable "availability_domain_index" {
  type        = number
  default     = 0
  description = "Zero-based index into the region's Availability Domains (adjust if an AD is out of A1 capacity)."
}

variable "instance_ocpus" {
  type        = number
  default     = 1
  description = "Number of Ampere A1 OCPUs (Always Free total quota across tenancy is 4)."

  validation {
    condition     = var.instance_ocpus >= 1 && var.instance_ocpus <= 4
    error_message = "instance_ocpus must be between 1 and 4."
  }
}

variable "instance_memory_gb" {
  type        = number
  default     = 6
  description = "RAM in GB (Always Free total quota across tenancy is 24 GB)."

  validation {
    condition     = var.instance_memory_gb >= 1 && var.instance_memory_gb <= 24
    error_message = "instance_memory_gb must be between 1 and 24."
  }
}

variable "boot_volume_size_gb" {
  type        = number
  default     = 50
  description = "Boot volume size in GB (OCI minimum ~47 GB; Always Free total storage across tenancy is 200 GB)."

  validation {
    condition     = var.boot_volume_size_gb >= 50 && var.boot_volume_size_gb <= 200
    error_message = "boot_volume_size_gb must be between 50 and 200 GB."
  }
}

variable "data_volume_size_gb" {
  type        = number
  default     = 75
  description = "Persistent data block volume size in GB (50 boot + 75 data + 75 existing = 200 GB Always Free cap)."

  validation {
    condition     = var.data_volume_size_gb >= 50 && var.data_volume_size_gb <= 200
    error_message = "data_volume_size_gb must be between 50 and 200 GB."
  }
}

variable "vcn_cidr" {
  type        = string
  default     = "10.42.0.0/16"
  description = "CIDR block for the dedicated OCI VCN."
}

variable "subnet_cidr" {
  type        = string
  default     = "10.42.1.0/24"
  description = "CIDR block for the lab subnet."
}

variable "allow_tailscale_direct_udp" {
  type        = bool
  default     = true
  description = "Allow inbound UDP 41641 for direct Tailscale WireGuard peering (no TCP/app ports are opened)."
}

variable "emergency_ssh_cidr" {
  type        = string
  default     = ""
  sensitive   = true
  description = "Optional break-glass CIDR allowed to reach TCP/22 (leave empty to enforce Tailscale-only SSH)."
}

variable "ssh_public_key" {
  type        = string
  default     = ""
  sensitive   = true
  description = "Optional SSH public key installed on the ubuntu user (Tailscale SSH is the primary access method)."
}

# -----------------------------------------------------------------------------
# Tailscale Configuration
# -----------------------------------------------------------------------------

variable "tailscale_auth_key" {
  type        = string
  sensitive   = true
  description = "Tailscale OAuth client secret (tskey-client-..., recommended) or reusable auth key (tskey-auth-...)."
}

variable "tailscale_hostname" {
  type        = string
  default     = "ai-lab"
  sensitive   = true
  description = "Tailscale node hostname on the tailnet."
}

variable "tailscale_tags" {
  type        = string
  default     = "tag:ai-lab"
  description = "Comma-separated Tailscale ACL tags advertised by the VM (required when using an OAuth client secret)."
}

# -----------------------------------------------------------------------------
# -----------------------------------------------------------------------------
# Application Configuration (Hermes Agent, Snowflake Cortex AI Gateway, n8n)
# -----------------------------------------------------------------------------

variable "snowflake_token" {
  type        = string
  sensitive   = true
  description = "Snowflake PAT or other supported bearer token for Cortex AI Gateway."
}

variable "snowflake_ai_gateway_url" {
  type        = string
  description = "Exact base_url returned by DESCRIBE AI GATEWAY SNOWFLAKE."
}

variable "snowflake_model" {
  type        = string
  description = "Model identifier exposed by the gateway and authorized for the token's role."
}

variable "n8n_encryption_key" {
  type        = string
  sensitive   = true
  description = "32+ char secret used by n8n to encrypt stored credentials on the persistent volume."

  validation {
    condition     = length(var.n8n_encryption_key) >= 16
    error_message = "n8n_encryption_key must be at least 16 characters long."
  }
}

variable "hermes_api_key" {
  type        = string
  sensitive   = true
  description = "Bearer API key protecting the Hermes OpenAI-compatible API server (shared between Hermes and n8n)."

  validation {
    condition     = length(var.hermes_api_key) >= 16
    error_message = "hermes_api_key must be at least 16 characters long."
  }
}

variable "hermes_dashboard_session_token" {
  type        = string
  default     = ""
  sensitive   = true
  description = "Optional pinned session token for the Hermes Web UI dashboard (auto-generated and persisted if left blank)."
}

variable "hermes_image_tag" {
  type        = string
  default     = "latest"
  description = "Docker image tag for nousresearch/hermes-agent."
}

variable "n8n_image_tag" {
  type        = string
  default     = "latest"
  description = "Docker image tag for docker.n8n.io/n8nio/n8n."
}

variable "timezone" {
  type        = string
  default     = "UTC"
  description = "IANA timezone for n8n schedules and host logs (override via GitHub Variable LAB_TIMEZONE)."
}
