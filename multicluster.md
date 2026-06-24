# Multi-Cluster Addendum: Unified Policy Control Across Clusters

This document details the configuration requirements to extend the single-cluster policies to a multi-cluster Kubernetes topology.

---

## 📡 Topology Overview

A typical multi-cluster setup consists of:

1.  **Cluster West (Ingress Plane / Attacker and Victim):** Houses the public Gateway resource and external ingress traffic handlers.
2.  **Cluster East (Internal Plane / Protected Services):** Houses backend services that must not be exposed to the public internet directly.

The clusters are connected via **Cilium Cluster Mesh** or **Kgateway Multi-Cluster routing**.

For a complete architectural reference on configuring multi-cluster container connections and active threat containment, refer to the [CiliumCon NA 2025 Network Immune System Repository](https://github.com/g-greatdevaks/network-immune-system-ciliumcon).

---

## 🛠️ Step 1: Provisioning Local Multi-Cluster Kind Topology

To simulate two clusters connected over a shared bridge network locally, execute the following commands:

```bash
# 1. Create a custom docker bridge network (if not already present)
docker network create kind-multicluster --subnet=172.18.0.0/16 || true

# 2. Create Cluster West (NodePort / Ingress)
cat <<EOF | kind create cluster --name kcd-west --config -
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
networking:
  podSubnet: "10.244.0.0/16"
  serviceSubnet: "10.96.0.0/16"
nodes:
- role: control-plane
  image: kindest/node:v1.35.1
  extraPortMappings:
  - containerPort: 30080
    hostPort: 8081
    listenAddress: "127.0.0.1"
    protocol: TCP
EOF

# 3. Create Cluster East (Protected Core)
cat <<EOF | kind create cluster --name kcd-east --config -
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
networking:
  podSubnet: "10.245.0.0/16"
  serviceSubnet: "10.97.0.0/16"
nodes:
- role: control-plane
  image: kindest/node:v1.35.1
EOF
```

---

## 🔒 Step 2: Enforcing Cross-Cluster Unified Policy

Because both clusters run the Kubernetes Gateway API and Kyverno, the policies are applied uniformly to both:

### West Cluster (Ingress Control)

Apply the following policies to protect the public entry points:

- `require-corporate-tls-gateway`: Ensures that all external-facing Gateways use the audited wildcard certificates.
- `restrict-wildcard-hostnames`: Prevents developers from deploying routes that hijack the entire namespace or ingress class.

### East Cluster (Service Mesh / GAMMA Control)

Apply the following policies to protect internal communication:

- `inject-default-httproute-timeouts`: Injects timeouts automatically onto internal `HTTPRoutes` pointing to peer services in the mesh. This prevents thread pool exhaustion and hanging service calls during cross-cluster network lag.

---

## ⚡ Step 3: Verifying the Setup

Verify connection status across the cluster mesh by running:

```bash
# Query the cluster mesh status on the West cluster control plane
kubectl exec -it -n kube-system daemonset/cilium -- cilium-dbg status
```

This multi-cluster layout shows that policy definitions remain identical whether governing public ingress (North-South) or internal microservice traffic (East-West) across cluster boundaries.
