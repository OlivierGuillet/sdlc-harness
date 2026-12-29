# 0005. Security tools run in the shared workflow, gitleaks also before a push

- Status: Accepted
- Date: 2026-12-29
- Deciders: repository owner
- Related: docs/specs/android-template/design.md (REQ-android-template-5.3 to 5.10 and 7.1 to 7.5), ADR 0001

## Context and problem statement

mobsfscan, Semgrep, gitleaks and OSV-Scanner must check every project. GitHub Free offers no
code scanning on private repositories, so the tools have to fail the CI job themselves. Who
owns the list of tools and their versions: the harness or each project?

## Decision drivers

- One person maintains several projects.
- A finding must be visible, with a place to accept it with a reason.
- A secret must be stopped before it leaves the machine.

## Considered options

1. In the shared workflow, called at `@v1`.
2. In `scripts/check.sh full` of each project.

## Decision outcome

Chosen option: **the shared workflow**, plus a gitleaks scan in the pre-push hook when gitleaks
is installed. Exceptions stay in the project, one file per tool. The mobsfscan rules that only
report a missing hardening measure are accepted by default in this repository.

### Consequences

- Good: a new tool version or a fix reaches every project at once, with nothing to install.
- Bad: findings appear in CI, after the push. gitleaks is the exception, because a secret found
  in CI is already on GitHub and has to be revoked.
- Bad: a mistake on `v1` turns every project red. The CI of this repository therefore runs the
  workflow on a generated project before a merge, and `v1` moves by hand.
- Bad: Semgrep rules and the vulnerability database are not pinned. A run can turn red without a
  change in the project.
- The pre-push scan reaches existing projects, on any platform, when their setup script is run
  again.

## Pros and cons of the other option

- In each project: everything can be replayed locally and no project breaks from outside, at the
  price of four tools to install and one `copier update` per project for each change.
