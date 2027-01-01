#!/usr/bin/env bash
# Installs the iOS version of the selected Xcode for the simulator, several gigabytes, unless it is there:
#
#   tests/ios/install-ios.sh
#
# For the CI of this repository: the macOS image of GitHub holds Xcode 27.3 without iOS 27.3. In that state, Xcode
# 26.5 refused to build for a device ("iOS 26.5 is not installed", issue 14000 of actions/runner-images), and
# Xcode 26.1 to compile the images of an application (issue 13317).
#
# It tries two downloads at most: users of the image report 10 to 15 minutes for one, and the step of the CI stops
# after 35.
set -euo pipefail

error() { printf 'install-ios.sh: %s\n' "$*" >&2; }

command -v jq > /dev/null || { error "jq is missing. It reads the list of the iOS versions."; exit 1; }
version="$(xcrun --sdk iphoneos --show-sdk-version < /dev/null)" || { error "the selected Xcode has no SDK for iOS."; exit 1; }

# is_installed: stops the script when the answer is not known, which is no reason to download
is_installed() {
  local runtimes installed
  if ! runtimes="$(xcrun simctl list runtimes --json < /dev/null)" ||
    ! installed="$(printf '%s\n' "$runtimes" | jq -e --arg version "$version" '[.runtimes[]
      | select(.platform == "iOS" and .isAvailable and (.version == $version or (.version | startswith($version + "."))))]
      | length')"; then
    error "cannot list the iOS versions that are installed for the simulator."
    exit 1
  fi
  [ "$installed" -gt 0 ]
}

if is_installed; then exit 0; fi
for try in 1 2; do
  echo "iOS $version is not installed for the simulator. Download $try of 2."
  if ! xcodebuild -downloadPlatform iOS < /dev/null; then
    error "the download failed."
    continue
  fi
  # The simulators can see it a little later: two minutes at most.
  for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do
    if is_installed; then echo "iOS $version is installed."; exit 0; fi
    sleep 10
  done
  error "the download ended, but the simulators do not see iOS $version."
done
error "iOS $version could not be installed for the simulator."
exit 1
