#!/usr/bin/env bash
# Says for which platforms a pull request, or a push to main, changes what the tests of tests/android and
# tests/ios check, in the current repository:
#
#   tests/changed.sh <base> <head>
#
# <base> and <head> are those of the pull request, or the commits of main before and after the push. It
# prints "android=<true|false>" and "ios=<true|false>", in the form of GITHUB_OUTPUT. When git cannot compare
# the two commits, it prints nothing on the standard output and fails.
set -euo pipefail

if [ "$#" -ne 2 ] || [ -z "$1" ] || [ -z "$2" ]; then
  echo "Usage: tests/changed.sh <base> <head>" >&2
  exit 2
fi

# "..." compares with the common ancestor: what reached the base since then is no change of the pull
# request. A file that moves counts under its two names. With -z, git does not put a name between quotes.
files="$(git diff --name-only --no-renames --no-relative -z "$1...$2" -- | tr '\0' '\n')" || {
  echo "changed.sh: git cannot compare $1 and $2" >&2
  exit 1
}

android=false ios=false
while IFS= read -r file; do
  # The first line that matches decides: what belongs to one platform comes before what both use.
  case "$file" in
    project/android/* | ci/android-security.sh | ci/*.init.gradle.kts | .github/workflows/android-ci.yml | \
      templates/android* | tests/android/*) android=true ;;
    project/ios/* | ci/ios-security.sh | ci/stored-coverage.sh | .github/workflows/ios-quality.yml | templates/ios* | \
      tests/ios/*) ios=true ;;
    templates/web*) ;; # no project template uses them
    copier.yml | ci/* | .github/workflows/ci.yml | templates/* | tests/lib.sh | tests/changed.sh) android=true ios=true ;;
  esac
done <<< "$files"
printf 'android=%s\nios=%s\n' "$android" "$ios"
