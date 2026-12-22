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
- **Copier** generates your private site repository and brings later template releases into it.

## Architecture

![Architecture: a request goes from the user through Cloudflare and an outbound tunnel to the Cilium Gateway on the node; Argo CD pulls from GitHub; External Secrets reads AWS SSM; cluster-autoscaler scales Spot workers that join over Tailscale](docs/assets/diagrams/architecture.drawio.svg)

A request reaches the node without any open port: `cloudflared` keeps an outbound connection to Cloudflare, and Cloudflare Access asks for a login before any admin UI. Inside the cluster, Argo CD pulls the desired state from Git, External Secrets copies secrets from SSM, and cluster-autoscaler adds Spot workers when pods do not fit on the node.

### IRSA without EKS

![IRSA without EKS: Ansible publishes the JWKS to a public S3 bucket; the kube-apiserver signs the pod's token; the pod exchanges it at AWS STS, which checks the signature against the bucket, and gets temporary credentials for SSM or S3](docs/assets/diagrams/irsa.drawio.svg)

EKS hosts the OIDC discovery documents for you; here a public S3 bucket does it. The kube-apiserver signs ServiceAccount tokens with that bucket as issuer, and AWS STS trusts it through an IAM OIDC provider. Each component (External Secrets, the backup jobs, cluster-autoscaler) assumes its own narrowly scoped role.

### How a Spot worker joins

![Spot worker join: a CronJob publishes a rotating join token to SSM and Ansible publishes the CA hash; cluster-autoscaler scales the ASG; the worker reads the token, hash and Tailscale key from SSM, runs tailscale up and joins the kube-apiserver over the tailnet](docs/assets/diagrams/spot-join.drawio.svg)

The worker has no inbound rule at all. Its user data reads a join token that a CronJob rotates every 12 hours, the CA hash that pins the API server's identity, and an ephemeral Tailscale key; then it joins through the control plane's Tailscale IP.

### Template and site

![Template and site: Copier generates the private site from the public template; when a new tag appears Renovate opens a pull request that runs copier update; Argo CD, Terraform and Ansible read the site and the template at the pinned tag](docs/assets/diagrams/template-site.drawio.svg)

| Repository | Contents | Visibility |
|---|---|---|
| `k8s-homelab` (this one) | Ansible roles, Terraform modules, the Argo CD root chart, component values, the site template | public, no personal data |
| your site | generated from [`site-template/`](site-template): `cluster-config.yaml`, Terraform stacks, inventory, your apps | **private** |

The site pins the template by tag. A new release reaches it as one pull request (Renovate's Copier manager runs `copier update`) that moves `template.revision` and the Terraform module refs together and merges any change to the site skeleton. Per-component tweaks go in `overrides/<component>.yaml` without forking.

## Design decisions

Choices marked *Learning* were made to practice that technology hands-on; a production cluster might pick differently.

| Decision | Why |
|---|---|
| kubeadm instead of k3s or k0s | *Learning.* Running static pods, the PKI, etcd and `kubeadm upgrade` by hand shows how a control plane works. It costs more memory and upgrade effort than a bundled distribution. |
| One node plus Spot workers on demand | No paid control plane (EKS charges about USD 73/month for it alone). Extra capacity costs money only while pods need it. |
| Cilium as CNI, kube-proxy replacement and Gateway API | One component covers pod networking, Services, network policy from L3 to L7, ingress and flow visibility (Hubble). Istio does not replace it: a mesh runs on top of a CNI. |
| Gateway API instead of an Ingress controller | Gateway API is the successor to Ingress, and Cilium implements it, so there is no separate controller to run. |
| Cloudflare Tunnel and Access | No port forwarding, works behind carrier-grade NAT, and admin UIs get SSO at the edge before any packet reaches the node. |
| Tailscale | A WireGuard mesh with NAT traversal and a stable 100.x address for the API server, used for admin SSH and for Spot workers to join. |
| Argo CD app-of-apps | Git is the only source of truth; drift is reverted, and sync waves install CRDs and the CNI before what depends on them. |
| Public template, private site, Copier | Reusable code stays public and per-installation values stay private. Copier asks for those values once and merges later template changes. |
| SSM Parameter Store, External Secrets, IRSA | Standard parameters are free, KMS encrypts them, and no static AWS key exists anywhere. |
| etcd snapshots to S3 from a CronJob | The backup role can only write, so a compromised node cannot read or delete old backups. |
| Audit log, encryption at rest, PSA and Kyverno | *Learning.* Hardening from the CIS Kubernetes Benchmark. Kyverno partly overlaps PSA; it stays for rules PSA cannot express (image tags, resource limits). |
| kube-prometheus-stack, OpenTelemetry Collector, Argo Rollouts | *Learning.* Metrics, alerting, OTLP ingestion and canary releases. Grafana Cloud is optional instead of running Grafana locally. |
| Istio Ambient, Falco and Backstage add-ons | *Learning.* Off by default. They are not needed for the homelab to work. |
| helm and etcdctl on the host | *Learning*, and the bootstrap uses helm to install Cilium and Argo CD before Argo CD exists. |
| Ubuntu 26.04 LTS | First LTS whose `python3-kubernetes` package is new enough for the Ansible `kubernetes.core` modules; it also ships containerd 2.x. |

## Repository layout

```text
ansible/            idempotent roles for the control plane (hardening, kubeadm) and the GitOps bootstrap
terraform/modules/  state-bootstrap · aws-hybrid (IRSA, backups, Spot) · cloudflare-tunnel
gitops/root/        app-of-apps chart: one Application per component, toggled from cluster-config.yaml
gitops/platform/    values and local charts (config/) for the platform components
gitops/addons/      optional add-ons (Falco, Istio Ambient, Backstage)
site-template/      Copier template of the private site repository (questions in copier.yml)
docs/               product, tech and structure notes, secrets, runbooks (etcd restore, upgrade)
```

## Components

Wave is the Argo CD sync order. Add-ons are off by default.

| Component | What it does | Default | Wave |
|---|---|---|---|
| kubeadm control plane | Static pods for the API server, scheduler, controller manager and etcd | always | – |
| Audit log, EncryptionConfiguration, PSA, kubelet hardening | Records API calls, encrypts Secrets in etcd, enforces pod security levels | always | – |
| Gateway API CRDs + Cilium | Pod networking, Services without kube-proxy, network policy, the Gateway, and Hubble (flow logs and a service map UI) | on | -5/-4 |
| Argo CD | Syncs every component and app from Git | on | -4 |
| External Secrets | Copies secrets from SSM into Kubernetes Secrets | on | -3 |
| cert-manager | TLS certificates from Let's Encrypt through Cloudflare DNS-01 | on | -2 |
| local-path-provisioner | Default StorageClass backed by the node's disk | on | -2 |
| Kyverno + policies | Rejects `:latest` images, missing requests/limits and privileged pods | on | -2/-1 |
| cloudflared | Outbound tunnel to Cloudflare | on | 0 |
| etcd-backup | Nightly etcd snapshot and PKI copy to S3 | on | 0 |
| volume-backup | Nightly encrypted copy of every app volume to S3, with restic | on | 0 |
| cluster-autoscaler + Node Termination Handler | Adds Spot workers for pending pods, drains them before interruption, and rotates their join token | if `spotWorkers` | 0 |
| Trivy Operator | Scans workloads for vulnerabilities and misconfiguration | on | 0 |
| kube-prometheus-stack | Prometheus and Alertmanager, no Grafana, 2-day retention | on | 0 |
| Grafana Cloud k8s-monitoring | Ships metrics and logs to Grafana Cloud | if `grafanaCloud` | 0 |
| OpenTelemetry Collector | Receives OTLP from apps, forwards to Prometheus or Grafana Cloud | on | 1 |
| Argo Rollouts | Canary and blue-green releases, with its dashboard behind Access (`apps/hello` uses it) | on | 0 |
| Falco | Detects suspicious syscalls at runtime with eBPF | add-on | 0 |
| Istio Ambient (base, istiod, CNI, ztunnel) | Service mesh without sidecars: ztunnel, one proxy per node, gives mTLS at L4; waypoints add L7 only where needed | add-on (`istio.enabled`) | -1/0/1 |
| Backstage | Developer portal with a service catalog and templates | add-on | 1 |

## Requirements

**Node**

- A clean machine with Ubuntu 26.04 LTS or newer (the template rebuilds it from scratch), SSH key access and a user with `sudo`.
- [Tailscale](https://tailscale.com/download/linux) installed and logged in (`sudo tailscale up`). Copier asks for the address that `tailscale ip -4` prints. Turn on [Disable key expiry](https://tailscale.com/kb/1028/key-expiry) for the machine: keys expire after 180 days by default, and the API server is reached at that address.
- With full-disk encryption (LUKS), every reboot waits for the passphrase at the console. Plan for physical access, or install without it.

**Accounts**

- An AWS account with **account-level Block Public Access turned off for policies only**: the OIDC bucket needs public read on its two discovery objects. ACLs stay blocked.
- A DNS zone on Cloudflare. One API token with `Account > Cloudflare Tunnel Edit`, `Account > Access: Apps and Policies Edit` and `Zone > DNS Write` for Terraform, and another with only `Zone > DNS Write` and `Zone > Zone Read` for cert-manager (names as in [API token permissions](https://developers.cloudflare.com/fundamentals/api/reference/permissions/)).
- For Spot workers, a tailnet tag (default `tag:k8s-worker`, variable `tailscale_advertise_tags`) and an **ephemeral, pre-approved** auth key or an OAuth client secret (`tskey-client-*`).

**Your machine**

- [uv](https://docs.astral.sh/uv/) (runs Copier), [mise](https://mise.jdx.dev), [Terraform](https://developer.hashicorp.com/terraform/install) 1.11 or newer, the [GitHub CLI](https://cli.github.com) logged in (`gh auth login`) and the AWS CLI with administrator credentials (`aws login` or SSO).

## Bootstrap

1. **Generate the site** from a [release tag](https://github.com/jhermesn/k8s-homelab/releases). Copier asks for the domain, AWS account, Cloudflare IDs and node addresses. Create the private repository, but do not push yet: a push to `main` runs Terraform, which needs steps 2 and 3.
   ```sh
   uvx copier copy --vcs-ref <tag> gh:jhermesn/k8s-homelab homelab-site
   cd homelab-site && git init -b main && git add . && git commit -m "feat: create the site"
   gh repo create <owner>/homelab-site --private --source .
   ```
   Keep the repository **private**: `terraform plan` output ends up in its GitHub Actions logs.
2. **State, KMS key and GitHub OIDC roles**, once, from your machine. The last command sets the variables the workflow reads:
   ```sh
   cd terraform/bootstrap && terraform init && terraform apply
   terraform output -raw github_variables | gh variable set -f - -R <owner>/homelab-site
   ```
   Keep the local `terraform.tfstate` out of Git and back it up. An AWS account holds one GitHub Actions OIDC provider; if another project already created it, answer `aws_github_oidc_exists: true` in Copier and the stack reuses it.
3. **Cloudflare token for Terraform** in SSM: `<prefix>/terraform/cloudflare-api-token` ([how to write a parameter](docs/secrets.md#populate-or-rotate)).
4. **Push** with `git push -u origin main`. The workflow applies the `aws` and `cloudflare` stacks. Later changes go through pull requests, where the workflow writes the plan to the job summary and the merge applies it. GitHub offers required reviewers on the `production` environment only for public repositories on the Free, Pro and Team plans, so on those the merge is the approval.
5. **Manual secrets** in SSM, now that the parameters exist: the rows marked "you" in [docs/secrets.md](docs/secrets.md#parameters).
6. **Control plane**, from a checkout of the template at the same tag. Add `-K` to `ansible-playbook` if `sudo` asks for a password on the node:
   ```sh
   git clone --branch <tag> https://github.com/jhermesn/k8s-homelab.git && cd k8s-homelab
   mise trust && mise install
   cd ansible
   mise exec -- ansible-galaxy collection install -r requirements.yml -p .collections
   mise exec -- ansible-playbook -i <site>/ansible/inventory.yml playbooks/site.yml
   mise exec -- ansible-playbook -i <site>/ansible/inventory.yml playbooks/bootstrap-gitops.yml
   ```
   The bootstrap installs only Cilium, Argo CD and the root Application. From then on Argo CD takes over, including itself and Cilium.
7. **Watch it converge**, on the node. Applications appear wave by wave until every one is `Synced` and `Healthy`:
   ```sh
   kubectl get applications -n argocd -w
   ```
   If one stays behind, `kubectl describe application <name> -n argocd` shows the error under `Operation State`.
8. **Open** `https://argocd.<domain>`, behind Cloudflare Access. The initial password is in
   `kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d`.
9. **Close SSH to the LAN.** Once SSH over the tailnet works in a second session, point `ansible_host` at the Tailscale address, set `ssh_only_via_tailscale: true` in `<site>/ansible/group_vars/all.yml` and run `site.yml` again; the firewall then allows SSH only on `tailscale0`.

### Your own apps

Each directory in `<site>/apps/<name>/` becomes an Application in namespace `<name>`, with `restricted` PSA and the Kyverno policies. To add one, in a pull request to the site:

1. Copy `apps/hello` (canary Rollout, HTTPRoute, CiliumNetworkPolicy) to `apps/<name>/` and adapt it.
2. If it needs a secret, write the value to SSM under `<prefix>/apps/<name>/` and add an `ExternalSecret` that reads it from the `aws-ssm` ClusterSecretStore ([example](docs/secrets.md#application-secrets)). Only the reference goes in Git.
3. Publish the hostname in `cloudflare.hostnames` (`cluster-config.yaml`); `access: true` puts it behind the Cloudflare Access login, and `public: true` opens it even if a wildcard Access application covers your domain.

The merge creates the DNS record and Argo CD deploys the app.

For an app that should open only with Tailscale on, list its name in `cloudflare.privateHostnames` instead of `hostnames`. It gets a Let's Encrypt certificate and answers at `https://<name>.<domain>:8443`.

### Turning components on or off

Set `components.<name>.enabled` in `cluster-config.yaml` (`istio.enabled` for the four Istio charts). Turning one off removes its Application and resources. Names and defaults are in [gitops/root/values.yaml](gitops/root/values.yaml).

### Taking a new template release

Merge the pull request that the site's Renovate opens, or run `uvx copier update` in the site. Both move `template.revision` and the module refs to the new tag and merge changes to the site files with your edits.

## Operations

| Task | Where |
|---|---|
| Version updates | Renovate pull requests (charts, images, actions, binaries) |
| Kubernetes upgrade | `playbooks/upgrade.yml`; pre-checks in [docs/runbooks/upgrade.md](docs/runbooks/upgrade.md) |
| etcd restore and node rebuild | `playbooks/etcd-restore.yml`; steps in [docs/runbooks/etcd-restore.md](docs/runbooks/etcd-restore.md) |
| App data restore | [docs/runbooks/volume-restore.md](docs/runbooks/volume-restore.md) |
| Secrets and rotation | [docs/secrets.md](docs/secrets.md) |
| Audit log | `/var/log/kubernetes/audit/audit.log` on the node (policy in `ansible/roles/kubeadm/templates/audit-policy.yaml.j2`) |

## Cost

There is no paid control plane: EKS charges USD 0.10/h, about **USD 73/month**, for the control plane alone.

```text
USD/month ≈ 1.00                          # CMK (KMS)
          + 0.023 × GB_backup             # S3 Standard (etcd snapshots × retention, plus app volumes)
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

See [CONTRIBUTING.md](CONTRIBUTING.md) and [AGENTS.md](AGENTS.md). Run `mise run validate` before opening a pull request; CI runs the same checks and comments the Argo CD manifest diff on the pull request ([argocd-diff-preview](https://github.com/dag-andersen/argocd-diff-preview)). Report vulnerabilities privately as described in [SECURITY.md](SECURITY.md).

## License

[MIT](LICENSE). The logo and the concept icons in the diagrams come from [Lucide](https://lucide.dev) ([ISC license](docs/assets/LICENSE-lucide.txt)); product logos come from [Simple Icons](https://simpleicons.org) ([CC0](docs/assets/LICENSE-simple-icons.md)); AWS service icons are the official [AWS Architecture Icons](https://aws.amazon.com/architecture/icons/) from the draw.io library. All logos are trademarks of their owners.
