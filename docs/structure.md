# Structure

```text
ansible/                 roles and playbooks for the node (OS, kubeadm) and the GitOps bootstrap
gitops/root/             app-of-apps chart: AppProjects and one Application per component
gitops/platform/<name>/  core components: values.yaml (upstream chart), config/ (local chart), manifests/ (kustomize)
gitops/addons/<name>/    optional components, off by default
terraform/modules/       reusable modules consumed by the site's Terraform stacks
site-template/           Copier template of the private site repository (questions in copier.yml)
mise-tasks/validate/     validation tasks shared by CI and contributors
mise-tasks/preview/      renders the Applications that the diff preview compares
docs/                    product, tech and structure notes, secrets and runbooks
```

## Where a change goes

| Change | Place |
|---|---|
| New in-cluster component | An entry under `components` in `gitops/root/values.yaml` plus a directory in `gitops/platform/` or `gitops/addons/` |
| Value that differs per installation | A question in `copier.yml` used in `site-template/`, read through the root chart |
| Node configuration | An Ansible role under `ansible/roles/` |
| Cloud resource | A Terraform module under `terraform/modules/`, wired in `site-template/terraform/` |
| New check | A task in `mise-tasks/validate/` and an entry in the CI matrix |
