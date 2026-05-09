#!/bin/bash
set -e

# Add Worker Node to Existing Kubernetes Cluster
# Uses Kubespray's official scale.yml playbook

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"

# Load configuration (check multiple locations)
CONFIG_LOCATIONS=(
  "${PROJECT_ROOT}/config/cluster-config.sh"
  "/vagrant_data/cluster-config.sh"
  "${HOME}/config/cluster-config.sh"
  "${SCRIPT_DIR}/../config/cluster-config.sh"
)

CONFIG_LOADED=false
for CONFIG_FILE in "${CONFIG_LOCATIONS[@]}"; do
  if [ -f "${CONFIG_FILE}" ]; then
    source "${CONFIG_FILE}"
    CONFIG_LOADED=true
    break
  fi
done

if [ "${CONFIG_LOADED}" != "true" ]; then
  echo "ERROR: Configuration file not found!"
  echo "Searched: ${CONFIG_LOCATIONS[@]}"
  exit 1
fi

export PATH=$PATH:~/.local/bin

KUBESPRAY_DIR="${HOME}/kubespray"
INVENTORY_DIR="${KUBESPRAY_DIR}/inventory/mycluster"
INVENTORY_FILE="${INVENTORY_DIR}/inventory.ini"

# Check arguments
if [ $# -lt 2 ]; then
  echo "Usage: $0 <node-hostname> <node-ip>"
  echo ""
  echo "Example: $0 worker-2 172.16.16.22"
  echo ""
  echo "This script adds a new worker node to the existing Kubernetes cluster"
  echo "using Kubespray's official scale.yml playbook."
  exit 1
fi

NODE_NAME="$1"
NODE_IP="$2"

echo "========================================================"
echo "Add Worker Node to Kubernetes Cluster"
echo "========================================================"
echo "Node: ${NODE_NAME}"
echo "IP: ${NODE_IP}"
echo "Cluster: ${CLUSTER_NAME}"
echo "========================================================"
echo ""

# Validate Kubespray
if [ ! -d "${KUBESPRAY_DIR}" ] || [ ! -f "${INVENTORY_FILE}" ]; then
  echo "ERROR: Kubernetes cluster not found!"
  echo "Please deploy the cluster first: ./scripts/deploy-cluster.sh"
  exit 1
fi

cd "${KUBESPRAY_DIR}"

echo "[Step 1/4] Setting up SSH access to new node"
echo "--------------------------------------------"

# Test SSH access
echo -n "Testing SSH connection to ${NODE_IP}... "
if ssh -o BatchMode=yes -o ConnectTimeout=5 "${ANSIBLE_USER}@${NODE_IP}" exit 2>/dev/null; then
  echo "✓"
else
  echo "✗"
  echo ""
  echo "ERROR: Cannot connect to ${NODE_IP}"
  echo ""
  echo "Please ensure:"
  echo "  1. Node is running and reachable"
  echo "  2. SSH keys are configured: ssh-copy-id ${ANSIBLE_USER}@${NODE_IP}"
  echo "  3. User has sudo privileges"
  exit 1
fi

echo ""
echo "[Step 2/4] Adding node to inventory"
echo "------------------------------------"

# Backup inventory
cp "${INVENTORY_FILE}" "${INVENTORY_FILE}.backup.$(date +%Y%m%d_%H%M%S)"

# Add node to inventory using yq or manual edit
# For now, we'll use Python to manipulate YAML safely
python3 <<EOF
import yaml

with open('${INVENTORY_FILE}', 'r') as f:
    inventory = yaml.safe_load(f)

# Generate node number
existing_nodes = list(inventory['all']['hosts'].keys())
node_num = len(existing_nodes) + 1
node_id = f'node{node_num}'

# Add to hosts
inventory['all']['hosts'][node_id] = {
    'ansible_host': '${NODE_IP}',
    'ip': '${NODE_IP}',
    'access_ip': '${NODE_IP}'
}

# Add to kube_node group
if 'kube_node' not in inventory['all']['children']:
    inventory['all']['children']['kube_node'] = {'hosts': {}}

inventory['all']['children']['kube_node']['hosts'][node_id] = None

with open('${INVENTORY_FILE}', 'w') as f:
    yaml.dump(inventory, f, default_flow_style=False)

print(f"✓ Added {node_id} (${NODE_NAME}: ${NODE_IP}) to inventory")
EOF

echo ""
echo "[Step 3/4] Running Kubespray scale playbook"
echo "--------------------------------------------"
echo "This will install Kubernetes components on the new node..."
echo ""

# Run scale.yml playbook (Official Kubespray method for adding nodes)
ansible-playbook -i "${INVENTORY_FILE}" \
  --become --become-user=root \
  -e ansible_user="${ANSIBLE_USER}" \
  -e ansible_ssh_private_key_file="${ANSIBLE_SSH_KEY}" \
  scale.yml

echo ""
echo "[Step 4/4] Verifying new node"
echo "------------------------------"

sleep 5

# Check node status
echo "Node status:"
kubectl get nodes | grep -E "(NAME|${NODE_NAME}|node${node_num})" || kubectl get nodes

echo ""
echo "========================================================"
echo "✓ Node Added Successfully!"
echo "========================================================"
echo ""
echo "Node: ${NODE_NAME} (${NODE_IP})"
echo ""
echo "The node may take a few minutes to become Ready."
echo "Monitor status: watch kubectl get nodes"
echo ""
echo "========================================================"
