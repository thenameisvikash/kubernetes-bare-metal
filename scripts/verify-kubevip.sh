#!/bin/bash
# Kube-vip Verification Script
# This script verifies that kube-vip is properly deployed and the VIP is accessible

set -e

VIP="172.16.16.100"
MASTERS=("172.16.16.11" "172.16.16.12" "172.16.16.13")

echo "========================================="
echo "Kube-vip HA Verification Script"
echo "========================================="
echo ""

# Check VIP connectivity
echo "=== 1. Testing VIP Connectivity ==="
if ping -c 3 "$VIP" > /dev/null 2>&1; then
    echo "✓ VIP $VIP is pingable"
else
    echo "✗ FAIL: VIP $VIP is not reachable"
    exit 1
fi
echo ""

# Check Kubernetes API via VIP
echo "=== 2. Testing Kubernetes API via VIP ==="
if kubectl cluster-info 2>&1 | grep -q "$VIP"; then
    echo "✓ Kubernetes API is accessible via VIP"
    kubectl cluster-info | head -1
else
    echo "✗ FAIL: Kubernetes API is not accessible via VIP"
    exit 1
fi
echo ""

# Check kube-vip pods
echo "=== 3. Checking Kube-vip Pods ==="
kubectl get pods -n kube-system -l k8s-app=kube-vip -o wide
RUNNING_PODS=$(kubectl get pods -n kube-system -l k8s-app=kube-vip --field-selector=status.phase=Running --no-headers 2>/dev/null | wc -l)
if [ "$RUNNING_PODS" -ge 1 ]; then
    echo "✓ At least one kube-vip pod is running ($RUNNING_PODS/3 running)"
else
    echo "✗ FAIL: No kube-vip pods are running"
    exit 1
fi
echo ""

# Check leader election
echo "=== 4. Checking Leader Election ==="
LEADER=$(kubectl get lease plndr-cp-lock -n kube-system -o jsonpath='{.spec.holderIdentity}')
if [ -n "$LEADER" ]; then
    echo "✓ Current VIP leader: $LEADER"
else
    echo "✗ FAIL: No leader elected"
    exit 1
fi
echo ""

# Check kube-vip manifests on all masters
echo "=== 5. Checking Kube-vip Manifests on Master Nodes ==="
for MASTER in "${MASTERS[@]}"; do
    echo -n "  Checking master $MASTER: "
    if ssh -o StrictHostKeyChecking=no vagrant@$MASTER "sudo test -f /etc/kubernetes/manifests/kube-vip.yaml" 2>/dev/null; then
        echo "✓ Manifest exists"
    else
        echo "✗ Manifest missing"
    fi
done
echo ""

# Check super-admin.conf on all masters
echo "=== 6. Checking super-admin.conf on Master Nodes ==="
for MASTER in "${MASTERS[@]}"; do
    echo -n "  Checking master $MASTER: "
    FILE_SIZE=$(ssh -o StrictHostKeyChecking=no vagrant@$MASTER "sudo wc -c < /etc/kubernetes/super-admin.conf 2>/dev/null || echo 0")
    if [ "$FILE_SIZE" -gt 1000 ]; then
        echo "✓ Valid config ($FILE_SIZE bytes)"
    else
        echo "✗ Invalid/empty config ($FILE_SIZE bytes)"
    fi
done
echo ""

# Test cluster nodes
echo "=== 7. Cluster Nodes Status ==="
kubectl get nodes -o wide
echo ""

# Summary
echo "========================================="
echo "Verification Complete!"
echo "========================================="
echo "VIP: $VIP"
echo "Leader: $LEADER"
echo "Running kube-vip pods: $RUNNING_PODS/3"
echo ""
echo "✓ Kube-vip is operational and cluster is accessible via VIP"
