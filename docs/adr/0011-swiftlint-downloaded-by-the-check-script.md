# 0011. The check script of iOS projects downloads SwiftLint and has its own simulator

- Status: Proposed
- Date: 2026-12-31
- Deciders: repository owner
- Related: docs/specs/ios-template/design.md (REQ-ios-template-3.5, 3.6, 3.11, 3.13), ADR 0002, ADR 0009

## Context and problem statement

`scripts/check.sh` needs two things that Xcode does not give ready to use: SwiftLint, in the same version on the
Mac and in CI, and a simulator to run the tests. Both have to be there without a step by hand.

## Decision drivers

- The same code must give the same result on the Mac and on Linux.
- The check runs at the end of each turn: seconds matter.
- It must not disturb what the owner does in Xcode.

## Considered options

For SwiftLint: a pinned download by the script; Homebrew; a Swift package plugin.

For the simulator: one created by the script and left running; an existing one; one stopped after each run.

## Decision outcome

Chosen options: **a pinned download**, with its SHA-256, into `.build/tools/` of the checkout, and **a simulator
named `Harness tests`**, shared by all the projects, created by the script and left running.

SwiftLint runs without SourceKit, which leaves out one default rule, `statement_position`, and gives the same
rules on both systems. swift-format comes from Xcode on the Mac and from the Swift of the runner on Linux.

### Consequences

- Good: nothing to install, and `copier update` raises the version of SwiftLint everywhere.
- Good: tests take 5 to 20 seconds instead of about a minute.
- Good: a blocked test only costs the simulator of the script.
- Bad: 12 MB per checkout, and the first run needs the network.
- Bad: a simulator without a window stays in memory until the Mac restarts or it is shut down.
- Bad: only one check of this kind runs at a time on the Mac. The others wait.
- Bad: swift-format is not pinned. Two versions that format differently would make the CI refuse code that the
  Mac accepts. The workflow would then install a chosen version.

## Pros and cons of the other options

- Homebrew: usual, but only the latest version is offered, so the Mac and the CI end up apart.
- Package plugin: pinned, but it adds a dependency to the application and needs a build to lint.
- Existing simulator: nothing to create, but the tests replace the application that the owner is running.
- Simulator stopped after each run: no memory kept, about one minute per turn.
