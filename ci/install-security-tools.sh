#!/usr/bin/env bash
# Installs the security tools that ci/android-security.sh runs, for Linux x64 and macOS arm64:
#
#   ci/install-security-tools.sh <directory>
#
# puts gitleaks, osv-scanner, semgrep and mobsfscan in <directory>/bin, to add to the PATH. It changes
# nothing outside <directory> and can be run again. It needs curl, shasum and Python 3.10 or later.
set -euo pipefail
unset CDPATH

GITLEAKS=8.30.1
OSV_SCANNER=2.8.1
SEMGREP=1.190.0
MOBSFSCAN=1.2.0

error() { printf 'install-security-tools.sh: %s\n' "$*" >&2; }

if [ "$#" -ne 1 ] || [ -z "$1" ]; then
  echo "Usage: ci/install-security-tools.sh <directory>" >&2
  exit 2
fi

# The checksums are those of the release pages. A new version needs new ones.
case "$(uname -s) $(uname -m)" in
  "Linux x86_64")
    gitleaks_file="gitleaks_${GITLEAKS}_linux_x64.tar.gz"
    gitleaks_sha256=551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb
    osv_scanner_file=osv-scanner_linux_amd64
    osv_scanner_sha256=57f5f728d1d2e5fe74c38e9e900d3ce707316b206360cfc3a798eb997d183b1f
    ;;
  "Darwin arm64")
    gitleaks_file="gitleaks_${GITLEAKS}_darwin_arm64.tar.gz"
    gitleaks_sha256=b40ab0ae55c505963e365f271a8d3846efbc170aa17f2607f13df610a9aeb6a5
    osv_scanner_file=osv-scanner_darwin_arm64
    osv_scanner_sha256=93c32a5854767fe0d99a5065ee082d9d9f62a20499b3dae2d0d7d21e62d84fe5
    ;;
  *)
    error "no tools for $(uname -s) $(uname -m), only for Linux x64 and macOS arm64."
    exit 1
    ;;
esac

find_python() { # prints a Python that the tools support, the one of ubuntu-24.04 first
  local candidate
  for candidate in python3.12 python3.13 python3.14 python3.15 python3.11 python3.10 python3; do
    if "$candidate" -c 'import sys, venv; sys.exit(sys.version_info < (3, 10))' > /dev/null 2>&1 < /dev/null; then
      command -v "$candidate"
      return
    fi
  done
  error "no Python 3.10 or later with the venv module was found."
  return 1
}

download() { # download <URL> <file> <SHA-256>
  curl --fail --silent --show-error --location --proto '=https' --retry 3 --output "$2" "$1" < /dev/null
  printf '%s  %s\n' "$3" "$2" | shasum -a 256 -c - > /dev/null 2>&1 || {
    error "wrong checksum: $1"
    return 1
  }
}

# install_python_tool <name> <version>: gives the tool an environment of its own, and a command that puts
# this environment first on the PATH. mobsfscan calls the semgrep it finds there, needs the version it
# was released with, and scans less without an error with another one.
install_python_tool() {
  local environment="$directory/environments/$1"
  "$python" -m venv "$environment" < /dev/null
  "$environment/bin/python" -m pip install --quiet --no-input --no-cache-dir --disable-pip-version-check \
    "$1==$2" < /dev/null
  {
    echo '#!/usr/bin/env bash'
    printf 'PATH=%q:"$PATH" exec %q "$@"\n' "$environment/bin" "$environment/bin/$1"
  } > "$work/$1"
  chmod +x "$work/$1"
  mv -f "$work/$1" "$directory/bin/$1"
}

python="$(find_python)"
mkdir -p "$1/bin"
directory="$(cd "$1" && pwd -P)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# Both files are checked before one of them can run.
download "https://github.com/gitleaks/gitleaks/releases/download/v$GITLEAKS/$gitleaks_file" \
  "$work/gitleaks.tar.gz" "$gitleaks_sha256"
download "https://github.com/google/osv-scanner/releases/download/v$OSV_SCANNER/$osv_scanner_file" \
  "$work/osv-scanner" "$osv_scanner_sha256"
tar -xzf "$work/gitleaks.tar.gz" -C "$work" gitleaks
chmod +x "$work/gitleaks" "$work/osv-scanner"
mv -f "$work/gitleaks" "$work/osv-scanner" "$directory/bin/"

install_python_tool semgrep "$SEMGREP"
install_python_tool mobsfscan "$MOBSFSCAN"
