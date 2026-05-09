# Complete Step-by-Step Guide: Kubernetes Cluster with Kubespray

## Overview
This guide will help you deploy a production-ready Kubernetes cluster using **Kubespray v2.29.0** (latest) with **Kubernetes v1.32.x** (latest supported version).

---

## Prerequisites

### Hardware Requirements (Minimum)
- **Master Nodes**: 2 GB RAM, 2 CPU cores each
- **Worker Nodes**: 2 GB RAM, 2 CPU cores each
- **Config VM (Ansible Controller)**: 4 GB RAM, 2 CPU cores

### Software Requirements
- **Host Machine**: Vagrant, VirtualBox or Libvirt
- **OS**: Ubuntu 22.04 (generic/ubuntu2204)
- **Python**: 3.8+ (will be installed automatically)
- **Ansible**: v2.14+ (will be installed via pip)

---

## Phase 1: Infrastructure Setup

### Step 1: Create Project Directory Structure

```bash
mkdir -p ~/kubespray-cluster/{data,config,scripts}
cd ~/kubespray-cluster
```

### Step 2: Create the Vagrantfile

Save the improved Vagrantfile provided above in `~/kubespray-cluster/Vagrantfile`

### Step 3: Start All VMs

```bash
# Start all VMs (this will take 10-15 minutes)
vagrant up

# Verify all VMs are running
vagrant status
```

Expected output:
```
master-1                  running (libvirt/virtualbox)
master-2                  running (libvirt/virtualbox)
master-3                  running (libvirt/virtualbox)
worker-1                  running (libvirt/virtualbox)
worker-2                  running (libvirt/virtualbox)
config-vm                 running (libvirt/virtualbox)
```

---

## Phase 2: Configure SSH Access (Critical Step!)

### Step 4: SSH into Config-VM

```bash
vagrant ssh config-vm
```

### Step 5: Generate SSH Key on Config-VM

```bash
# Generate SSH key (press Enter for all prompts)
ssh-keygen -t rsa -b 4096 -N "" -f ~/.ssh/id_rsa

# Verify key was created
ls -la ~/.ssh/
```

### Step 6: Install sshpass and Copy SSH Keys to All Nodes

```bash
# Install sshpass (required for password-based SSH key copying)
sudo apt-get install -y sshpass

# Create a script to copy keys
cat > ~/copy-ssh-keys.sh << 'EOF'
#!/bin/bash
NODES=(
    "172.16.16.11"  # master-1
    "172.16.16.12"  # master-2
    "172.16.16.13"  # master-3
    "172.16.16.21"  # worker-1
)

for node in "${NODES[@]}"; do
    echo "Copying SSH key to $node..."
    sshpass -p 'vagrant' ssh-copy-id -o StrictHostKeyChecking=no vagrant@$node
done
EOF

chmod +x ~/copy-ssh-keys.sh
./copy-ssh-keys.sh
```

### Step 7: Test SSH Connectivity

```bash
# Test connection to each node (3 masters + 1 worker)
for ip in 172.16.16.{11..13} 172.16.16.21; do
    echo "Testing $ip..."
    ssh -o StrictHostKeyChecking=no vagrant@$ip "hostname && date"
done
```

All nodes should respond with their hostname and date.

---

## Phase 3: Install Kubespray

### Step 8: Clone Kubespray Repository (Latest Version)

```bash
cd ~
git clone https://github.com/kubernetes-sigs/kubespray.git
cd kubespray

# Checkout the latest stable version (v2.29.0 as of Dec 2025)
git checkout v2.29.0
```

### Step 9: Install Python Dependencies

```bash
# Create Python virtual environment
python3 -m venv ~/kubespray-venv
source ~/kubespray-venv/bin/activate

# Install Ansible and dependencies
pip install -U pip
pip install -r requirements.txt

# Verify Ansible installation
ansible --version
```

Expected: Ansible version 2.14 or higher

---

## Phase 4: Configure Kubespray Inventory

### Step 10: Create Your Cluster Inventory

```bash
# Copy sample inventory
cp -rfp inventory/sample inventory/mycluster

# Create the hosts.yml file manually (inventory builder may not exist in v2.29)
cat > inventory/mycluster/hosts.yml << 'EOF'
all:
  hosts:
    master-1:
      ansible_host: 172.16.16.11
      ip: 172.16.16.11
      access_ip: 172.16.16.11
    master-2:
      ansible_host: 172.16.16.12
      ip: 172.16.16.12
      access_ip: 172.16.16.12
    master-3:
      ansible_host: 172.16.16.13
      ip: 172.16.16.13
      access_ip: 172.16.16.13
    worker-1:
      ansible_host: 172.16.16.21
      ip: 172.16.16.21
      access_ip: 172.16.16.21
  children:
    kube_control_plane:
      hosts:
        master-1:
        master-2:
        master-3:
    kube_node:
      hosts:
        master-1:
        master-2:
        master-3:
        worker-1:
    etcd:
      hosts:
        master-1:
        master-2:
        master-3:
    k8s_cluster:
      children:
        kube_control_plane:
        kube_node:
    calico_rr:
      hosts: {}
EOF
```

### Step 11: Verify Inventory File

```bash
cat inventory/mycluster/hosts.yml
```

### Step 12: Configure Ansible Settings

```bash
vi inventory/mycluster/group_vars/all/all.yml
```

Add these lines at the bottom of the file:

Edit main cluster configuration:

```bash
vi inventory/mycluster/group_vars/k8s_cluster/k8s-cluster.yml
```

Key settings to configure:

```yaml
# Kubernetes version (latest supported by Kubespray v2.29.0)
kube_version: v1.32.10

# Container runtime (containerd is recommended)
container_manager: containerd

# Network plugin (Calico is default and recommended)
kube_network_plugin: calico

# Cluster name
cluster_name: mycluster.local

# Enable kubectl on control plane nodes
kubectl_localhost: false
kubeconfig_localhost: true  # Generate kubeconfig on config-vm

# DNS settings
dns_mode: coredns
enable_nodelocaldns: true

# Metrics server
metrics_server_enabled: true
```

```yaml
# SSH user for Ansible
ansible_user: vagrant
ansible_ssh_private_key_file: ~/.ssh/id_rsa
ansible_become: true
ansible_become_user: root
```

Save and exit (press `Esc`, then type `:wq` and press Enter)

### Step 13: Configure Kubernetes Version and Settings

---

## Phase 5: Deploy Kubernetes Cluster

### Step 14: Verify Ansible Connectivity

```bash
# Ensure you're in the kubespray directory with venv activated
cd ~/kubespray
source ~/kubespray-venv/bin/activate

# Test Ansible connectivity
ansible all -i inventory/mycluster/hosts.yml -m ping
```

All nodes should return `SUCCESS` with `"ping": "pong"`

### Step 15: Deploy the Cluster (This takes 20-40 minutes!)

```bash
# Deploy Kubernetes cluster
ansible-playbook -i inventory/mycluster/hosts.yml cluster.yml -b -v
```

**What's happening?**
- Installing container runtime (containerd)
- Setting up etcd cluster
- Installing Kubernetes control plane components
- Installing network plugin (Calico)
- Configuring worker nodes
- Installing CoreDNS
- Installing metrics server

**Expected duration**: 20-40 minutes depending on your system

### Step 16: Monitor Deployment Progress

Watch for these key tasks:
- `TASK [container-engine/containerd : Install containerd]`
- `TASK [etcd : Configure | Check if etcd cluster is healthy]`
- `TASK [kubernetes/control-plane : Kubeadm | Initialize first master]`
- `TASK [kubernetes/node : Join to cluster]`
- `TASK [network_plugin/calico : Start Calico resources]`

---

## Phase 6: Access Your Cluster

### Step 17: Configure kubectl

```bash
# The kubeconfig file is created in the inventory artifacts directory
mkdir -p ~/.kube
cp inventory/mycluster/artifacts/admin.conf ~/.kube/config

# Install kubectl (if not already installed)
curl -LO "https://dl.k8s.io/release/$(curl -L -s https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl"
sudo install -o root -g root -m 0755 kubectl /usr/local/bin/kubectl

# Verify kubectl installation
kubectl version --client
```

### Step 18: Verify Cluster Health

```bash
# Check nodes
kubectl get nodes

# Expected output:
# NAME    STATUS   ROLES           AGE   VERSION
# node1   Ready    control-plane   5m    v1.32.10
# node2   Ready    control-plane   5m    v1.32.10
# node3   Ready    control-plane   5m    v1.32.10
# node4   Ready    <none>          4m    v1.32.10
# node5   Ready    <none>          4m    v1.32.10

# Check all system pods
kubectl get pods -A

# Check cluster info
kubectl cluster-info

# Check component status
kubectl get componentstatuses
```

### Step 19: Verify Network Plugin

```bash
# Check Calico pods
kubectl get pods -n kube-system | grep calico

# Should show:
# calico-kube-controllers-xxx   Running
# calico-node-xxx                Running (on each node)
```

---

## Phase 7: Test Your Cluster

### Step 20: Deploy a Test Application

```bash
# Create a test deployment
kubectl create deployment nginx --image=nginx:latest

# Expose it as a service
kubectl expose deployment nginx --port=80 --type=NodePort

# Check the deployment
kubectl get deployment nginx
kubectl get pods -l app=nginx
kubectl get service nginx

# Get the NodePort
NODE_PORT=$(kubectl get svc nginx -o jsonpath='{.spec.ports[0].nodePort}')
echo "Nginx is accessible on any node IP at port: $NODE_PORT"

# Test access from config-vm
curl http://172.16.16.21:$NODE_PORT
```

### Step 21: Scale the Application

```bash
# Scale to 3 replicas
kubectl scale deployment nginx --replicas=3

# Watch pods being created
kubectl get pods -l app=nginx -w

# Verify distribution across nodes
kubectl get pods -l app=nginx -o wide
```

---

## Useful Commands

### Cluster Management

```bash
# View cluster events
kubectl get events -A --sort-by='.lastTimestamp'

# Check resource usage
kubectl top nodes
kubectl top pods -A

# View logs
kubectl logs -n kube-system <pod-name>

# Describe resources
kubectl describe node node1
kubectl describe pod <pod-name>
```

### Adding More Worker Nodes

```bash
# Edit hosts.yml to add new node
# Then run:
ansible-playbook -i inventory/mycluster/hosts.yml scale.yml -b -v \
  --limit=<new-node-name>
```

### Upgrading Kubernetes

```bash
# 1. Backup etcd first!
# 2. Checkout new kubespray version
# 3. Update kube_version in k8s-cluster.yml
# 4. Run upgrade playbook
ansible-playbook -i inventory/mycluster/hosts.yml upgrade-cluster.yml -b -v
```

### Removing a Node

```bash
ansible-playbook -i inventory/mycluster/hosts.yml remove-node.yml -b -v \
  --extra-vars "node=<node-name>"
```

### Complete Cluster Reset

```bash
ansible-playbook -i inventory/mycluster/hosts.yml reset.yml -b -v
```

---

## Troubleshooting

### Issue: Nodes Not Ready

```bash
# Check kubelet status on the node
ssh vagrant@172.16.16.21 "sudo systemctl status kubelet"

# Check kubelet logs
ssh vagrant@172.16.16.21 "sudo journalctl -u kubelet -n 100"
```

### Issue: Pods Stuck in Pending

```bash
# Check pod events
kubectl describe pod <pod-name>

# Check node resources
kubectl describe node <node-name>
```

### Issue: Network Issues

```bash
# Check Calico status
kubectl get pods -n kube-system -l k8s-app=calico-node

# Check Calico logs
kubectl logs -n kube-system <calico-pod-name>

# Verify IP forwarding
ssh vagrant@172.16.16.21 "sysctl net.ipv4.ip_forward"
```

### Issue: DNS Not Working

```bash
# Check CoreDNS pods
kubectl get pods -n kube-system -l k8s-app=kube-dns

# Test DNS resolution
kubectl run busybox --rm -it --restart=Never --image=busybox:1.28 \
  -- nslookup kubernetes.default
```

---

## Additional Resources

### Kubespray Documentation
- GitHub: https://github.com/kubernetes-sigs/kubespray
- Docs: https://kubespray.io/

### Kubernetes Documentation
- Official Docs: https://kubernetes.io/docs/

### Monitoring Setup (Optional)

To add monitoring to your cluster:

```bash
# Enable Prometheus and Grafana
vi inventory/mycluster/group_vars/k8s_cluster/addons.yml

# Set:
# helm_enabled: true
# prometheus_enabled: true
# grafana_enabled: true

# Re-run playbook
ansible-playbook -i inventory/mycluster/hosts.yml cluster.yml -b -v --tags prometheus,grafana
```

---

## Summary

Congratulations! You now have a fully functional **High Availability Kubernetes cluster** with:

✅ 3 control plane nodes (masters) with etcd
✅ 1 worker node  
✅ Kubernetes v1.32.x (latest)
✅ Containerd runtime
✅ Calico networking
✅ CoreDNS for service discovery
✅ Metrics server for resource monitoring

**Next Steps:**
1. Deploy your applications
2. Set up persistent storage (NFS, Ceph, etc.)
3. Configure Ingress controller (NGINX, Traefik)
4. Set up monitoring (Prometheus + Grafana)
5. Implement backup strategy for etcd
6. Configure RBAC and security policies

**Key Kubespray Features You Can Explore:**
- Multiple network plugins (Calico, Cilium, Flannel, Weave)
- Multiple container runtimes (containerd, CRI-O)
- Cloud provider integrations
- Add-ons (Dashboard, Helm, Metrics Server, Ingress)
- Certificate rotation
- Node upgrades and maintenance
