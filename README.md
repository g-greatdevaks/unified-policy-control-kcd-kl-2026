# Unified Policy for North-South and East-West Traffic with Kyverno and Gateway API

<div align="center">
  <img src="unified-policy-for-north-south-east-west-traffic_sachdeva-kotnala_1107556_banner.jpeg" alt="Workshop Banner" width="400" />
  <br /><br />
  <img src="https://img.shields.io/badge/Kyverno-3.8.1-blue?logo=kyverno&logoColor=white" alt="Kyverno Version" />
  <img src="https://img.shields.io/badge/Gateway%20API-v1.5.1-blue?logo=kubernetes&logoColor=white" alt="Gateway API Version" />
  <img src="https://img.shields.io/badge/Kgateway-v2.3.4-blue?logo=envoyproxy&logoColor=white" alt="Kgateway Version" />
  <img src="https://img.shields.io/badge/Kind-v0.32.0-blue?logo=kubernetes&logoColor=white" alt="Kind Version" />
  <img src="https://img.shields.io/badge/License-Apache%202.0-green" alt="License" />
</div>

This repository contains the materials and codebase for the KCD Kuala Lumpur 2026 workshop. The workshop demonstrates how platform teams can secure decentralized Kubernetes traffic routing using [Kyverno](https://kyverno.io) and the [Kubernetes Gateway API](https://gateway-api.sigs.k8s.io).

---

## 🎯 Core Objectives

This workshop is designed to demonstrate the operational balance between developer velocity and network security governance. It provides examples of traffic policy design patterns for platform engineers, application developers, and open-source tool maintainers:

- **Enable Guardrailed Ingress Self-Service:** Enable application teams to manage their own routing logic (`HTTPRoutes`) independently while enforcing platform safety boundaries.
- **Automate Compliance Validation:** Enforce compliance rules (such as corporate TLS certificates and hostname validation) at the admission controller gate.
- **Configure Network Resiliency Rules:** Leverage mutation policies to insert timeouts into developer-configured routes, preventing connection hanging and thread pool exhaustion.
- **Consolidate Traffic Policy Governance:** Apply identical policy definitions to both public ingress (North-South) and internal service mesh (East-West/GAMMA) traffic paths by leveraging the role-oriented design of the Gateway API.

---

## 📅 Workshop Agenda (30 Minutes)

| Time              | Phase                     | Focus                            | Hands-on Activity                                                                      |
| :---------------- | :------------------------ | :------------------------------- | :------------------------------------------------------------------------------------- |
| **00:00 - 00:05** | Bootstrap and Preparation | Environment Initialization       | Execute `setup.sh` to build the Kind cluster and deploy Kgateway/Kyverno               |
| **00:05 - 00:12** | Ingress TLS Compliance    | Demo 1: TLS Validation and Audit | Apply insecure Gateway, observe the Admission Gap via PolicyReports, and remediate     |
| **00:12 - 00:18** | Ingress Domain Protection | Demo 2: Hostname Hijacking       | Deploy wildcard routes, trigger traffic hijacking, and deploy policy to block          |
| **00:18 - 00:24** | Resilience Mutation       | Demo 3: Auto-Injecting Timeouts  | Deploy route without timeouts, trigger hanging connections, and deploy mutation policy |
| **00:24 - 00:28** | East-West Governance      | Demo 4: GAMMA Service Mesh       | Apply the same validation and mutation rules to internal service mesh traffic          |
| **00:28 - 00:30** | Cleanup and QA            | Cluster Teardown                 | Run `cleanup.sh` and Q&A                                                               |

---

## 📖 Tech Stack Primer

This section outlines the foundational concepts of the tools utilized in this workshop for participants of all experience levels:

### ☸️ Kubernetes Gateway API

The [Kubernetes Gateway API](https://gateway-api.sigs.k8s.io) is an open-source, standard collection of resources standardizing service networking in Kubernetes. It defines only the resources (the specification) using a role-oriented schema:

- **[GatewayClass](https://gateway-api.sigs.k8s.io/reference/api-types/gatewayclass/):** Defines the controller implementation template (managed by infrastructure providers).
- **[Gateway](https://gateway-api.sigs.k8s.io/reference/api-types/gateway/):** Defines the ports, protocols, TLS configurations, and entry points (managed by platform teams).
- **[HTTPRoute](https://gateway-api.sigs.k8s.io/reference/api-types/httproute/):** Defines host matching rules and target backend services (managed by application developers).

To route actual network traffic, the cluster requires a **Gateway Controller** that implements the specification. In this workshop, the CNCF-incubating **[kgateway](https://kgateway.dev/)** (formerly Gloo Gateway) controller is used, which watches these Gateway API resources and translates them into configurations for underlying Envoy proxy instances.

> [!NOTE]
> **Controller Alternatives:** Other industry-standard implementations of the Gateway API specification include **[Envoy Gateway](https://gateway.envoyproxy.io/)** (the official Envoy sub-project), **[Cilium Service Mesh](https://cilium.io/use-cases/service-mesh/)**, **[Kong Ingress Controller](https://konghq.com/products/kong-ingress-controller)**, **[Emissary-Ingress (Ambassador)](https://github.com/emissary-ingress/emissary)**, **[Traefik](https://doc.traefik.io/traefik/providers/kubernetes-gateway/)**, and **[Istio Gateway](https://istio.io/latest/docs/tasks/traffic-management/ingress/gateway-api/)**.

### 🛡️ Kyverno

[Kyverno](https://kyverno.io) is a Policy-as-Code engine built specifically for Kubernetes. Unlike other policy engines that require custom programming languages, Kyverno policies are written as standard Kubernetes manifests (YAML). Kyverno intercepts requests at the admission control gate to perform three primary actions:

- **Validate:** Evaluates resource schemas and values against compliance rules, rejecting non-compliant resources.
- **Mutate:** Intercepts and modifies resources during creation to enforce defaults (such as timeouts or labels).
- **Generate:** Creates auxiliary resources automatically based on triggers (such as namespace initialization).

> [!NOTE]
> **Policy Engine and Runtime Security Alternatives:** While this workshop uses **Kyverno** for Kubernetes-native admission validation and configuration mutations, alternative admission policy engines include **[Open Policy Agent (OPA)](https://www.openpolicyagent.org/)** with **[Gatekeeper](https://open-policy-agent.github.io/gatekeeper/website/)** (using the Rego language) or Kubernetes **[Validating Admission Policies](https://kubernetes.io/docs/reference/access-authn-authz/validating-admission-policy/)** (natively supported in Kubernetes 1.30+). For **runtime auditing and security threat detection** (monitoring container behaviors after they are running in the cluster), tools like **[Falco](https://falco.org/)** and **[Cilium Tetragon](https://tetragon.cilium.io/)** are industry-standard solutions.

### 🌐 The GAMMA Initiative

The [GAMMA](https://gateway-api.sigs.k8s.io/docs/mesh/gamma/) (Gateway API for Mesh Management and Administration) initiative is a workgroup within the Gateway API project standardizing service-to-service routing (East-West traffic) inside a service mesh.
GAMMA enables teams to reuse the same `HTTPRoute` resource for mesh traffic by attaching its `parentRef` directly to a local Kubernetes `Service` resource rather than to an external `Gateway`.

---

## ⚖️ Ingress Agility vs. Cluster Governance

### Centralized Ingress Management

Traditional Kubernetes traffic routing relied on the [Ingress](https://kubernetes.io/docs/concepts/services-networking/ingress/) resource. The platform team fully owned both the Ingress controller and the Ingress manifests. While secure, this centralized control meant that all changes were coordinated through a single operational pipeline, which could increase the time required to deploy routing updates.

### Decentralized Gateway API Operations

The [Kubernetes Gateway API](https://gateway-api.sigs.k8s.io) replaces Ingress with a role-oriented, **decentralized routing model**.

Unlike the monolithic Ingress model where a single resource contains all host and backend mappings, the Gateway API splits routing configurations into separate, independent resources that align with organizational roles:

- **Platform Infrastructure Teams (Centralized Infrastructure):** Configure and provision the physical ingress controllers and entry points by deploying [GatewayClass](https://gateway-api.sigs.k8s.io/reference/api-types/gatewayclass/) and [Gateway](https://gateway-api.sigs.k8s.io/reference/api-types/gateway/) resources. They define the listeners, ports, and allowed namespaces.
- **Application Development Teams (Decentralized Self-Service):** Manage their own application routing independently by deploying [HTTPRoute](https://gateway-api.sigs.k8s.io/reference/api-types/httproute/) resources inside their own application namespaces. They attach these routes to the platform's shared Gateways without needing administrative access or manual approvals.

This **decentralization** enables self-service speed and agility, allowing application teams to release updates and expose APIs independently.

### The Risk: Unguardrailed Traffic Self-Service

Operating traffic routing in a decentralized model shifts configuration responsibility across multiple namespaces. Without automated validation, this increase in configuration entry points can lead to misconfigurations:

- **Domain Hijacking:** A developer might attach an `HTTPRoute` with a wildcard hostname (`*`) that intercepts traffic intended for other services.
- **Exposure of Internal Services:** A route might be incorrectly mapped to a public Gateway instead of an internal service mesh.
- **Cascading Failures:** Developers often omit request timeouts, exposing the ingress gateway to thread and connection pool exhaustion when backend services slow down.

[Kyverno](https://kyverno.io) validates these resources at admission time, allowing platform teams to define and enforce organizational security, compliance, and resilience rules automatically.

---

## 📐 Architectural Topology

### 1. North-South Ingress Protection (External Ingress)

This diagram illustrates the external traffic path. The platform team deploys a Gateway listener, application teams bind routes self-service, and Kyverno intercepts the route generation to block hijacking wildcards.

```mermaid
graph TD
    %% Roles
    subgraph Platform Namespace [Namespace: production]
        GW[Gateway: external-gateway]
    end
    subgraph Dev Namespace [Namespace: development]
        RT2[HTTPRoute: wildcard-hijack-route]
    end
    subgraph Prod Namespace [Namespace: production]
        RT1[HTTPRoute: payments-route]
    end

    %% Ingress Traffic
    Client([External Client]) -->|Port 80/443| GW
    GW -->|Route Selection| RT1
    GW -.->|Attempted Hijack| RT2

    RT1 -->|Allowed by Policy| Svc1[payments-svc]
    RT2 -.->|Blocked by Kyverno Policy| Svc2[hijacker-svc]

    %% Policy Admission Control
    subgraph Admission Controller
        Policy{Kyverno Engine}
    end
    kubectl[kubectl apply] --> Policy
    Policy -->|Inspect and Admit| RT1
    Policy --x|Intercept and Reject| RT2
```

### 2. East-West Mesh Protection (GAMMA Service Mesh)

This diagram illustrates internal service-to-service communication. By standardizing internal mesh traffic on Gateway API `HTTPRoute` bindings, the exact same Kyverno policies automatically govern the service mesh.

```mermaid
graph LR
    subgraph Protected Service Mesh Namespace [Namespace: production]
        frontend[frontend pod] -->|Internal Request| Service[Service: slow-svc]
        HTTPRoute[HTTPRoute: internal-resilient-route] -.->|Binds to parentRef| Service
        Service -->|Mutated Timeout| backend[slow-svc pod]
    end

    subgraph Policy Engine Namespace
        Kyverno{Kyverno Engine}
    end
    kubectl[kubectl apply] --> Kyverno
    Kyverno -->|Auto-Inject Timeout Mutation| HTTPRoute
```

---

## 🛠️ Prerequisites, Version Matrix, and Setup Paths

This section details the system requirements, version matrices, and execution paths.

### 🚀 Setup Path Options

The workshop environment can be bootstrapped using one of two methods:

#### Path A: Isolated Dev Container Sandbox (Recommended)

This path runs the entire environment (Kind, Kubectl, Helm, Runme, and Kyverno) inside a containerized workspace. It does not install files or modify settings on the host workstation.

- **Requirements:**

   - Docker Desktop or Docker Engine running on the host system.
   - VS Code with the [Dev Containers Extension](https://marketplace.visualstudio.com/items?itemName=ms-vscode-remote.remote-containers) installed.

- **Instructions:**

1. Open this repository folder in VS Code.
2. Click the notification **"Reopen in Container"** when prompted, or open the Command Palette (`Ctrl+Shift+P` / `Cmd+Shift+P`) and execute: `Dev Containers: Reopen in Container`.
3. Once initialized inside the Dev Container, run the bootstrap command directly from this notebook:

```bash
make bootstrap
```

4. Proceed directly to the **Runme Extension Setup and Execution** section.

#### Path B: Local Workstation Installation

This path installs all binary dependencies directly onto the host system.

- **Requirements:** Follow the installation script instructions for macOS, Linux, or Windows detailed below.

---

### 📋 Tool Version Matrix

| Tool / Resource             | Tested Version   | Minimum Requirement | Purpose                                                                                                                                                                                                                       |
| :-------------------------- | :--------------- | :------------------ | :---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **Docker Engine**           | `29.6.0`         | `20.10.x`           | Local container runtime engine (Kind provider)                                                                                                                                                                                |
| **Kind**                    | `v0.32.0`        | `v0.31.0`           | Kubernetes cluster emulator with NodePort forwarding support. Alternatives: [Minikube](https://minikube.sigs.k8s.io/), [K3s](https://k3s.io/), [MicroK8s](https://microk8s.io/), [Colima](https://github.com/abiosoft/colima) |
| **Kubectl**                 | `v1.36.2`        | `v1.32.0`           | Kubernetes command-line client CLI                                                                                                                                                                                            |
| **Kubernetes API (Server)** | `v1.35.1` (Kind) | `v1.33.0`           | Base container orchestration API                                                                                                                                                                                              |
| **Kubernetes Gateway API**  | `v1.5.1`         | `v1.1.0`            | Routing API resource specifications                                                                                                                                                                                           |
| **Kgateway**                | `v2.3.4`         | `v2.3.0`            | Envoy proxy traffic gateway API controller                                                                                                                                                                                    |
| **Kyverno (Helm Chart)**    | `3.8.1` (v1.18.1)| `3.8.0` (v1.18.0)   | Cluster validation and mutation webhook engine (v1.18+ required for ValidatingPolicy/MutatingPolicy)                                                                                           |
| **Helm**                    | `v4.2.2`         | `v3.8.0`            | Deployment tool supporting OCI chart registries                                                                                                                                                                               |
| **OpenSSL**                 | `3.5.5`          | `1.1.1`             | Certificate generation engine                                                                                                                                                                                                 |
| **VS Code**                 | `1.85+`          | `1.80+`             | Workshop editor environment                                                                                                                                                                                                   |
| **Runme Extension**         | `v3.0+`          | `v2.0+`             | Interactive markdown notebook executor                                                                                                                                                                                        |
| **Krew**                    | `v0.4.4`         | `v0.4.0`            | Kubernetes CLI plugin manager                                                                                                                                                                                                 |
| **Kyverno CLI**             | `v1.18.1`        | `v1.18.0`           | Offline Kyverno policy schema validator                                                                                                                                                                                       |

### 🔗 Dependency Tree

- **Docker Engine:** (Upstream dependency for Kind. Must be configured and running with at least 4GB of RAM).
- **Kind:** (Downstream dependency for Docker. Upstream dependency for the Kubernetes API cluster).
- **Kubernetes Gateway API CRDs:** (Upstream dependency for Kgateway. Must be deployed before gateway pods start).
- **Kgateway Controller:** (Downstream dependency for Gateway API CRDs. Orchestrates Envoy proxy instances).
- **Kyverno Controller:** (Downstream dependency for Kubernetes Webhooks. Validates and mutates resources during admission).
- **VS Code + Runme:** (Downstream dependency for executing the interactive workshop notebook).

---

### 💻 Local Workstation Installation Instructions

#### macOS Installation

Install the required tools using Homebrew:

```bash
brew install docker kind kubectl kubernetes-helm openssl

# Install VS Code and the Runme extension
brew install --cask visual-studio-code
code --install-extension stateful.runme
```

#### Linux Installation (Ubuntu/Debian)

Install Docker using the official repository, then run:

```bash
# Install Kind, Kubectl, Helm, and OpenSSL
sudo apt-get update && sudo apt-get install -y curl openssl

# Install kubectl
curl -LO "https://dl.k8s.io/release/$(curl -L -s https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl"
sudo install -o root -g root -m 0755 kubectl /usr/local/bin/kubectl

# Install Kind
curl -Lo ./kind https://kind.sigs.k8s.io/dl/v0.32.0/kind-linux-amd64
chmod +x ./kind
sudo mv ./kind /usr/local/bin/kind

# Install Helm
curl https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash

# Install VS Code and the Runme extension
sudo apt-get install -y code || echo "Install VS Code manually from https://code.visualstudio.com/"
code --install-extension stateful.runme
```

#### Windows Installation

Install the required tools using Chocolatey:

```powershell
choco install docker-desktop kind kubernetes-cli kubernetes-helm openssl vscode

# Install the Runme extension
code --install-extension stateful.runme
```

---

### 📓 Runme Extension Setup and Execution

VS Code opens standard Markdown (`.md`) files as plain text. To run `workshop.md` in interactive notebook mode:

1. Open **VS Code**.
2. Open the cloned repository folder in VS Code.
3. Open **`workshop.md`**.
4. Click the **"Open with Runme"** button located at the top-right corner of the editor tab, or right-click `workshop.md` in the explorer and select **"Open With..."** -> **"Runme Markdown Notebook"**.
5. Once opened, execute the code cells sequentially by clicking the **"Run"** icon on the left side of each block.

---

## 📂 Repository Layout and File Mapping

This repository is structured as a self-contained, automated hands-on environment. The role of each core directory and configuration file is outlined below:

- **[`policies/`](policies/)**: Contains the Kyverno Policy-as-Code manifests (using the new v1.18+ `ValidatingPolicy` and `MutatingPolicy` kinds):

   - [`restrict-wildcard-hostnames.yaml`](policies/restrict-wildcard-hostnames.yaml): `ValidatingPolicy` that blocks wildcard hostnames (`*`) and prevents policy bypasses via empty hostname listings.
   - [`require-corporate-tls-gateway.yaml`](policies/require-corporate-tls-gateway.yaml): `ValidatingPolicy` that verifies that public-facing HTTPS listeners reference corporate-authorized wildcard TLS secrets.
   - [`inject-default-httproute-timeouts.yaml`](policies/inject-default-httproute-timeouts.yaml): `MutatingPolicy` that automatically mutates `HTTPRoute` resources to inject default timeouts if omitted.

- **[`demo/`](demo/)**: Houses the target application deployments and test gateway/route manifests:

   - [`apps/apps.yaml`](demo/apps/apps.yaml): Deploys the mock microservices (payments, slow-svc, and hijacker-svc) hardened with container-level security contexts.
   - [`gateway-parameters.yaml`](demo/gateway-parameters.yaml): Overrides Kgateway service configurations to configure static local NodePorts (`30080`/`30443`).
   - [`gateway-insecure.yaml`](demo/gateway-insecure.yaml) / [`gateway-secure.yaml`](demo/gateway-secure.yaml): Represents non-compliant and compliant gateway configurations referencing the NodePort parameter settings.
   - [`route-normal.yaml`](demo/route-normal.yaml) / [`route-hijacker.yaml`](demo/route-hijacker.yaml) / [`route-no-timeout.yaml`](demo/route-no-timeout.yaml): Traffic routing definitions to test different policy rules.

- **[`setup.sh`](setup.sh)**: Cluster bootstrap script. Automates Kind cluster provisioning, NodePort overrides, OpenSSL certificate generation, and installs Kgateway and Kyverno.
- **[`cleanup.sh`](cleanup.sh)**: Cleans up the Kind cluster and host Docker networking.
- **[`Makefile`](Makefile)**: Task runner automating bootstrap, teardown, and dry-run syntax validations.
- **[`workshop.md`](workshop.md)**: The interactive lab playbook designed for Runme.
- **[`multicluster.md`](multicluster.md)**: Advanced topology guide extending policy boundaries to connected clusters.
- **[`LICENSE`](LICENSE)**: Standard Apache License 2.0.
- **[`CONTRIBUTING.md`](CONTRIBUTING.md)**: Guidelines explaining how to submit issues or pull requests.
- **[`.devcontainer/`](.devcontainer/)**: Configuration folder provisioning the cloud Codespaces / devcontainer workspace environment.

---

## 🔌 Local Ingress Simulation: Bypassing External Load Balancers

In cloud environments, an API Gateway controller provisions an external load balancer. To simulate this locally without the complexity of configuring MetalLB, this workshop configures **Kind Extra Port Mappings** inside `setup.sh`:

1. The local workstation ports `80` and `443` are forwarded to the Kind control plane node on ports `30080` and `30443`.
2. Kgateway (Envoy Proxy) is exposed via a Kubernetes `NodePort` service mapping:

   - Port `80` (External) -> NodePort `30080` -> Envoy HTTP Port
   - Port `443` (External) -> NodePort `30443` -> Envoy HTTPS Port

3. Testing traffic is simulated locally by running `curl` commands directly against `http://localhost/` or `https://localhost/` while sending custom `Host` headers.

---

## 🚀 Interactive Execution Playbook

### 1. Bootstrap the Environment

Initialize the local Kind cluster and install Kgateway, Kyverno, sample applications, and certificates by running the setup script:

```bash
./setup.sh
```

### 2. Run the Interactive Lab

Open [workshop.md](workshop.md) using VS Code and the **Runme** extension. Execute the commands sequentially to run through:

- **Demo 1:** Enforcing HTTPS corporate TLS compliance and analyzing the admission gap with `PolicyReports`.
- **Demo 2:** Simulating domain takeover/wildcard hijacking and blocking it.
- **Demo 3:** Simulating connection exhaustion and automatically injecting request timeouts.
- **Demo 4:** Extending the same validation and mutation rules to East-West traffic using [GAMMA](https://gateway-api.sigs.k8s.io/docs/mesh/gamma/).
- **Multi-Cluster Advanced Addendum:** Take the policy framework to the next level by routing and securing multi-cluster networks. Refer to [multicluster.md](multicluster.md) for the multi-cluster simulation.

### 3. Static Code Validation and Linting (Optional)

The repository contains automated tasks to validate configurations, manage plugins, and run style lints:

- **Install Kubectl Plugins:** Setup the Krew plugin manager and install the `kyverno` and `neat` CLI plugins:

```bash
make krew-setup
```

- **Validate Policy Schemas Offline:** Use the Kyverno CLI to validate the syntax of all policies in the `policies/` directory without applying them to a live cluster:

```bash
make test-policies
```

- **Run Pre-Commit Hooks Manually:** Run formatting, trailing whitespace fixes, and secrets scans on all files:

```bash
make run-pre-commit
```

- **Validate Manifests via API Server Dry-Run:** Perform client-side dry-run validation checks on all manifests in the cluster:

```bash
make validate
```

### 4. Teardown the Lab

Delete the Kind cluster and clean up all local Docker configurations by running:

```bash
make teardown
```

---

## 🧠 Key Takeaways

- __The Admission Gap:__ Kubernetes admission webhooks evaluate _active requests_ (create, update, delete). Existing workloads are not retroactively modified upon policy deployment. Background audit scans and `PolicyReport` controllers are required for complete visibility.
- **Policy Automation in Distributed Ownership Models:** Distributing routing configuration to application namespaces reduces cross-team dependencies but shifts configuration governance. Automated policy validation provides a mechanism to verify configurations against compliance baselines at scale.
- **Unified Routing Schema Alignment:** Standardizing internal and external routing on the Gateway API `HTTPRoute` schema enables applying identical validation and mutation policies to both edge ingress and service mesh topologies (via the GAMMA specification).
- **Resource Hardening Boundaries:** Hardened configurations require setting runtime boundaries (read-only filesystems, dropping kernel capabilities, non-root user settings) and rejecting inputs that attempt to bypass policies via omitted fields (such as empty hostname blocks).

---

## ⚠️ Architectural Limitations and Trade-offs

This section outlines the operational trade-offs, limits, and mitigation strategies associated with the demonstrated technologies to provide a balanced overview for production planning:

### 1. Ingress Admission Latency

Operating Kyverno as a Validating/Mutating Webhook requires the Kubernetes API server to perform network round-trips to the Kyverno pods for every write transaction (create, update, delete) on targeted resources.

- **The Limit:** This HTTP call introduces admission latency (typically 50ms–200ms). Under high-velocity scaling (such as horizontal pod autoscaling), the webhook controller can become a bottleneck.
- **Mitigation Strategy:**
   - **Shift-Left CLI Testing:** Run validations in pull request pipelines using the [Kyverno CLI](https://kyverno.io/docs/kyverno-cli/) before resources reach the cluster, catching errors early and reducing runtime controller load.
   - **Tuning Webhook Replication:** Deploy Kyverno in a High Availability (HA) configuration. Refer to the [Kyverno Scaling and Performance Guide](https://kyverno.io/docs/installation/scaling/) for tuning instructions.

### 2. The Mutating Webhook Availability Dilemma

Mutating webhooks introduce operational dependency risk during controller down-times:

- **The Limit:** Setting the Webhook Configuration to `FailurePolicy: Fail` protects compliance but halts deployments if Kyverno is offline. Setting it to `FailurePolicy: Ignore` preserves uptime but bypasses mutations, introducing configuration drift.
- **Mitigation Strategy:**
   - **Customizing Webhook Scopes:** Use namespace selectors in Kyverno configs to limit webhook scope, bypassing core namespaces (like `kube-system`). Refer to the [Kyverno Webhook Customization Guide](https://kyverno.io/docs/installation/customization/).
   - **GitOps Linting Fallbacks:** Enforce default values using Helm templates or Kustomize defaults in Git repositories before deployment, treating the mutating webhook as a secondary safety net.

### 3. GAMMA Service Mesh Implementation Variance

While the GAMMA initiative standardizes service mesh routing using standard schemas, vendor implementation coverage varies:

- **The Limit:** Not all service mesh controllers support the complete GAMMA specification. Some meshes only support traffic splitting (routing), while lacking support for advanced capabilities like standard `BackendTLSPolicy` attachments. Cross-namespace routing boundaries also vary by mesh implementation.
- **Mitigation Strategy:**
   - **Verify Specification Compliance:** Cross-reference controller capabilities with the official [Gateway API Conformance Reports](https://gateway-api.sigs.k8s.io/implementations/conformance/).
   - **Vendor Custom Resources Fallbacks:** For unsupported standard specifications, fall back to vendor-specific policy configurations (e.g. Istio custom resources) while keeping the core routing standardized on `HTTPRoute`.

### 4. Background Compliance Window

Although background scans audit existing resources, Kyverno does not run background validation continuously due to CPU/memory considerations.

- **The Limit:** Scans run on a periodic schedule, meaning there is a temporal window during which a non-compliant resource can run undetected if it was created before the validating policy was applied.
- **Mitigation Strategy:**
   - **Continuous GitOps Reconciliation:** Use GitOps controllers like ArgoCD or FluxCD, which continuously reconcile live cluster configurations against Git. Refer to [ArgoCD Automated Sync Options](https://argo-cd.readthedocs.io/en/stable/user-guide/sync-options/).
   - **Exporter Alerting:** Deploy [Policy Reporter](https://kyverno.github.io/policy-reporter/) to stream PolicyReport violations to Prometheus, Slack, or Elasticsearch, ensuring immediate alerting when violations are detected.

---

## 🌐 Multi-Cluster Policy Addendum

For scenarios extending policy governance across cluster boundaries, refer to the multi-cluster addendum:

- **[`multicluster.md`](multicluster.md):** Details the provisioning of a local two-cluster topology (`kcd-west` and `kcd-east`), setup of multi-cluster traffic routing, and uniform enforcement of Kyverno validation/mutation rules across network planes.

---

## 👥 Speakers

### Ankit Kotnala

- **Title**: AI Consultant, Google
- **LinkedIn**: [@kotnala](https://www.linkedin.com/in/kotnala)
- **Twitter**: [@kotnalankit](https://www.twitter.com/kotnalankit)
- **Sessionize**: [sessionize.com/ankit-kotnala](https://sessionize.com/ankit-kotnala)

### Anmol Krishan Sachdeva

- **Title**: Sr. Solutions Engineer (Platform Engineering), Google
- **LinkedIn**: [@greatdevaks](https://www.linkedin.com/in/greatdevaks)
- **Twitter**: [@greatdevaks](https://www.twitter.com/greatdevaks)
- **Sessionize**: [sessionize.com/greatdevaks](http://sessionize.com/greatdevaks)

---

## ⚠️ Disclaimer

- The content and views presented during the session are the authors' own and not of any organizations they are associated with or employed at.
- **The code shown in this repository is for illustration and educational purposes only.**
   - It is not production-grade; error handling, security, and scalability are not fully addressed.
