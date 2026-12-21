# ---------------------------------------------------------------------------
# OpenStack connection
# ---------------------------------------------------------------------------
variable "cloud" {
  description = "Entry name from clouds.yaml. Empty string means use OS_* env vars."
  type        = string
  default     = "openstack"
}

variable "insecure" {
  description = "Skip TLS verification for the OpenStack API (self-signed certs)."
  type        = bool
  default     = false
}

# ---------------------------------------------------------------------------
# Provisioning mode
# ---------------------------------------------------------------------------
variable "create_vm" {
  description = "true: Terraform creates a new OpenStack VM. false: use an already existing VM (existing_host)."
  type        = bool
  default     = true
}

variable "existing_host" {
  description = "IP/DNS of an existing VM when create_vm = false."
  type        = string
  default     = ""
}

variable "existing_ssh_user" {
  description = "SSH user for an existing VM."
  type        = string
  default     = "ubuntu"
}

variable "existing_ssh_key" {
  description = "Path to the SSH private key for an existing VM."
  type        = string
  default     = "~/.ssh/kopats-key"
}

# ---------------------------------------------------------------------------
# VM definition
# ---------------------------------------------------------------------------
variable "prefix" {
  description = "Prefix for OpenStack resource names."
  type        = string
  default     = "street-sign-detector"
}

variable "instance_name" {
  description = "VM name. Empty string means <prefix>-vm."
  type        = string
  default     = ""
}

variable "image_name" {
  description = "OpenStack image name (Ubuntu 22.04/24.04 cloud image)."
  type        = string
  default     = "ubuntu-24.04"
}

variable "flavor_name" {
  description = "OpenStack flavor name (recommended: 4 vCPU / 8 GB RAM)."
  type        = string
  default     = "m1.large"
}

variable "root_volume_size" {
  description = "Size in GB of the boot volume created from the image."
  type        = number
  default     = 30
}

variable "network_name" {
  description = "Name of the private/tenant network to attach the VM to."
  type        = string
  default     = "student-net"
}

variable "keypair_name" {
  description = "Existing OpenStack keypair name (the public key must match ssh_private_key_path)."
  type        = string
  default     = "kopats-key"
}

variable "ssh_private_key_path" {
  description = "Local private key used by Ansible and for the ssh command output."
  type        = string
  default     = "~/.ssh/kopats-key"
}

variable "instance_ssh_user" {
  description = "Cloud image default user."
  type        = string
  default     = "ubuntu"
}

variable "availability_zone" {
  description = "Optional availability zone."
  type        = string
  default     = ""
}

variable "security_group_name" {
  description = "Security group name. Empty string means <prefix>-sg."
  type        = string
  default     = ""
}

# ---------------------------------------------------------------------------
# Network exposure
# ---------------------------------------------------------------------------
variable "allowed_cidr" {
  description = "CIDR allowed to reach application ports (VPN/office network)."
  type        = string
  default     = "192.168.24.0/24"
}

variable "ssh_cidr" {
  description = "CIDR allowed to reach SSH. Keep it narrow in production."
  type        = string
  default     = "192.168.24.0/24"
}

variable "app_ports" {
  description = "Published application ports opened in the security group."
  type        = map(number)
  default = {
    http       = 80
    api        = 8000
    grafana    = 3000
    prometheus = 9090
  }
}

variable "assign_floating_ip" {
  description = "Allocate and associate a floating IP (requires an external network)."
  type        = bool
  default     = true
}

variable "external_network_name" {
  description = "External/floating-IP network name. Must be set when assign_floating_ip = true."
  type        = string
  default     = "public-ext"
}
