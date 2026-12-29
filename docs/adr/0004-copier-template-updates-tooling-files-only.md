# 0004. The Copier template updates the tooling files only

- Status: Accepted
- Date: 2026-12-29
- Deciders: repository owner
- Related: docs/specs/android-template/design.md (REQ-android-template-4.1 to 4.5), ADR 0001

## Context and problem statement

New Android projects come from a Copier template in this repository. Copier can also
update a project it created. Application code diverges from the template from the first
day, and Dependabot changes the library versions, while the check script, the CI call and
the lint rules should keep improving everywhere. What should an update touch?

## Decision drivers

- An update must never overwrite application code or a library version.
- Two tools must not own the same lines.
- An improvement to the tooling must reach existing projects.

## Considered options

1. Update a short list of tooling files, generate everything else once.
2. Update every file of the template.
3. Generate once, never update.

## Decision outcome

Chosen option: **update the tooling files only**. The design lists them. `copier.yml`
excludes all the others when the operation is an update, and a test fails when a new
template file is in neither list.

### Consequences

- Good: `copier update` can be run without reading a diff of the application.
- Good: the Gradle plugins of the quality tools carry their versions in a tooling file, so
  an update never depends on the version catalog of the project.
- Bad: an improvement to the skeleton (a new theme, a newer navigation recipe) reaches new
  projects only.
- Bad: a tooling file changed in a project can conflict. Copier then leaves markers.
- The question ADR 0001 left open is answered: Copier records `git describe --tags`, and the
  `v1` branch on the same commit does not appear in it.

## Pros and cons of the other options

- Every file: improvements to the skeleton travel, but arrive as conflicts in code that has
  moved on, and collide with Dependabot on every version.
- Never: no conflict, and the state of the old generator, whose projects could not be fixed.
