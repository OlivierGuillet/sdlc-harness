# 0009. iOS projects are built and tested on the Mac, linted and scanned on Linux

- Status: Proposed
- Date: 2026-12-31
- Deciders: repository owner
- Related: docs/specs/ios-template/design.md (REQ-ios-template-3.6, 5.2, 5.13, 7.1, 7.2, 9.1), ADR 0001, ADR 0005

## Context and problem statement

An iOS application only builds on macOS. The projects are private repositories on GitHub Free, whose 2,000
minutes a month leave no room for macOS runners. Android projects are built again in CI from the pushed
commit. Something else has to play that part for iOS.

## Decision drivers

- One person works on these projects.
- A new project should need no setup by hand.
- The owner has no Apple Developer account yet.
- What is pushed must be what was tested.

## Considered options

1. Build and test on the Mac, at the end of each turn and before each push. Lint and security on Linux.
2. The same, plus Xcode Cloud for each pull request.
3. A macOS runner of GitHub.

## Decision outcome

Chosen option: **the Mac builds and tests, Linux lints and scans.** The check before a push refuses a checkout
that is not exactly the pushed commit, because nothing builds that commit afterwards.

The CI of this repository does use macOS runners, to build the generated projects. It is public, so they are
free and take none of the 2,000 minutes.

### Consequences

- Good: no setup per project and no paid account before the first delivery.
- Good: a run on GitHub takes a few minutes of Linux.
- Bad: `git push --no-verify` escapes the build and the tests, and GitHub shows a green run. Its summary
  therefore says that it does not build.
- Bad: unfinished work has to be committed or set aside before a push.
- Bad: tests run on the newest iOS that is installed. The compiler guards the older versions, not their
  behaviour.
- Follow-up: the delivery script (`docs/specs/ios-release/`) builds and tests again from a clean copy.

## Pros and cons of the other options

- Xcode Cloud: an independent check with 25 hours a month included, but a first workflow to create in Xcode
  for each project, and a paid account from the first pull request. It can be added later.
- macOS runner: the same check as Android, but macOS minutes cost more than Linux ones and would
  use up the monthly allowance.
