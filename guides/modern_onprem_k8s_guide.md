# Set up a Highly Available Kubernetes Cluster using Kubeadm & Kube-vip (The Modern Way)

This guide follows the exact structure of your reference blog but replaces the "Old Way" (External Nginx LB) with the "New Way" (**Kube-vip**).

**Why Kube-vip?**
*   **Trusted:** It is a **CNCF Sandbox Project** (Cloud Native Computing Foundation).
*   **Stable:** It runs as a "Static Pod". It does not depend on external package updates (like `apt upgrade nginx`) that could break your config. If you don't change the docker image tag, it never changes.
*   **No Extra Servers:** You save the resources used by the "Nginx LB" node.

---

## 1. Environment

We will use 3 Masters and 3 Workers. **We do NOT need the "Nginx LB" node.** Instead, we pick a **Virtual IP (VIP)** that is free in your network.

| Role | Hostname | IP | OS | RAM | CPU |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **VIP** | **(Virtual)** | **10.0.1.200** | - | - | - |
| Master | master-1 | 10.0.1.24 | Ubuntu 22.04 | 4G | 2 |
| Master | master-2 | 10.0.1.100 | Ubuntu 22.04 | 4G | 2 |
| Master | master-3 | 10.0.1.101 | Ubuntu 22.04 | 4G | 2 |
| Worker | worker-1 | 10.0.1.162 | Ubuntu 22.04 | 2G | 2 |
| Worker | worker-2 | 10.0.1.5 | Ubuntu 22.04 | 2G | 2 |
| Worker | worker-3 | 10.0.1.6 | Ubuntu 22.04 | 2G | 2 |

---

## 2. Set up Load Balancer (The Kube-vip Way)

*Instead of installing Nginx on a separate node, we configure Kube-vip on the **First Master Node (master-1)**.*

**On `master-1` only:**

1.  **Get the Kube-vip Image:**
    ```bash
    # Set your VIP (The free IP you chose)
    export VIP=10.0.1.200
    export INTERFACE=eth0  # Check with `ip a`
    export KVVERSION=$(curl -sL https://api.github.com/repos/kube-vip/kube-vip/releases | jq -r ".[0].name")

    # Pull the image (uses containerd, same as K8s)
    sudo ctr image pull ghcr.io/kube-vip/kube-vip:$KVVERSION
    ```

2.  **Generate the Static Pod Manifest:**
    This tells Kubernetes to run Kube-vip automatically.
    ```bash
    alias kube-vip="sudo ctr run --rm --net-host ghcr.io/kube-vip/kube-vip:$KVVERSION vip /kube-vip"

    # Create the manifest directory if it doesn't exist
    sudo mkdir -p /etc/kubernetes/manifests

    # Generate the config
    kube-vip manifest pod \
        --interface $INTERFACE \
        --address $VIP \
        --controlplane \
        --services \
        --arp \
        --leaderElection | sudo tee /etc/kubernetes/manifests/kube-vip.yaml
    ```

### Verify Load Balancer
*   *Old Way:* `systemctl status nginx`
*   *New Way:* The VIP won't be active *yet* because the Kubelet isn't running. It will start automatically in the "Initialize Kubernetes Cluster" step.

---

## 3. On all Kubernetes nodes (Masters & Workers)

*These steps are identical to your blog.*

**Disable Firewall**
```bash
sudo ufw disable
```

**Disable swap**
```bash
sudo swapoff -a
sudo sed -i '/swap/d' /etc/fstab
```

**Update sysctl settings**
```bash
cat <<EOF | sudo tee /etc/sysctl.d/kubernetes.conf
net.bridge.bridge-nf-call-ip6tables = 1
net.bridge.bridge-nf-call-iptables = 1
net.ipv4.ip_forward = 1
EOF
sudo sysctl --system
```

**Install containerd**
```bash
# Install dependencies
sudo apt-get update
sudo apt-get install -y ca-certificates curl gnupg lsb-release

# Add Docker repo
sudo mkdir -p /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/ubuntu/gpg | sudo gpg --dearmor -o /etc/apt/keyrings/docker.gpg
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu $(lsb_release -cs) stable" | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null

# Install containerd
sudo apt-get update
sudo apt-get install -y containerd.io

# Configure containerd (Critical Step!)
sudo mkdir -p /etc/containerd
containerd config default | sudo tee /etc/containerd/config.toml
sudo sed -i 's/SystemdCgroup = false/SystemdCgroup = true/' /etc/containerd/config.toml
sudo systemctl restart containerd
```

---

## 4. Kubernetes Setup

*These steps are identical to your blog.*

**Install Kubeadm, Kubelet, Kubectl**
```bash
sudo apt-get update
sudo apt-get install -y apt-transport-https ca-certificates curl gpg

curl -fsSL https://pkgs.k8s.io/core:/stable:/v1.34/deb/Release.key | sudo gpg --dearmor -o /etc/apt/keyrings/kubernetes-apt-keyring.gpg
echo 'deb [signed-by=/etc/apt/keyrings/kubernetes-apt-keyring.gpg] https://pkgs.k8s.io/core:/stable:/v1.34/deb/ /' | sudo tee /etc/apt/sources.list.d/kubernetes.list

sudo apt-get update
sudo apt-get install -y kubelet kubeadm kubectl
sudo apt-mark hold kubelet kubeadm kubectl
```

---

## 5. Initialize Kubernetes Cluster

**On `master-1` only:**

*   *Old Way:* `kubeadm init --control-plane-endpoint="10.0.1.84:6443" ...` (Pointed to Nginx IP)
*   *New Way:* Point to the **VIP** (`10.0.1.200`).

```bash
sudo kubeadm init \
  --control-plane-endpoint="10.0.1.200:6443" \
  --upload-certs \
  --pod-network-cidr=192.168.0.0/16
```

**What happens now?**
1.  Kubeadm starts the Kubelet.
2.  Kubelet sees `/etc/kubernetes/manifests/kube-vip.yaml`.
3.  Kubelet starts the Kube-vip pod.
4.  Kube-vip broadcasts `10.0.1.200` to the network.
5.  Kubeadm finishes initialization using that IP.

**Save the Join Commands:**
Copy the output! You will need the `certificate-key` for the masters.

---

## 6. Deploy Calico Network

**On `master-1`:**
```bash
kubectl --kubeconfig=/etc/kubernetes/admin.conf create -f https://raw.githubusercontent.com/projectcalico/calico/v3.26.1/manifests/calico.yaml
```

---

## 7. Join other nodes to the cluster

### Join other Master nodes (`master-2`, `master-3`)

**CRITICAL STEP (The "New Way" Difference):**
Before running the join command, you must copy the Kube-vip configuration to these nodes so they can also host the VIP.

1.  **Copy Manifest:**
    Copy `/etc/kubernetes/manifests/kube-vip.yaml` from `master-1` to `master-2` and `master-3`.
    ```bash
    # Run this on master-1 to copy to master-2 (example)
    scp /etc/kubernetes/manifests/kube-vip.yaml user@10.0.1.100:~/
    # Then on master-2, move it to the right place
    sudo mkdir -p /etc/kubernetes/manifests
    sudo mv ~/kube-vip.yaml /etc/kubernetes/manifests/
    ```

2.  **Run Join Command:**
    Now run the `kubeadm join ... --control-plane ...` command you saved.

### Join Worker nodes

Run the `kubeadm join ...` (worker version) command. No extra config needed here.

---

## 8. Verifying the cluster

**On `master-1`:**
```bash
kubectl get nodes
```
You should see all 3 masters and 3 workers.
Try turning off `master-1`. The VIP `10.0.1.200` will instantly jump to `master-2` or `master-3`, and your cluster API will stay online.

---

## 9. Future Expansion

*   **Adding Masters:**
    1.  Install K8s tools.
    2.  Copy `kube-vip.yaml` to `/etc/kubernetes/manifests/`.
    3.  Run `kubeadm join --control-plane`.
    *   *Improvement:* No need to edit an Nginx config file! Kube-vip handles the new node automatically.

*   **Adding Workers:**
    1.  Install K8s tools.
    2.  Run `kubeadm join`.
