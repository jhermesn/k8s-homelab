# Product

`k8s-homelab` is a template for running a single-node Kubernetes homelab that can borrow cheap cloud capacity when it needs it.

## What it provides

- A hardened kubeadm control plane on Ubuntu 26.04 LTS, converged by Ansible.
- Cilium as CNI and kube-proxy replacement, with Gateway API for ingress.
- Argo CD managing every in-cluster component as an app-of-apps.
- Public access through Cloudflare Tunnel and Cloudflare Access; admin access through Tailscale.
- AWS for state, secrets (SSM + KMS), backups of etcd and app volumes (S3), workload identity (IRSA) and optional Spot workers.
- Optional add-ons (Falco, Istio Ambient, Backstage), off by default.

## How it is used

1. Generate the site with Copier from a release tag: `uvx copier copy --vcs-ref <tag> gh:jhermesn/k8s-homelab <dir>`. It asks for the per-installation values and pins the site to that tag.
2. Follow the bootstrap in the README, which creates the private repository and pushes the site once its credentials exist.
3. Take later releases with `copier update`, or merge the pull request that the site's Renovate opens for it.

## Non-goals

- Multi-node control planes or production SLAs.
- Distribution choices other than kubeadm on Ubuntu LTS.
- Anything specific to one person's hardware, network or location.
