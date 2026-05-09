#!/bin/bash
# Post-Deployment Kube-vip Fix Script
# Run this if kube-vip is not working after initial deployment

set -e

# Source cluster config if available; fall back to defaults
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_FILE="${SCRIPT_DIR}/../config/cluster-config.sh"
if [ -f "${CONFIG_FILE}" ]; then
  source "${CONFIG_FILE}"
fi

VIP="${VIP_ADDRESS:-172.16.16.100}"
INTERFACE="${VIP_INTERFACE:-eth1}"
KVVERSION="${KUBEVIP_VERSION:-v0.8.0}"

# Build masters array from cluster config if available, else use defaults
if [ -n "${MASTER_NODES+x}" ] && [ ${#MASTER_NODES[@]} -gt 0 ]; then
  MASTERS=()
  for entry in "${MASTER_NODES[@]}"; do
    MASTERS+=("${entry##*:}")  # extract IP after the colon
  done
else
  MASTERS=("172.16.16.11" "172.16.16.12" "172.16.16.13")
fi

echo "========================================="
echo "Kube-vip Post-Deployment Fix Script"
echo "========================================="
echo ""

# Function to deploy kube-vip manifest
deploy_manifest() {
    local NODE=$1
    echo "Deploying kube-vip manifest to $NODE..."

    ssh -o StrictHostKeyChecking=no vagrant@$NODE 'cat > /tmp/kube-vip.yaml << "EOFMANIFEST"
apiVersion: v1
kind: Pod
metadata:
  name: kube-vip
  namespace: kube-system
  labels:
    addonmanager.kubernetes.io/mode: Reconcile
    k8s-app: kube-vip
spec:
  containers:
  - name: kube-vip
    image: ghcr.io/kube-vip/kube-vip:v0.8.0
    imagePullPolicy: IfNotPresent
    args:
    - manager
    env:
    - name: vip_arp
      value: "true"
    - name: port
      value: "6443"
    - name: address
      value: "172.16.16.100"
    - name: vip_interface
      value: "eth1"
    - name: vip_cidr
      value: "32"
    - name: cp_enable
      value: "true"
    - name: svc_enable
      value: "true"
    - name: vip_leaderelection
      value: "true"
    - name: vip_leasename
      value: "plndr-cp-lock"
    - name: svc_leasename
      value: "plndr-svcs-lock"
    - name: lb_fwdmethod
      value: "local"
    - name: dns_mode
      value: "first"
    securityContext:
      capabilities:
        add:
        - NET_ADMIN
        - NET_RAW
        - SYS_TIME
    volumeMounts:
    - mountPath: /etc/kubernetes/admin.conf
      name: kubeconfig
      readOnly: true
    resources:
      requests:
        cpu: 50m
        memory: 50Mi
  hostNetwork: true
  hostAliases:
  - hostnames:
    - kubernetes
    ip: 127.0.0.1
  volumes:
  - name: kubeconfig
    hostPath:
      path: /etc/kubernetes/super-admin.conf
      type: FileOrCreate
status: {}
EOFMANIFEST
sudo rm -f /etc/kubernetes/manifests/kube-vip.yml
sudo mv /tmp/kube-vip.yaml /etc/kubernetes/manifests/kube-vip.yaml'
}

# Step 1: Copy super-admin.conf from master-1 to other masters
echo "=== Step 1: Ensuring super-admin.conf exists on all masters ==="
FIRST_MASTER="${MASTERS[0]}"

# Save super-admin.conf to temp location
ssh -o StrictHostKeyChecking=no vagrant@$FIRST_MASTER 'sudo cat /etc/kubernetes/super-admin.conf' > /tmp/super-admin.conf

for MASTER in "${MASTERS[@]:1}"; do
    echo "  Copying super-admin.conf to $MASTER..."
    scp -o StrictHostKeyChecking=no /tmp/super-admin.conf vagrant@$MASTER:/tmp/
    ssh -o StrictHostKeyChecking=no vagrant@$MASTER 'sudo mv /tmp/super-admin.conf /etc/kubernetes/super-admin.conf && sudo chown root:root /etc/kubernetes/super-admin.conf && sudo chmod 600 /etc/kubernetes/super-admin.conf'
done

rm -f /tmp/super-admin.conf
echo "✓ super-admin.conf synchronized"
echo ""

# Step 2: Deploy corrected manifests
echo "=== Step 2: Deploying corrected kube-vip manifests ==="
for MASTER in "${MASTERS[@]}"; do
    deploy_manifest "$MASTER"
    echo "✓ Manifest deployed to $MASTER"
done
echo ""

# Step 3: Wait for pods to start
echo "=== Step 3: Waiting for kube-vip pods to start ==="
echo "Waiting 20 seconds..."
sleep 20
echo ""

# Step 4: Verify
echo "=== Step 4: Verification ==="
echo "Testing VIP connectivity..."
if ping -c 3 "$VIP" > /dev/null 2>&1; then
    echo "✓ VIP $VIP is reachable"
else
    echo "✗ VIP still not reachable - checking pod status..."
    kubectl get pods -n kube-system -l k8s-app=kube-vip
fi
echo ""

echo "Kube-vip pod status:"
kubectl get pods -n kube-system -l k8s-app=kube-vip -o wide
echo ""

echo "Current leader:"
kubectl get lease plndr-cp-lock -n kube-system -o jsonpath='{.spec.holderIdentity}'
echo ""
echo ""

echo "========================================="
echo "Fix Complete!"
echo "========================================="
echo ""
echo "Run './scripts/verify-kubevip.sh' for full verification"
