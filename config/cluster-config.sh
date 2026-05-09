#!/bin/bash
# ================================================================
# Kubernetes Cluster Configuration
# Works for: Vagrant Lab, Bare Metal, Cloud VMs
#
# Kubespray is an open-source project by Kubernetes SIGs (Apache 2.0).
# See: https://github.com/kubernetes-sigs/kubespray
# ================================================================

# --- Version Configuration ---
# Check https://github.com/kubernetes-sigs/kubespray/releases for the latest stable release.
# Kubespray v2.31.0 (April 2025) defaults to Kubernetes v1.35.4.
export KUBESPRAY_VERSION="v2.31.0"
export KUBERNETES_VERSION="v1.35.4"
export KUBEVIP_VERSION="v0.8.0"

# --- Environment Type ---
# Options: lab (Vagrant), production (bare metal/cloud)
export ENVIRONMENT="${ENVIRONMENT:-lab}"

# --- Cluster Identity ---
export CLUSTER_NAME="k8s-ha-prod"
export CLUSTER_DOMAIN="cluster.local"

# --- Network Configuration ---
export POD_NETWORK_CIDR="10.233.0.0/16"
export SERVICE_NETWORK_CIDR="10.233.64.0/18"
export NETWORK_PLUGIN="calico"  # Official Kubespray default

# --- HA Control Plane with Kube-vip (Official Kubespray Method) ---
export VIP_ADDRESS="172.16.16.100"
export VIP_INTERFACE="eth1"
export API_SERVER_PORT="6443"

# --- Node Configuration ---
# Master nodes (control plane + etcd)
export MASTER_NODES=(
  "master-1:172.16.16.11"
  "master-2:172.16.16.12"
  "master-3:172.16.16.13"
)

# Worker nodes
export WORKER_NODES=(
  "worker-1:172.16.16.21"
)

# --- SSH Configuration ---
export ANSIBLE_USER="vagrant"           # Change to your user for bare metal
export ANSIBLE_SSH_KEY="~/.ssh/id_rsa"
export SSH_PASSWORD="vagrant"           # Only for initial setup

# --- Container Runtime (Kubespray Official) ---
export CONTAINER_MANAGER="containerd"   # Kubespray default

# --- Production Features ---
# Node labels and taints
export AUTO_ASSIGN_NODE_LABELS="true"

# etcd configuration (odd numbers for quorum)
export ETCD_DEPLOYMENT_TYPE="host"      # host or kubeadm

# Kube-proxy mode
export KUBE_PROXY_MODE="ipvs"           # ipvs or iptables
export KUBE_PROXY_STRICT_ARP="true"     # Required for kube-vip with IPVS

# Download settings (use Kubespray defaults to avoid variable scoping issues)
export DOWNLOAD_RUN_ONCE="false"  # true causes download_cache_dir undefined errors
export DOWNLOAD_LOCALHOST="false"

# --- Kube-vip Configuration (Official Kubespray) ---
export KUBEVIP_ENABLED="true"
export KUBEVIP_CONTROLPLANE_ENABLED="true"
export KUBEVIP_SERVICES_ENABLED="true"
export KUBEVIP_ARP_ENABLED="true"
export KUBEVIP_INTERFACE="${VIP_INTERFACE}"
export KUBEVIP_LEADER_ELECTION="true"

# --- Add-ons (Production Grade) ---
export METRICS_SERVER_ENABLED="true"
export INGRESS_NGINX_ENABLED="true"
export CERT_MANAGER_ENABLED="false"     # Set true if using Let's Encrypt
export HELM_ENABLED="true"

# --- Security (Production) ---
export KUBECONFIG_LOCALHOST="true"      # Copy admin.conf to localhost
export KUBECTL_LOCALHOST="true"         # Install kubectl on localhost
export KUBE_API_ANONYMOUS_AUTH="false"  # Disable anonymous API access
# PodSecurityPolicy was removed in Kubernetes 1.25. Use PodSecurity admission or OPA Gatekeeper instead.
export KUBE_APISERVER_ENABLE_ADMISSION_PLUGINS=(
  "NodeRestriction"
)

# --- Node Resources (Adjust for production) ---
export MASTER_MEMORY="4096"  # MB
export MASTER_CPU="2"
export WORKER_MEMORY="8192"  # MB - Increase for production workloads
export WORKER_CPU="4"

# --- Validation ---
export KUBESPRAY_VALIDATE_CERTS="true"
export RETRY_STAGGER="5"

# --- Upgrade Settings ---
export UPGRADE_CLUSTER_SETUP="true"
export DRAIN_NODES="true"
export DRAIN_GRACE_PERIOD="300"
export DRAIN_TIMEOUT="360s"

# --- Advanced: Multi-network Interface (if needed) ---
# export KUBE_OVERRIDE_HOSTNAME="true"
# export NODELOCALDNS_IP="169.254.25.10"

# --- Print Configuration Summary ---
if [ "${1}" == "--show" ]; then
  echo "================================================"
  echo "Kubernetes Production Cluster Configuration"
  echo "================================================"
  echo "Environment: ${ENVIRONMENT}"
  echo "Cluster: ${CLUSTER_NAME}"
  echo "Kubernetes: ${KUBERNETES_VERSION}"
  echo "Kubespray: ${KUBESPRAY_VERSION}"
  echo "Kube-vip: ${KUBEVIP_VERSION}"
  echo ""
  echo "Network:"
  echo "  VIP: ${VIP_ADDRESS}:${API_SERVER_PORT}"
  echo "  Interface: ${VIP_INTERFACE}"
  echo "  Plugin: ${NETWORK_PLUGIN}"
  echo ""
  echo "Nodes:"
  echo "  Masters: ${#MASTER_NODES[@]}"
  echo "  Workers: ${#WORKER_NODES[@]}"
  echo "================================================"
fi
