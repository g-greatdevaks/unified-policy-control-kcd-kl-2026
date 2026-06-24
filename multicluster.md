# Multi-Cluster Addendum: Unified Policy Control Across Clusters

This document details the configuration requirements to extend the single-cluster policies to a multi-cluster Kubernetes topology.

---

A typical multi-cluster setup consists of:

1. **Cluster West (Ingress Plane):** Houses the public Gateway resource and external ingress traffic handlers (mapped to hostPort `8081`).
2. **Cluster East (Internal Plane):** Houses secure backend services (`payments-svc` and `slow-svc`) that are not directly exposed to the public internet.

The clusters are connected at the routing layer using standard Gateway API components:

* **East Internal Gateway:** Exposes backend services to the internal Docker network on NodePort `32000`.
* **West External Gateway & Bridge:** Employs a Kubernetes **`ExternalName` Service** pointing to the East cluster Node IP (`kcd-east-control-plane`) to forward incoming public traffic (`payments.api.company.com` or `slow.api.company.com`) directly to the internal East Gateway.

---

## 🛠️ Step 1: Provisioning and Bootstrapping Local Multi-Cluster Environment

To automate provisioning the two Kind clusters (`kcd-west` and `kcd-east`) and bootstrapping them with Gateway API CRDs, the Kgateway controller, and Kyverno, execute the multi-cluster setup script:

```bash
chmod +x setup-multicluster.sh
./setup-multicluster.sh
```

This bootstrap script automates:

1. Tearing down the single-cluster environment (`kcd-kl-2026`).
2. Creating the Docker bridge network (`kind-multicluster`).
3. Launching `kcd-west` (ingress cluster) and `kcd-east` (internal plane cluster).
4. Applying Gateway API standard CRDs on both cluster contexts (`kind-kcd-west` and `kind-kcd-east`).
5. Deploying `kgateway` and `kyverno` (along with custom aggregated RBAC roles) onto both contexts.
6. Generating self-signed TLS certificates for the West Ingress routing.

---

## 🔒 Step 2: Enforcing Cross-Cluster Unified Policy

Apply the policies to the respective cluster contexts:

### West Cluster (Ingress Control)

Apply the ingress protection and resilience policies to the West cluster (ingress plane):

```bash
kubectl --context kind-kcd-west apply -f policies/require-corporate-tls-gateway.yaml
kubectl --context kind-kcd-west apply -f policies/restrict-wildcard-hostnames.yaml
kubectl --context kind-kcd-west apply -f policies/inject-default-httproute-timeouts.yaml
```

### East Cluster (Service Mesh / GAMMA Control)

Apply the resilience mutation policy to the East cluster (mesh plane):

```bash
kubectl --context kind-kcd-east apply -f policies/inject-default-httproute-timeouts.yaml
```

---

## ⚡ Step 3: Deploying Applications and Verifying Policy Enforcement

### 1. Bootstrap Demo Applications on Cluster East

Deploy the target application deployments (payments and slow services) inside the East cluster:

```bash
kubectl --context kind-kcd-east apply -f demo/apps/apps.yaml
```

### 2. Deploy Cross-Cluster Route Infrastructure

Deploy the internal routing configurations and gateways inside the East cluster:

```bash
kubectl --context kind-kcd-east apply -f demo/multicluster/east-backend.yaml
```

Deploy the public ingress gateways and ExternalName bridge configurations inside the West cluster:

```bash
kubectl --context kind-kcd-west apply -f demo/multicluster/west-ingress.yaml
```

### 3. Verify TLS Validation Policy (West Ingress Cluster)

Attempt to override the West cluster's Gateway to use a local self-signed certificate instead of the audited corporate certificate:

```bash
kubectl --context kind-kcd-west apply -f - <<EOF
apiVersion: gateway.networking.k8s.io/v1
kind: Gateway
metadata:
  name: external-gateway
  namespace: production
spec:
  gatewayClassName: kgateway
  infrastructure:
    parametersRef:
      group: gateway.kgateway.dev
      kind: GatewayParameters
      name: west-gateway-params
  listeners:
  - allowedRoutes:
      namespaces:
        from: All
    name: https-listener
    port: 443
    protocol: HTTPS
    tls:
      certificateRefs:
      - name: local-tls-secret # Non-compliant cert secret!
      mode: Terminate
EOF
```

_Expected output: The admission request is rejected by Kyverno with a validation error stating the gateway listener must reference 'corp-tls-secret'._

---

### 4. Verify Resilience Timeout Mutation (West Ingress Cluster)

During multi-cluster operations, network latency or backend cluster failures can cause connections to hang. We check that our mutation policy automatically injected the `5s` timeout into the cross-cluster route on the West Ingress:

```bash
kubectl --context kind-kcd-west get httproute slow-west-route -n production -o yaml
```

Inspect the returned spec rules. You will see that Kyverno automatically mutated the rule to inject the request timeout:

```yaml
spec:
  rules:
  - backendRefs:
    - name: east-payments-bridge
      port: 32000
    timeouts:
      request: 5s # <-- Mutated and injected by Kyverno!
```

Test the cross-cluster connection path by sending a request to the public-facing endpoint on the West Ingress (NodePort `8081` mapping to HTTPS `443` port):

```bash
curl -k -i -H "Host: slow.api.company.com" https://localhost:8081/
```

_Expected output: The request is terminated after exactly 5 seconds, returning an `HTTP/1.1 504 Gateway Timeout` from the West cluster Gateway. This demonstrates that the Ingress plane successfully protects its thread pool and client connection capacity from the slow upstream backend cluster (`kcd-east`)._

> [!NOTE]
> **Cross-Cluster Policy Enforcement Architecture**
> By utilizing Kyverno, the platform team enforces compliance across cluster boundaries without managing separate policy specifications:
>
> 1. **Ingress Protection (West Cluster):** Kyverno evaluates the public entry points on `kcd-west`. It blocks wildcard DNS routing, validates corporate certificates, and mutates the cross-cluster routing definition to inject a `5s` fail-fast threshold. This protects the ingress gateway thread pool from upstream failures in remote clusters.
> 2. **Mesh Resilience (East Cluster):** Kyverno enforces internal policies (like timeouts) directly on the local backend service routes in `kcd-east`.
> 3. **Declarative Consistency:** Since policies are Kubernetes-native objects (`ClusterPolicy`), the same policy files are deployed across all clusters in the fleet via GitOps, maintaining uniform governance automatically.

---

## 🧹 Step 4: Teardown Multi-Cluster Topology

Tear down the multi-cluster topology to clean up host resources:

```bash
kind delete cluster --name kcd-west
kind delete cluster --name kcd-east
```
