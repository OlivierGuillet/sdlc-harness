#!/usr/bin/env bash
# Generates a project from the template of the working tree, adds the harness to it as new-project.sh does,
# and commits it:
#
#   tests/ios/generate.sh <combination> <directory> [min_ios]
#
# A combination is "base", without any feature, or features joined by "-" in the order
# navigation-swiftdata. The directory must be empty or not exist yet. Nothing is built.
#
# SONAR=cloud chooses Sonar. By default, the project has none.
. "$(dirname "$0")/../lib.sh"

combination="${1:-}"; directory="${2:-}"; min_ios="${3:-}"
case "$combination" in
  base | navigation | swiftdata | navigation-swiftdata) ;;
  *) directory="" ;;
esac
if [ -z "$directory" ]; then
  echo "Usage: tests/ios/generate.sh <base, or features in the order navigation-swiftdata> <directory> [min_ios]" >&2
  exit 2
fi

answers=($(feature_answers "$combination" navigation swiftdata))
[ -z "$min_ios" ] || answers+=("min_ios=$min_ios")
[ -z "${SONAR:-}" ] || answers+=("sonar=$SONAR")
generate_committed ios "$directory" "${answers[@]}"
