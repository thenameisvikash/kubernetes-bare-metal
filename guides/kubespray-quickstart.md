# Kubespray Quick Reference: Direct Commands (Official Way)

This is a condensed, command-focused guide for deploying a Kubernetes HA cluster using Kubespray
([v2.29.0](https://github.com/kubernetes-sigs/kubespray/releases/tag/v2.29.0)) with kube-vip and metrics-server.
No wrapper scripts — run these directly on `config-vm`.

**Stack versions:**
- Kubernetes: 1.32.x (latest supported by Kubespray v2.29.0)
- containerd: latest stable
- kube-vip: Latest supported by Kubespray

---

## 🎯 Pure Official Kubespray Way - Direct Commands

Run these commands directly on config-vm (no wrapper scripts):

  Step 1: Install Kubespray

  # SSH to config-vm
  vagrant ssh config-vm

  # Install dependencies
  sudo apt-get update
  sudo apt-get install -y python3-pip git

  # Clone Kubespray
  git clone https://github.com/kubernetes-sigs/kubespray.git
  cd kubespray

  # Checkout v2.29.0
  git checkout v2.29.0

  # Install requirements
  pip3 install -r requirements.txt
  export PATH=$PATH:~/.local/bin

  Step 2: Setup SSH Keys

  # Generate SSH key
  ssh-keygen -t rsa -b 4096 -N "" -f ~/.ssh/id_rsa

  # Copy to all nodes
  for ip in 172.16.16.11 172.16.16.12 172.16.16.13 172.16.16.21; do
    ssh-keyscan -H $ip >> ~/.ssh/known_hosts
    sshpass -p vagrant ssh-copy-id -o StrictHostKeyChecking=no vagrant@$ip
  done

  Step 3: Create Inventory (Official Way)

  # Copy sample inventory
  cp -r inventory/sample inventory/mycluster

  # Create inventory.ini
  cat > inventory/mycluster/inventory.ini <<'EOF'
  # Kubespray HA Cluster Inventory

  [kube_control_plane]
  node1 ansible_host=172.16.16.11 ip=172.16.16.11 etcd_member_name=etcd1
  node2 ansible_host=172.16.16.12 ip=172.16.16.12 etcd_member_name=etcd2
  node3 ansible_host=172.16.16.13 ip=172.16.16.13 etcd_member_name=etcd3

  [etcd:children]
  kube_control_plane

  [kube_node]
  node4 ansible_host=172.16.16.21 ip=172.16.16.21

  [k8s_cluster:children]
  kube_control_plane
  kube_node
  EOF

  Step 4: Configure Kube-vip (Official Kubespray Method)

  # Edit k8s-cluster.yml for kube-vip configuration
  cat >> inventory/mycluster/group_vars/k8s_cluster/k8s-cluster.yml <<'EOF'

  ## Kube-vip for HA Control Plane
  kube_vip_enabled: true
  kube_vip_controlplane_enabled: true
  kube_vip_address: "172.16.16.100"
  kube_vip_interface: "eth1"
  kube_vip_arp_enabled: true
  kube_vip_services_enabled: true

  ## Load balancer for API server
  loadbalancer_apiserver:
    address: "172.16.16.100"
    port: 6443

  ## Include VIP in API server certificate
  supplementary_addresses_in_ssl_keys:
    - "172.16.16.100"

  ## Kube-proxy configuration for kube-vip
  kube_proxy_mode: ipvs
  kube_proxy_strict_arp: true
  EOF

  Step 5: Deploy Cluster (Pure Kubespray)

  # Run the official Kubespray playbook
  ansible-playbook -i inventory/mycluster/inventory.ini \
    --become --become-user=root \
    cluster.yml

  Step 6: Access Cluster

  # Wait for deployment to complete (20-40 minutes)

  # Setup kubeconfig
  mkdir -p ~/.kube
  sudo cp /etc/kubernetes/admin.conf ~/.kube/config
  sudo chown vagrant:vagrant ~/.kube/config

  # Or if kubeconfig_localhost was enabled:
  # It will be in inventory/mycluster/artifacts/admin.conf

  # Verify
  kubectl get nodes
  kubectl get pods -A
  ping 172.16.16.100

  📋 What Kubespray v2.29.0 Deploys (Official Defaults)

  | Component  | Version          |
  |------------|------------------|
  | Kubernetes | 1.33.5           |
  | containerd | 2.1.4            |
  | etcd       | Latest stable    |
  | Calico     | Latest stable    |
  | CoreDNS    | Latest stable    |
  | kube-vip   | Latest supported |

  🔧 Optional: Customize Versions

  If you want to pin specific versions, edit before deployment:

  # Edit all.yml
  vi inventory/mycluster/group_vars/all/all.yml

  # Set specific versions (optional)
  kube_version: v1.33.5
  container_manager: containerd

  📖 Official Kubespray Documentation

  - https://github.com/kubernetes-sigs/kubespray/blob/v2.29.0/docs/getting_started/getting-started
  .md
  - https://github.com/kubernetes-sigs/kubespray/blob/v2.21.0/docs/kube-vip.md
  - https://github.com/kubernetes-sigs/kubespray/blob/master/docs/operations/nodes.md

  Ready to deploy? Run Step 1 on your config-vm now! 🚀

