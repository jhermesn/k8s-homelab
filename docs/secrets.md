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
| `<prefix>/volume-backup/restic-password` | TF aws (`random_bytes`) | automatic | volume-backup CronJob; needed to restore |
| `<prefix>/spot-worker/kubeadm-token` | `join-token` CronJob in kube-system (rotates every 12 h) | automatic | Spot worker user data |
| `<prefix>/spot-worker/kubeadm-ca-cert-hash` | Ansible (`String`, not a secret) | automatic | Spot worker user data |

Parameters that you populate start as `CHANGE_ME`. Terraform writes that placeholder through a
write-only argument (`value_wo`) and never reads the value back, so what you set **stays out of tfvars
and state**. The values that Terraform generates (tunnel token, encryption key, restic password) are in
the state, in the private KMS-encrypted bucket.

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

## Application secrets

An app in `<site>/apps/<name>/` reads its secrets from `<prefix>/apps/<name>/`. Create the parameter with
`--key-id alias/<cluster>`, then reference it:

```yaml
apiVersion: external-secrets.io/v1
kind: ExternalSecret
metadata:
  name: <name>
spec:
  refreshInterval: 1h
  secretStoreRef: {kind: ClusterSecretStore, name: aws-ssm}
  target: {name: <name>}
  data:
    - secretKey: API_KEY
      remoteRef: {key: <prefix>/apps/<name>/api-key}
```

## Notes

- **Rotate the Spot join token now** with `kubectl create job -n kube-system --from=cronjob/join-token join-token-manual`.
- **etcd encryption key.** Losing `kube-apiserver/encryption-key` makes Secrets in any snapshot
  unreadable. The key is stored in Terraform state (a bucket with SSE-KMS) and in SSM.
- **Tailscale authkey.** Prefer an OAuth client secret (`tskey-client-*`, which does not expire). User data
  adds `ephemeral=true&preauthorized=true`, and the node leaves the tailnet when the instance terminates.
