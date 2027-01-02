#!/usr/bin/env bash
# Generates a project from the template of the working tree, adds the harness to it as new-project.sh does,
# and commits it:
#
#   tests/android/generate.sh <combination> <directory> [min_sdk]
#
# A combination is "base", without any feature, or features joined by "-" in the order
# navigation-hilt-room. The directory must be empty or not exist yet. Nothing is built.
#
# SONAR=server chooses Sonar. By default, the project has none.
. "$(dirname "$0")/../lib.sh"

combination="${1:-}"; directory="${2:-}"; min_sdk="${3:-}"
case "$combination" in
  base | navigation | hilt | room | navigation-hilt | navigation-room | hilt-room | navigation-hilt-room) ;;
  *) directory="" ;;
esac
if [ -z "$directory" ]; then
  echo "Usage: tests/android/generate.sh <base, or features in the order navigation-hilt-room> <directory> [min_sdk]" >&2
  exit 2
fi

answers=($(feature_answers "$combination" navigation hilt room))
[ -z "$min_sdk" ] || answers+=("min_sdk=$min_sdk")
[ -z "${SONAR:-}" ] || answers+=("sonar=$SONAR")
generate_committed android "$directory" "${answers[@]}"
