# Secrets

No secrets are stored in Git. Values live in **SSM Parameter Store** (Standard, `SecureString`
with the CMK `alias/<cluster>`). ESO syncs them to Secrets via IRSA (`ClusterSecretStore aws-ssm`).
etcd stores Secrets encrypted with secretbox (`EncryptionConfiguration`).

`<prefix>` = `aws.ssmPrefix` in `cluster-config.yaml` (e.g. `/k8s-homelab`).

## Parameters

| Parameter | Created by | Populated by | Consumer |
|---|---|---|---|
| `<prefix>/terraform/cloudflare-api-token` | TF bootstrap (placeholder) | you | site Terraform `cloudflare` stack (ephemeral, outside state) |
| `<prefix>/cert-manager/cloudflare-api-token` | TF aws (placeholder) | you | cert-manager (DNS-01) |
| `<prefix>/argocd/site-repo-ssh-key` | TF aws (placeholder) | you | `bootstrap-gitops.yml` → Secret `argocd/site-repo` (read-only deploy key) |
| `<prefix>/grafana-cloud/token` | TF aws (placeholder) | you, if `grafanaCloud.enabled` | k8s-monitoring, OTel Collector |
| `<prefix>/spot-worker/tailscale-authkey` | TF aws (placeholder) | you, if `spotWorkers.enabled` | Spot worker user data |
| `<prefix>/cloudflared/tunnel-token` | TF cloudflare (actual value) | automatic | cloudflared |
| `<prefix>/kube-apiserver/encryption-key` | TF aws (`random_bytes`) | automatic | Ansible → EncryptionConfiguration |
| `<prefix>/spot-worker/kubeadm-token` | ESO `PushSecret` (rotates every 12 h) | automatic | Spot worker user data |
| `<prefix>/spot-worker/kubeadm-ca-cert-hash` | Ansible (`String`, not a secret) | automatic | Spot worker user data |

Placeholders start with `CHANGE_ME`, and Terraform ignores value changes
(`ignore_changes`). The actual value **never passes through tfvars or state**.

## Populate or rotate

```sh
# Read from stdin to keep the value out of shell history
read -rs VALUE && aws ssm put-parameter --overwrite --type SecureString \
  --name "<prefix>/cert-manager/cloudflare-api-token" --value "$VALUE"; unset VALUE
```

Read-only deploy key for the site repository:

```sh
ssh-keygen -t ed25519 -N '' -C argocd-homelab-site -f ./site-deploy-key
# ./site-deploy-key.pub -> GitHub: Settings > Deploy keys (without write access)
aws ssm put-parameter --overwrite --type SecureString \
  --name "<prefix>/argocd/site-repo-ssh-key" --value "file://./site-deploy-key"
shred -u ./site-deploy-key
# After rotation, rerun playbooks/bootstrap-gitops.yml (idempotent)
```

ESO rereads parameters according to each `ExternalSecret`'s `refreshInterval` (1 h). To force a refresh:
`kubectl annotate externalsecret -n <ns> <name> force-sync=$(date +%s) --overwrite`.

## Notes

- **Do not create `spot-worker/kubeadm-token` manually.** ESO only overwrites parameters it
  created itself (tag `managed-by=external-secrets`). If it already exists without the tag, delete it
  and let the `PushSecret` recreate it.
- **etcd encryption key.** Losing `kube-apiserver/encryption-key` makes Secrets in any snapshot
  unreadable. The key is stored in Terraform state (a bucket with SSE-KMS) and in SSM.
- **Tailscale authkey.** Prefer an OAuth client secret (`tskey-client-*`, which does not expire). User data
  adds `ephemeral=true&preauthorized=true`, and the node leaves the tailnet when the instance terminates.
