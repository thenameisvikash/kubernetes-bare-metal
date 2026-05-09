# Kubespray with kube-vip: High Availability Kubernetes Cluster Guide

This guide deploys a production-ready HA Kubernetes cluster using **Kubespray** with **kube-vip** for control-plane high availability and **metrics-server** — all via native Kubespray support (no manual hacks).

**Topology used in this guide:**

| Node | IP | Role |
|------|----|------|
| master-1 | 172.16.16.11 | Control Plane + etcd |
| master-2 | 172.16.16.12 | Control Plane + etcd |
| master-3 | 172.16.16.13 | Control Plane + etcd |
| worker-1 | 172.16.16.21 | Worker |
| VIP (kube-vip) | 172.16.16.100 | Virtual IP on eth1 |

OS: Ubuntu 22.04, user: `vagrant`

---

## Phase 0 – Ground Rules / Versions

* **Kubespray branch/tag**: `release-2.29` or tag `v2.29.0`
* **Kubernetes version**: `v1.33.5` (supported & tested with release-2.29; there are known rough edges on 1.33 but people are running it)
* **Network plugin**: Calico (default in Kubespray, kube-vip docs assume it)
* **VIP**: Only for **API server** (control plane VIP). Service VIPs still handled by kube-proxy / CNI.

If you hit weird Calico+1.33 bugs, drop to **1.32.x** by just changing `kube_version` and re-deploying – Kubespray 2.29 officially supports 1.29–1.33.

---

## Phase 1 – Infra (same as previous doc)

I’ll keep this short since you already did it.

### 1. Project and Vagrant

```bash
mkdir -p ~/kubespray-cluster/{data,config,scripts}
cd ~/kubespray-cluster
# (Use the same Vagrantfile you already have: 3 masters, 1 worker, 1 config-vm)
vagrant up
vagrant status
```

You should see all 5 VMs running.

---

## Phase 2 – SSH & Base Setup (Config-VM)

### 2. SSH into config-vm

```bash
vagrant ssh config-vm
```

### 3. Generate SSH key & copy to nodes

```bash
ssh-keygen -t rsa -b 4096 -N "" -f ~/.ssh/id_rsa

sudo apt-get update
sudo apt-get install -y sshpass
```

Create helper script:

```bash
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

Sanity test:

```bash
for ip in 172.16.16.{11..13} 172.16.16.21; do
  echo "Testing $ip..."
  ssh -o StrictHostKeyChecking=no vagrant@$ip "hostname -s && ip -o link show eth1 | awk '{print \$2,\$9}'"
done
```

Check that **eth1** exists on all nodes (this is what kube-vip will bind to).

---

## Phase 3 – Install Kubespray (release-2.29)

### 4. Clone Kubespray

```bash
cd ~
git clone https://github.com/kubernetes-sigs/kubespray.git
cd kubespray

# Recommended: use the release branch, not random master
git checkout release-2.29
```

Release-2.29 is where 1.33.5 support and recent fixes live.

### 5. Python venv + Ansible deps

```bash
python3 -m venv ~/kubespray-venv
source ~/kubespray-venv/bin/activate

pip install -U pip
pip install -r requirements.txt

ansible --version
```

You should see ansible-core 2.17.x or whatever requirements.txt pins.

---

## Phase 4 – Inventory (hosts.yml)

We’ll use **YAML inventory**, not the old INI.

### 6. Copy sample inventory

```bash
cd ~/kubespray
cp -rfp inventory/sample inventory/mycluster
```

### 7. Create `inventory/mycluster/hosts.yml`

```bash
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

### 8. Global Ansible/SSH config – `all.yml`

Append at the **bottom** of:

`inventory/mycluster/group_vars/all/all.yml`:

```bash
cat >> inventory/mycluster/group_vars/all/all.yml << 'EOF'

## SSH Configuration for Ansible
ansible_user: vagrant
ansible_ssh_private_key_file: ~/.ssh/id_rsa
ansible_become: true
ansible_become_user: root
EOF
```

This is exactly how Kubespray docs suggest configuring SSH user when not using root.

---

## Phase 5 – Core Cluster Settings (k8s-cluster.yml)

Now the **important part**: we’ll configure:

* Kubernetes **1.33.5**
* Containerd
* Calico
* **kube-vip enabled**
* **metrics-server enabled** (via addons)
* VIP + SSL SAN + ipvs strict ARP

### 9. Kubernetes + kube-vip: `k8s-cluster.yml`

Open:

```bash
vi inventory/mycluster/group_vars/k8s_cluster/k8s-cluster.yml
```

Do these edits (search with `/` if needed):

#### 9.1 Kubernetes version & runtime

Make sure these lines are set:

```yaml
kube_version: v1.33.5
container_manager: containerd
kube_network_plugin: calico
cluster_name: mycluster.local
```

#### 9.2 Kubeconfig creation on config-vm

```yaml
kubectl_localhost: false        # we don't need kubectl on control-plane nodes
kubeconfig_localhost: true      # put admin.conf under inventory/mycluster/artifacts/
```

#### 9.3 DNS & nodelocaldns

```yaml
dns_mode: coredns
enable_nodelocaldns: true
```

#### 9.4 kube-proxy/ipvs (REQUIRED for kube-vip ARP)

Add / ensure:

```yaml
kube_proxy_mode: ipvs
kube_proxy_strict_arp: true
```

kube-vip docs explicitly require strict ARP when using ARP mode.

#### 9.5 kube-vip configuration (via Kubespray)

Append this block near the bottom of `k8s-cluster.yml`:

```yaml
## kube-vip configuration (control-plane VIP)
kube_vip_enabled: true
kube_vip_controlplane_enabled: true

# Virtual IP for Kubernetes API
kube_vip_address: "172.16.16.100"

# Interface to bind VIP on (check with `ip -o link show`)
kube_vip_interface: "eth1"

# ARP-based VIP for bare metal / L2
kube_vip_arp_enabled: true
kube_vip_services_enabled: true

# API server load balancer using VIP
loadbalancer_apiserver:
  address: "172.16.16.100"
  port: 6443

# Add VIP to API server certificate SANs
supplementary_addresses_in_ssl_keys:
  - "172.16.16.100"
```

This structure matches the official kube-vip+Kubespray docs (just adapted to your IP/interface).

> **Important:** Do **NOT** manually deploy kube-vip now. Kubespray will handle the RBAC + DaemonSet for you.

---

## Phase 6 – Addons (metrics-server via Kubespray)

Kubespray exposes metrics-server through `addons.yml` and `metrics_server_enabled`.

### 10. Edit `addons.yml`

Open:

```bash
vi inventory/mycluster/group_vars/k8s_cluster/addons.yml
```

Set / ensure:

```yaml
helm_enabled: false  # or true if you want Helm, not required for metrics-server

# Metrics server (for `kubectl top`)
metrics_server_enabled: true
metrics_server_chart_enabled: false   # use upstream static manifests (simpler)
metrics_server_kubelet_insecure_tls: true  # typical in homelab, adjust if you want TLS hardening
```

You might already see some of these commented; just uncomment and set to the values above.

---

## Phase 7 – Pre-flight & Deployment

### 11. Ansible inventory sanity check

From `~/kubespray` with venv active:

```bash
source ~/kubespray-venv/bin/activate

ansible-inventory -i inventory/mycluster/hosts.yml --graph
```

You should see `kube_control_plane`, `kube_node`, `etcd`, `k8s_cluster` with the right hosts.

Ping test:

```bash
ansible all -i inventory/mycluster/hosts.yml -m ping
```

All nodes must return `SUCCESS`.

### 12. Optional dry-run (`--check`)

```bash
ansible-playbook \
  -i inventory/mycluster/hosts.yml \
  cluster.yml \
  --check
```

This should run pre-checks and **not** show fatal errors like unsupported kube_version etc.

### 13. Actual deployment

```bash
ansible-playbook \
  -i inventory/mycluster/hosts.yml \
  cluster.yml -b -v
```

Watch for key stages (roughly 15–40 minutes):

* containerd install / config
* etcd host deployment & health check
* control-plane `kubeadm init`
* `kubeadm join` for other masters & worker
* Calico install
* metrics-server install
* **kube-vip DaemonSet** on control-plane nodes (you’ll see tasks referencing kube-vip).

If it finishes with `PLAY RECAP` and no `failed=1`, you’re good.

---

## Phase 8 – Using the Cluster via VIP

### 14. Set up kubeconfig on config-vm

Kubespray will place admin.conf here:

```bash
ls inventory/mycluster/artifacts/admin.conf
```

Then:

```bash
mkdir -p ~/.kube
cp inventory/mycluster/artifacts/admin.conf ~/.kube/config
chmod 600 ~/.kube/config
```

Now **change the server in kubeconfig to the VIP** (Kubespray might still have one of the masters as the endpoint):

```bash
sed -i 's#server: https://.*:6443#server: https://172.16.16.100:6443#' ~/.kube/config
```

Because we set `supplementary_addresses_in_ssl_keys` with the VIP, the certificate will be valid for 172.16.16.100 and you **won’t** get x509 errors this time.

### 15. Basic verification

```bash
kubectl version
kubectl get nodes -o wide
kubectl get pods -A
```

You should see:

* Server Version: v1.33.5
* Nodes: 3 control-plane, 1 worker, all `Ready`.

### 16. Confirm kube-vip

Check pods:

```bash
kubectl -n kube-system get pods -l app.kubernetes.io/name=kube-vip-ds -o wide
```

You should see a DaemonSet pod running on each control-plane node (masters). This is deployed by Kubespray from its kube-vip role, not your manual YAML.

VIP check from config-vm or your host:

```bash
curl -k https://172.16.16.100:6443/version
```

If kube-vip is healthy, this returns the Kubernetes version JSON (which you already saw with manual kube-vip).

### 17. Confirm metrics-server

```bash
kubectl -n kube-system get pods | grep -i metrics
kubectl top nodes
kubectl top pods -A
```

If `metrics_server_enabled: true` worked, you’ll see `metrics-server-xxxxx` Running and `kubectl top` will show CPU/Memory.

---

## Phase 9 – Quick sanity app

Just to prove VIP + networking is fine:

```bash
kubectl create deployment nginx --image=nginx:1.27
kubectl expose deployment nginx --port=80 --type=NodePort

kubectl get svc nginx
NODE_PORT=$(kubectl get svc nginx -o jsonpath='{.spec.ports[0].nodePort}')
echo $NODE_PORT

# test from config-vm against any node
curl http://172.16.16.21:${NODE_PORT}
```

You should get the Nginx welcome page HTML.

---

## What Changed vs “No kube-vip” Doc

To be crystal clear, compared to your **“no kube-vip”** doc, this one adds/changes:

1. **k8s-cluster.yml**

   * `kube_version: v1.33.5`
   * `kube_proxy_mode: ipvs`
   * `kube_proxy_strict_arp: true`
   * `kube_vip_enabled: true`
   * `kube_vip_controlplane_enabled: true`
   * `kube_vip_address: "172.16.16.100"`
   * `kube_vip_interface: "eth1"`
   * `kube_vip_arp_enabled: true`
   * `kube_vip_services_enabled: true`
   * `loadbalancer_apiserver.address: "172.16.16.100"`
   * `supplementary_addresses_in_ssl_keys: ["172.16.16.100"]`

2. **addons.yml**

   * `metrics_server_enabled: true`
   * Optional tls / chart toggles.

3. **kubeconfig** now properly points to VIP without cert error because VIP is in SAN.

No manual kube-vip rbac, no nerdctl / ctr hacks, no hand-crafted DaemonSet – **all handled by Kubespray’s kube-vip integration**.

---

## Troubleshooting Common Issues

This section documents issues you may encounter during deployment and their solutions.

### Issue 1: DNS Resolution Failure During `kubeadm init`

**Error:**
```
error execution phase wait-control-plane: failed while waiting for the control plane to start:
kube-apiserver check failed at https://172.16.16.11:6443/livez:
Get "https://lb-apiserver.kubernetes.local:6443/livez?timeout=10s":
dial tcp: lookup lb-apiserver.kubernetes.local on 127.0.0.53:53: server misbehaving
```

**Root Cause:**
Kubespray generates kubeadm config files that reference `lb-apiserver.kubernetes.local`, but this hostname is not resolvable via DNS and not in /etc/hosts.

**Solution:**
Add the VIP to `/etc/hosts` on all nodes **before** deployment:

```bash
# Run from your host machine
for node in master-1 master-2 master-3 worker-1; do
  vagrant ssh $node -c "echo '172.16.16.100 lb-apiserver.kubernetes.local' | sudo tee -a /etc/hosts"
done
```

**When to Apply:**
- Apply this BEFORE running `ansible-playbook cluster.yml`
- Or if deployment fails with the DNS error above, apply it and re-run deployment

**Alternative:**
You can add this to your Vagrantfile provisioning script to apply it automatically when VMs are created.

---

### Issue 2: kube-proxy TLS Certificate Verification Failure

**Symptoms:**
- kube-proxy pod running but no IPVS rules created
- kube-proxy logs show TLS certificate verification errors:
  ```
  failed to verify certificate: x509: certificate signed by unknown authority
  ```

**Root Cause:**
After a `kubeadm reset` on a master node, the kube-proxy pod may have stale service account tokens that don't match the new cluster certificates.

**Solution:**
Delete the kube-proxy pod on the affected node to force recreation with fresh tokens:

```bash
# Identify the affected kube-proxy pod
vagrant ssh master-1 -c "sudo kubectl --kubeconfig=/etc/kubernetes/admin.conf get pods -n kube-system -l k8s-app=kube-proxy"

# Delete the pod (it will be recreated automatically by the DaemonSet)
vagrant ssh master-1 -c "sudo kubectl --kubeconfig=/etc/kubernetes/admin.conf delete pod <kube-proxy-pod-name> -n kube-system"
```

**Verification:**
```bash
# Check IPVS rules are now created
vagrant ssh master-1 -c "sudo ipvsadm -L -n"
```

---

### Issue 3: Calico CNI install-cni Container Failing to Reach API

**Error:**
```
fatal: [worker-1]: FAILED! => {"elapsed": 300,
"msg": "Timeout when waiting for file /etc/cni/net.d/calico-kubeconfig"}

# Calico logs show:
[FATAL][1] cni-installer/install.go 499: Unable to create token for CNI kubeconfig
error=Post "https://10.233.0.1:443/api/v1/namespaces/kube-system/serviceaccounts/calico-cni-plugin/token":
dial tcp 10.233.0.1:443: i/o timeout
```

**Root Cause:**
In IPVS mode, the ClusterIP (10.233.0.1) is added as a local address on the `kube-ipvs0` interface. When pods running in host network mode (like Calico's install-cni init container) try to connect to the ClusterIP, the kernel selects 10.233.0.1 as the source IP (since it's local). This creates a routing loop where packets can't reach the backend API servers.

**Solution:**
Configure the `kubernetes-services-endpoint` ConfigMap to redirect Calico and other system components to use the VIP instead of the ClusterIP:

```bash
# Update the ConfigMap
vagrant ssh master-1 -c "sudo kubectl --kubeconfig=/etc/kubernetes/admin.conf patch cm kubernetes-services-endpoint -n kube-system --type merge -p '{\"data\":{\"KUBERNETES_SERVICE_HOST\":\"172.16.16.100\",\"KUBERNETES_SERVICE_PORT\":\"6443\"}}'"

# Restart Calico pods to pick up the new configuration
vagrant ssh master-1 -c "sudo kubectl --kubeconfig=/etc/kubernetes/admin.conf delete pods -n kube-system -l k8s-app=calico-node"
```

**Additional Fix:**
Ensure the `kube-ipvs0` interface is UP on all nodes:

```bash
# Check status
for node in master-1 master-2 master-3 worker-1; do
  echo "=== $node ==="
  vagrant ssh $node -c "ip addr show kube-ipvs0 2>/dev/null | grep -E 'state|inet'"
done

# Bring up if DOWN
for node in master-1 master-2 master-3 worker-1; do
  vagrant ssh $node -c "sudo ip link set kube-ipvs0 up 2>/dev/null || true"
done
```

**Verification:**
```bash
# Check all Calico pods are Running
vagrant ssh master-1 -c "sudo kubectl --kubeconfig=/etc/kubernetes/admin.conf get pods -n kube-system -l k8s-app=calico-node"

# Check all nodes are Ready
vagrant ssh master-1 -c "sudo kubectl --kubeconfig=/etc/kubernetes/admin.conf get nodes"
```

**When to Apply:**
- If Calico pods are stuck in Init:CrashLoopBackOff
- If deployment hangs waiting for CNI configuration
- If nodes remain NotReady after deployment completes

---

### Issue 4: Expected Errors During Deployment (Safe to Ignore)

During deployment, you may see these errors that are **normal** and **safe to ignore**:

**Error 1: etcd version check failed**
```
fatal: [master-1]: FAILED! => {"cmd": "/usr/local/bin/etcd --version", "msg": "No such file or directory"}
...ignoring
```

**Reason:** Task runs before etcd is installed. It has `ignore_errors: true` by design.

**Error 2: kubectl connection refused**
```
fatal: [master-1]: FAILED! => {"cmd": ["kubectl", "get", "nodes", ...],
"msg": "connection refused localhost:8080"}
...ignoring
```

**Reason:** Task runs before API server is available. It has `ignore_errors: true` by design.

**Action:** None required - these are idempotency checks that fail gracefully when components aren't installed yet.

---

### Issue 5: Check Mode Symlink Error

**Error (during `--check` mode):**
```
fatal: [master-1]: FAILED! => {"msg": "src file does not exist: /etc/kubernetes/ssl"}
TASK: Create kubernetes kubeadm compat cert dir
```

**Reason:**
Check mode (`--check`) doesn't actually create directories, so when the playbook tries to verify creating a symlink, the source directory doesn't exist yet.

**Action:**
This is expected behavior in check mode. Run the actual deployment without `--check`:
```bash
ansible-playbook -i inventory/mycluster/hosts.yml cluster.yml -b -v
```

---

### Quick Reference: Fix Commands

**Apply all preventive fixes before deployment:**
```bash
# 1. Add lb-apiserver.kubernetes.local to /etc/hosts on all nodes
for node in master-1 master-2 master-3 worker-1; do
  vagrant ssh $node -c "echo '172.16.16.100 lb-apiserver.kubernetes.local' | sudo tee -a /etc/hosts"
done

# 2. Run deployment
cd ~/kubespray
source ~/kubespray-venv/bin/activate
ansible-playbook -i inventory/mycluster/hosts.yml cluster.yml -b -v
```

**If Calico fails after deployment:**
```bash
# Fix kubernetes-services-endpoint ConfigMap
vagrant ssh master-1 -c "sudo kubectl --kubeconfig=/etc/kubernetes/admin.conf patch cm kubernetes-services-endpoint -n kube-system --type merge -p '{\"data\":{\"KUBERNETES_SERVICE_HOST\":\"172.16.16.100\",\"KUBERNETES_SERVICE_PORT\":\"6443\"}}'"

# Bring up kube-ipvs0 interfaces
for node in master-1 master-2 master-3 worker-1; do
  vagrant ssh $node -c "sudo ip link set kube-ipvs0 up 2>/dev/null || true"
done

# Restart Calico
vagrant ssh master-1 -c "sudo kubectl --kubeconfig=/etc/kubernetes/admin.conf delete pods -n kube-system -l k8s-app=calico-node"

# Wait and verify
sleep 30
vagrant ssh master-1 -c "sudo kubectl --kubeconfig=/etc/kubernetes/admin.conf get nodes"
vagrant ssh master-1 -c "sudo kubectl --kubeconfig=/etc/kubernetes/admin.conf get pods -n kube-system -l k8s-app=calico-node"
```

---
