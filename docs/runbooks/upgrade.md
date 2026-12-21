# Runbook: Kubernetes upgrade (kubeadm)

References: [Upgrading kubeadm clusters](https://kubernetes.io/docs/tasks/administer-cluster/kubeadm/kubeadm-upgrade/)
· [Version skew policy](https://kubernetes.io/releases/version-skew-policy/).

Upgrade rules:

- Upgrade **one minor version at a time** (1.36 → 1.37 → 1.38).
- Upgrade the **control plane first**, then workers. The kubelet must never be newer than
  kube-apiserver; it can be up to 3 minor versions behind.
- The `pkgs.k8s.io` repository is **per minor version**: changing minor versions requires changing the apt repo.

## 0. Pre-check

| Item | Where to check |
|---|---|
| Cilium supports the new minor version | Cilium compatibility matrix (docs → *Kubernetes Compatibility*); if not, upgrade the chart first |
| cluster-autoscaler matches the minor version | `gitops/platform/cluster-autoscaler/values.yaml` (`image.tag`) |
| etcd image in the backup CronJob | `images.etcd` in `gitops/platform/etcd-backup/config/values.yaml` = version shown by `kubeadm upgrade plan` |
| Charts with a restricted `kubeVersion` | `helm show chart <repo>/<chart> --version <v> \| yq .kubeVersion` |
| Recent backup | `kubectl -n kube-system create job --from=cronjob/etcd-backup pre-upgrade` |

Renovate minor version PRs for these three items are disabled (`renovate.json`): they upgrade with the cluster.

## 1. Control plane (on a branch in the site repo)

```sh
# cluster-config.yaml: cluster.kubernetesVersion: "1.37.<patch>"
# Change the apt repo for the new minor version; packages remain on hold
ansible-playbook -i ansible/inventory.yml <template>/ansible/playbooks/site.yml --tags kubernetes
```

On the host:

```sh
V=1.37.<patch>
sudo apt-mark unhold kubeadm && sudo apt-get update && sudo apt-get install -y "kubeadm=${V}-*" && sudo apt-mark hold kubeadm
sudo kubeadm upgrade plan
sudo kubeadm upgrade apply "v${V}"

# On a single node, draining stops everything until uncordon
kubectl drain "$(hostname)" --ignore-daemonsets --delete-emptydir-data
sudo apt-mark unhold kubelet kubectl && sudo apt-get install -y "kubelet=${V}-*" "kubectl=${V}-*" && sudo apt-mark hold kubelet kubectl
sudo systemctl daemon-reload && sudo systemctl restart kubelet
kubectl uncordon "$(hostname)"
```

Then reconverge the rest (kubeadm-config and host etcdctl):

```sh
ansible-playbook -i ansible/inventory.yml <template>/ansible/playbooks/site.yml
```

> **Static pod configuration.** `kubeadm upgrade apply` regenerates static pods from the
> `kube-system/kubeadm-config` ConfigMap. Flags edited by hand in `/etc/kubernetes/manifests/*.yaml`
> are lost. They belong in the `ClusterConfiguration` rendered by Ansible
> (`ansible/roles/kubeadm/templates/kubeadm-config.yaml.j2`).

## 2. Spot workers

Open a PR for the branch: the plan shows the new launch template. The **merge** applies it, and the ASG
`instance_refresh` replaces active workers with the new version. Workers created by cluster-autoscaler
afterward also start on the new version. Upgrade the cluster-autoscaler image to the same minor version
(a PR in the template or `overrides/cluster-autoscaler.yaml` in the site).

## 3. Validation

```sh
kubectl get nodes -o wide          # VERSION matches on all nodes
kubectl -n kube-system get pods    # static pods on the new version
kubectl -n argocd get applications # Synced/Healthy
cilium status 2>/dev/null || kubectl -n kube-system exec ds/cilium -- cilium-dbg status --brief
```
