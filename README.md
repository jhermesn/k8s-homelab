# k8s-homelab

Template de homelab Kubernetes **declarativo** para estudo (trilha Golden
Kubestronaut) e para testar apps próprias com segurança, com custo perto de zero:

- **kubeadm** em Ubuntu LTS, um nó (notebook com 12 GB), sem kube-proxy;
- **Cilium** (eBPF, Gateway API, Hubble) + **Cloudflare Tunnel** (nenhuma porta aberta no roteador);
- **Tailscale** liga o control plane a **workers Spot na AWS** que sobem e descem com o cluster-autoscaler;
- **Argo CD** reconcilia tudo a partir do Git, segredos vêm do **SSM Parameter Store** via **ESO + IRSA**.

Sem scripts mantidos à mão: **Ansible** converge o SO, **Terraform** cria AWS e Cloudflare
(plan no PR, apply no merge) e o **Argo CD** cuida do resto.

## Template público + site privado

| Repo | Conteúdo | Visibilidade |
|---|---|---|
| `k8s-homelab` (este) | roles Ansible, módulos Terraform, chart raiz do Argo CD, values dos componentes | público, sem dado pessoal |
| `homelab-site` (seu) | cópia de [`site-example/`](site-example): `cluster-config.yaml`, stacks Terraform, inventário, suas apps | **privado** |

O site referencia o template por tag (`template.revision` e `?ref=` dos módulos). O Renovate do site
abre PR quando sai release nova. Ajustes sem fork entram em `overrides/<componente>.yaml`.

## Arquitetura

```mermaid
flowchart LR
  user((Você)) -->|HTTPS| cf[Cloudflare<br/>DNS + Access]
  cf -->|Tunnel de saída| cfd

  subgraph home[Notebook · Ubuntu · kubeadm]
    cfd[cloudflared<br/>hostNetwork] -->|127.0.0.1:8080| gw[Cilium Gateway<br/>Envoy hostNetwork]
    gw --> apps[apps/* do site<br/>PSA restricted + Kyverno]
    gw --> uis[Argo CD · Hubble · Prometheus]
    argo[Argo CD] -.->|Git| gh[(GitHub<br/>template + site)]
    eso[External Secrets] -->|IRSA| ssm
    cron[CronJob etcd-backup] -->|IRSA| s3b
    ca[cluster-autoscaler] -->|IRSA| asg
  end

  subgraph aws[AWS]
    ssm[(SSM Parameter Store<br/>SecureString + CMK)]
    s3o[(S3 OIDC discovery)]
    s3b[(S3 backups etcd)]
    asg[ASG Spot<br/>price-capacity-optimized] --> w[worker Spot]
  end

  w <-->|Tailscale + VXLAN| home
  sts[AWS STS] -.->|valida JWT| s3o
```

**IRSA fora do EKS.** O kube-apiserver emite tokens de ServiceAccount com o issuer apontando para
um bucket S3 público. Esse bucket só contém `openid-configuration` + JWKS. Cada componente assume
a própria role IAM com `AssumeRoleWithWebIdentity`. Nenhuma credencial AWS fica no cluster nem no host.

## Estrutura

```text
ansible/            roles idempotentes do control plane (hardening, kubeadm, CKS) + bootstrap do GitOps
terraform/modules/  state-bootstrap · aws-hybrid (IRSA, backups, Spot) · cloudflare-tunnel
gitops/root/        chart app-of-apps: 1 Application por componente, ligado pelo cluster-config.yaml
gitops/platform/    values e charts locais (config/) dos componentes de plataforma
gitops/labs/        labs opcionais (Falco, Istio Ambient, Backstage, demo de CiliumNetworkPolicy)
site-example/       esqueleto do repo privado do site
docs/               segredos, runbooks (restore do etcd, upgrade) e roteiro de labs
```

## Componentes e certificações

Wave = ordem de sync do Argo CD. Labs ficam desligados por padrão para caber em 12 GB.

| Componente | Padrão | Wave | Certificações |
|---|---|---|---|
| kubeadm, static pods, etcd, PKI, upgrade | sempre | – | CKA, LFCS |
| Audit log, EncryptionConfiguration, PSA (AdmissionConfiguration), kubelet hardening | sempre | – | CKS, KCSA |
| Gateway API CRDs + Cilium (KPR, Gateway, Hubble) | on | -5/-4 | CKA, CCA, CKS |
| Argo CD (app-of-apps, AppProjects, sync waves) | on | -4 | CAPA, CGOA |
| External Secrets (SSM, IRSA) | on | -3 | CKS, CNPA |
| cert-manager (DNS-01 Cloudflare) | on | -2 | CKA, CKAD |
| local-path-provisioner (StorageClass padrão) | on | -2 | CKA |
| Kyverno + ValidatingPolicies (`:latest`, requests/limits, privileged) | on | -2/-1 | KCA, CKS |
| cloudflared | on | 0 | – |
| etcd-backup (CronJob, IRSA) | on | 0 | CKA |
| cluster-autoscaler + Node Termination Handler (Spot) | se `spotWorkers` | 0 | CKA, CNPA |
| Trivy Operator | on | 0 | CKS |
| kube-prometheus-stack (sem Grafana, retenção 2d) | on | 0 | PCA |
| Grafana Cloud k8s-monitoring | se `grafanaCloud` | 0 | PCA, OTCA |
| OpenTelemetry Collector (OTLP → Prometheus/Grafana Cloud) | on | 1 | OTCA |
| Argo Rollouts (canary em `apps/hello`) | on | 0 | CAPA, CKAD |
| Falco (modern eBPF) | lab | 0 | CKS |
| Istio Ambient (base, istiod, CNI, ztunnel) | lab | -1/0/1 | ICA |
| Backstage (sqlite em memória) | lab | 1 | CBA, CNPA |
| Demo CiliumNetworkPolicy L3/L4/L7 + DNS | lab | 1 | CCA, CKS |

KCNA cobre o conjunto. O roteiro de exercícios por certificação está em [docs/kubestronaut-labs.md](docs/kubestronaut-labs.md).

## Pré-requisitos

- Máquina com Ubuntu 26.04 LTS ou mais novo, limpa (o template reconstrói do zero) e acesso SSH com chave.
- Conta AWS com **Block Public Access de conta desligado só para policies**: o bucket OIDC precisa de leitura pública dos 2 objetos de discovery. ACLs continuam bloqueadas.
- Zona DNS na Cloudflare. API token com `Account > Cloudflare Tunnel Edit`, `Account > Access: Apps and Policies Edit` e `Zone > DNS Write` para o Terraform, e outro token só com `Zone > DNS Write` + `Zone > Zone Read` para o cert-manager (nomes conforme [API token permissions](https://developers.cloudflare.com/fundamentals/api/reference/permissions/)).
- Tailnet com tag para os workers (padrão `tag:k8s-worker`, variável `tailscale_advertise_tags`). Use authkey **efêmera + pré-aprovada** ou OAuth client secret (`tskey-client-*`).
- Localmente: [mise](https://mise.jdx.dev) e AWS CLI com SSO. `mise install` instala Terraform, Ansible (com `boto3`), `kustomize` (o bootstrap renderiza os CRDs no controller) e os linters nas versões do CI; `mise run validate` roda os mesmos checks do PR.
- Os logs de `terraform plan` ficam no Actions. Mantenha o repo do site **privado**.

## Bootstrap

1. **Crie o site.** Copie o conteúdo de `site-example/` para um repo privado novo e troque `<OWNER>`, `<ACCOUNT_ID>`, `<REGION>`, `<UNIQUE_PREFIX>` e os demais placeholders do `cluster-config.yaml`.
2. **State e OIDC do GitHub**, uma única vez, com credenciais de admin:
   ```sh
   cd terraform/bootstrap && terraform init && terraform apply
   ```
   Guarde o `terraform.tfstate` local fora do Git.
3. **GitHub do site**:
   - variáveis `AWS_REGION`, `AWS_ROLE_ARN_PLAN`, `AWS_ROLE_ARN_APPLY`, `TF_STATE_BUCKET` e `SSM_PREFIX`, com os valores dos outputs do passo 2;
   - environment `production` com aprovação obrigatória.
4. **Token da Cloudflare do Terraform** no SSM (ver [docs/secrets.md](docs/secrets.md)). Depois, abra um PR (o workflow faz o plan) e faça o merge (o workflow faz o apply de `aws` e `cloudflare`).
5. **Segredos manuais** no SSM: [docs/secrets.md](docs/secrets.md).
6. **Control plane**:
   ```sh
   cd ansible   # do template
   ansible-galaxy collection install -r requirements.yml -p .collections
   ansible-playbook -i <site>/ansible/inventory.yml playbooks/site.yml
   # 1º run: instala o Tailscale e para pedindo login -> no host: sudo tailscale up; rode de novo
   ansible-playbook -i <site>/ansible/inventory.yml playbooks/bootstrap-gitops.yml
   ```
   O bootstrap instala só o Cilium, o Argo CD e a Application raiz. A partir daí o Argo CD assume
   (inclusive a si mesmo e ao Cilium).
7. **Acesse** `https://argocd.<domínio>`, protegido pelo Cloudflare Access. A senha inicial está em
   `kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d`.

### Apps próprias

Cada diretório em `<site>/apps/<nome>/` vira um Application no namespace `<nome>`, com PSA
`restricted` e as políticas do Kyverno. Use [`site-example/apps/hello`](site-example/apps/hello)
como base (Rollout canary + HTTPRoute + CiliumNetworkPolicy) e publique o hostname em
`cloudflare.hostnames`.

### Ligar ou desligar componentes

Edite `components.<nome>.enabled` no `cluster-config.yaml`. Desligar remove o Application e os
recursos dele, o que libera RAM. Os nomes e defaults estão em [gitops/root/values.yaml](gitops/root/values.yaml).

## Operação

| Tarefa | Onde |
|---|---|
| Atualizar versões | PRs do Renovate (charts, imagens, actions, binários) |
| Upgrade de Kubernetes (lab CKA) | [docs/runbooks/upgrade.md](docs/runbooks/upgrade.md) |
| Backup/restore do etcd e reconstrução do nó | [docs/runbooks/etcd-restore.md](docs/runbooks/etcd-restore.md) |
| Segredos e rotação | [docs/secrets.md](docs/secrets.md) |
| Audit log | `/var/log/kubernetes/audit/audit.log` no nó (policy em `ansible/roles/kubeadm/templates/audit-policy.yaml.j2`) |

## Custo

Sem control plane pago: o EKS cobra US$ 0,10/h, cerca de **US$ 73/mês**, só pelo control plane.

```text
US$/mês ≈ 1,00                         # CMK (KMS)
        + 0,023 × GB_backup            # S3 Standard (snapshots × retenção)
        + 0,03 × max(0, req_KMS − 20.000) / 10.000
        + H × (P_spot + 0,0022 + 0,005) # H = horas de worker Spot no mês
                                        # 0,0022 = 20 GiB gp3 por hora; 0,005 = IPv4 público por hora
```

SSM Parameter Store Standard, Cloudflare (Tunnel, DNS, Access até 50 usuários) e Tailscale pessoal
são gratuitos. A tabela usa P_spot = US$ 0,007/h (t3.small Spot, valor ilustrativo) e 1 GB de backup.
Confira o preço atual com `aws ec2 describe-spot-price-history`.

| Horas Spot/mês | Spot | EBS + IPv4 | Fixo | Total aprox. |
|---|---|---|---|---|
| 0 | 0,00 | 0,00 | 1,02 | **US$ 1,02** |
| 50 | 0,35 | 0,36 | 1,02 | **US$ 1,73** |
| 200 | 1,40 | 1,44 | 1,02 | **US$ 3,86** |
| 730 (1 nó 24/7) | 5,11 | 5,26 | 1,02 | **US$ 11,39** |

Os preços são de lista da us-east-1. O free tier de requisições KMS pode não valer para contas
novas; com poucos milhares de chamadas por mês o impacto fica em centavos.

## Licença

[MIT](LICENSE)
