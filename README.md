# EKS MLOps Platform

An end-to-end MLOps project: a YOLOv8 object-detection app running on **Amazon EKS**, with infrastructure in **Terraform**, a **GitHub Actions** CI pipeline with security scanning, and **ArgoCD** GitOps deployments, served over **HTTPS** on a custom domain and monitored with **Prometheus and Grafana**.

> Push code → images are built, scanned and pushed to ECR → the new tag is committed to git → ArgoCD deploys it to the cluster. No manual steps.

---

## Architecture

```mermaid
flowchart LR
    Dev[Developer] -->|git push| GH[GitHub repo]

    subgraph CI[GitHub Actions]
        OIDC[OIDC login to AWS<br/>no stored keys] --> Build[Build images]
        Build --> Scan[Trivy scan<br/>fail on CRITICAL]
        Scan --> Push[Push to ECR]
        Push --> Tag[Commit new image tag<br/>to k8s/]
    end

    GH --> CI
    Push --> ECR[(Amazon ECR)]
    Tag --> GH

    subgraph EKS[Amazon EKS cluster]
        Argo[ArgoCD] -->|sync k8s/| Apps
        Traefik[Traefik ingress] --> FE[Frontend<br/>nginx]
        Traefik --> BE[Backend<br/>Flask + YOLOv8]
        CM[cert-manager] -.TLS cert.-> Traefik
        EDNS[ExternalDNS]
        Prom[Prometheus + Grafana] -.scrape.-> Apps
        Apps[Deployments / Services / Ingress]
    end

    GH -->|polls| Argo
    ECR -->|pull images| EKS
    User[User] -->|HTTPS| NLB[AWS NLB] --> Traefik
    EDNS -->|A record| R53[Route 53]
    CM -->|DNS-01 challenge| R53
    CM <-->|ACME| LE[Let's Encrypt]
```

### Request flow
1. The browser resolves `ml.mustafawarsame.com` through **Route 53**, which returns the NLB's address.
2. The **AWS NLB** forwards traffic on ports 80/443 to **Traefik**.
3. Traefik terminates **TLS** (certificate issued automatically by **cert-manager** + Let's Encrypt), and redirects HTTP to HTTPS.
4. Ingress rules route `/predict` and `/health` to the **backend** (Flask + YOLOv8), and everything else to the **frontend** (nginx).

---

## Tech stack

| Area | Tools |
|---|---|
| App | Python, Flask, YOLOv8 (Ultralytics), nginx |
| Containers | Docker (multi-stage builds, non-root users, CPU-only PyTorch) |
| Infrastructure as Code | Terraform (modules, S3 remote state with locking, split shared/cluster stacks) |
| Cloud | AWS: VPC, EKS, ECR, IAM, Route 53, NLB |
| Kubernetes add-ons | Traefik, cert-manager, ExternalDNS, metrics-server |
| Observability | kube-prometheus-stack: Prometheus, Grafana, Alertmanager, node-exporter, kube-state-metrics |
| GitOps | ArgoCD (automated sync, prune, self-heal) |
| CI | GitHub Actions, OIDC federation to AWS, Trivy image scanning |
| Security | IRSA (pod-level IAM), OIDC (no long-lived CI keys), least-privilege IAM policies, immutable ECR tags |

---

## Repository structure

```
.
├── app/
│   ├── backend/        # Flask + YOLOv8 API and Dockerfile
│   └── frontend/       # Static UI served by nginx-unprivileged
├── infra/
│   ├── modules/        # vpc, eks, ecr, irsa
│   ├── shared/         # long-lived: ECR repos, GitHub OIDC role
│   └── cluster/        # VPC, EKS, IRSA roles, Helm releases (incl. monitoring)
├── k8s/                # Manifests synced by ArgoCD
│   ├── backend/
│   ├── frontend/
│   ├── ingress.yaml
│   └── cluster-issuer*.yaml
├── argocd/             # ArgoCD Application
└── .github/workflows/  # CI pipeline
```

---

## Key design decisions

- **Two Terraform stacks.** `shared` (ECR, CI role) survives cluster rebuilds; `cluster` can be destroyed nightly to save cost.
- **IRSA instead of node roles.** ExternalDNS and cert-manager each get their own IAM role, scoped to Route 53, via the cluster's OIDC provider.
- **OIDC for CI.** GitHub Actions assumes an IAM role with short-lived credentials. The trust policy only allows the `main` branch of this repo.
- **GitOps (pull model).** CI never touches the cluster. It only commits the new image tag; ArgoCD reconciles the cluster to match git.
- **Commit-SHA image tags + immutable ECR repos.** Every running image traces back to an exact commit, and rollback is a `git revert`.
- **Security gate.** Trivy fails the pipeline on CRITICAL vulnerabilities, so a vulnerable image never reaches the registry.
- **Health and resources.** Readiness/liveness probes on `/health`, plus CPU/memory requests and limits sized from load tests, not guesses.
- **Observability.** kube-prometheus-stack installed via Terraform, giving per-pod CPU, memory and throttling dashboards plus default alert rules.

---

## What's next

- Horizontal Pod Autoscaling for the backend
- Custom alerts routed through Alertmanager

---

## Running it

```bash
# 1. Shared infrastructure (ECR + GitHub OIDC role)
cd infra/shared && terraform init && terraform apply

# 2. Cluster (VPC, EKS, Traefik, cert-manager, ExternalDNS, ArgoCD)
cd ../cluster && terraform init && terraform apply

# 3. Point ArgoCD at the k8s/ folder: it deploys everything else
kubectl apply -f argocd/application.yaml
```

After that, every push to `main` builds, scans and deploys automatically.
