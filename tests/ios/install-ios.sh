#!/usr/bin/env bash
# Installs the iOS version of the selected Xcode for the simulator, several gigabytes, unless it is there:
#
#   tests/ios/install-ios.sh
#
# For the CI of this repository: the macOS image of GitHub holds Xcode 27.3 without iOS 27.3. In that state, Xcode
# 26.5 refused to build for a device ("iOS 26.5 is not installed", issue 14000 of actions/runner-images), and
# Xcode 26.1 to compile the images of an application (issue 13317).
set -euo pipefail

version="$(xcrun --sdk iphoneos --show-sdk-version < /dev/null)"

is_installed() {
  xcrun simctl list runtimes --json < /dev/null | jq -e --arg version "$version" 'any(.runtimes[];
    .platform == "iOS" and .isAvailable and (.version == $version or (.version | startswith($version + "."))))' > /dev/null
}

# A download can fail, or end well before the simulators see its result.
for _ in 1 2 3; do
  if is_installed; then exit 0; fi
  echo "iOS $version is not installed for the simulator. Downloading it."
  xcodebuild -downloadPlatform iOS < /dev/null || true
done
is_installed || { echo "install-ios.sh: iOS $version could not be installed for the simulator." >&2; exit 1; }
