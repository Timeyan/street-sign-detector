#!/usr/bin/env bash
# Helper around Terraform + Ansible for Street Sign Detector.
#
# Usage:
#   ./deploy/deploy.sh deploy       # terraform apply + generate inventory + ansible-playbook
#   ./deploy/deploy.sh plan         # terraform plan
#   ./deploy/deploy.sh apply        # terraform apply only
#   ./deploy/deploy.sh configure    # ansible-playbook only (uses existing inventory/state)
#   ./deploy/deploy.sh inventory    # regenerate ansible/inventory.ini from terraform output
#   ./deploy/deploy.sh status       # show containers + health on the VM
#   ./deploy/deploy.sh logs [args]  # docker compose logs on the VM
#   ./deploy/deploy.sh ssh          # open SSH session on the VM
#   ./deploy/deploy.sh tunnel       # SSH port-forward: 18080/18000/13000/19090 on localhost
#   ./deploy/deploy.sh destroy      # terraform destroy (asks for confirmation)
#
# Environment:
#   CLOUDS_FILE   path to clouds.yaml (default: ../clouds (1).yaml, then ../clouds.yaml)
#   TF_VAR_*      standard Terraform variables overrides, e.g.
#                 TF_VAR_create_vm=false TF_VAR_existing_host=192.168.24.35 ./deploy/deploy.sh deploy

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
TF_DIR="$SCRIPT_DIR/terraform"
ANSIBLE_DIR="$SCRIPT_DIR/ansible"
DIST_DIR="$SCRIPT_DIR/dist"
DEST_DIR="/opt/street-sign-detector"

export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"

TERRAFORM="${TERRAFORM:-$(command -v terraform || true)}"
ANSIBLE_PLAYBOOK="${ANSIBLE_PLAYBOOK:-$(command -v ansible-playbook || true)}"
if [[ -z "${CLOUDS_FILE:-}" ]]; then
  if [[ -f "$PROJECT_DIR/../clouds (1).yaml" ]]; then
    CLOUDS_FILE="$PROJECT_DIR/../clouds (1).yaml"
  else
    CLOUDS_FILE="$PROJECT_DIR/../clouds.yaml"
  fi
fi

if [[ -z "$TERRAFORM" ]]; then
  echo "ERROR: terraform not found in PATH" >&2
  exit 1
fi

if [[ -f "$CLOUDS_FILE" ]]; then
  export OS_CLIENT_CONFIG_FILE="$CLOUDS_FILE"
  export OS_CLOUD="${OS_CLOUD:-openstack}"
fi

tf() {
  "$TERRAFORM" -chdir="$TF_DIR" "$@"
}

tf_output() {
  tf output -raw "$1" 2>/dev/null || true
}

ensure_init() {
  if [[ ! -d "$TF_DIR/.terraform" ]]; then
    tf init -input=false
  fi
}

write_inventory() {
  mkdir -p "$ANSIBLE_DIR"
  local inv
  inv="$(tf_output ansible_inventory)"
  if [[ -z "$inv" || "$inv" == *"No outputs found"* ]]; then
    echo "ERROR: Terraform state has no outputs yet. Run '$0 apply' first." >&2
    exit 1
  fi
  printf '%s\n' "$inv" > "$ANSIBLE_DIR/inventory.ini"
  chmod 600 "$ANSIBLE_DIR/inventory.ini"
}

run_ansible() {
  if [[ -z "$ANSIBLE_PLAYBOOK" ]]; then
    echo "ERROR: ansible-playbook not found in PATH" >&2
    exit 1
  fi
  write_inventory
  ANSIBLE_CONFIG="$ANSIBLE_DIR/ansible.cfg" \
    "$ANSIBLE_PLAYBOOK" -i "$ANSIBLE_DIR/inventory.ini" "$ANSIBLE_DIR/site.yml" "$@"
}

ssh_vm() {
  local host user key tty_opt=""
  if [[ "${1:-}" == "--tty" ]]; then
    tty_opt="-t"
    shift
  fi
  host="$(tf_output access_host)"
  user="$(tf_output ssh_user)"
  key="$(tf_output ssh_key_path)"
  if [[ -z "$host" || -z "$key" ]]; then
    echo "ERROR: no access_host/ssh_key_path in terraform output. Run '$0 apply' first." >&2
    exit 1
  fi
  # shellcheck disable=SC2086
  ssh $tty_opt -i "$key" -o StrictHostKeyChecking=accept-new -o ServerAliveInterval=30 "$user@$host" "$@"
}

action="${1:-deploy}"
shift || true

case "$action" in
  init)
    ensure_init
    ;;
  plan)
    ensure_init
    tf plan "$@"
    ;;
  apply)
    ensure_init
    tf apply -auto-approve "$@"
    write_inventory
    ;;
  inventory)
    write_inventory
    echo "Wrote $ANSIBLE_DIR/inventory.ini"
    ;;
  configure)
    run_ansible "$@"
    ;;
  deploy)
    ensure_init
    tf apply -auto-approve "$@"
    run_ansible
    ;;
  status)
    ssh_vm "cd $DEST_DIR && docker compose -f docker-compose.deploy.yml --env-file .env ps && echo '--- health ---' && curl -fsS http://127.0.0.1:80/health && echo && echo '--- systemd ---' && systemctl is-enabled street-sign-detector && systemctl is-active street-sign-detector || true"
    ;;
  logs)
    ssh_vm "cd $DEST_DIR && docker compose -f docker-compose.deploy.yml --env-file .env logs --tail=100 $*"
    ;;
  ssh)
    if [[ $# -eq 0 ]]; then
      set -- bash -l
    fi
    ssh_vm --tty "$@"
    ;;
  tunnel)
    cmd="$(tf_output ssh_tunnel_command)"
    if [[ -z "$cmd" ]]; then
      echo "ERROR: no ssh_tunnel_command in terraform output. Run '$0 apply' first." >&2
      exit 1
    fi
    echo "Opening SSH tunnel (Ctrl+C to stop):"
    echo "  UI:         http://localhost:18080"
    echo "  Swagger:    http://localhost:18000/docs"
    echo "  Grafana:    http://localhost:13000 (admin/admin)"
    echo "  Prometheus: http://localhost:19090"
    eval "$cmd"
    ;;
  destroy)
    ensure_init
    tf destroy "$@"
    ;;
  *)
    echo "Unknown action: $action" >&2
    sed -n '2,25p' "$0" >&2
    exit 1
    ;;
esac
