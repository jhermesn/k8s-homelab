# Roteiro de labs: Golden Kubestronaut

Os currículos oficiais estão em [cncf/curriculum](https://github.com/cncf/curriculum); confira a
versão vigente antes de cada prova. Cada lab abaixo usa algo que já roda (ou liga) neste cluster.
Labs pesados ficam desligados: ligue com `components.<nome>.enabled: true` no `cluster-config.yaml`
e desligue ao terminar.

| Cert | Lab neste cluster | Gotcha de prova |
|---|---|---|
| **LFCS** | Roles `base`, `ssh_hardening`, `firewall`, `kernel`: refaça cada task à mão numa VM (systemd units, `sysctl`, UFW, `sshd -t`, swap, LVM) | `systemctl edit` cria drop-in; `sysctl -w` não persiste sem arquivo em `/etc/sysctl.d/` |
| **KCNA** | Visão geral: leia `gitops/root` e explique cada componente (CNI, CSI, GitOps, observabilidade) | Perguntas conceituais sobre o ecossistema CNCF e maturidade dos projetos (sandbox/incubating/graduated) |
| **CKA** | Upgrade ([runbook](runbooks/upgrade.md)), snapshot/restore do etcd ([runbook](runbooks/etcd-restore.md)), PV/PVC com `local-path`, Gateway API/HTTPRoute, troubleshooting de static pods em `/etc/kubernetes/manifests` | `etcdutl snapshot restore` exige data-dir novo; kubelet não roda mais novo que o apiserver |
| **CKAD** | `site-example/apps/hello`: Rollout canary, probes, `securityContext` restrito, requests/limits (Kyverno bloqueia sem eles), Jobs/CronJobs (`etcd-backup`) | Gere YAML com `kubectl create ... --dry-run=client -o yaml`; `kubectl explain` vale ouro |
| **CKS** | Audit log (`/var/log/kubernetes/audit/audit.log`), EncryptionConfiguration (confira com `etcdctl get /registry/secrets/... \| hexdump`), PSA, Kyverno, Trivy (`kubectl get vulnerabilityreports -A`), Falco, CiliumNetworkPolicy, `seccompDefault` | Depois de mudar flags do apiserver, o pod demora a voltar; acompanhe com `crictl ps` e `crictl logs` |
| **KCSA** | Mesmo material do CKS, em nível conceitual (4Cs, STRIDE, supply chain com digests pinados e Renovate) | Diferença entre os modos de PSA: enforce, audit e warn |
| **PCA** | kube-prometheus-stack: PromQL no Prometheus UI, `PrometheusRule homelab`, Alertmanager, ServiceMonitor/PodMonitor do Cilium | `rate()` só com counter; `histogram_quantile` precisa de `le` no `by` |
| **OTCA** | OTel Collector: aponte o app `hello` (`OTEL_EXPORTER_OTLP_ENDPOINT`) e veja as métricas via OTLP no Prometheus; edite pipelines (receivers/processors/exporters) | Ordem dos processors importa (`memory_limiter` primeiro, `batch` por último) |
| **ICA** | Ligue `istioBase`, `istiod`, `istioCni`, `ztunnel`; rotule o namespace `istio.io/dataplane-mode=ambient`; adicione um waypoint para L7 (AuthorizationPolicy) | Ambient sobre Cilium exige `cni.exclusive=false` e `socketLB.hostNamespaceOnly=true` (já configurados) |
| **CCA** | `netpolDemo`: default-deny, L7 HTTP e DNS; observe drops com `kubectl -n kube-system exec ds/cilium -- hubble observe --verdict DROPPED`; Hubble UI | Política L7 coloca o tráfego no proxy Envoy; tráfego de entrada do Gateway chega com a identidade `ingress` |
| **CAPA** | Argo CD: app-of-apps, sync waves, AppProjects, ApplicationSet (`site-apps`), prune/self-heal; Argo Rollouts (canary com pausa) | Sync waves não ordenam Applications geradas por ApplicationSet |
| **CGOA** | Princípios OpenGitOps no próprio repo: declarativo, versionado, pull, reconciliação contínua (self-heal desfaz `kubectl edit`) | Pull (Argo CD) × push (pipeline com kubectl) |
| **KCA** | Escreva uma `ValidatingPolicy` nova (ex.: exigir label `app.kubernetes.io/name`) em `Audit` e passe para `Deny`; teste com `kubectl apply --dry-run=server` | CEL × JMESPath; `validationActions` controla Deny/Audit/Warn |
| **CBA** | Ligue `backstage`; registre `apps/hello` no catálogo com um `catalog-info.yaml` | O sqlite em memória perde o catálogo a cada restart; para persistir é preciso Postgres |
| **CNPA** | Visão de plataforma: template + site como "golden path", IRSA, ESO, Crossplane fica de fora (sem RAM) | Platform as a product: interface (cluster-config) × implementação (template) |

## Orçamento de RAM (12 GB)

Os requests e limits estão nos `values.yaml` de cada componente. Antes de ligar um lab pesado,
confira a folga com `kubectl top nodes` (o `metrics-server` não vem instalado; use o Prometheus:
`node_memory_MemAvailable_bytes`). Em vez de ligar todos os labs de uma vez:

- **CKS × PCA.** O Falco (modern eBPF) e o kube-prometheus-stack são os maiores consumidores
  contínuos. Para a semana do CKS, considere desligar o `kubePrometheusStack` e ligar o `falco`.
- **ICA.** O Istio Ambient (istiod + ztunnel + CNI) cabe junto com a plataforma, mas não junto com o
  Backstage.
- **Spot.** Se faltar memória, o cluster-autoscaler sobe um worker Spot para os pods pendentes
  (precisa de `aws.spotWorkers.enabled`). É o lab de autoscaling.
