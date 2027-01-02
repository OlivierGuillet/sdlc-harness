#!/usr/bin/env bash
# Installs the scanner that ci/sonar.sh runs, for Linux x64 and macOS arm64:
#
#   ci/install-sonar-scanner.sh <directory>
#
# puts sonar-scanner in <directory>/bin, to add to the PATH. The archive holds the Java that the scanner needs. It
# changes nothing outside <directory> and can be run again. It needs curl, shasum and unzip.
set -euo pipefail
unset CDPATH

SONAR_SCANNER=8.5.0.16571

error() { printf 'install-sonar-scanner.sh: %s\n' "$*" >&2; }

if [ "$#" -ne 1 ] || [ -z "$1" ]; then
  echo "Usage: ci/install-sonar-scanner.sh <directory>" >&2
  exit 2
fi

# A new version needs new checksums. Sonar publishes them next to the archives, in <archive>.sha256.
case "$(uname -s) $(uname -m)" in
  "Linux x86_64")
    name="$SONAR_SCANNER-linux-x64"
    sha256=62a200079f5ed38682e59ce5fb507f75b7a3c8dd672cfaf647be15a2406422cd
    ;;
  "Darwin arm64")
    name="$SONAR_SCANNER-macosx-aarch64"
    sha256=b4470a59d7705ac6283caf50664afc45f58a3226eb3e5eef3a782c371e63bd57
    ;;
  *)
    error "no scanner for $(uname -s) $(uname -m), only for Linux x64 and macOS arm64."
    exit 1
    ;;
esac

mkdir -p "$1/bin"
directory="$(cd "$1" && pwd -P)"
work="$(mktemp -d)"
trap 'rm -rf "${work:?}"' EXIT

url="https://binaries.sonarsource.com/Distribution/sonar-scanner-cli/sonar-scanner-cli-$name.zip"
curl --fail --silent --show-error --location --proto '=https' --retry 3 --output "$work/scanner.zip" "$url" < /dev/null
printf '%s  %s\n' "$sha256" "$work/scanner.zip" | shasum -a 256 -c - > /dev/null 2>&1 || {
  error "wrong checksum: $url"
  exit 1
}
unzip -q "$work/scanner.zip" -d "$work" < /dev/null

rm -rf "${directory:?}/sonar-scanner"
mv "$work/sonar-scanner-$name" "$directory/sonar-scanner"
# The scanner follows the link to find its own files.
ln -sf ../sonar-scanner/bin/sonar-scanner "$directory/bin/sonar-scanner"
