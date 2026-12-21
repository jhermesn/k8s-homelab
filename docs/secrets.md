# Segredos

Nenhum segredo vive no Git. Os valores ficam no **SSM Parameter Store** (Standard, `SecureString`
com a CMK `alias/<cluster>`). O ESO os sincroniza para Secrets via IRSA (`ClusterSecretStore aws-ssm`).
O etcd guarda Secrets criptografados com secretbox (`EncryptionConfiguration`).

`<prefix>` = `aws.ssmPrefix` do `cluster-config.yaml` (ex.: `/k8s-homelab`).

## Parâmetros

| Parâmetro | Quem cria | Quem preenche | Consumidor |
|---|---|---|---|
| `<prefix>/terraform/cloudflare-api-token` | TF bootstrap (placeholder) | você | stack Terraform `cloudflare` do site (ephemeral, fora do state) |
| `<prefix>/cert-manager/cloudflare-api-token` | TF aws (placeholder) | você | cert-manager (DNS-01) |
| `<prefix>/argocd/site-repo-ssh-key` | TF aws (placeholder) | você | `bootstrap-gitops.yml` → Secret `argocd/site-repo` (deploy key read-only) |
| `<prefix>/grafana-cloud/token` | TF aws (placeholder) | você, se `grafanaCloud.enabled` | k8s-monitoring, OTel Collector |
| `<prefix>/spot-worker/tailscale-authkey` | TF aws (placeholder) | você, se `spotWorkers.enabled` | user data do worker Spot |
| `<prefix>/cloudflared/tunnel-token` | TF cloudflare (valor real) | automático | cloudflared |
| `<prefix>/kube-apiserver/encryption-key` | TF aws (`random_bytes`) | automático | Ansible → EncryptionConfiguration |
| `<prefix>/spot-worker/kubeadm-token` | ESO `PushSecret` (rotaciona a cada 12 h) | automático | user data do worker Spot |
| `<prefix>/spot-worker/kubeadm-ca-cert-hash` | Ansible (`String`, não é segredo) | automático | user data do worker Spot |

Os placeholders nascem com `CHANGE_ME`, e o Terraform ignora mudanças de valor
(`ignore_changes`). Por isso o valor real **nunca passa por tfvars nem pelo state**.

## Preencher ou rotacionar

```sh
# Lê o valor do stdin para não ficar no histórico do shell
read -rs VALUE && aws ssm put-parameter --overwrite --type SecureString \
  --name "<prefix>/cert-manager/cloudflare-api-token" --value "$VALUE"; unset VALUE
```

Deploy key do repo do site, só leitura:

```sh
ssh-keygen -t ed25519 -N '' -C argocd-homelab-site -f ./site-deploy-key
# ./site-deploy-key.pub -> GitHub: Settings > Deploy keys (sem write access)
aws ssm put-parameter --overwrite --type SecureString \
  --name "<prefix>/argocd/site-repo-ssh-key" --value "file://./site-deploy-key"
shred -u ./site-deploy-key
# rotação: rode de novo playbooks/bootstrap-gitops.yml (idempotente)
```

O ESO relê os parâmetros conforme o `refreshInterval` de cada `ExternalSecret` (1 h). Para forçar a leitura:
`kubectl annotate externalsecret -n <ns> <nome> force-sync=$(date +%s) --overwrite`.

## Gotchas

- **`spot-worker/kubeadm-token` não pode ser criado à mão.** O ESO só sobrescreve parâmetros que ele
  mesmo criou (tag `managed-by=external-secrets`). Se ele já existir sem a tag, apague e deixe o
  `PushSecret` recriar.
- **Chave de criptografia do etcd.** Perder `kube-apiserver/encryption-key` torna ilegíveis os
  Secrets de qualquer snapshot. Ela vive no state do Terraform (bucket com SSE-KMS) e no SSM.
- **Authkey da Tailscale.** Prefira OAuth client secret (`tskey-client-*`, não expira). O user data
  acrescenta `ephemeral=true&preauthorized=true`, e o nó some da tailnet quando a instância morre.
