#!/bin/bash
set -e

# Production-Grade Kubespray Setup Script
# Latest Stable Version: v2.29.0 (December 2025)

# Configuration Variables (Edit as needed)
KUBESPRAY_VERSION="${KUBESPRAY_VERSION:-v2.29.0}"
KUBESPRAY_DIR="${HOME}/kubespray"

# Fix PATH warnings by adding local bin to PATH
export PATH=$PATH:~/.local/bin
# Make it permanent for future sessions
if ! grep -q "export PATH=\$PATH:~/.local/bin" ~/.bashrc; then
  echo 'export PATH=$PATH:~/.local/bin' >> ~/.bashrc
fi

echo "=========================================="
echo "Kubespray Setup Script"
echo "Version: ${KUBESPRAY_VERSION}"
echo "=========================================="

echo ""
echo "[TASK 1] Install Dependencies"
sudo apt-get update -qq
sudo apt-get install -y python3-pip git sshpass curl jq

echo ""
echo "[TASK 2] Install Ansible & Kubespray Requirements"
# Clone Kubespray if not exists
if [ ! -d "${KUBESPRAY_DIR}" ]; then
  echo "Cloning Kubespray repository..."
  git clone https://github.com/kubernetes-sigs/kubespray.git "${KUBESPRAY_DIR}"
fi

cd "${KUBESPRAY_DIR}"

# Checkout latest stable release
echo "Checking out ${KUBESPRAY_VERSION}..."
git fetch --all --tags
git checkout ${KUBESPRAY_VERSION}

# Install Python requirements in a virtual environment
# (Ubuntu 22.04+ blocks pip3 system installs — venv avoids that)
echo "Installing Ansible and dependencies..."
if [ ! -d "${HOME}/kubespray-venv" ]; then
  python3 -m venv "${HOME}/kubespray-venv"
fi
source "${HOME}/kubespray-venv/bin/activate"
pip install -r requirements.txt --quiet
# Activate venv automatically in future sessions
if ! grep -q "kubespray-venv/bin/activate" ~/.bashrc; then
  echo 'source ~/kubespray-venv/bin/activate' >> ~/.bashrc
fi

echo ""
echo "[TASK 3] Setup SSH Keys"
# Generate key if not exists
if [ ! -f ~/.ssh/id_rsa ]; then
  echo "Generating SSH keypair..."
  ssh-keygen -t rsa -b 4096 -N "" -f ~/.ssh/id_rsa -C "kubespray-admin"
fi

# Auto-detect nodes from Vagrant/network or use provided list
# For Vagrant: detect from .vagrant directory
# For bare metal/cloud: read from environment variable or config file

if [ -n "${NODE_IPS}" ]; then
  # Use provided node IPs (comma-separated)
  IFS=',' read -ra NODES <<< "${NODE_IPS}"
else
  # Default Vagrant setup
  NODES=(
    "172.16.16.11"  # master-1
    "172.16.16.12"  # master-2
    "172.16.16.13"  # master-3
    "172.16.16.21"  # worker-1
    "172.16.16.5"   # config-vm (self)
  )
fi

# SSH password (default for Vagrant, override with SSH_PASSWORD env var)
SSH_PASSWORD="${SSH_PASSWORD:-vagrant}"

# Copy keys to all nodes
echo "Distributing SSH keys to ${#NODES[@]} nodes..."
for IP in "${NODES[@]}"; do
  echo -n "  $IP ... "

  # Add to known_hosts
  ssh-keyscan -H $IP >> ~/.ssh/known_hosts 2>/dev/null

  # Copy SSH key (skip if already copied)
  if ssh -o PasswordAuthentication=no -o BatchMode=yes -o ConnectTimeout=5 vagrant@$IP exit 2>/dev/null; then
    echo "already configured"
  else
    sshpass -p "${SSH_PASSWORD}" ssh-copy-id -o StrictHostKeyChecking=no -i ~/.ssh/id_rsa.pub vagrant@$IP 2>/dev/null && echo "done" || echo "failed"
  fi
done

echo ""
echo "=========================================="
echo "Setup Complete!"
echo "=========================================="
echo ""
echo "Kubespray: ${KUBESPRAY_VERSION}"
echo "Location: ${KUBESPRAY_DIR}"
echo ""
echo "Next steps:"
echo "  1. Review cluster configuration in ./config/cluster-config.sh"
echo "  2. Run: ./scripts/deploy-cluster.sh"
echo ""
