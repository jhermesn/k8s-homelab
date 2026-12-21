# Runbook: etcd backup and restore

References: [Operating etcd clusters for Kubernetes](https://kubernetes.io/docs/tasks/administer-cluster/configure-upgrade-etcd/)
· [etcd disaster recovery](https://etcd.io/docs/v3.6/op-guide/recovery/).

## Automatic backup

The `kube-system/etcd-backup` CronJob runs at 03:15 UTC. It uploads
`s3://<etcdBackupBucket>/etcd/<node>/<timestamp>/{etcd.db,pki/}` to a versioned bucket
with SSE-KMS and `etcdBackupRetentionDays` retention. The IRSA role only has `s3:PutObject`, so
the cluster cannot read or delete backups. Use admin credentials (SSO) to read them.

```sh
kubectl -n kube-system create job --from=cronjob/etcd-backup etcd-backup-manual   # run a backup now
kubectl -n kube-system logs job/etcd-backup-manual -c upload
```

## A. Restore on the same node

```sh
# 1. Snapshot using the kubeadm paths
sudo etcdctl --endpoints=https://127.0.0.1:2379 \
  --cacert=/etc/kubernetes/pki/etcd/ca.crt \
  --cert=/etc/kubernetes/pki/etcd/server.crt \
  --key=/etc/kubernetes/pki/etcd/server.key \
  snapshot save /var/tmp/snap.db
sudo etcdutl snapshot status /var/tmp/snap.db -w table

# 2. Restore to a new data directory (etcd 3.6 uses etcdutl for restore)
sudo etcdutl snapshot restore /var/tmp/snap.db --data-dir /var/lib/etcd-restore

# 3. Replace the data directory with etcd stopped; removing the manifest stops the static pod
sudo mv /etc/kubernetes/manifests/etcd.yaml /etc/kubernetes/
sudo crictl ps --name etcd -q | xargs -r sudo crictl stop   # wait for it to stop
sudo mv /var/lib/etcd /var/lib/etcd.old && sudo mv /var/lib/etcd-restore /var/lib/etcd
sudo mv /etc/kubernetes/etcd.yaml /etc/kubernetes/manifests/

kubectl get nodes   # the API server reconnects in about 1 minute
```

> **Data directory.** Editing the `hostPath` of the `etcd-data` volume in
> `/etc/kubernetes/manifests/etcd.yaml` to point to the new directory also works, but
> `kubeadm upgrade` regenerates the manifest from `ClusterConfiguration`
> (`etcd.local.dataDir`) and reverts the change. Replacing the directory keeps the manifest intact.

Argo CD reconciles changes made after the snapshot. Objects created after the snapshot that are not in
Git (generated Secrets, dynamic PVs) return to the snapshot state.

## B. Rebuild the node from S3

Use this procedure when the disk fails or the machine has been reinstalled.

1. **Download the backup** (on your machine, with admin credentials):
   ```sh
   aws s3 ls "s3://<etcdBackupBucket>/etcd/<node>/"            # choose the timestamp
   aws s3 cp --recursive "s3://<etcdBackupBucket>/etcd/<node>/<ts>/" ./restore/
   ```
2. **Reinstall Ubuntu** with the same hostname to preserve the MagicDNS name used in
   `cluster.apiEndpoint`. Run `site.yml` until Tailscale is active, **without** kubeadm:
   ```sh
   ansible-playbook -i <site>/ansible/inventory.yml playbooks/site.yml --tags tailscale
   # Installation pauses for login -> on the host: sudo tailscale up
   ansible-playbook -i <site>/ansible/inventory.yml playbooks/site.yml --skip-tags kubeadm,aws_identity
   ```
3. **Restore PKI and data** (on the host):
   ```sh
   sudo mkdir -p /etc/kubernetes && sudo cp -a restore/pki /etc/kubernetes/
   sudo chmod 600 /etc/kubernetes/pki/*.key /etc/kubernetes/pki/etcd/*.key
   sudo etcdutl snapshot restore restore/etcd.db --data-dir /var/lib/etcd
   ```
4. **Run kubeadm init using both**:
   ```sh
   ansible-playbook -i <site>/ansible/inventory.yml playbooks/site.yml \
     -e kubeadm_init_extra_args=--ignore-preflight-errors=DirAvailable--var-lib-etcd
   ansible-playbook -i <site>/ansible/inventory.yml playbooks/bootstrap-gitops.yml
   ```

IRSA remains valid without republishing anything to IAM because the backup contains `sa.key` and the JWKS
does not change. Secrets remain readable because the `EncryptionConfiguration` key is the same, read from
SSM. If the PKI is lost, the cluster is new: run `site.yml` normally and the `aws_identity` role
republishes OIDC discovery and the CA hash.

## Validation

```sh
kubectl get --raw /readyz?verbose | tail -3
kubectl -n argocd get applications            # all Synced/Healthy
kubectl get secrets -A | wc -l                 # Secrets readable (no decrypt errors in the API server)
```
