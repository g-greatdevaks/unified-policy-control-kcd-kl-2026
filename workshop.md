# Interactive Workshop Notebook: Unified Policy Control with Kyverno and Gateway API

This interactive notebook (runnable via [Runme](https://runme.dev/)) guides participants through demonstrating security vulnerabilities in decentralized Kubernetes Gateway API environments and mitigating them using [Kyverno](https://kyverno.io).

---

## 🛠️ Step 0: Cluster Verification and Setup

Before proceeding with the demos, verify that the bootstrap process completed successfully.

### Verify Cluster Status

Execute the following command to check that the [Kind](https://kind.sigs.k8s.io/) nodes are running:

```bash
kubectl get nodes
```

### Verify Controller Pods

Check that both [Kyverno](https://kyverno.io) and [Kgateway](https://kgateway.dev/) are running and healthy:

```bash
kubectl get pods -A | grep -E "kyverno|kgateway"
```

### Verify Demo Application Deployments

Verify that the target applications are deployed:

```bash
kubectl get pods -n production
kubectl get pods -n development
```

---

## 🔒 Demo 1: Ingress Gateway TLS Compliance and The Admission Gap

### The Problem (The Break)

Platform security rules mandate that all public-facing HTTPS listeners must use the official, audited corporate wildcard certificate secret (`corp-tls-secret`).

However, a DevOps engineer accidentally deploys a Gateway that references a weak self-signed certificate (`local-tls-secret`).

Apply the insecure Gateway manifest:

```bash
kubectl apply -f demo/gateway-insecure.yaml
```

Check the status to verify that the non-compliant Gateway has successfully deployed:

```bash
kubectl get gateways -n production
```

### The Solution (The Fix)

Apply the Kyverno validation policy to enforce corporate TLS certificates on all Gateways:

```bash
kubectl apply -f policies/require-corporate-tls-gateway.yaml
```

### The Admission Gap (Vulnerability Check)

Verify if the pre-existing insecure Gateway was deleted by Kyverno:

```bash
kubectl get gateways -n production
```

_Note: The insecure gateway remains active. Kyverno does not retroactively delete existing resources upon policy deployment._

To find this compliance violation, inspect the generated [PolicyReport](https://kyverno.io/docs/monitoring/policy-reports/):

```bash
kubectl get policyreports -n production
```

> [!IMPORTANT]
> **Production Best Practice: Audit-First Rollouts**
> Direct policy enforcement can cause unexpected application failures. In production, always deploy new policies with `validationFailureAction: Audit` first. This generates background `PolicyReport` objects for existing resources without blocking them. Once existing non-compliant assets are resolved by the app teams, update the policy to `Enforce` mode.

> [!TIP]
> **Production Certificate Lifecycle:**
> In production environments, certificates must not be generated manually or applied as static secrets. [cert-manager](https://cert-manager.io/) should be deployed to automate certificate requests, provisioning, and automatic rotation via a trusted Certificate Authority (e.g. Let's Encrypt or Vault).

### Verifying Policy Enforcement

Delete the insecure Gateway first to clear the pre-existing state, then attempt to recreate it to trigger admission control:

```bash
kubectl delete -f demo/gateway-insecure.yaml
kubectl apply -f demo/gateway-insecure.yaml
```

_Expected output: The API server rejects the creation request with a validation error stating it must reference 'corp-tls-secret'._

Now deploy the compliant Gateway manifest:

```bash
kubectl apply -f demo/gateway-secure.yaml
```

Verify that the secure Gateway is ready:

```bash
kubectl get gateways -n production
```

Verify policy status

```bash
kubectl get policyreports -n production
```

---

## 🔀 Demo 2: Wildcard Hostname Hijacking (North-South Traffic)

### The Problem (The Break)

In a decentralized Gateway API model, application teams own their `HTTPRoute` resources.

A production team deploys a legitimate route for `payments.api.company.com`:

```bash
kubectl apply -f demo/route-normal.yaml
```

Test that traffic successfully routes to the Payments service (mocked to return `Payments Service [Production Namespace]`):

```bash
curl -s -H "Host: payments.api.company.com" http://localhost/
# curl -s -H "Host: checkout.api.company.com" http://localhost/
```

Now, a developer in the `development` namespace unintentionally deploys a wildcard route `*.api.company.com` pointing to a test service:

```bash
kubectl apply -f demo/route-hijacker.yaml
```

Test a new corporate endpoint (e.g. checkout.api.company.com) that should be protected:

```bash
curl -s -H "Host: checkout.api.company.com" http://localhost/
```

_Expected output: The request returns "HIJACKED! Traffic routed to Attacker Service", showing that the wildcard route hijacked routing for the corporate subdomain._

### The Solution (The Fix)

Apply the Kyverno validation policy to block wildcard hostnames in `HTTPRoutes`:

```bash
kubectl apply -f policies/restrict-wildcard-hostnames.yaml
```

Delete the offending wildcard route:

```bash
kubectl delete -f demo/route-hijacker.yaml
```

Attempt to deploy the wildcard route again:

```bash
kubectl apply -f demo/route-hijacker.yaml
```

_Expected output: Kyverno blocks the admission request, outputting a validation error stating wildcards are prohibited._

### Test Case: Bypassing via Empty Hostnames (Loophole Mitigation)

Developers may attempt to bypass wildcard checks by omitting the `hostnames` field entirely, which makes the route implicitly match all hosts (acting as a global wildcard).

Attempt to deploy a route that omits the hostnames field:

```bash
cat <<EOF | kubectl apply -f -
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: implicit-wildcard-route
  namespace: development
spec:
  parentRefs:
  - name: external-gateway
    namespace: production
  rules:
  - backendRefs:
    - name: hijacker-svc
      port: 80
EOF
```

_Expected output: Kyverno blocks the admission request with a validation error stating that leaving hostnames empty is prohibited._

> [!WARNING]
> **Production Best Practice: Control Plane Namespaces Exclusions**
> When deploying global ClusterPolicies in production, exclude system namespaces (e.g., `kube-system`, `kyverno`, `kgateway-system`) from validation. If a system-level operator attempts to generate an internal route or service containing wildcards or missing parameters, Kyverno will block it, potentially causing cluster-wide instability.

> [!NOTE]
> **Shift-Left Policy Testing:**
> To prevent developer friction, run validation checks before cluster admission. Implement **`kyverno CLI`** (`kyverno test`) validation tests inside CI/CD pull request pipelines. This catches policy violations in developer configurations before they are applied to Git or the live API server.

Verify that the legitimate Payments route is restored and secure:

```bash
curl -s -H "Host: payments.api.company.com" http://localhost/
```

---

## ⚡ Demo 3: Auto-Injecting Resiliency (Mutation)

### The Problem (The Break)

Cascading service failures are often caused by missing timeout configurations. A developer deploys a route pointing to a slow backend service without specifying any timeouts:

```bash
kubectl apply -f demo/route-no-timeout.yaml
```

The slow backend is configured to delay responses by 30 seconds. Trigger a request to this endpoint:

```bash
curl -i -H "Host: slow.api.company.com" http://localhost/
```

_Expected output: The connection is terminated after 15 seconds due to Envoy's internal default timeout, returning a 504 Gateway Timeout._

### The Solution (The Fix)

Apply the Kyverno mutating policy to inject default timeouts of 5 seconds:

```bash
kubectl apply -f policies/inject-default-httproute-timeouts.yaml
```

Delete the existing route to force a re-admission mutation check:

```bash
kubectl delete -f demo/route-no-timeout.yaml
```

Reapply the route:

```bash
kubectl apply -f demo/route-no-timeout.yaml
```

Inspect the live manifest to confirm that the `timeouts` block was mutated and injected by Kyverno:

```bash
kubectl get httproute slow-route -n production -o yaml
```

_Note: Look for `timeouts.request: 5s` inside the spec._

> [!IMPORTANT]
> **Production Best Practice: Webhook Availability**
> Mutating webhooks are in the critical deployment path. If Kyverno goes offline or encounters high latency, the cluster cannot process new workloads. In production, run at least **3 replicas** of the Kyverno admission controller, assign them the `system-cluster-critical` priority class, and configure pod anti-affinity to ensure high availability.

Test the connection again:

```bash
curl -i -H "Host: slow.api.company.com" http://localhost/
```

_Expected output: The connection is terminated after exactly 5 seconds by the Gateway (compared to the 15-second baseline before the policy), protecting system resources._

> [!NOTE]
> **Why Mutate timeouts if Envoy has a Default Fallback?**
> While Envoy-based controllers (like Kgateway) default to a 15-second timeout if none is declared, relying on default proxy fallbacks is a risk:
>
> 1. **Provider Drift:** Different ingress controllers default to different limits (e.g. Nginx defaults to 60s, Traefik defaults to infinite/no timeout). Explicit injection ensures vendor-agnostic resilience.
> 2. **SLO Control:** Enables platform teams to enforce company-standard fail-fast limits (e.g. 5s) automatically.
> 3. **Declarative Auditing:** Mutation writes the timeout directly into the `HTTPRoute` spec, making it visible during audits (via `kubectl get httproute -o yaml`).

---

## 🌐 Demo 4: [GAMMA](https://gateway-api.sigs.k8s.io/docs/mesh/gamma/) Mesh Internal Guardrails (East-West Traffic)

### The Concept

The [GAMMA](https://gateway-api.sigs.k8s.io/docs/mesh/gamma/) initiative extends the Kubernetes Gateway API specification to service mesh environments. It allows internal service-to-service routing by binding an `HTTPRoute` directly to a target `Service` (via its `parentRef`) rather than to an external `Gateway`.

Because the API is unified, **the exact same Kyverno policies written for North-South automatically protect East-West (mesh) traffic as well.**

### The Verification

Create a GAMMA route inside the cluster that attempts to use a wildcard hostname or lacks timeouts.

Apply an internal route that violates the wildcard hostname policy:

```bash
cat <<EOF | kubectl apply -f -
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: internal-wildcard-route
  namespace: production
spec:
  parentRefs:
  - group: ""
    kind: Service
    name: payments-svc
    namespace: production
  hostnames:
  - "*.api.company.com"
  rules:
  - backendRefs:
    - name: hijacker-svc
      namespace: development
      port: 80
EOF
```

_Expected output: Kyverno blocks the request instantly, using the same "restrict-wildcard-hostnames" policy applied in Demo 2._

Apply an internal route without timeouts:

```bash
cat <<EOF | kubectl apply -f -
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: internal-resilient-route
  namespace: production
spec:
  parentRefs:
  - group: ""
    kind: Service
    name: slow-svc
    namespace: production
  rules:
  - backendRefs:
    - name: slow-svc
      port: 80
EOF
```

Inspect the internal route to confirm the timeout mutation was applied:

```bash
kubectl get httproute internal-resilient-route -n production -o yaml
```

_Expected output: The `timeouts.request: 15s` block is injected automatically, protecting internal mesh routing._

> [!NOTE]
> **GAMMA Production Policy Architecture:**
> Using a single unified API (`HTTPRoute`) simplifies governance. Platform teams write a policy once (e.g., mandating timeouts) and it automatically enforces resiliency boundary lines for external internet traffic (North-South) and internal pod-to-pod mesh traffic (East-West) consistently.
