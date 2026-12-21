# Runbook: upgrade do Kubernetes (kubeadm)

Referências: [Upgrading kubeadm clusters](https://kubernetes.io/docs/tasks/administer-cluster/kubeadm/kubeadm-upgrade/)
· [Version skew policy](https://kubernetes.io/releases/version-skew-policy/).

Regras que caem na CKA e valem aqui:

- O upgrade é de **uma minor por vez** (1.36 → 1.37 → 1.38).
- Ordem: **control plane primeiro**, workers depois. O kubelet nunca pode ser mais novo que o
  kube-apiserver; pode estar até 3 minors atrás.
- O repositório `pkgs.k8s.io` é **por minor**: trocar de minor exige trocar o repo apt.

## 0. Pré-checagem

| Item | Onde conferir |
|---|---|
| Cilium suporta a minor nova | matriz de compatibilidade do Cilium (docs → *Kubernetes Compatibility*); se não suportar, suba o chart antes |
| cluster-autoscaler da mesma minor | `gitops/platform/cluster-autoscaler/values.yaml` (`image.tag`) |
| Imagem do etcd no CronJob de backup | `gitops/platform/etcd-backup/config/templates/cronjob.yaml` = versão que o `kubeadm upgrade plan` mostra |
| Charts com `kubeVersion` restrito | `helm show chart <repo>/<chart> --version <v> \| grep kubeVersion` |
| Backup recente | `kubectl -n kube-system create job --from=cronjob/etcd-backup pre-upgrade` |

Os PRs de minor desses três itens estão desabilitados no Renovate de propósito (`renovate.json`): eles sobem junto com o cluster.

## 1. Control plane (no repo do site, num branch)

```sh
# cluster-config.yaml: cluster.kubernetesVersion: "1.37.<patch>"
# Troca o repo apt para a minor nova (pacotes ficam em hold, nada é atualizado ainda)
ansible-playbook -i ansible/inventory.yml <template>/ansible/playbooks/site.yml --tags kubernetes
```

No host:

```sh
V=1.37.<patch>
sudo apt-mark unhold kubeadm && sudo apt-get update && sudo apt-get install -y "kubeadm=${V}-*" && sudo apt-mark hold kubeadm
sudo kubeadm upgrade plan
sudo kubeadm upgrade apply "v${V}"

# Nó único: o drain derruba tudo até o uncordon (downtime aceito no homelab)
kubectl drain "$(hostname)" --ignore-daemonsets --delete-emptydir-data
sudo apt-mark unhold kubelet kubectl && sudo apt-get install -y "kubelet=${V}-*" "kubectl=${V}-*" && sudo apt-mark hold kubelet kubectl
sudo systemctl daemon-reload && sudo systemctl restart kubelet
kubectl uncordon "$(hostname)"
```

Depois, reconverja o resto (kubeadm-config e etcdctl do host):

```sh
ansible-playbook -i ansible/inventory.yml <template>/ansible/playbooks/site.yml
```

> **Gotcha.** O `kubeadm upgrade apply` regenera os static pods a partir do ConfigMap
> `kube-system/kubeadm-config`. Flags editadas à mão em `/etc/kubernetes/manifests/*.yaml`
> se perdem. Aqui elas vivem no `ClusterConfiguration` renderizado pelo Ansible
> (`ansible/roles/kubeadm/templates/kubeadm-config.yaml.j2`).

## 2. Workers Spot

Abra o PR do branch: o plan mostra o launch template novo. O **merge** aplica e o `instance_refresh`
do ASG troca os workers ativos pela versão nova. Workers que o cluster-autoscaler criar daí em diante
já sobem na versão nova. Suba a imagem do cluster-autoscaler para a mesma minor (PR no template ou
`overrides/cluster-autoscaler.yaml` no site).

## 3. Validação

```sh
kubectl get nodes -o wide          # VERSION igual em todos
kubectl -n kube-system get pods    # static pods na versão nova
kubectl -n argocd get applications # Synced/Healthy
cilium status 2>/dev/null || kubectl -n kube-system exec ds/cilium -- cilium-dbg status --brief
```
