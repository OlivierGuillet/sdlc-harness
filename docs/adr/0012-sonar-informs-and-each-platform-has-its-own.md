# 0012. Sonar informs without blocking, on the server for Android and on Cloud for iOS

- Status: Accepted
- Date: 2027-01-01
- Deciders: repository owner
- Related: docs/specs/sonar/design.md (REQ-sonar-1.1, 2.1 to 2.3, 3.1 to 3.5), ADR 0005

## Context and problem statement

The owner wants one place that shows the coverage and the quality measures of each project. The lint, the tests
and the security tools already block what must not be merged. Where do the projects go, and what does a bad
result of Sonar change?

## Decision drivers

- The owner has a SonarQube Community server. It analyses Kotlin but not Swift, and `main` only.
- SonarQube Cloud Free analyses Swift and the pull requests to `main`, for 50,000 lines in total.
- A failure of an external service must not stop the work.

## Considered options

1. Android on the server, iOS on Cloud, and nothing blocks.
2. Both on Cloud.
3. Both on the server, with the plugins `sonar-apple` and `sonarqube-community-branch-plugin`.
4. The same places as option 1, with the quality gate blocking.

## Decision outcome

Chosen option: **Android on the server, iOS on Cloud, and nothing blocks.** A failed analysis, a failed gate and
a missing connection leave the result of the CI unchanged.

### Consequences

- Good: the 50,000 lines are kept for iOS, and the Android code stays on the server of the owner.
- Good: an outage or an expired token only gives a warning.
- Bad: two dashboards.
- Bad: a problem of an Android project shows in Sonar after the merge, not before.
- Bad: nobody is forced to look at the results.
- Bad: on the Free plan, no token is limited to one project. Each iOS repository holds one with the rights
  of the owner.

## Pros and cons of the other options

- Both on Cloud: one dashboard and the pull requests of Android, but the limit is shared and the
  Android code leaves the server.
- Both on the server: one dashboard and no limit. `sonar-apple` brings no rule of its own, knows Swift 5 only,
  and its code has not changed since June 2025. The branch plugin is maintained, but replaces a part of the
  server and has to follow each of its versions.
- A blocking gate: the gates of Cloud Free cannot be changed, and ask for 80 % of coverage on the new code.
