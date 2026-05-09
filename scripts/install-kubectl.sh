#!/bin/bash
set -e

echo "[TASK 1] Install Kubectl"
# Download latest stable kubectl
curl -LO "https://dl.k8s.io/release/$(curl -L -s https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl"
chmod +x kubectl
sudo mv kubectl /usr/local/bin/

echo "[TASK 2] Fetch Kubeconfig"
mkdir -p ~/.kube
# Fetch admin.conf from master-1 using the SSH key we set up
# We use 'sudo cat' on the remote side because admin.conf is root-owned
ssh -o StrictHostKeyChecking=no -i ~/.ssh/id_rsa vagrant@172.16.16.11 "sudo cat /etc/kubernetes/admin.conf" > ~/.kube/config

# Fix permissions
chmod 600 ~/.kube/config

# Fix Server Address (Kubespray sets it to 127.0.0.1 on the node, we need the VIP)
sed -i 's/127.0.0.1:6443/172.16.16.100:6443/g' ~/.kube/config
sed -i 's/localhost:6443/172.16.16.100:6443/g' ~/.kube/config

echo "Setup Complete! Run 'kubectl get nodes' to verify."
