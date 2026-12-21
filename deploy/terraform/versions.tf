terraform {
  required_version = ">= 1.5.0"

  required_providers {
    openstack = {
      source  = "terraform-provider-openstack/openstack"
      version = "~> 3.6.0"
    }
  }
}

# Credentials are intentionally NOT stored here. Use clouds.yaml + OS_CLOUD or
# standard OS_* environment variables (see README.md). `cloud = ""` makes the
# provider fall back to environment variables.
provider "openstack" {
  cloud    = var.cloud != "" ? var.cloud : null
  insecure = var.insecure
}
