locals {
  instance_name       = var.instance_name != "" ? var.instance_name : "${var.prefix}-vm"
  security_group_name = var.security_group_name != "" ? var.security_group_name : "${var.prefix}-sg"

  # For a Terraform-managed VM the cloud image user is used; for an existing
  # VM the values come from the existing_* variables.
  ssh_user = var.create_vm ? var.instance_ssh_user : var.existing_ssh_user
  ssh_key  = pathexpand(var.create_vm ? var.ssh_private_key_path : var.existing_ssh_key)

  floating_pool = var.external_network_name

  # Floating IP if one was requested/allocated, otherwise the fixed IP.
  access_host = var.create_vm ? try(coalesce(
    try(openstack_networking_floatingip_v2.app[0].address, ""),
    try(openstack_networking_port_v2.app[0].all_fixed_ips[0], ""),
    ""
  ), "") : var.existing_host

  fixed_ip = var.create_vm ? try(openstack_networking_port_v2.app[0].all_fixed_ips[0], "") : var.existing_host

  ansible_inventory = join("\n", [
    "[street_sign_detector]",
    "ssd-vm ansible_host=${local.access_host} ansible_user=${local.ssh_user} ansible_ssh_private_key_file=${local.ssh_key} ansible_ssh_common_args='-o StrictHostKeyChecking=accept-new'",
    "",
  ])
}

# ---------------------------------------------------------------------------
# Lookups (only when Terraform creates the VM)
# ---------------------------------------------------------------------------
data "openstack_images_image_v2" "ubuntu" {
  count       = var.create_vm ? 1 : 0
  name        = var.image_name
  most_recent = true
}

data "openstack_compute_flavor_v2" "app" {
  count = var.create_vm ? 1 : 0
  name  = var.flavor_name
}

data "openstack_networking_network_v2" "private" {
  count = var.create_vm ? 1 : 0
  name  = var.network_name
}

# ---------------------------------------------------------------------------
# Security group
# ---------------------------------------------------------------------------
resource "openstack_networking_secgroup_v2" "app" {
  count       = var.create_vm ? 1 : 0
  name        = local.security_group_name
  description = "Street Sign Detector: SSH, UI, API, Grafana, Prometheus"
}

resource "openstack_networking_secgroup_rule_v2" "ssh" {
  count             = var.create_vm ? 1 : 0
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "tcp"
  port_range_min    = 22
  port_range_max    = 22
  remote_ip_prefix  = var.ssh_cidr
  security_group_id = openstack_networking_secgroup_v2.app[0].id
}

resource "openstack_networking_secgroup_rule_v2" "web" {
  for_each = var.create_vm ? var.app_ports : {}

  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "tcp"
  port_range_min    = each.value
  port_range_max    = each.value
  remote_ip_prefix  = var.allowed_cidr
  security_group_id = one(openstack_networking_secgroup_v2.app[*].id)
}

# ---------------------------------------------------------------------------
# Port + instance + floating IP
# ---------------------------------------------------------------------------
resource "openstack_networking_port_v2" "app" {
  count      = var.create_vm ? 1 : 0
  name       = "${local.instance_name}-port"
  network_id = data.openstack_networking_network_v2.private[0].id

  admin_state_up     = true
  security_group_ids = [openstack_networking_secgroup_v2.app[0].id]

  depends_on = [
    openstack_networking_secgroup_rule_v2.ssh,
    openstack_networking_secgroup_rule_v2.web,
  ]
}

resource "openstack_blockstorage_volume_v3" "root" {
  count = var.create_vm ? 1 : 0

  name     = "${local.instance_name}-root"
  size     = var.root_volume_size
  image_id = data.openstack_images_image_v2.ubuntu[0].id

  metadata = {
    project    = "street-sign-detector"
    managed_by = "terraform"
  }
}

resource "openstack_compute_instance_v2" "app" {
  count = var.create_vm ? 1 : 0

  name              = local.instance_name
  flavor_id         = data.openstack_compute_flavor_v2.app[0].id
  key_pair          = var.keypair_name
  availability_zone = var.availability_zone != "" ? var.availability_zone : null

  metadata = {
    project    = "street-sign-detector"
    managed_by = "terraform"
  }

  block_device {
    uuid                  = openstack_blockstorage_volume_v3.root[0].id
    source_type           = "volume"
    destination_type      = "volume"
    boot_index            = 0
    delete_on_termination = false
  }

  network {
    port = openstack_networking_port_v2.app[0].id
  }
}

resource "openstack_networking_floatingip_v2" "app" {
  count = var.create_vm && var.assign_floating_ip && local.floating_pool != "" ? 1 : 0

  pool        = local.floating_pool
  port_id     = openstack_networking_port_v2.app[0].id
  description = "Street Sign Detector VM"
}
