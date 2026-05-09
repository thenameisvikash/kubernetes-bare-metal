# Kube-vip HA Fix for Kubespray Deployment

## Problem Summary

The initial Kubespray deployment had two issues:

1. **Kube-vip not working** - Missing environment variables in the kube-vip manifest template
2. **Only 2 control plane nodes** - Kubespray inventory builder defaulted to 2 masters instead of 3

### Root Cause

The `deploy-cluster.sh` script was setting `kube_vip_enabled: true` but was missing critical configuration variables required by the Kubespray kube-vip template:

- `kube_vip_controlplane_enabled` - Enable control plane VIP feature
- `kube_vip_services_enabled` - Enable services VIP feature
- `kube_vip_arp_enabled` - Enable ARP mode for VIP announcement
- `kube_vip_leader_election_enabled` - Enable HA leader election

**Result**: Kube-vip pods were crashing with error:
```
level=fatal msg="no features are enabled"
Features(s): Control Plane:[false], Services:[false]
```

### Additional Issues Found

1. **Empty super-admin.conf**: Master-2 and Master-3 had empty `/etc/kubernetes/super-admin.conf` files
2. **Wrong ARP setting**: `vip_arp` was set to "False" instead of "true"
3. **Missing environment variables**: Several critical env vars were not being set in the manifest

## Solution Applied

### 1. Fixed deploy-cluster.sh

Updated `/scripts/deploy-cluster.sh` to include all required kube-vip configuration variables:

```yaml
kube_vip_enabled: true
kube_vip_controlplane_enabled: true
kube_vip_services_enabled: true
kube_vip_arp_enabled: true
kube_vip_leader_election_enabled: true
kube_vip_leasename: "plndr-cp-lock"
kube_vip_svc_leasename: "plndr-svcs-lock"
kube_vip_lb_enable: true
kube_vip_lb_fwdmethod: "local"
kube_vip_dns_mode: "first"
# ... and more (see deploy-cluster.sh)
```

### 2. Created Fix Scripts

Created post-deployment scripts to fix existing deployments:

- **scripts/verify-kubevip.sh** - Comprehensive verification script
- **scripts/fix-kubevip-post-deploy.sh** - Post-deployment fix script
- **data/kube-vip-fixed.yaml** - Corrected manifest template

## Usage Instructions

### For NEW Deployments (From Scratch)

The fixed `deploy-cluster.sh` script now includes all necessary configuration.

```bash
# 1. Set up VMs
vagrant up

# 2. SSH to config-vm
vagrant ssh config-vm

# 3. Run setup
cd ~/scripts
./setup-config-vm.sh

# 4. Deploy cluster (now includes fixed kube-vip config)
./deploy-cluster.sh

# 5. Verify kube-vip is working
./verify-kubevip.sh
```

### For EXISTING Deployments (Already Broken)

If you already deployed the cluster and kube-vip is not working:

```bash
# On your host (or from config-vm)
cd ~/kubespray-cluster  # or wherever your Vagrantfile lives
vagrant ssh config-vm

# Run the fix script
cd ~/scripts
./fix-kubevip-post-deploy.sh

# Verify it's working
./verify-kubevip.sh
```

## Verification Commands

### Quick VIP Check
```bash
# Test VIP connectivity
ping -c 3 172.16.16.100

# Test kubectl via VIP
kubectl cluster-info
```

### Detailed Status Check
```bash
# Check kube-vip pods
kubectl get pods -n kube-system -l k8s-app=kube-vip

# Check which node is the leader
kubectl get lease plndr-cp-lock -n kube-system

# Check kube-vip logs (replace node1 with actual pod name)
kubectl logs -n kube-system kube-vip-node1
```

### Check Manifests on Master Nodes
```bash
# From config-vm
ssh vagrant@172.16.16.11 'sudo cat /etc/kubernetes/manifests/kube-vip.yaml | grep -A2 "cp_enable\|svc_enable\|vip_arp"'
```

## Expected Behavior After Fix

1. **VIP Accessible**:
   - `ping 172.16.16.100` should succeed
   - `kubectl cluster-info` shows API at https://172.16.16.100:6443

2. **Kube-vip Pods**:
   - At least 1-2 pods should be in "Running" state
   - One node is the leader (check with `kubectl get lease`)
   - Some pods may show CrashLoopBackOff as non-leaders - this can be normal behavior

3. **High Availability**:
   - If master-1 goes down, another master takes over the VIP
   - API remains accessible throughout

## Troubleshooting

### Issue: VIP still not reachable

```bash
# Check pod status
kubectl get pods -n kube-system -l k8s-app=kube-vip

# Check pod logs
POD_NAME=$(kubectl get pods -n kube-system -l k8s-app=kube-vip -o jsonpath='{.items[0].metadata.name}')
kubectl logs -n kube-system $POD_NAME

# Check manifest on master nodes
ssh vagrant@172.16.16.11 'sudo cat /etc/kubernetes/manifests/kube-vip.yaml'
```

### Issue: Pods crashing with "no features enabled"

Run the fix script:
```bash
./scripts/fix-kubevip-post-deploy.sh
```

### Issue: "invalid configuration: no configuration has been provided"

Check super-admin.conf:
```bash
# Should have content (5000+ bytes)
ssh vagrant@172.16.16.11 'sudo ls -lh /etc/kubernetes/super-admin.conf'

# If empty, run fix script
./scripts/fix-kubevip-post-deploy.sh
```

## Architecture

### Network Setup
- **VIP**: 172.16.16.100 (floating IP managed by kube-vip)
- **Master-1**: 172.16.16.11
- **Master-2**: 172.16.16.12
- **Master-3**: 172.16.16.13
- **Worker-1**: 172.16.16.21
- **Network**: eth1 interface on all nodes

### How Kube-vip Works
1. Runs as static pod on each master node
2. Uses leader election (Kubernetes lease: plndr-cp-lock)
3. Leader announces VIP via ARP on eth1
4. If leader fails, another master takes over instantly
5. All masters can manage the VIP, but only one is active

### Files Modified
- `scripts/deploy-cluster.sh` - Added complete kube-vip configuration + fixed 3 master nodes
- `scripts/verify-kubevip.sh` - New verification script
- `scripts/fix-kubevip-post-deploy.sh` - New fix script
- `data/kube-vip-fixed.yaml` - Corrected manifest template

## Additional Fix: 3 Control Plane Nodes

### Issue
The Kubespray inventory builder defaults to creating only 2 control plane nodes. When given 4 IPs, it creates:
- 2 control plane nodes (node1, node2)
- 2 worker nodes (node3, node4)

But we wanted:
- 3 control plane nodes (node1, node2, node3)
- 1 worker node (node4)

### Solution

**Quick Fix (Current Cluster)**:
```bash
kubectl label node node3 node-role.kubernetes.io/control-plane=
```

**Permanent Fix**: Updated `deploy-cluster.sh` to use `KUBE_CONTROL_HOSTS=3`:
```bash
CONFIG_FILE=inventory/mycluster/hosts.yaml \
KUBE_CONTROL_HOSTS=3 \
python3 contrib/inventory_builder/inventory.py ${IPS[@]}
```

## Testing the Fix

### Test Failover
```bash
# 1. Check current leader
kubectl get lease plndr-cp-lock -n kube-system -o jsonpath='{.spec.holderIdentity}'

# 2. Stop kube-vip on leader node (example: node1)
vagrant ssh master-1 -c 'sudo mv /etc/kubernetes/manifests/kube-vip.yaml /tmp/'

# 3. Wait 10 seconds and check new leader
sleep 10
kubectl get lease plndr-cp-lock -n kube-system -o jsonpath='{.spec.holderIdentity}'

# 4. Verify VIP still works
ping -c 3 172.16.16.100
kubectl get nodes

# 5. Restore original leader
vagrant ssh master-1 -c 'sudo mv /tmp/kube-vip.yaml /etc/kubernetes/manifests/'
```

## References

- [Kubespray Documentation](https://github.com/kubernetes-sigs/kubespray)
- [Kube-vip Documentation](https://kube-vip.io/)
- [Kube-vip GitHub](https://github.com/kube-vip/kube-vip)

## Summary

This fix ensures that kube-vip is properly configured during Kubespray deployment, enabling true HA for the Kubernetes control plane with automatic VIP failover. The updated `deploy-cluster.sh` script prevents this issue in future deployments, and the fix scripts can remediate existing broken deployments.
