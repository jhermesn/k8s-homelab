<p align="center">
  <img src="docs/assets/logo.svg" alt="k8s-homelab logo: a server rack with a gear" width="96">
</p>

<h1 align="center">k8s-homelab</h1>

<p align="center">
  A declarative template for a single-node Kubernetes homelab that borrows cheap cloud capacity when it needs it.
</p>

<p align="center">
  <a href="https://github.com/jhermesn/k8s-homelab/actions/workflows/validate.yml"><img alt="validate" src="https://github.com/jhermesn/k8s-homelab/actions/workflows/validate.yml/badge.svg"></a>
  <a href="LICENSE"><img alt="License: MIT" src="https://img.shields.io/github/license/jhermesn/k8s-homelab"></a>
</p>

<p align="center">
  <img alt="Kubernetes" src="https://img.shields.io/badge/Kubernetes-326CE5?logo=kubernetes&logoColor=white">
  <img alt="Cilium" src="https://img.shields.io/badge/Cilium-F8C517?logo=cilium&logoColor=black">
  <img alt="Argo CD" src="https://img.shields.io/badge/Argo%20CD-EF7B4D?logo=argo&logoColor=white">
  <img alt="Terraform" src="https://img.shields.io/badge/Terraform-844FBA?logo=terraform&logoColor=white">
  <img alt="Ansible" src="https://img.shields.io/badge/Ansible-EE0000?logo=ansible&logoColor=white">
  <img alt="Cloudflare" src="https://img.shields.io/badge/Cloudflare-F38020?logo=cloudflare&logoColor=white">
  <img alt="Tailscale" src="https://img.shields.io/badge/Tailscale-242424?logo=tailscale&logoColor=white">
</p>

## Features

- **kubeadm** on Ubuntu 26.04 LTS, a single node, no kube-proxy.
- **Cilium** (eBPF, Gateway API, Hubble) behind **Cloudflare Tunnel**: no port open on the router.
- **Tailscale** connects the control plane to **AWS Spot workers** that cluster-autoscaler adds and removes.
- **Argo CD** reconciles everything from Git; secrets come from **SSM Parameter Store** through **External Secrets** and **IRSA**.
- **Ansible** converges the OS, **Terraform** creates the AWS and Cloudflare resources (plan on pull request, apply on merge), and Argo CD handles the rest. No hand-maintained scripts.

## Public template, private site

| Repository | Contents | Visibility |
|---|---|---|
| `k8s-homelab` (this one) | Ansible roles, Terraform modules, the Argo CD root chart, component values | public, no personal data |
| your site | a copy of [`site-example/`](site-example): `cluster-config.yaml`, Terraform stacks, inventory, your apps | **private** |

The site pins the template by tag (`template.revision` and the modules' `?ref=`). The site's Renovate opens a pull request when a new release comes out. Per-component tweaks go in `overrides/<component>.yaml` without forking.

## Architecture

```mermaid
flowchart LR
  user((User)) -->|HTTPS| cf[Cloudflare<br/>DNS + Access]
  cf -->|Outbound tunnel| cfd

  subgraph home[Node · Ubuntu · kubeadm]
    cfd[cloudflared<br/>hostNetwork] -->|127.0.0.1:8080| gw[Cilium Gateway<br/>Envoy hostNetwork]
    gw --> apps[site apps/*<br/>PSA restricted + Kyverno]
    gw --> uis[Argo CD · Hubble · Prometheus]
    argo[Argo CD] -.->|Git| gh[(GitHub<br/>template + site)]
    eso[External Secrets] -->|IRSA| ssm
    cron[etcd-backup CronJob] -->|IRSA| s3b
    ca[cluster-autoscaler] -->|IRSA| asg
  end

  subgraph aws[AWS]
    ssm[(SSM Parameter Store<br/>SecureString + CMK)]
    s3o[(S3 OIDC discovery)]
    s3b[(S3 etcd backups)]
    asg[Spot ASG<br/>price-capacity-optimized] --> w[Spot worker]
  end

  w <-->|Tailscale + VXLAN| home
  sts[AWS STS] -.->|validates JWT| s3o
```

**IRSA outside EKS.** The kube-apiserver issues ServiceAccount tokens whose issuer points to a public S3 bucket that holds only `openid-configuration` and the JWKS. Each component assumes its own IAM role with `AssumeRoleWithWebIdentity`. No AWS credential is stored in the cluster or on the host.

## Repository layout

```text
ansible/            idempotent roles for the control plane (hardening, kubeadm) and the GitOps bootstrap
terraform/modules/  state-bootstrap · aws-hybrid (IRSA, backups, Spot) · cloudflare-tunnel
gitops/root/        app-of-apps chart: one Application per component, toggled from cluster-config.yaml
gitops/platform/    values and local charts (config/) for the platform components
gitops/addons/      optional add-ons (Falco, Istio Ambient, Backstage)
site-example/       skeleton of the private site repository
docs/               product, tech and structure notes, secrets, runbooks (etcd restore, upgrade)
```

## Components

Wave is the Argo CD sync order. Add-ons are off by default.

| Component | Default | Wave |
|---|---|---|
| kubeadm, static pods, etcd, PKI | always | – |
| Audit log, EncryptionConfiguration, PSA (AdmissionConfiguration), kubelet hardening | always | – |
| Gateway API CRDs + Cilium (kube-proxy replacement, Gateway, Hubble) | on | -5/-4 |
| Argo CD (app-of-apps, AppProjects, sync waves) | on | -4 |
| External Secrets (SSM, IRSA) | on | -3 |
| cert-manager (Cloudflare DNS-01) | on | -2 |
| local-path-provisioner (default StorageClass) | on | -2 |
| Kyverno + ValidatingPolicies (`:latest`, requests/limits, privileged) | on | -2/-1 |
| cloudflared | on | 0 |
| etcd-backup (CronJob, IRSA) | on | 0 |
| cluster-autoscaler + Node Termination Handler (Spot) | if `spotWorkers` | 0 |
| Trivy Operator | on | 0 |
| kube-prometheus-stack (no Grafana, 2-day retention) | on | 0 |
| Grafana Cloud k8s-monitoring | if `grafanaCloud` | 0 |
| OpenTelemetry Collector (OTLP to Prometheus or Grafana Cloud) | on | 1 |
| Argo Rollouts (canary in `apps/hello`) | on | 0 |
| Falco (modern eBPF) | add-on | 0 |
| Istio Ambient (base, istiod, CNI, ztunnel) | add-on | -1/0/1 |
| Backstage (in-memory SQLite) | add-on | 1 |

## Requirements

- A clean machine with Ubuntu 26.04 LTS or newer (the template rebuilds it from scratch) and SSH key access.
- An AWS account with **account-level Block Public Access turned off for policies only**: the OIDC bucket needs public read on its two discovery objects. ACLs stay blocked.
- A DNS zone on Cloudflare. One API token with `Account > Cloudflare Tunnel Edit`, `Account > Access: Apps and Policies Edit` and `Zone > DNS Write` for Terraform, and another with only `Zone > DNS Write` and `Zone > Zone Read` for cert-manager (names as in [API token permissions](https://developers.cloudflare.com/fundamentals/api/reference/permissions/)).
- A tailnet with a tag for the workers (default `tag:k8s-worker`, variable `tailscale_advertise_tags`). Use an **ephemeral, pre-approved** auth key or an OAuth client secret (`tskey-client-*`).
- On your machine: [mise](https://mise.jdx.dev) and the AWS CLI with SSO. `mise install` installs Terraform, Ansible (with `boto3`), `kustomize` (the bootstrap renders the CRDs on the controller) and the linters at the versions CI uses.
- `terraform plan` logs end up in GitHub Actions, so keep the site repository **private**.

## Bootstrap

1. **Create the site.** Copy `site-example/` into a new private repository and replace `<OWNER>`, `<ACCOUNT_ID>`, `<REGION>`, `<UNIQUE_PREFIX>` and the other placeholders in `cluster-config.yaml`.
2. **State and GitHub OIDC**, once, with admin credentials:
   ```sh
   cd terraform/bootstrap && terraform init && terraform apply
   ```
   Keep the local `terraform.tfstate` out of Git.
3. **Site repository settings on GitHub:**
   - variables `AWS_REGION`, `AWS_ROLE_ARN_PLAN`, `AWS_ROLE_ARN_APPLY` and `TF_STATE_BUCKET`, from the outputs of step 2;
   - a `production` environment with required reviewers.
4. **Cloudflare token for Terraform** in SSM (see [docs/secrets.md](docs/secrets.md)). Then open a pull request (the workflow runs the plan) and merge it (the workflow applies `aws` and `cloudflare`).
5. **Manual secrets** in SSM: [docs/secrets.md](docs/secrets.md).
6. **Control plane**, from a checkout of the template:
   ```sh
   mise install
   cd ansible
   ansible-galaxy collection install -r requirements.yml -p .collections
   ansible-playbook -i <site>/ansible/inventory.yml playbooks/site.yml
   # The first run installs Tailscale and stops for login: run `sudo tailscale up` on the host, then run it again.
   ansible-playbook -i <site>/ansible/inventory.yml playbooks/bootstrap-gitops.yml
   ```
   The bootstrap installs only Cilium, Argo CD and the root Application. From then on Argo CD takes over, including itself and Cilium.
7. **Open** `https://argocd.<domain>`, behind Cloudflare Access. The initial password is in
   `kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d`.

### Your own apps

Each directory in `<site>/apps/<name>/` becomes an Application in namespace `<name>`, with `restricted` PSA and the Kyverno policies. Start from [`site-example/apps/hello`](site-example/apps/hello) (canary Rollout, HTTPRoute, CiliumNetworkPolicy) and publish the hostname in `cloudflare.hostnames`.

### Turning components on or off

Set `components.<name>.enabled` in `cluster-config.yaml`. Turning one off removes its Application and resources. Names and defaults are in [gitops/root/values.yaml](gitops/root/values.yaml).

## Operations

| Task | Where |
|---|---|
| Version updates | Renovate pull requests (charts, images, actions, binaries) |
| Kubernetes upgrade | [docs/runbooks/upgrade.md](docs/runbooks/upgrade.md) |
| etcd backup and restore, node rebuild | [docs/runbooks/etcd-restore.md](docs/runbooks/etcd-restore.md) |
| Secrets and rotation | [docs/secrets.md](docs/secrets.md) |
| Audit log | `/var/log/kubernetes/audit/audit.log` on the node (policy in `ansible/roles/kubeadm/templates/audit-policy.yaml.j2`) |

## Cost

There is no paid control plane: EKS charges USD 0.10/h, about **USD 73/month**, for the control plane alone.

```text
USD/month ≈ 1.00                          # CMK (KMS)
          + 0.023 × GB_backup             # S3 Standard (snapshots × retention)
          + 0.03 × max(0, KMS_requests − 20,000) / 10,000
          + H × (P_spot + 0.0022 + 0.005)  # H = Spot worker hours per month
                                           # 0.0022 = 20 GiB gp3 per hour; 0.005 = public IPv4 per hour
```

SSM Parameter Store Standard, Cloudflare (Tunnel, DNS, Access up to 50 users) and the Tailscale Personal plan are free. The table uses P_spot = USD 0.007/h (t3.small Spot, illustrative) and 1 GB of backups. Check the current price with `aws ec2 describe-spot-price-history`.

| Spot hours/month | Spot | EBS + IPv4 | Fixed | Approx. total |
|---|---|---|---|---|
| 0 | 0.00 | 0.00 | 1.02 | **USD 1.02** |
| 50 | 0.35 | 0.36 | 1.02 | **USD 1.73** |
| 200 | 1.40 | 1.44 | 1.02 | **USD 3.86** |
| 730 (one node 24/7) | 5.11 | 5.26 | 1.02 | **USD 11.39** |

Prices are us-east-1 list prices. The KMS request free tier may not apply to new accounts; at a few thousand calls a month the impact is a few cents.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) and [AGENTS.md](AGENTS.md). Run `mise run validate` before opening a pull request; CI runs the same checks. Report vulnerabilities privately as described in [SECURITY.md](SECURITY.md).

## License

[MIT](LICENSE). The logo is the `server-cog` icon from [Lucide](https://lucide.dev), under the [ISC license](docs/assets/LICENSE-lucide.txt).
