# Runbook: etcd backup and restore

References: [Operating etcd clusters for Kubernetes](https://kubernetes.io/docs/tasks/administer-cluster/configure-upgrade-etcd/)
· [etcd disaster recovery](https://etcd.io/docs/v3.6/op-guide/recovery/).

## Backups

The `kube-system/etcd-backup` CronJob runs at 03:15 UTC and uploads
`s3://<etcdBackupBucket>/etcd/<node>/<timestamp>/{etcd.db,pki/}` to a versioned bucket with SSE-KMS and
`etcdBackupRetentionDays` retention. Its IRSA role only has `s3:PutObject`, so the cluster cannot read or
delete backups; reading them takes your admin credentials.

```sh
kubectl -n kube-system create job --from=cronjob/etcd-backup etcd-backup-manual   # back up now
```

## Restore

[`ansible/playbooks/etcd-restore.yml`](../../ansible/playbooks/etcd-restore.yml) handles both cases below and asks for an explicit confirmation, because it replaces the cluster state. Objects created after the snapshot and not stored in Git (generated Secrets, dynamic PVs) go back to the snapshot state; Argo CD reapplies everything that is in Git.

1. **Download one backup** on your machine:
   ```sh
   aws s3 ls "s3://<etcdBackupBucket>/etcd/<node>/"
   aws s3 cp --recursive "s3://<etcdBackupBucket>/etcd/<node>/<timestamp>/" ./restore/
   ```
2. **Run the playbook.**
   ```sh
   ansible-playbook -i <site>/ansible/inventory.yml <template>/ansible/playbooks/etcd-restore.yml \
     -e etcd_restore_dir=./restore -e etcd_restore_confirm=yes
   ```

### On a running control plane

The playbook restores the snapshot into a new directory, stops etcd by moving its static pod manifest out, keeps the current data as `/var/lib/etcd.before-restore-<epoch>`, puts the restored data in place, starts etcd and waits for the API server. The data directory is swapped instead of editing `etcd.local.dataDir`, because `kubeadm upgrade` would revert a manifest edit.

### On a reinstalled node

Use this when the disk failed or the machine was reinstalled. Give the reinstalled machine the same Tailscale IPv4 (admin console, Machines, Edit IP address) so `cluster.apiEndpoint` still points to it.

```sh
ansible-playbook -i <site>/ansible/inventory.yml playbooks/site.yml --tags tailscale
# The run stops for login: run `sudo tailscale up` on the host.
ansible-playbook -i <site>/ansible/inventory.yml playbooks/site.yml --skip-tags kubeadm,aws_identity
ansible-playbook -i <site>/ansible/inventory.yml playbooks/etcd-restore.yml \
  -e etcd_restore_dir=./restore -e etcd_restore_confirm=yes
ansible-playbook -i <site>/ansible/inventory.yml playbooks/site.yml \
  -e kubeadm_init_extra_args=--ignore-preflight-errors=DirAvailable--var-lib-etcd
ansible-playbook -i <site>/ansible/inventory.yml playbooks/bootstrap-gitops.yml
```

With no running control plane, the playbook also restores the PKI. IRSA keeps working without touching IAM, because `sa.key` comes back with the PKI and the JWKS does not change; Secrets stay readable because the `EncryptionConfiguration` key is read again from SSM. Without the PKI the cluster is new: run `site.yml` normally and the `aws_identity` role republishes OIDC discovery and the CA hash.

## Validation

```sh
kubectl get --raw '/readyz?verbose' | tail -3
kubectl -n argocd get applications   # Synced/Healthy
kubectl get secrets -A | wc -l       # no decrypt errors in the API server
```
