# Contributing

Thanks for helping improve the template. Start with [AGENTS.md](AGENTS.md): it points to the product, tech and structure notes that every change should follow.

## Set up

1. Install [mise](https://mise.jdx.dev).
2. Run `mise install` in the repository. It installs the pinned tools and syncs the Python environment.

## Make a change

1. Fork the repository and create a branch from `main`.
2. Keep the change focused; one logical change per commit.
3. Write commit messages in the [Conventional Commits](https://www.conventionalcommits.org) format, for example `fix(gitops): pin the Istio chart repository`.
4. Run `mise run validate`. CI runs the same tasks.
5. Open a pull request and fill in the template.

`main` accepts changes only through pull requests whose `validate` checks pass, and every commit on it must be signed. Pull requests with unsigned commits are squash-merged. The diff preview comment shows what each change does to the rendered manifests.

## Releases

Merging to `main` publishes the release. The commit types decide the version: `fix` raises the patch, `feat` the minor, and a breaking change (`feat!` or a `BREAKING CHANGE:` footer) the major. Other types, such as `docs` and `ci`, do not publish anything.

## Reporting bugs and ideas

Everyone taking part follows the [Code of Conduct](CODE_OF_CONDUCT.md). Use the issue forms. For security problems, follow [SECURITY.md](SECURITY.md) instead of opening a public issue.
