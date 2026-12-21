# Runbook: backup e restore do etcd

Referência: [Operating etcd clusters for Kubernetes](https://kubernetes.io/docs/tasks/administer-cluster/configure-upgrade-etcd/)
· [etcd disaster recovery](https://etcd.io/docs/v3.6/op-guide/recovery/).

## Backup automático

O CronJob `kube-system/etcd-backup` roda às 03:15 UTC. Ele envia
`s3://<etcdBackupBucket>/etcd/<nó>/<timestamp>/{etcd.db,pki/}` para o bucket, que é versionado,
usa SSE-KMS e tem retenção de `etcdBackupRetentionDays`. A role IRSA só tem `s3:PutObject`, então
o cluster não lê nem apaga backups. A leitura é feita com a sua credencial de admin (SSO).

```sh
kubectl -n kube-system create job --from=cronjob/etcd-backup etcd-backup-manual   # backup agora
kubectl -n kube-system logs job/etcd-backup-manual -c upload
```

## A. Restore no próprio nó (formato do exame CKA)

```sh
# 1. Snapshot (no exame os caminhos vêm no enunciado; aqui, os do kubeadm)
sudo etcdctl --endpoints=https://127.0.0.1:2379 \
  --cacert=/etc/kubernetes/pki/etcd/ca.crt \
  --cert=/etc/kubernetes/pki/etcd/server.crt \
  --key=/etc/kubernetes/pki/etcd/server.key \
  snapshot save /var/tmp/snap.db
sudo etcdutl snapshot status /var/tmp/snap.db -w table

# 2. Restore para um data-dir NOVO (etcd 3.6: restore é do etcdutl)
sudo etcdutl snapshot restore /var/tmp/snap.db --data-dir /var/lib/etcd-restore

# 3. Trocar o data-dir com o etcd parado (o kubelet para o static pod quando o manifest sai)
sudo mv /etc/kubernetes/manifests/etcd.yaml /etc/kubernetes/
sudo crictl ps --name etcd -q | xargs -r sudo crictl stop   # aguarde sumir
sudo mv /var/lib/etcd /var/lib/etcd.old && sudo mv /var/lib/etcd-restore /var/lib/etcd
sudo mv /etc/kubernetes/etcd.yaml /etc/kubernetes/manifests/

kubectl get nodes   # o apiserver reconecta em ~1 min
```

> **Gotcha.** A alternativa do exame é editar o `hostPath` do volume `etcd-data` em
> `/etc/kubernetes/manifests/etcd.yaml` para o novo diretório. Funciona, mas o
> `kubeadm upgrade` regenera o manifest a partir do `ClusterConfiguration`
> (`etcd.local.dataDir`) e reverte a mudança. Aqui o diretório é trocado e o manifest fica intacto.

O Argo CD reconcilia o que mudou depois do snapshot. Objetos criados depois dele e que não estão no
Git (Secrets gerados, PVs dinâmicos) voltam ao estado do snapshot.

## B. Reconstruir o nó a partir do S3

Use quando o disco morreu ou a máquina foi reinstalada.

1. **Baixar o backup** (na sua máquina, com credencial de admin):
   ```sh
   aws s3 ls "s3://<etcdBackupBucket>/etcd/<nó>/"            # escolha o timestamp
   aws s3 cp --recursive "s3://<etcdBackupBucket>/etcd/<nó>/<ts>/" ./restore/
   ```
2. **Reinstalar o Ubuntu** com o mesmo hostname, para manter o nome MagicDNS usado em
   `cluster.apiEndpoint`. Rode o `site.yml` até o Tailscale estar ativo, **sem** o kubeadm:
   ```sh
   ansible-playbook -i <site>/ansible/inventory.yml playbooks/site.yml --tags tailscale
   # instala e para pedindo login -> no host: sudo tailscale up
   ansible-playbook -i <site>/ansible/inventory.yml playbooks/site.yml --skip-tags kubeadm,aws_identity
   ```
3. **Devolver PKI e dados** (no host):
   ```sh
   sudo mkdir -p /etc/kubernetes && sudo cp -a restore/pki /etc/kubernetes/
   sudo chmod 600 /etc/kubernetes/pki/*.key /etc/kubernetes/pki/etcd/*.key
   sudo etcdutl snapshot restore restore/etcd.db --data-dir /var/lib/etcd
   ```
4. **kubeadm init reaproveitando os dois**:
   ```sh
   ansible-playbook -i <site>/ansible/inventory.yml playbooks/site.yml \
     -e kubeadm_init_extra_args=--ignore-preflight-errors=DirAvailable--var-lib-etcd
   ansible-playbook -i <site>/ansible/inventory.yml playbooks/bootstrap-gitops.yml
   ```

O IRSA continua válido sem republicar nada no IAM, porque a chave `sa.key` veio no backup e o JWKS
não muda. Os Secrets voltam legíveis porque a chave do `EncryptionConfiguration` é a mesma, lida do
SSM. Se a PKI se perdeu, o cluster é novo: rode o `site.yml` normal e o role `aws_identity`
republica o discovery OIDC e o hash da CA.

## Validação

```sh
kubectl get --raw /readyz?verbose | tail -3
kubectl -n argocd get applications            # tudo Synced/Healthy
kubectl get secrets -A | wc -l                 # Secrets legíveis (sem erro de decrypt no apiserver)
```
