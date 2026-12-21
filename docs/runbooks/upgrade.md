# Runbook: Kubernetes upgrade

References: [Upgrading kubeadm clusters](https://kubernetes.io/docs/tasks/administer-cluster/kubeadm/kubeadm-upgrade/)
· [Version skew policy](https://kubernetes.io/releases/version-skew-policy/).

[`ansible/playbooks/upgrade.yml`](../../ansible/playbooks/upgrade.yml) performs the kubeadm procedure; read its task names for the order of steps. It refuses to skip a minor version, does nothing when the node already runs the target version, and finishes only when the node is Ready on the new version.

## 1. Pre-checks

| Item | Where to check |
|---|---|
| Cilium supports the new minor version | Cilium compatibility matrix (docs → *Kubernetes Compatibility*); if not, upgrade the chart first |
| cluster-autoscaler matches the minor version | `image.tag` in `gitops/platform/cluster-autoscaler/values.yaml` |
| etcd image in the backup CronJob | `images.etcd` in `gitops/platform/etcd-backup/config/values.yaml`; the playbook prints `kubeadm upgrade plan`, which shows the target etcd version |
| Charts with a restricted `kubeVersion` | `helm show chart <repo>/<chart> --version <v> \| yq .kubeVersion` |
| Recent backup | `kubectl -n kube-system create job --from=cronjob/etcd-backup pre-upgrade` |

Renovate leaves minor updates of these three images to this runbook (`renovate.json`).

## 2. Control plane

In the site repository, set `cluster.kubernetesVersion` to the target patch of the next minor version, then:

```sh
ansible-playbook -i <site>/ansible/inventory.yml <template>/ansible/playbooks/upgrade.yml
```

On a single node the drain stops every workload until the playbook uncordons the node, usually a few minutes.

## 3. Spot workers

Open a pull request with the version change: the plan shows the new launch template. The merge applies it, and the ASG instance refresh replaces running workers; new workers start on the new version. Move the cluster-autoscaler image to the same minor version in the same change (or in `overrides/cluster-autoscaler.yaml`).

## 4. Validation

```sh
kubectl get nodes -o wide            # every node on the new version
kubectl -n argocd get applications   # Synced/Healthy
kubectl -n kube-system exec ds/cilium -- cilium-dbg status --brief
```

Flags for the control plane components belong in `ansible/roles/kubeadm/templates/kubeadm-config.yaml.j2`. `kubeadm upgrade apply` regenerates the static pod manifests from that configuration, so edits made directly in `/etc/kubernetes/manifests/` are lost.
