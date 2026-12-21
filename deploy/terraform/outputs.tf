output "instance_name" {
  description = "VM name (managed or existing)."
  value       = var.create_vm ? local.instance_name : "existing-vm"
}

output "instance_id" {
  description = "OpenStack instance ID (empty in existing-VM mode)."
  value       = var.create_vm ? openstack_compute_instance_v2.app[0].id : ""
}

output "access_host" {
  description = "IP/host to connect to (floating IP when available)."
  value       = local.access_host
}

output "fixed_ip" {
  description = "Private/fixed IP of the VM."
  value       = local.fixed_ip
}

output "ssh_user" {
  description = "SSH user for Ansible."
  value       = local.ssh_user
}

output "ssh_key_path" {
  description = "Absolute path to the SSH private key."
  value       = local.ssh_key
}

output "ssh_command" {
  description = "Ready-to-use SSH command."
  value       = local.access_host != "" ? "ssh -i '${local.ssh_key}' ${local.ssh_user}@${local.access_host}" : ""
}

output "ssh_tunnel_command" {
  description = "SSH tunnel for local access if direct ports are blocked by VPN/security policy."
  value = local.access_host != "" ? join(" ", [
    "ssh -N -i '${local.ssh_key}'",
    "-L 18080:127.0.0.1:${var.app_ports.http}",
    "-L 18000:127.0.0.1:${var.app_ports.api}",
    "-L 13000:127.0.0.1:${var.app_ports.grafana}",
    "-L 19090:127.0.0.1:${var.app_ports.prometheus}",
    "${local.ssh_user}@${local.access_host}",
  ]) : ""
}

output "http_url" {
  description = "Frontend URL."
  value       = local.access_host != "" ? "http://${local.access_host}" : ""
}

output "api_url" {
  description = "FastAPI/Swagger URL."
  value       = local.access_host != "" ? "http://${local.access_host}:${var.app_ports.api}" : ""
}

output "grafana_url" {
  description = "Grafana URL."
  value       = local.access_host != "" ? "http://${local.access_host}:${var.app_ports.grafana}" : ""
}

output "prometheus_url" {
  description = "Prometheus URL."
  value       = local.access_host != "" ? "http://${local.access_host}:${var.app_ports.prometheus}" : ""
}

output "ansible_inventory" {
  description = "Inventory line for ansible-playbook. Write it with: terraform output -raw ansible_inventory > ../ansible/inventory.ini"
  value       = local.ansible_inventory
}
