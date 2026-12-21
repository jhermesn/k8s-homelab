# Product

`k8s-homelab` is a template for running a single-node Kubernetes homelab that can borrow cheap cloud capacity when it needs it.

## What it provides

- A hardened kubeadm control plane on Ubuntu 26.04 LTS, converged by Ansible.
- Cilium as CNI and kube-proxy replacement, with Gateway API for ingress.
- Argo CD managing every in-cluster component as an app-of-apps.
- Public access through Cloudflare Tunnel and Cloudflare Access; admin access through Tailscale.
- AWS for state, secrets (SSM + KMS), etcd backups (S3), workload identity (IRSA) and optional Spot workers.
- Optional add-ons (Falco, Istio Ambient, Backstage), off by default.

## How it is used

1. Copy `site-example/` into a new private repository (the site).
2. Fill in the placeholders in the site.
3. Pin the site to a release tag of this template and follow the bootstrap in the README.

## Non-goals

- Multi-node control planes or production SLAs.
- Distribution choices other than kubeadm on Ubuntu LTS.
- Anything specific to one person's hardware, network or location.
