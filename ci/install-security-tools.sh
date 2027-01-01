#!/usr/bin/env bash
# Installs the security tools that ci/android-security.sh and ci/ios-security.sh run, for Linux x64 and
# macOS arm64:
#
#   ci/install-security-tools.sh <directory>
#
# puts gitleaks, osv-scanner, semgrep and mobsfscan in <directory>/bin, to add to the PATH. It changes
# nothing outside <directory> and can be run again. It needs curl, shasum and Python 3.10 to 3.14.
#
# The two Python tools, and every package they need, are installed as ci/<tool>-requirements.txt says, with
# exact versions and checksums. README.md says how to raise a version.
set -euo pipefail
unset CDPATH

GITLEAKS=8.30.1
OSV_SCANNER=2.8.1

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"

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

# find_python: prints a Python for which every package has a wheel, the one of ubuntu-24.04 first. A package of
# mobsfscan, ruamel.yaml.clib 0.2.15, has none for Python 3.15.
find_python() {
  local candidate
  for candidate in python3.12 python3.13 python3.14 python3.11 python3.10 python3; do
    if "$candidate" -c 'import sys, venv; sys.exit(not (3, 10) <= sys.version_info[:2] <= (3, 14))' > /dev/null 2>&1 < /dev/null; then
      command -v "$candidate"
      return
    fi
  done
  error "no Python 3.10 to 3.14 with the venv module was found. Install one, for example with \"brew install python@3.12\" or \"apt install python3.12-venv\"."
  return 1
}

download() { # download <URL> <file> <SHA-256>
  curl --fail --silent --show-error --location --proto '=https' --retry 3 --output "$2" "$1" < /dev/null
  printf '%s  %s\n' "$3" "$2" | shasum -a 256 -c - > /dev/null 2>&1 || {
    error "wrong checksum: $1"
    return 1
  }
}

# install_python_tool <name>: gives the tool an environment of its own. pip refuses a package whose version or
# checksum is not in the file. It never builds one, which would download other packages that no file pins.
install_python_tool() {
  # --clear: an environment of an earlier run, made by another Python or with other packages, is emptied first.
  "$python" -m venv --clear "$environments/$1" < /dev/null
  "$environments/$1/bin/python" -m pip install --quiet --no-input --no-cache-dir --disable-pip-version-check \
    --only-binary :all: --require-hashes --requirement "$here/$1-requirements.txt" < /dev/null
}

install_command() { # install_command <file>: makes the standard input an executable file
  cat > "$work/command"
  chmod +x "$work/command"
  mv -f "$work/command" "$1"
}

# start_mobsfscan: prints the program that starts mobsfscan
start_mobsfscan() {
  cat <<'PYTHON'
# Written by install-security-tools.sh. mobsfscan skips, without saying so, every file whose path holds
# one of the words of IGNORE_PATHS, such as "spec" in AspectRatio.kt. Only the .mobsf of the project
# decides what is not scanned.
import sys

from mobsfscan import settings, utils
from mobsfscan.__main__ import main

settings.IGNORE_PATHS.clear()  # fails with a version that no longer has this setting
if utils.get_config(["/dev/null"], False)["ignore_paths"]:
    sys.exit("start-mobsfscan.py: this version of mobsfscan still ignores paths")
main()
PYTHON
}

# semgrep_of_mobsfscan: prints the semgrep that mobsfscan calls. mobsfscan takes a Semgrep that stops
# without a word, for example killed for lack of memory, for one that found nothing.
semgrep_of_mobsfscan() {
  printf '#!/usr/bin/env bash\nsemgrep=%q\n' "$environments/mobsfscan/bin/semgrep"
  cat <<'BASH'
status=0
report="$("$semgrep" "$@")" || status=$?
if [ "$status" != 0 ] || [ -z "$report" ]; then
  echo "Semgrep stopped without a report (exit status $status)" >&2
  exit 1
fi
printf '%s\n' "$report"
BASH
}

python="$(find_python)"
mkdir -p "$1/bin"
directory="$(cd "$1" && pwd -P)"
environments="$directory/environments"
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

# Each command puts its own environment first on the PATH. mobsfscan calls the semgrep it finds there, needs
# the version it was released with, and scans less without an error with another one.
install_python_tool semgrep
printf '#!/usr/bin/env bash\nPATH=%q:"$PATH" exec %q "$@"\n' \
  "$environments/semgrep/bin" "$environments/semgrep/bin/semgrep" | install_command "$directory/bin/semgrep"

install_python_tool mobsfscan
start_mobsfscan > "$environments/mobsfscan/start-mobsfscan.py"
mkdir -p "$environments/mobsfscan/checked"
semgrep_of_mobsfscan | install_command "$environments/mobsfscan/checked/semgrep"
# -I: Python must not load a module from the scanned project, which is the current directory.
printf '#!/usr/bin/env bash\nPATH=%q:%q:"$PATH" exec %q -I %q "$@"\n' \
  "$environments/mobsfscan/checked" "$environments/mobsfscan/bin" "$environments/mobsfscan/bin/python" \
  "$environments/mobsfscan/start-mobsfscan.py" | install_command "$directory/bin/mobsfscan"
