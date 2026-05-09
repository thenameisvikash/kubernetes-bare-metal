# On-Premise Kubernetes with Kubespray

**Practical guides and automation scripts for deploying production-grade Kubernetes clusters on bare-metal / local VMs using Kubespray.**

No managed cloud required — deploy a fully HA Kubernetes cluster on your own hardware or local Vagrant environment.

> **Important:** [Kubespray](https://github.com/kubernetes-sigs/kubespray) is an open-source project
> maintained by the [Kubernetes SIGs](https://github.com/kubernetes-sigs) community and licensed under
> **Apache 2.0**. This repository contains community-authored **guides and helper scripts** that use
> Kubespray as the underlying deployment tool — it is not a fork or replacement. Always refer to the
> [official Kubespray docs](https://kubespray.io) for authoritative information.

---

## What's Included

| Path | Description |
|------|-------------|
| `guides/kubespray-without-vip.md` | Full step-by-step: Kubespray HA cluster, no VIP |
| `guides/kubespray-with-vip.md` | Full step-by-step: Kubespray + kube-vip HA cluster |
| `guides/kubespray-quickstart.md` | Condensed direct-command reference |
| `guides/modern_automated_k8s_guide.md` | Automated deployment guide (scripted) |
| `guides/modern_talos_k8s_guide.md` | Talos Linux Kubernetes guide |
| `guides/modern_onprem_k8s_guide.md` | General on-prem Kubernetes guide |
| `guides/onprem_storage_guide.md` | Persistent storage with Rook-Ceph |
| `guides/network_architecture_and_case_studies.md` | Network design and real-world cases |
| `scripts/` | Automation scripts for cluster lifecycle |
| `config/cluster-config.sh` | Central configuration file |
| `Vagrantfiles/Vagrantfile` | VM topology for local testing |
| `docs/` | Additional reference docs, kube-vip troubleshooting |

---

## Prerequisites

- **Host Machine**: Linux or macOS
- **Vagrant** + **VirtualBox** or **libvirt/KVM**
- **6+ GB RAM** available on the host (VMs need ~2 GB each)
- Internet access for package downloads

---

## Quick Start

### 1. Start the VMs

```bash
cd Vagrantfiles
vagrant up
```

This creates:
- 3 control plane nodes: `master-1/2/3` (172.16.16.11–13)
- 1 worker node: `worker-1` (172.16.16.21)
- 1 Ansible controller: `config-vm`

### 2. Choose Your Path

**Without kube-vip** (simpler, good for dev/test):
```
Follow guides/kubespray-without-vip.md
```

**With kube-vip** (production-ready HA with VIP):
```
Follow guides/kubespray-with-vip.md
VIP will be available at 172.16.16.100
```

**Quick reference** (if you know Kubespray):
```
Follow guides/kubespray-quickstart.md
```

---

## Cluster Topology

```
┌─────────────────────────────────────────────┐
│              Your Host Machine               │
│                                             │
│  ┌──────────┐  ┌──────────┐  ┌──────────┐  │
│  │ master-1 │  │ master-2 │  │ master-3 │  │
│  │.11       │  │.12       │  │.13       │  │
│  └────┬─────┘  └────┬─────┘  └────┬─────┘  │
│       └─────────────┴─────────────┘         │
│                     │                       │
│             VIP: 172.16.16.100              │
│             (kube-vip, optional)            │
│                     │                       │
│              ┌──────────┐                   │
│              │ worker-1 │                   │
│              │.21       │                   │
│              └──────────┘                   │
│                                             │
│  ┌───────────┐                              │
│  │ config-vm │ ← Ansible controller         │
│  └───────────┘                              │
└─────────────────────────────────────────────┘
```

All nodes: Ubuntu 22.04, user `vagrant`

---

## Configuration

Edit `config/cluster-config.sh` before deploying:

```bash
# Key settings to review
KUBERNETES_VERSION="v1.32.10"     # Kubespray-supported version
KUBESPRAY_VERSION="v2.27.0"       # Latest stable Kubespray
CLUSTER_NAME="mycluster"
VIP_ADDRESS="172.16.16.100"       # kube-vip VIP (with-VIP path only)
VIP_INTERFACE="eth1"
```

> **Note:** Check the [Kubespray releases page](https://github.com/kubernetes-sigs/kubespray/releases)
> for the latest stable version before deploying.

---

## Scripts

| Script | Purpose |
|--------|---------|
| `scripts/setup-config-vm.sh` | Prepare the Ansible controller (run first) |
| `scripts/deploy-cluster.sh` | Deploy the full cluster |
| `scripts/add-node.sh` | Add a worker node to an existing cluster |
| `scripts/install-kubectl.sh` | Configure kubectl on config-vm |
| `scripts/verify-kubevip.sh` | Verify kube-vip VIP is working |
| `scripts/fix-kubevip-post-deploy.sh` | Fix kube-vip if it failed during deploy |
| `scripts/debug-networking.sh` | Network diagnostics |

Run scripts from `config-vm` after SSHing in:
```bash
vagrant ssh config-vm
bash /vagrant/scripts/setup-config-vm.sh
```

---

## Included Guides

### Kubespray Guides (this repo's main focus)
- **Without VIP** — straightforward HA with nginx-proxy load balancing
- **With kube-vip** — adds a floating VIP (172.16.16.100) for true HA API access
- **Quickstart** — command reference for experienced users

### Additional Guides
- **Talos Linux** — immutable, minimal OS for Kubernetes nodes
- **Storage** — Rook-Ceph for persistent volumes
- **Networking** — CNI comparison, IPVS vs iptables, MetalLB

---

## Troubleshooting

**kube-vip not working after deploy?**
See `docs/KUBEVIP_FIX_README.md` — common post-deploy fixes.

**VMs won't start?**
- VirtualBox: ensure no conflicting host-only network adapter
- libvirt: `virsh net-list --all` to check for conflicts

**Ansible connectivity failures?**
```bash
ansible all -i inventory/mycluster/hosts.yml -m ping
# Check that SSH keys were copied: bash ~/copy-ssh-keys.sh
```

**General deployment issues?**
See `docs/DEPLOYMENT_STEPS.md` for the reference deployment flow.

---

## License

MIT — see [LICENSE](LICENSE) for details.

---

## Built On Open Source

This repo is a set of guides and scripts layered on top of these open-source projects:

| Project | License | What it does |
|---------|---------|--------------|
| [Kubespray](https://github.com/kubernetes-sigs/kubespray) | Apache 2.0 | Ansible-based Kubernetes installer (the core tool) |
| [kube-vip](https://kube-vip.io) | MIT | VIP / load balancer for HA control plane |
| [Talos Linux](https://talos.dev) | MPL 2.0 | Immutable, minimal OS for Kubernetes nodes |
| [Rook / Ceph](https://rook.io) | Apache 2.0 | Cloud-native storage orchestration |
| [Calico](https://github.com/projectcalico/calico) | Apache 2.0 | CNI network plugin (Kubespray default) |
| [Vagrant](https://www.vagrantup.com) | BUSL 1.1 | Local VM provisioning for dev/test |

**Kubespray** in particular is the foundational tool — it is maintained by the Kubernetes SIGs
community and is not affiliated with or owned by this repository's authors.
