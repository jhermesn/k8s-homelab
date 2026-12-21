# AGENTS.md

Entry point for anyone, human or tool, changing this repository.

| Read | When |
|---|---|
| [docs/product.md](docs/product.md) | Always: what the template is and what it is not |
| [docs/tech.md](docs/tech.md) | Always: stack, pinned tools, how changes are validated |
| [docs/structure.md](docs/structure.md) | Always: where each kind of change goes |
| [docs/secrets.md](docs/secrets.md) | Touching anything that reads or stores a secret |
| [docs/runbooks/](docs/runbooks/) | Changing etcd backup/restore or the upgrade flow |
| [copier.yml](copier.yml) | Adding a question or a per-installation value to the site template |

Rules that matter most:

- The template is generic. Values that differ per installation belong in the site repository (generated from `site-template/` with Copier), never in the template.
- No secrets in Git. Secrets live in AWS SSM Parameter Store and reach the cluster through External Secrets.
- Run `mise run validate` before opening a pull request; CI runs the same tasks.
- Pin every upstream artifact (chart version, image digest, module ref) and keep `mise.lock` and `uv.lock` in sync.
- Prefer a module, a native Renovate manager or a config drop-in over shell, regex managers or in-place file patches.
