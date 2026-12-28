# 0001. One public repository, with three version lines

- Status: Accepted
- Date: 2026-12-28
- Deciders: repository owner
- Related: docs/specs/quality-hooks/design.md (REQ-quality-hooks-6.1), ADR 0002, ADR 0003

## Context and problem statement

The harness (plugin, dotfiles, setup scripts) is about to be joined by a Copier
template for iOS and Android projects and by reusable GitHub Actions workflows
that those projects call. The question is whether all of it lives in this
repository or whether the mobile parts get a repository of their own. The
harness must stay usable in projects that are neither iOS nor Android.

## Decision drivers

- The template generates the call to the workflows, and the workflows call the
  `scripts/check.sh` that the template provides: the three change together.
- Project settings for Claude Code already exist here
  (`templates/*.settings.json`) and the template needs the same content.
- One person maintains and uses everything.
- The projects are private repositories on GitHub Free, with 2,000 CI minutes a
  month; a public repository does not draw on them.
- Copier reads every git tag of a template repository as a template version
  (sorted as PEP 440).

## Considered options

1. One public repository for the harness, the template and the workflows.
2. Two repositories: the harness, and the template with the workflows.
3. Three repositories: the harness, the template, the workflows.

## Decision outcome

Chosen option: **one public repository**, because a change to the contract
between template, workflows and hooks is then one commit tested together, and
nothing in the other options pays for the second clone and the compatibility
to track between repositories.

Three things are versioned separately, so that they do not collide:

| What | Versioned by |
|---|---|
| Plugin | `version` in `plugins/harness-sdlc/.claude-plugin/plugin.json` |
| Copier template | full `vX.Y.Z` git tags, and no other tag in the repository |
| Reusable workflows | a `v1` branch, which `uses: …@v1` accepts |

Dependencies go one way: the plugin and the dotfiles hold no reference to the
template (REQ-quality-hooks-6.1), so the base works in any project.

### Consequences

- Good: one clone, one place to test the template against the workflows.
- Good: CI in this repository is free, and the marketplace and the workflows
  are reachable without credentials.
- Bad: the repository is public, so no token, private URL or personal detail
  may ever be committed; they reach the projects as secrets and variables.
- Bad: a tag created for any reason becomes a template release for Copier. The
  tag discipline above has to be kept by hand.
- Follow-up: path filters on this repository's CI, so that a hook change does
  not run the template builds (step 2). Check in step 2 what `copier update`
  records as `_commit` when several refs point at one commit.

## Pros and cons of the options

### One public repository

- Good: atomic changes; a single source for project settings.
- Bad: three version lines in one place; public by necessity.

### Two repositories

- Good: each half can have its own visibility and its own tag namespace.
- Bad: two clones, cross-repository changes, a compatibility matrix, for a
  single user. It becomes the right choice if one half must be private or is
  used by someone else without the other.

### Three repositories

- Good: the workflows get their own `v1` tag.
- Bad: separates the template from the workflows, the two parts that change
  together.

## More information

The four steps of the work are listed in docs/specs/quality-hooks/design.md.
The split of option 2, if it is ever needed, follows the layering: `plugins/`,
`dotfiles/` and `templates/` on one side; `copier.yml`, `project/` and
`.github/workflows/` on the other.
