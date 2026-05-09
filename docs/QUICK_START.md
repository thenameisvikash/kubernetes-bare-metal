# Quick Start Guide

## 🚀 Deploy in 3 Commands

### Vagrant (Lab)
```bash
vagrant up && vagrant ssh config-vm
cd /vagrant_scripts && ./setup-config-vm.sh && ./deploy-cluster.sh
```

### Bare Metal/Cloud
```bash
# 1. Edit config
vi config/cluster-config.sh

# 2. Setup
scripts/setup-config-vm.sh

# 3. Deploy
scripts/deploy-cluster.sh
```

## 📋 Key Commands

| Action | Command |
|--------|---------|
| **Deploy cluster** | `./scripts/deploy-cluster.sh` |
| **Add worker** | `./scripts/add-node.sh worker-2 172.16.16.22` |
| **View config** | `config/cluster-config.sh --show` |
| **Verify cluster** | `kubectl get nodes` |
| **Check kube-vip** | `kubectl get pods -n kube-system \| grep kube-vip` |
| **Test VIP** | `ping 172.16.16.100` |
| **View kubeconfig** | `cat ~/.kube/config` |

## 🔧 Configuration

**Single file**: `config/cluster-config.sh`

Key variables:
```bash
export KUBESPRAY_VERSION="v2.29.0"
export KUBERNETES_VERSION="v1.33.0"
export VIP_ADDRESS="172.16.16.100"
export ENVIRONMENT="lab"  # or "production"
```

## 📂 File Structure

```
onpremk8/
├── config/cluster-config.sh    ← Edit this
├── scripts/deploy-cluster.sh   ← Run this
├── scripts/add-node.sh         ← Scale with this
└── Vagrantfile                 ← VM definitions
```

## ✅ What You Get

- ✅ Kubernetes v1.33.0 (latest stable)
- ✅ 3-node HA control plane
- ✅ Kube-vip VIP (172.16.16.100)
- ✅ Calico CNI
- ✅ Metrics Server
- ✅ Ingress NGINX
- ✅ Ready for production

## 🆘 Common Issues

| Problem | Solution |
|---------|----------|
| VIP not pingable | Check `kubectl get pods -n kube-system \| grep kube-vip` |
| Nodes Not Ready | Check `sudo systemctl status kubelet` on node |
| SSH fails | Run `ssh-copy-id user@node-ip` |
| Deployment hangs | Check network connectivity between nodes |

## 📖 Full Documentation

See [README_PRODUCTION.md](README_PRODUCTION.md) for complete guide.

## 🎯 Next Steps After Deployment

1. **Verify**: `kubectl get nodes`
2. **Deploy app**: `kubectl create deployment nginx --image=nginx`
3. **Expose**: `kubectl expose deployment nginx --port=80 --type=NodePort`
4. **Scale**: `./scripts/add-node.sh worker-2 172.16.16.22`
5. **Monitor**: Install Prometheus/Grafana

---

**🎉 Production-Ready Kubernetes in Minutes!**
