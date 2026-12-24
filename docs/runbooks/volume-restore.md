# Volume restore

The `volume-backup` CronJob in kube-system runs [restic](https://restic.net) every night at 03:45 UTC over
`/opt/local-path-provisioner`, where every PersistentVolume lives, and writes to the encrypted repository in
`s3://<volumeBackupBucket>`. It keeps 7 daily, 4 weekly and 6 monthly snapshots. Metrics (`monitoring`) and the Trivy vulnerability database (`trivy-system`) are left out.

Files are copied while the apps run. An app with a database should also write dumps into its volume, because a
copy of a busy database file may not open.

To run it now: `kubectl create job -n kube-system --from=cronjob/volume-backup volume-backup-manual`.

## Prepare

On your machine, with [restic](https://restic.readthedocs.io/en/stable/020_installation.html) and AWS administrator
credentials in the environment:

```sh
export RESTIC_REPOSITORY="s3:https://s3.<region>.amazonaws.com/<volumeBackupBucket>"
export RESTIC_PASSWORD_COMMAND="aws ssm get-parameter --with-decryption --region <region> --name <ssmPrefix>/volume-backup/restic-password --query Parameter.Value --output text"
restic snapshots
restic ls latest /volumes          # one folder per volume: pvc-<id>_<namespace>_<claim>
```

## Look at the files, or recover one

```sh
restic restore latest:/volumes/<folder> --target ./restored
```

Use a snapshot ID instead of `latest` to go back further.

## Put a volume back

The app must exist, with its PersistentVolumeClaim, even if the volume is new and empty: after a node rebuild, let
Argo CD create it first. On a single node, cordoning keeps the app from starting while its files are replaced.

```sh
kubectl get pvc -n <namespace> <claim> -o jsonpath='{.spec.volumeName}'   # the folder on the node starts with this name
kubectl cordon <node>
kubectl delete pod -n <namespace> --all
rsync -a --delete --rsync-path='sudo rsync' ./restored/ <user>@<node>:/opt/local-path-provisioner/<folder on the node>/
kubectl uncordon <node>
```

`restic restore` run as a normal user does not keep the owner of the files. Set it to the UID the app runs as
(`securityContext.runAsUser` or `fsGroup`): `sudo chown -R <uid>:<gid> /opt/local-path-provisioner/<folder on the node>`.
