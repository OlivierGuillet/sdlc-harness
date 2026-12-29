# 0008. In CI, Robolectric comes from Google's mirror of Maven Central

- Status: Accepted
- Date: 2026-12-30
- Deciders: repository owner
- Related: docs/specs/android-template/design.md (REQ-android-template-5.13), ADR 0001, ADR 0004

## Context and problem statement

Two CI runs of this repository failed because Maven Central answered with the status 429 (too many
requests) on the same file: `nativeruntime-dist-compat-1.0.20.jar` of Robolectric, 164 MB, the largest
dependency of a generated project. The second time, Gradle tried 8 times over 2 minutes and almost
nothing else was being downloaded. Another job that started 3 seconds later, on another runner, got the
file. Other projects report the same refusal on GitHub runners. The rule that Maven Central applies is not
published; a limit per IP address, which runners share, is likely but not proven.

A cache helps only once it is full: the first run of a new project always downloads the file.

## Decision drivers

- The first run of a new project must not depend on the runner it gets.
- A correction must reach existing projects. `copier update` never changes their `settings.gradle.kts`.
- Generated projects should hold no workaround for a problem of the CI.

## Considered options

1. Google's mirror of Maven Central for the group `org.robolectric`, set by the shared workflow and by the
   CI of this repository.
2. The same mirror in the `settings.gradle.kts` of the template.
3. Retries and caches only.

## Decision outcome

Chosen option: **the mirror, in CI only**, through a Gradle init script of this repository. Retries and
caches stay, for all the other files.

### Consequences

- Good: every project gets it, and any later correction, through `v1`.
- Good: Robolectric itself already turns to this mirror for its Android images.
- Bad: CI trusts a second host, run by Google, for this group. The file that failed has the same size and
  the same SHA-1 on both hosts.
- Bad: CI and a developer machine download these files from different hosts.
- Bad: if the mirror answers 429 or 5xx until the last try, or cannot be reached, the build fails even when
  Maven Central works. Gradle turns to Maven Central only after a 404 or a 403 of the mirror.
- Bad: if Maven Central refuses another file for a long time, the run still fails.

## Pros and cons of the other options

- In the template: one source everywhere, but each later change has to be made by hand in every project.
- Retries and caches only: nothing to trust or maintain, but this is what failed.
