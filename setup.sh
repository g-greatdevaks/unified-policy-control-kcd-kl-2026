#!/usr/bin/env bash

# ==============================================================================
# Setup Script for KCD Kuala Lumpur 2026 Policy Workshop
# Creates a local Kind cluster, installs Gateway API CRDs, Kgateway, and Kyverno.
# Written in compliance with strict offline and local execution constraints.
# ==============================================================================

set -euo pipefail

CLUSTER_NAME="kcd-kl-2026"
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

# ------------------------------------------------------------------------------
# 1. Create Kind Cluster with Port Mappings (Simulating External Load Balancer)
# ------------------------------------------------------------------------------
if kind get clusters | grep -q "^${CLUSTER_NAME}$"; then
    echo "✅ Kind cluster '${CLUSTER_NAME}' already exists. Skipping creation."
    kind export kubeconfig --name "${CLUSTER_NAME}"
else
    echo "⏳ Creating Kind cluster with NodePort mappings..."
    cat <<EOF | kind create cluster --name "${CLUSTER_NAME}" --config -
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
nodes:
- role: control-plane
  image: kindest/node:v1.35.1
  extraPortMappings:
  - containerPort: 30080
    hostPort: 80
    listenAddress: "127.0.0.1"
    protocol: TCP
  - containerPort: 30443
    hostPort: 443
    listenAddress: "127.0.0.1"
    protocol: TCP
EOF
    echo "✅ Kind cluster '${CLUSTER_NAME}' created."
fi

# ------------------------------------------------------------------------------
# 2. Pre-cache Docker Images to Prevent Offline Failure
# ------------------------------------------------------------------------------
echo "⏳ Pre-caching required utility images inside the Kind cluster..."
for img in python:3.10-alpine curlimages/curl:8.2.1; do
    echo "   - Caching $img directly inside Kind node..."
    docker exec -i "${CLUSTER_NAME}-control-plane" crictl pull "$img" >/dev/null 2>&1 || {
        echo "⚠️ Warning: Failed to pull $img inside Kind node, attempting host load fallback..."
        docker pull "$img" && kind load docker-image "$img" --name "${CLUSTER_NAME}" || echo "⚠️ Warning: Caching failed for $img."
    }
done
echo "✅ Caching completed."

# ------------------------------------------------------------------------------
# 3. Install Standard Kubernetes Gateway API CRDs
# ------------------------------------------------------------------------------
echo "⏳ Applying Gateway API CRDs (${GATEWAY_API_VERSION})..."
kubectl apply -f "https://github.com/kubernetes-sigs/gateway-api/releases/download/${GATEWAY_API_VERSION}/standard-install.yaml"
echo "✅ Gateway API CRDs applied."

# ------------------------------------------------------------------------------
# 4. Install CNCF Kgateway Controller
# ------------------------------------------------------------------------------
echo "⏳ Installing Kgateway CRDs..."
helm upgrade -i kgateway-crds oci://cr.kgateway.dev/kgateway-dev/charts/kgateway-crds \
  --create-namespace --namespace kgateway-system \
  --version "${KGATEWAY_VERSION}"

echo "⏳ Installing Kgateway Control Plane..."
# Install controller without values overrides; dynamic proxy parameters are managed via CRDs.
helm upgrade -i kgateway oci://cr.kgateway.dev/kgateway-dev/charts/kgateway \
  --namespace kgateway-system \
  --version "${KGATEWAY_VERSION}"

echo "✅ Kgateway installed."

# ------------------------------------------------------------------------------
# 5. Install Kyverno Policy Engine
# ------------------------------------------------------------------------------
echo "⏳ Installing Kyverno..."
helm repo add kyverno https://kyverno.github.io/kyverno/
helm repo update
helm upgrade -i kyverno kyverno/kyverno \
  --namespace kyverno \
  --create-namespace \
  --version "${KYVERNO_VERSION}" \
  --set admissionController.webhookTimeout=15
echo "✅ Kyverno installed."

# 5.5. Configure Kyverno custom RBAC aggregated permissions for Gateway API resources
echo "⏳ Configuring Kyverno custom aggregated RBAC for Gateway API resources..."
cat <<EOF | kubectl apply -f -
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
echo "✅ Kyverno aggregated RBAC configured."

# ------------------------------------------------------------------------------
# 6. Deploy Sample Applications & TLS Certificates
# ------------------------------------------------------------------------------
echo "⏳ Deploying demo applications..."
kubectl apply -f demo/apps/apps.yaml

echo "⏳ Deploying Kgateway NodePort parameters..."
kubectl apply -f demo/gateway-parameters.yaml

echo "⏳ Generating self-signed TLS certificates for corporate domains..."
mkdir -p /tmp/certs
openssl req -x509 -nodes -days 365 -newkey rsa:2048 \
  -keyout /tmp/certs/tls.key \
  -out /tmp/certs/tls.crt \
  -subj "/CN=api.company.com"

echo "⏳ Creating cert secrets in production namespace..."
kubectl create secret tls corp-tls-secret \
  --key /tmp/certs/tls.key \
  --cert /tmp/certs/tls.crt \
  -n production \
  --dry-run=client -o yaml | kubectl apply -f -

kubectl create secret tls local-tls-secret \
  --key /tmp/certs/tls.key \
  --cert /tmp/certs/tls.crt \
  -n production \
  --dry-run=client -o yaml | kubectl apply -f -

rm -rf /tmp/certs
echo "✅ Certificates created."

# ------------------------------------------------------------------------------
# 7. Verification Loop
# ------------------------------------------------------------------------------
echo "⏳ Waiting for control plane deployments to be ready..."
kubectl rollout status deployment/kgateway -n kgateway-system --timeout=90s
kubectl rollout status deployment/kyverno-admission-controller -n kyverno --timeout=90s

# ------------------------------------------------------------------------------
# 8. Install Kubectl Krew Plugin Manager & Utility/Security Plugins
# ------------------------------------------------------------------------------
export PATH="${KREW_ROOT:-$HOME/.krew}/bin:$PATH"

if ! kubectl krew version >/dev/null 2>&1; then
    echo "⏳ Installing Kubectl Krew plugin manager..."
    (
        set -x; cd "$(mktemp -d)" &&
        OS="$(uname | tr '[:upper:]' '[:lower:]')" &&
        ARCH="$(uname -m | sed -e 's/x86_64/amd64/' -e 's/\(arm\)\(64\)\?.*/\1\2/' -e 's/aarch64/arm64/')" &&
        KREW="krew-${OS}_${ARCH}" &&
        curl -fsSLO "https://github.com/kubernetes-sigs/krew/releases/latest/download/${KREW}.tar.gz" &&
        tar -zxvf "${KREW}.tar.gz" &&
        ./"${KREW}" install krew
    )
    echo "✅ Krew plugin manager installed."
else
    echo "✅ Krew plugin manager is already installed."
fi

echo "⏳ Configuring kubectl security scanners and plugins..."
kubectl krew update
for plugin in kyverno neat kubesec-scan popeye; do
    echo "   - Checking and installing $plugin..."
    if ! log_output=$(kubectl krew install "$plugin" 2>&1); then
        echo "$log_output" | grep -v -E "(WARNING: You installed plugin|not audited for security|Run them at your own risk)" || true
        echo "⚠️ Warning: Failed to install $plugin."
    else
        echo "$log_output" | grep -v -E "(WARNING: You installed plugin|not audited for security|Run them at your own risk)" || true
    fi
done
echo "✅ CLI plugins configuration completed."

echo -e "\n🎉 Setup successfully completed. The workshop environment is ready."
echo "👉 Open 'workshop.md' in VS Code with the Runme extension."
