#!/usr/bin/env bash
# Says whether a pull request, or a push to main, changes what the tests of this directory check, in the
# current repository:
#
#   tests/android/changed.sh <base> <head>
#
# <base> and <head> are those of the pull request, or the commits of main before and after the push. It
# prints "true" when the change touches the template, the setup of the harness, the shared workflow or the CI,
# "false" otherwise. When git cannot compare the two commits, it prints nothing on the standard output and
# fails.
set -euo pipefail

if [ "$#" -ne 2 ] || [ -z "$1" ] || [ -z "$2" ]; then
  echo "Usage: tests/android/changed.sh <base> <head>" >&2
  exit 2
fi

# "..." compares with the common ancestor: what reached the base since then is no change of the pull
# request. ":/" starts at the root of the repository. The scripts of this directory use templates/ and
# tests/lib.sh.
status=0
git diff --quiet --no-ext-diff "$1...$2" -- \
  :/copier.yml :/project :/templates :/ci :/.github/workflows :/tests/android :/tests/lib.sh || status=$?
case "$status" in
  0) echo false ;;
  1) echo true ;;
  *) echo "changed.sh: git cannot compare $1 and $2" >&2; exit 1 ;;
esac
