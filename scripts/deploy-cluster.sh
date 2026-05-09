#!/bin/bash
set -e

# Production-Grade Kubernetes Deployment using Kubespray Official Method
# Works on: Vagrant, Bare Metal, Cloud VMs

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
    echo "Using config: ${CONFIG_FILE}"
    break
  fi
done

if [ "${CONFIG_LOADED}" != "true" ]; then
  echo "ERROR: Configuration file not found!"
  echo "Searched locations:"
  for loc in "${CONFIG_LOCATIONS[@]}"; do
    echo "  - ${loc}"
  done
  exit 1
fi

# Set PATH
export PATH=$PATH:~/.local/bin

# Kubespray directory
KUBESPRAY_DIR="${HOME}/kubespray"
INVENTORY_DIR="${KUBESPRAY_DIR}/inventory/mycluster"

echo "========================================================"
echo "Production-Grade Kubernetes Deployment"
echo "========================================================"
echo "Kubespray: ${KUBESPRAY_VERSION}"
echo "Kubernetes: ${KUBERNETES_VERSION}"
echo "Cluster: ${CLUSTER_NAME}"
echo "Environment: ${ENVIRONMENT}"
echo "========================================================"
echo ""

# Validate Kubespray installation
if [ ! -d "${KUBESPRAY_DIR}" ]; then
  echo "ERROR: Kubespray not found at ${KUBESPRAY_DIR}"
  echo "Please run: ./scripts/setup-config-vm.sh"
  exit 1
fi

cd "${KUBESPRAY_DIR}"

# Check Kubespray version
CURRENT_VERSION=$(git describe --tags 2>/dev/null || echo "unknown")
if [ "${CURRENT_VERSION}" != "${KUBESPRAY_VERSION}" ]; then
  echo "WARNING: Current Kubespray version (${CURRENT_VERSION}) != configured (${KUBESPRAY_VERSION})"
  read -p "Continue anyway? (y/N): " confirm
  [[ "$confirm" != [yY] ]] && exit 1
fi

echo "[Step 1/5] Creating Inventory"
echo "------------------------------"

# Remove old inventory
rm -rf "${INVENTORY_DIR}"

# Copy sample inventory (v2.29.0 uses inventory.ini format)
cp -rfp inventory/sample "${INVENTORY_DIR}"

echo "Creating inventory.ini with ${#MASTER_NODES[@]} masters and ${#WORKER_NODES[@]} workers..."

# Create inventory.ini file
cat > "${INVENTORY_DIR}/inventory.ini" <<EOF
# Kubespray Production Cluster Inventory
# Auto-generated from cluster-config.sh

[kube_control_plane]
EOF

# Add master nodes
node_idx=1
for node in "${MASTER_NODES[@]}"; do
  name="${node%%:*}"
  ip="${node##*:}"
  echo "node${node_idx} ansible_host=${ip} ip=${ip} etcd_member_name=etcd${node_idx}" >> "${INVENTORY_DIR}/inventory.ini"
  ((node_idx++))
done

cat >> "${INVENTORY_DIR}/inventory.ini" <<EOF

[etcd:children]
kube_control_plane

[kube_node]
EOF

# Add worker nodes
for node in "${WORKER_NODES[@]}"; do
  name="${node%%:*}"
  ip="${node##*:}"
  echo "node${node_idx} ansible_host=${ip} ip=${ip}" >> "${INVENTORY_DIR}/inventory.ini"
  ((node_idx++))
done

cat >> "${INVENTORY_DIR}/inventory.ini" <<EOF

[k8s_cluster:children]
kube_control_plane
kube_node
EOF

echo "✓ Inventory created (${node_idx} total nodes)"
echo ""

echo "[Step 2/5] Configuring Cluster Settings"
echo "----------------------------------------"

# Configure cluster-wide settings (all.yml)
cat > "${INVENTORY_DIR}/group_vars/all/all.yml" <<EOF

# ================================================
# Production Cluster Configuration
# ================================================
cluster_name: ${CLUSTER_NAME}
kube_version: ${KUBERNETES_VERSION}

# Kubespray download settings
download_run_once: ${DOWNLOAD_RUN_ONCE}
download_localhost: ${DOWNLOAD_LOCALHOST}

# Kubeconfig
kubeconfig_localhost: ${KUBECONFIG_LOCALHOST}
kubectl_localhost: ${KUBECTL_LOCALHOST}

# Container manager
container_manager: ${CONTAINER_MANAGER}

# Override minimum version check to prevent type errors
kube_version_min_required: "v1.30.0"

# Download directories (Fix for undefined variable error)
download_cache_dir: /tmp/kubespray_cache
local_release_dir: /tmp/releases
EOF

# Configure Kubernetes settings (k8s-cluster.yml)
cat > "${INVENTORY_DIR}/group_vars/k8s_cluster/k8s-cluster.yml" <<EOF

# ================================================
# Kubernetes Cluster Settings (Production)
# ================================================

# Network plugin
kube_network_plugin: ${NETWORK_PLUGIN}
kube_pods_subnet: ${POD_NETWORK_CIDR}
kube_service_addresses: ${SERVICE_NETWORK_CIDR}

# Kube-proxy configuration
kube_proxy_mode: ${KUBE_PROXY_MODE}
kube_proxy_strict_arp: ${KUBE_PROXY_STRICT_ARP}

# API server
kube_api_anonymous_auth: ${KUBE_API_ANONYMOUS_AUTH}

# etcd
etcd_deployment_type: ${ETCD_DEPLOYMENT_TYPE}

# ================================================
# Kube-vip HA Configuration (Official Kubespray)
# ================================================
kube_vip_enabled: ${KUBEVIP_ENABLED}
kube_vip_controlplane_enabled: ${KUBEVIP_CONTROLPLANE_ENABLED}
kube_vip_address: "${VIP_ADDRESS}"
kube_vip_interface: "${VIP_INTERFACE}"

# Kube-vip features
kube_vip_arp_enabled: ${KUBEVIP_ARP_ENABLED}
kube_vip_services_enabled: ${KUBEVIP_SERVICES_ENABLED}

# Leader election
kube_vip_leader_election_enabled: ${KUBEVIP_LEADER_ELECTION}
kube_vip_leasename: "plndr-cp-lock"
kube_vip_leaseduration: 5
kube_vip_renewdeadline: 3
kube_vip_retryperiod: 1

# Services lease
kube_vip_svc_leasename: "plndr-svcs-lock"

# Load balancer
kube_vip_lb_enable: true
kube_vip_lb_fwdmethod: "local"

# DNS mode
kube_vip_dns_mode: "first"

# ================================================
# Load Balancer API Server (Required for kube-vip)
# ================================================
loadbalancer_apiserver:
  address: "${VIP_ADDRESS}"
  port: ${API_SERVER_PORT}

# Include VIP in API server certificate
supplementary_addresses_in_ssl_keys:
  - "${VIP_ADDRESS}"
EOF

# Configure add-ons (addons.yml)
cat > "${INVENTORY_DIR}/group_vars/k8s_cluster/addons.yml" <<EOF

# ================================================
# Production Add-ons
# ================================================
metrics_server_enabled: ${METRICS_SERVER_ENABLED}
ingress_nginx_enabled: ${INGRESS_NGINX_ENABLED}
cert_manager_enabled: ${CERT_MANAGER_ENABLED}
helm_enabled: ${HELM_ENABLED}
EOF

echo "✓ Configuration applied"
echo ""

echo "[Step 3/5] Validating Configuration"
echo "------------------------------------"
echo "Inventory: ${INVENTORY_DIR}/inventory.ini"
echo "Control Plane Nodes: $(grep -c ansible_host ${INVENTORY_DIR}/inventory.ini | head -1 || echo ${#MASTER_NODES[@]})"
echo "VIP Address: ${VIP_ADDRESS}"
echo "Kube-vip: Enabled (Official Kubespray v2.29.0)"
echo ""
cat "${INVENTORY_DIR}/inventory.ini"
echo ""

read -p "Deploy cluster with above configuration? (y/N): " confirm
if [[ "$confirm" != [yY] ]]; then
  echo "Deployment cancelled."
  exit 0
fi

echo ""
echo "[Step 4/5] Deploying Kubernetes Cluster"
echo "----------------------------------------"
echo "This will take 20-40 minutes depending on your network and resources..."
echo ""

# Run Kubespray cluster.yml playbook (Official v2.29.0 method)
ansible-playbook -v -i "${INVENTORY_DIR}/inventory.ini" \
  --become --become-user=root \
  -e ansible_user="${ANSIBLE_USER}" \
  -e ansible_ssh_private_key_file="${ANSIBLE_SSH_KEY}" \
  cluster.yml

echo ""
echo "[Step 5/5] Post-Deployment Verification"
echo "----------------------------------------"

# Copy kubeconfig if enabled
if [ "${KUBECONFIG_LOCALHOST}" == "true" ] && [ -f "${INVENTORY_DIR}/artifacts/admin.conf" ]; then
  mkdir -p ~/.kube
  cp "${INVENTORY_DIR}/artifacts/admin.conf" ~/.kube/config
  echo "✓ Kubeconfig copied to ~/.kube/config"
fi

echo ""
echo "========================================================"
echo "✓ Deployment Complete!"
echo "========================================================"
echo ""
echo "Cluster: ${CLUSTER_NAME}"
echo "API Server: https://${VIP_ADDRESS}:${API_SERVER_PORT}"
echo ""
echo "Next steps:"
echo "  1. Verify cluster: kubectl get nodes"
echo "  2. Check kube-vip: kubectl get pods -n kube-system | grep kube-vip"
echo "  3. Test VIP: ping ${VIP_ADDRESS}"
echo ""
echo "To add worker nodes:"
echo "  ./scripts/add-node.sh <node-name> <node-ip>"
echo ""
echo "========================================================"
