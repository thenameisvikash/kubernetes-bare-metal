# On-Premise Kubernetes Storage Guide (Production Grade)

This guide addresses the critical question: **"How do I get Persistent Volumes (PVs) without AWS EBS or Google Persistent Disk?"**

In an on-premise environment, you must run a **Software Defined Storage (SDS)** solution. This software takes your raw disks (SSDs/NVMe) and aggregates them into a storage pool that Kubernetes can consume via CSI (Container Storage Interface).

---

## 1. The Contenders: Comparison Matrix

We evaluated the top 3 CNCF storage solutions for production use.

| Feature | **Rook-Ceph** (The Gold Standard) | **OpenEBS Mayastor** (High Performance) | **Longhorn** (The Easy Way) |
| :--- | :--- | :--- | :--- |
| **Architecture** | Distributed Object/Block/File (Ceph) | Container Attached Storage (NVMe-oF) | Distributed Block Storage |
| **Performance** | High (Tunable) | **Extreme** (Near local NVMe speed) | Medium (Good for general use) |
| **Complexity** | High (Steep learning curve) | Medium | **Low** (Click-to-install) |
| **Scalability** | Petabytes (Massive scale) | High | Medium |
| **Replication** | Yes (3x Replica / Erasure Coding) | Yes (Synchronous) | Yes (Synchronous) |
| **Best For** | **Enterprise / General Purpose** | **Databases / AI / High IOPS** | **Backups / Simple Apps** |

### Recommendation
*   **For General Production:** Use **Rook-Ceph**. It is the industry standard, battle-tested, and supports Block (RWO), File (RWX), and Object (S3) storage.
*   **For High Performance DBs:** Use **OpenEBS Mayastor**.
*   **For Homelab/Simple Ops:** Use **Longhorn**.

---

## 2. Implementation: Rook-Ceph (The Production Choice)

We will focus on **Rook-Ceph** as it is the most complete replacement for cloud storage.

### 2.1. Prerequisites
*   **Raw Disks:** You need at least 3 nodes, each with an **empty, unformatted raw disk** (e.g., `/dev/sdb`).
    *   *Warning:* Do not format these disks! Rook expects raw devices.
*   **Resources:** Ceph is hungry. Reserve 2-4GB RAM per OSD (disk) and 1-2 CPU cores.

### 2.2. Deploying on Kubespray
Kubespray has a built-in role for Rook-Ceph, but it's often better to deploy it via Helm *after* the cluster is up (Day 2 operation) for better control.

**Step 1: Install Rook Operator**
```bash
helm repo add rook-release https://charts.rook.io/release
helm install --create-namespace --namespace rook-ceph rook-ceph rook-release/rook-ceph
```

**Step 2: Create the Cluster**
Create a `cluster.yaml` to define your storage.
```yaml
apiVersion: ceph.rook.io/v1
kind: CephCluster
metadata:
  name: rook-ceph
  namespace: rook-ceph
spec:
  dataDirHostPath: /var/lib/rook
  mon:
    count: 3
    allowMultiplePerNode: false
  storage:
    useAllNodes: true
    useAllDevices: true # <--- Auto-discovers raw disks!
```
Apply it: `kubectl apply -f cluster.yaml`

**Step 3: Create Storage Class**
This is what makes the magic happen.
```yaml
apiVersion: storage.k8s.io/v1
kind: StorageClass
metadata:
  name: rook-ceph-block
provisioner: rook-ceph.rbd.csi.ceph.com
parameters:
  clusterID: rook-ceph
  pool: replicapool
  imageFormat: "2"
  imageFeatures: layering
reclaimPolicy: Delete
allowVolumeExpansion: true
```

### 2.3. Deploying on Talos Linux
Talos requires specific config because it's immutable.

**Step 1: Patch Machine Config**
You must tell Talos to mount the `/var/lib/rook` directory so it persists across reboots.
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

**Step 2: Deploy Rook (Same as above)**
Use the same Helm charts and manifests as the Kubespray method. Rook works perfectly on Talos as long as the raw disks are present.

---

## 3. Implementation: OpenEBS (The Simple/Fast Choice)

If Ceph is too scary, OpenEBS is your friend.

**Step 1: Install via Helm**
```bash
helm repo add openebs https://openebs.github.io/charts
helm install openebs --namespace openebs openebs/openebs --create-namespace
```

**Step 2: Use LocalPV (Zero Overhead)**
If you don't need replication (e.g., your app handles replication like Mongo/Cassandra), use LocalPV. It's just a directory on the host.
*   **StorageClass:** `openebs-hostpath`
*   **Pros:** Blazing fast (native disk speed).
*   **Cons:** If node dies, data is gone (unless app replicates).

**Step 3: Use Mayastor (Replicated NVMe)**
For replicated storage, enable the Mayastor engine.
*   **Requires:** HugePages enabled on nodes.
*   **Performance:** Near-local speed with 3x replication.

---

## 4. Verification
How do you know it works?

**Create a PVC:**
```yaml
kind: PersistentVolumeClaim
apiVersion: v1
metadata:
  name: test-pvc
spec:
  accessModes:
    - ReadWriteOnce
  resources:
    requests:
      storage: 1Gi
  storageClassName: rook-ceph-block # or openebs-hostpath
```

**Check Status:**
`kubectl get pvc` -> Should say **Bound**.

**Pod Test:**
Mount it to a pod and write a file. Kill the pod. New pod should see the file.
