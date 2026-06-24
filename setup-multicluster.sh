#!/usr/bin/env bash

# ==============================================================================
# Multi-Cluster Setup Script for KCD Kuala Lumpur 2026 Policy Workshop
# Bootstraps two local Kind clusters with Gateway API, Kgateway, and Kyverno.
# ==============================================================================

set -euo pipefail

GATEWAY_API_VERSION="v1.5.1"
KGATEWAY_VERSION="v2.3.4"
KYVERNO_VERSION="3.8.1"

echo "⏳ Checking prerequisites..."
for cmd in docker kind kubectl helm openssl; do
    if ! command -v "$cmd" &> /dev/null; then
        echo "❌ Error: '$cmd' is not installed. Install it before running this script."
        exit 1
    fi
done
echo "✅ Prerequisites verified."

# 1. Clean Single Cluster to Free Resources
echo "⏳ Tearing down any active single-cluster workspace..."
kind delete cluster --name kcd-kl-2026 || true

# 2. Create docker bridge network
docker network create kind-multicluster --subnet=172.18.0.0/16 || true

# 3. Create clusters using standard Kind CNI
for cluster in kcd-west kcd-east; do
    if kind get clusters | grep -q "^${cluster}$"; then
        echo "✅ Kind cluster '${cluster}' already exists. Skipping creation."
    else
        echo "⏳ Creating cluster '${cluster}'..."
        if [ "$cluster" = "kcd-west" ]; then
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
        else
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
        fi
        echo "✅ Cluster '${cluster}' created."
    fi
done

# 4. Bootstrap each cluster context
for ctx in kind-kcd-west kind-kcd-east; do
    echo -e "\n⚙️ Bootstrapping context '${ctx}'..."
    
    # 4.1. Apply Gateway API CRDs
    echo "⏳ Applying Gateway API CRDs on ${ctx}..."
    kubectl --context "${ctx}" apply -f "https://github.com/kubernetes-sigs/gateway-api/releases/download/${GATEWAY_API_VERSION}/standard-install.yaml"
    
    # 4.2. Install Kgateway CRDs & Controller
    echo "⏳ Installing Kgateway CRDs on ${ctx}..."
    helm --kube-context "${ctx}" upgrade -i kgateway-crds oci://cr.kgateway.dev/kgateway-dev/charts/kgateway-crds \
      --create-namespace --namespace kgateway-system \
      --version "${KGATEWAY_VERSION}"
      
    echo "⏳ Installing Kgateway Controller on ${ctx}..."
    helm --kube-context "${ctx}" upgrade -i kgateway oci://cr.kgateway.dev/kgateway-dev/charts/kgateway \
      --namespace kgateway-system \
      --version "${KGATEWAY_VERSION}"
      
    # 4.3. Install Kyverno
    echo "⏳ Installing Kyverno on ${ctx}..."
    helm --kube-context "${ctx}" upgrade -i kyverno kyverno/kyverno \
      --namespace kyverno \
      --create-namespace \
      --version "${KYVERNO_VERSION}" \
      --set admissionController.webhookTimeout=15
      
    # 4.4. Configure Aggregated RBAC Role
    echo "⏳ Configuring Kyverno custom aggregated RBAC on ${ctx}..."
    cat <<EOF | kubectl --context "${ctx}" apply -f -
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRole
metadata:
  name: kyverno:gateway-api-aggregated
  labels:
    rbac.kyverno.io/aggregate-to-admission-controller: "true"
    rbac.kyverno.io/aggregate-to-background-controller: "true"
    rbac.kyverno.io/aggregate-to-reports-controller: "true"
rules:
  - apiGroups: ["gateway.networking.k8s.io"]
    resources: ["gatewayclasses", "gateways", "httproutes"]
    verbs: ["get", "list", "watch", "update", "patch"]
EOF

    # 4.5. Generate mock namespaces
    echo "⏳ Creating namespaces on ${ctx}..."
    kubectl --context "${ctx}" create namespace production --dry-run=client -o yaml | kubectl --context "${ctx}" apply -f -
    kubectl --context "${ctx}" create namespace development --dry-run=client -o yaml | kubectl --context "${ctx}" apply -f -
done

# 5. Generate and install self-signed certs specifically in production namespace on West cluster
echo "⏳ Generating self-signed TLS certificates for West Ingress..."
mkdir -p /tmp/certs-mc
openssl req -x509 -nodes -days 365 -newkey rsa:2048 \
  -keyout /tmp/certs-mc/tls.key \
  -out /tmp/certs-mc/tls.crt \
  -subj "/CN=api.company.com"

echo "⏳ Creating cert secrets in production namespace on West cluster..."
kubectl --context kind-kcd-west create secret tls corp-tls-secret \
  --key /tmp/certs-mc/tls.key \
  --cert /tmp/certs-mc/tls.crt \
  -n production \
  --dry-run=client -o yaml | kubectl --context kind-kcd-west apply -f -

kubectl --context kind-kcd-west create secret tls local-tls-secret \
  --key /tmp/certs-mc/tls.key \
  --cert /tmp/certs-mc/tls.crt \
  -n production \
  --dry-run=client -o yaml | kubectl --context kind-kcd-west apply -f -

rm -rf /tmp/certs-mc
echo "✅ West Ingress certificates created."

# 6. Retrieve East cluster IP and provision static Endpoints in West cluster for cross-cluster bridge
echo "⏳ Resolving Cluster East control plane IP address..."
EAST_IP=$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' kcd-east-control-plane)
echo "   - Resolved IP: ${EAST_IP}"

echo "⏳ Provisioning dynamic cross-cluster Endpoints bridge targeting kcd-east..."
cat <<EOF | kubectl --context kind-kcd-west apply -f -
apiVersion: v1
kind: Endpoints
metadata:
  name: east-payments-bridge
  namespace: production
subsets:
  - addresses:
      - ip: ${EAST_IP}
    ports:
      - name: http
        port: 32000
        protocol: TCP
EOF
echo "✅ Endpoints bridge created."

echo -e "\n🎉 Multi-cluster setup successfully completed. Both clusters are ready."
echo "👉 Open 'multicluster.md' to proceed."
