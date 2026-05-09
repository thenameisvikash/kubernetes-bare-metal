# Deployment Steps - Corrected Sequence

## ✅ Working on Config-VM Now

You're on the right track! Here's the exact sequence:

### Step 1: Run Setup (First Time Only)
```bash
cd ~/scripts
./setup-config-vm.sh
```

**This will:**
- Install Kubespray v2.29.0
- Install Ansible
- Setup SSH keys
- Takes ~5-10 minutes

### Step 2: Deploy Cluster
```bash
cd ~/scripts
./deploy-cluster.sh
```

**This will:**
- Use config from `/vagrant_data/cluster-config.sh` ✓
- Create Kubespray inventory
- Deploy Kubernetes cluster
- Takes ~20-40 minutes

### Step 3: Verify
```bash
kubectl get nodes
kubectl get pods -A
ping 172.16.16.100
```

## 📁 File Locations (Inside config-vm)

| File | Location | Status |
|------|----------|--------|
| Config | `/vagrant_data/cluster-config.sh` | ✅ Available |
| Config | `/vagrant_config/cluster-config.sh` | ✅ Available |
| Scripts | `~/scripts/` | ✅ Available |
| Kubespray | `~/kubespray/` | ⏳ After setup-config-vm.sh |

## 🔧 Current Status

```
✅ VMs running
✅ Config file synced
✅ Scripts updated
⏳ Kubespray installation pending
⏳ Cluster deployment pending
```

## ⚡ Quick Commands

```bash
# You are here: vagrant@config-vm:~$

# Step 1 - Install Kubespray
cd ~/scripts && ./setup-config-vm.sh

# Step 2 - Deploy cluster
./deploy-cluster.sh

# Done!
kubectl get nodes
```

## 🐛 If Something Goes Wrong

### Config not found
```bash
# Check if config exists
ls -la /vagrant_data/cluster-config.sh
ls -la /vagrant_config/cluster-config.sh

# If missing, exit VM and run on host:
exit
cp config/cluster-config.sh data/
vagrant ssh config-vm
```

### Kubespray not found
```bash
# Run setup first
cd ~/scripts
./setup-config-vm.sh
```

### Permission denied
```bash
# Fix script permissions
chmod +x ~/scripts/*.sh
```

## 📝 What Each Script Does

| Script | Purpose | When to Run |
|--------|---------|-------------|
| `setup-config-vm.sh` | Install Kubespray & Ansible | First time only |
| `deploy-cluster.sh` | Deploy Kubernetes cluster | After setup |
| `add-node.sh` | Add worker nodes | After cluster is running |
| `verify-kubevip.sh` | Check kube-vip status | After deployment |

---

**🎯 Next: Run `./setup-config-vm.sh`**
