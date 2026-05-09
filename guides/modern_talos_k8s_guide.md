# Modern Immutable Kubernetes Guide (Talos Linux)

This guide outlines the **"Tesla Way"** (Immutable Infrastructure). Unlike Kubespray (which manages Ubuntu), Talos *is* the OS.

**Why practice this?**
*   **Security:** No SSH, No Console, No Shell. API only.
*   **Speed:** Boots in seconds.
*   **Maintenance:** Upgrades are atomic (A/B partition).

---

## 1. Prerequisites
You need a workstation (laptop/VM) with `talosctl` installed.

```bash
# Install talosctl (Linux/Mac)
curl -sL https://talos.dev/install | bash
```

---

## 2. Generate Configuration
Talos doesn't use Ansible inventories. It uses a "Machine Config" file generated from a "Secrets" bundle.

### 2.1. Define Cluster Name & VIP
```bash
export CLUSTER_NAME="talos-cluster"
export VIP="10.0.1.200"  # <--- The same VIP concept as Kube-vip
export API_ENDPOINT="https://$VIP:6443"
```

### 2.2. Generate Configs
```bash
# 1. Generate Secrets (keep this safe!)
talosctl gen secrets -o secrets.yaml

# 2. Generate Machine Configs
talosctl gen config $CLUSTER_NAME $API_ENDPOINT \
  --with-secrets secrets.yaml \
  --config-patch '[{"op": "add", "path": "/machine/network/interfaces", "value": [{"interface": "eth0", "vip": {"ip": "'$VIP'"}}]}]'
```

**Output:**
*   `controlplane.yaml`: Config for Master nodes.
*   `worker.yaml`: Config for Worker nodes.
*   `talosconfig`: Your "key" to access the cluster API.

---

## 3. Install Talos on Nodes
Since Talos is an OS, you "install" it by booting the ISO and applying the config.

**For VMs (VMware/Proxmox/Bare Metal):**
1.  Boot the node with the **Talos Linux ISO**.
2.  It will grab an IP from DHCP (e.g., `10.0.1.24`).
3.  It will wait in "Maintenance Mode".

**Troubleshooting Boot:**
*   **No IP?** Check your DHCP server. Talos *needs* DHCP to start (unless you burn a static IP ISO).
*   **Wrong Interface?** On the console, look for `[   5.123] eth0: link up`. If your interface is `eno1` or `ens18`, you MUST update the `config-patch` command in Step 2.2.

**Apply Config (Run from your workstation):**
```bash
# Apply to Master 1
talosctl apply-config --insecure --nodes 10.0.1.24 --file controlplane.yaml

# Apply to Master 2
talosctl apply-config --insecure --nodes 10.0.1.100 --file controlplane.yaml

# Apply to Master 3
talosctl apply-config --insecure --nodes 10.0.1.101 --file controlplane.yaml

# Apply to Worker 1
talosctl apply-config --insecure --nodes 10.0.1.162 --file worker.yaml
```

*Note: The node will reboot, install itself to disk, and join the cluster automatically.*

---

## 4. Bootstrap the Cluster
Once the nodes have the config, you need to tell the first master to "start" the cluster (Etcd).

```bash
# Configure talosctl to talk to the first node
talosctl config endpoint 10.0.1.24
talosctl config node 10.0.1.24

# Bootstrap!
talosctl bootstrap
```

**Wait 2-3 minutes.** The VIP (`10.0.1.200`) will come alive.

---

## 5. Access the Cluster
Now you can download the standard `kubeconfig` to use `kubectl`.

```bash
# Point talosctl to the VIP now (High Availability)
talosctl config endpoint 10.0.1.200
talosctl config node 10.0.1.200

# Get Kubeconfig
talosctl kubeconfig .
```

Now you can run:
```bash
kubectl --kubeconfig=./kubeconfig get nodes
```

---

## 6. Upgrading the Cluster
Talos upgrades are "Image Swaps". You tell the node to boot into a new image. If it fails, it can revert.

**Procedure:**
1.  **Get New Image:** Find the installer image for the new version (e.g., v1.8.0).
2.  **Upgrade Node:**
    ```bash
    # Upgrade one node at a time (Preserves HA)
    talosctl upgrade --nodes 10.0.1.24 --image ghcr.io/siderolabs/installer:v1.8.0
    ```
3.  **What happens?**
    *   Node downloads new image to a spare partition (A/B partitioning).
    *   Node reboots into new partition.
    *   If success -> It stays.
    *   If failure -> It reboots back to the old partition.

**Upgrade Kubernetes Version:**
After OS upgrade, you upgrade K8s itself:
```bash
talosctl upgrade-k8s --to 1.34.2
```

### 7. Storage (Rook-Ceph)
Talos works great with Rook-Ceph, but you need to patch the config to allow host mounts.

**Config Patch:**
```yaml
machine:
  kubelet:
    extraMounts:
      - destination: /var/lib/rook
        type: bind
        source: /var/lib/rook
        options:
          - bind
          - rshared
          - rw
```
*Apply this patch to your worker nodes before installing Rook.*

*See [onprem_storage_guide.md](./onprem_storage_guide.md) for full details.*

### 8. Disaster Recovery & Reset
*   **Reset a Node:** If you messed up a config, you can wipe the node back to maintenance mode:
    ```bash
    talosctl reset --nodes 10.0.1.24 --graceful=false --reboot
    ```
*   **Etcd Backup:** Talos takes snapshots automatically. To restore, use `talosctl etcd snapshot`.

---

---

## 7. Future Expansion (Adding Nodes)
Adding a node in Talos is as simple as booting it and applying a config.

**Procedure:**
1.  **Boot New Node:** Boot the new machine with the Talos ISO. Get its IP (e.g., `10.0.1.7`).
2.  **Apply Config:**
    ```bash
    # If it's a worker:
    talosctl apply-config --insecure --nodes 10.0.1.7 --file worker.yaml
    
    # If it's a master (Control Plane):
    talosctl apply-config --insecure --nodes 10.0.1.102 --file controlplane.yaml
    ```
3.  **Done:** The node will verify itself, install to disk, and join the cluster automatically. No join tokens needed (they are embedded in the config).

---

## Comparison: Talos vs. Kubespray

| Feature | Kubespray (Ansible) | Talos Linux (Immutable) |
| :--- | :--- | :--- |
| **OS** | Ubuntu/RHEL (Managed) | Talos (Purpose Built) |
| **SSH Access** | Yes (Required) | **No** (Impossible) |
| **Upgrades** | `apt upgrade` + Ansible | `talosctl upgrade` (Image swap) |
| **Security** | Hardened by Ansible | Secure by Design (Read-only FS) |
| **Learning Curve** | Medium (If you know Ansible) | High (New paradigm) |

**Recommendation:**
Use **Kubespray** if you need to run other apps on the OS or have strict "Standard Linux" policies.
Use **Talos** if you want a "set and forget" appliance-like Kubernetes experience.
