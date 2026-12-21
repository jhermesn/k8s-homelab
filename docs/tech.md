# Tech

| Layer | Tooling |
|---|---|
| Node OS | Ubuntu 26.04 LTS, Ansible (`ansible/`) |
| Cluster | kubeadm, containerd 2.x, Cilium, Gateway API |
| Delivery | Argo CD app-of-apps (`gitops/root`), Helm charts and kustomize |
| Cloud | Terraform modules (`terraform/modules`) for AWS and Cloudflare |
| Dependency updates | Renovate (`renovate.json`) |

## Tool versions

- Binaries (helm, kubeconform, kustomize, yq, crane, terraform, tflint, uv) are pinned in `mise.toml`, with checksums in `mise.lock`.
- The diff preview tools (argocd-diff-preview, kind) are pinned in `mise.preview.toml`, with checksums in `mise.preview.lock`; `MISE_ENV=preview mise install` adds them.
- Python tools (ansible-core, ansible-lint, boto3, Copier, yamllint) are pinned in `pyproject.toml` and locked in `uv.lock`. `mise install` runs `uv sync`.

## Validation

`mise run validate` runs every task in `mise-tasks/validate/`; CI runs each one as a separate job:

| Task | Checks |
|---|---|
| `validate:yaml` | yamllint, strict |
| `validate:gitops` | Renders a site with Copier's default answers, then the root chart, the local charts and the kustomizations, and runs kubeconform |
| `validate:pins` | Every upstream chart version and image digest still resolves |
| `validate:terraform` | fmt, validate and tflint for each module |
| `validate:ansible` | ansible-lint (production profile), which also installs the collections and runs the playbook syntax check |

## Diff preview

On every pull request, `diff-preview.yml` renders the child Applications of both branches (`mise run preview:render <checkout> <owner/repo>`, with Copier's default answers and every optional component on), runs [argocd-diff-preview](https://github.com/dag-andersen/argocd-diff-preview) against them in a kind cluster, and comments the manifest diff on the pull request. The preview Argo CD uses the chart version and `values.yaml` of `gitops/platform/argocd`. Pull requests from forks get the diff in the job summary instead.

To run it locally (needs Docker), clone the base branch into `base-branch/` and the pushed change into `target-branch/`, run `preview:render` on each, then `argocd-diff-preview` with the same flags as the workflow from the folder that holds both.

Changes that only a real cluster can prove (bootstrap, IRSA, Spot workers joining) need a manual run on a test node; say so in the pull request.
