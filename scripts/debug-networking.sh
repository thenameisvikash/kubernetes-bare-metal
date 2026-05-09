#!/bin/bash
set -e

echo "=== 1. Local Network Config (Config VM) ==="
ip -4 a | grep 172.16.16

echo -e "\n=== 2. Ping Check (Master-1: 172.16.16.11) ==="
ping -c 3 172.16.16.11 || echo "FAIL: Cannot ping Master-1"

echo -e "\n=== 3. Ping Check (VIP: 172.16.16.100) ==="
ping -c 3 172.16.16.100 || echo "FAIL: Cannot ping VIP"

echo -e "\n=== 4. Master-1 Network Config ==="
ssh -o StrictHostKeyChecking=no -i ~/.ssh/id_rsa vagrant@172.16.16.11 "ip -4 a"

echo -e "\n=== 5. Kube-vip Pod Status on Master-1 ==="
ssh -o StrictHostKeyChecking=no -i ~/.ssh/id_rsa vagrant@172.16.16.11 "sudo crictl ps | grep kube-vip || echo 'Kube-vip container not found'"

echo -e "\n=== 6. Kube-vip Logs (Last 20 lines) ==="
ssh -o StrictHostKeyChecking=no -i ~/.ssh/id_rsa vagrant@172.16.16.11 "sudo crictl logs \$(sudo crictl ps -a -q --name kube-vip | head -n 1) --tail 20"

echo -e "\n=== 7. Kube-vip Manifest ==="
ssh -o StrictHostKeyChecking=no -i ~/.ssh/id_rsa vagrant@172.16.16.11 "sudo cat /etc/kubernetes/manifests/kube-vip.yaml"
