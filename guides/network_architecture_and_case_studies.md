# On-Premise Kubernetes: Network Architecture & Industry Case Studies

## Part 1: Industry Case Studies

### A. Indian Big Tech & MNCs
| Company | Strategy & Tools | Key Takeaways |
| :--- | :--- | :--- |
| **Flipkart** | **Bare Metal K8s** (Self-Managed) | • Moved from VMs to Bare Metal for performance.<br>• Manages 350k+ cores.<br>• Uses **OpenEBS** for local storage.<br>• Built their own PaaS layer on top of K8s. |
| **Zerodha** | **Hybrid** (AWS + On-Prem) -> **Nomad** | • Initially used K8s but found it complex.<br>• Recently migrated *away* from K8s to **HashiCorp Nomad** for simplicity.<br>• Uses on-prem for critical exchange connectivity. |
| **Razorpay** | **EKS + Spot Instances** | • Heavily focused on cost optimization.<br>• Uses **Kong** as an API Gateway.<br>• Runs 60% of workloads on Spot instances.<br>• Built internal tools to generate Helm charts. |
| **Jio** | **Private Cloud / Azure Hybrid** | • Uses **Azure Kubernetes Service (AKS)** via Azure Arc for hybrid management.<br>• 5G Core runs on a custom private cloud with containerized network functions (CNFs). |
| **Hotstar** | **EKS (Managed)** | • Migrated from self-managed K8s to Amazon EKS to handle massive scale (IPL traffic).<br>• Focuses heavily on **Horizontal Pod Autoscaling (HPA)**. |

### B. Global Tech Giants & International Case Studies
| Company | Strategy & Tools | Key Takeaways |
| :--- | :--- | :--- |
| **Chick-fil-A** | **Edge K8s (K3s)** | • Runs a 3-node K8s cluster in *every* restaurant (Edge Computing).<br>• Uses **K3s** (lightweight K8s) on bare metal Intel NUCs.<br>• **GitOps** driven: "Vessel" pulls config from the cloud. |
| **Mercedes-Benz** | **Cluster API (CAPI)** | • Manages 900+ clusters on-premise (OpenStack).<br>• Switched to **Cluster API** to manage K8s clusters *as* K8s resources.<br>• Focus on "K8s as a Service" for internal teams. |
| **Bloomberg** | **Bare Metal + Kubeflow** | • Massive on-prem footprint for high-frequency trading data.<br>• Uses **Kubeflow** on bare metal for ML workloads.<br>• Achieves 90-95% hardware utilization. |
| **Target** | **Unimatrix (Custom)** | • Runs K8s in 2,000+ stores.<br>• Built "Unimatrix" to manage thousands of clusters as one.<br>• Hybrid: Uses GCP/Azure for burst, On-prem for steady state. |
| **CERN** | **OpenStack Magnum** | • Massive scale for Physics Data (LHC).<br>• Uses **OpenStack Magnum** to provision K8s on top of OpenStack.<br>• 600+ clusters, federated for burst capability. |

**Global Trend:**
*   **Edge is huge:** Retailers (Target, Chick-fil-A) are putting K8s in every store.
*   **Cluster API (CAPI):** Large enterprises (Mercedes) are moving to CAPI to automate the creation of clusters.
*   **Bare Metal:** Performance-critical users (Bloomberg, Flipkart) skip VMs and run K8s directly on hardware.

---

## Part 2: Network Architecture & Traffic Flow

You asked: *"If we don't use Nginx, how does traffic flow? Which IP do we bind to DNS? How do we handle Public/Private subnets?"*

### 1. The "No Nginx" Traffic Flow (Using MetalLB / Kube-vip)

You do not need a dedicated Nginx server *in front* of your cluster. Your Kubernetes cluster *is* the load balancer.

**The Concept:**
Instead of a physical load balancer appliance (F5) or a software one (Nginx VM), we use **MetalLB** or **Kube-vip**. These tools run *inside* your cluster but talk to your physical network switches to "announce" IP addresses.

**Step-by-Step Flow:**
1.  **User Request:** User types `api.myorg.com`.
2.  **DNS Resolution:** DNS resolves to `192.168.1.100` (This is a **Virtual IP** managed by MetalLB/Kube-vip).
3.  **Physical Switch:** Your router/switch sees that `192.168.1.100` is "owned" by one of your K8s Worker Nodes (via ARP or BGP).
4.  **Ingress Entry:** Traffic hits the physical interface of *any* K8s node.
5.  **Kube-Proxy:** The node's `iptables` or `IPVS` rules say "Oh, traffic for 1.100? Send that to the Ingress Controller Pod."
6.  **Ingress Controller (Nginx/Traefik):** This Pod (running inside K8s) looks at the Host header (`api.myorg.com`) and routes traffic to the correct Service (e.g., `backend-service`).

**Diagram:**
```mermaid
graph LR
    User((User)) -->|HTTPS| VIP[Virtual IP: 192.168.1.100]
    VIP -.->|ARP/BGP Announcement| Switch[Physical Switch]
    Switch -->|Route| Node1[K8s Node 1]
    Switch -->|Route| Node2[K8s Node 2]
    
    subgraph "Kubernetes Cluster"
        Node1 -->|Kube-Proxy| Ingress[Ingress Controller Pod]
        Node2 -->|Kube-Proxy| Ingress
        Ingress -->|Routing| App[My App Pod]
    end
```

### 2. Public vs. Private Subnets (On-Prem Style)

In AWS, "Public" means "has an Internet Gateway." On-prem, we use **VLANs** and **Firewalls**.

**Recommended Network Segmentation:**

*   **Zone A: DMZ / Public VLAN (e.g., 10.0.1.x)**
    *   **Purpose:** Exposed to the internet (via Firewall NAT).
    *   **Components:** **Load Balancer VIPs** (MetalLB range), **Bastion Host**.
    *   **Connectivity:** Inbound from Internet (Port 80/443 only). Outbound to Internet.
    
*   **Zone B: Private / App VLAN (e.g., 10.0.2.x)**
    *   **Purpose:** Where your K8s Nodes live.
    *   **Components:** **K8s Masters**, **K8s Workers**, **Internal Services**.
    *   **Connectivity:** NO direct Inbound from Internet. Inbound ONLY from DMZ (Load Balancer). Outbound via NAT Gateway (for pulling Docker images).

*   **Zone C: Data VLAN (e.g., 10.0.3.x)**
    *   **Purpose:** Databases, Storage.
    *   **Components:** PostgreSQL, MinIO, NFS.
    *   **Connectivity:** Inbound ONLY from App VLAN. NO Internet access.

**How to Implement:**
1.  **MetalLB Config:** Configure MetalLB to issue IPs *only* from the **DMZ VLAN range**.
2.  **Firewall Rules:**
    *   Allow Internet -> DMZ VIPs (Port 443).
    *   Allow DMZ VIPs -> K8s Nodes (Port 30000-32767 or CNI ports).
    *   Block Internet -> K8s Nodes directly.

### 3. Summary of Answers

*   **Which IP to bind to DNS?** You bind the **External VIP** created by MetalLB (for Apps) or Kube-vip (for Control Plane). This IP floats between your nodes.
*   **How traffic flows without Nginx nodes?** MetalLB speaks directly to your router (Layer 2 ARP or BGP). Your router sends traffic directly to the K8s nodes, where the Ingress Controller (running as a Pod) takes over.
*   **Server Placement:** Put all K8s nodes in a **Private VLAN**. Use MetalLB to "project" a Public IP from a **Public/DMZ VLAN** range.

This architecture is cleaner, has fewer moving parts (no extra Nginx VMs to patch), and is standard practice for modern on-prem clusters.
