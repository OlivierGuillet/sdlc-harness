#!/usr/bin/env bash
# Connects a generated project that chose Sonar: creates it in Sonar when it is not there, then writes in its GitHub
# repository what its CI needs to send an analysis. It can be run again at any time, to finish a run that was stopped
# or to replace a token. "--help" lists the arguments. It runs on a Mac, with bash 3.2.
#
# The token, the address of the server and the organization come from the keychain. The first two are never shown,
# written in a file, or given as an argument or in the environment of a command, since every process of the user can
# read those: curl and gh receive them on their standard input. Here, this means:
# - no here-document and no here-string with a value: bash 3.2 makes a temporary file of them;
# - no output of curl and no error of Sonar, which can quote them: the messages are all written in this script.
set +xva # a trace would show the values, and "a" exports them
set -euo pipefail
unset CDPATH # it makes cd print the directory
# A name that is already exported would stay so, and "local" keeps that. These are all the names that hold a value.
unset ADDRESS TOKEN NEW_TOKEN VALUE BODY ORGANIZATION answer value parameter organization host
exec </dev/null # for every command below

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
PROFILE="Sonar way comprehensive"
SERVER_ADDRESS=harness-sonar-server-url; SERVER_TOKEN=harness-sonar-server-token
CLOUD_ORGANIZATION=harness-sonar-cloud-organization; CLOUD_TOKEN=harness-sonar-cloud-token

usage() {
  cat <<'USAGE'
Usage: ./connect-sonar.sh <directory>
       ./connect-sonar.sh --check <android|ios>

  <directory>             directory of a project that chose Sonar. The script creates the project in Sonar and its
                          connection in its GitHub repository, or replaces this connection
  --check <platform>      only checks the values of the keychain and the access to Sonar
  --help                  prints this text

An Android project goes to your SonarQube server, an iOS project to SonarQube Cloud. Store once what the script
reads in the keychain. Each of these commands asks for the value without showing it:

  for Android, the address of the server, then a user token of an administrator:
USAGE
  printf '  %s\n' "$(store_command "$SERVER_ADDRESS")" "$(store_command "$SERVER_TOKEN")"
  printf '\n  for iOS, the key of the organization, then a token:\n'
  printf '  %s\n' "$(store_command "$CLOUD_ORGANIZATION")" "$(store_command "$CLOUD_TOKEN")"
}

fail() { printf 'error: %s\n' "$*" >&2; exit 1; }
warn() { printf 'warning: %s\n' "$*" >&2; }
wrong_usage() { printf 'error: %s. "%s --help" lists the arguments.\n' "$*" "$0" >&2; exit 2; }
stop() { fail "$1. When the cause is fixed, run again: $AGAIN"; } # once something may have been created

quoted() ( # quoted <text>: as a shell reads it. In a UTF-8 locale, bash 3.2 cuts the characters that are not ASCII.
  LC_ALL=C; printf '%q' "$1"
)
# shellcheck disable=SC2016
store_command() { printf 'security add-generic-password -U -a "$USER" -s %s -w' "$1"; }

# The keychain

# read_keychain <entry> <what it is>: sets VALUE, without the white space around it. When there is none, prints the
# command that stores it and sets missing.
read_keychain() {
  local status=0
  VALUE="$(security find-generic-password -a "${USER:-$(id -un)}" -s "$1" -w 2>/dev/null)" || status=$?
  case "$status" in
    0) ;;
    44) VALUE="" ;; # no such entry
    *) fail "the keychain did not give $1 (status $status). Unlock it with: security unlock-keychain" ;;
  esac
  VALUE="${VALUE#"${VALUE%%[![:space:]]*}"}"
  VALUE="${VALUE%"${VALUE##*[![:space:]]}"}"
  case "$VALUE" in
    '')
      printf 'error: %s is not in the keychain. Store it with: %s\n' "$2" "$(store_command "$1")" >&2
      missing=1
      ;;
    *[[:cntrl:]]*) fail "$2 in the keychain has more than one line. Store it again with: $(store_command "$1")" ;;
  esac
}

is_safe_address() ( # is_safe_address <address>: "https://", or "http://" on this Mac, without a name, a query or a quote
  LC_ALL=C
  case "$1" in *[!]A-Za-z0-9._~:/%[-]*) exit 1 ;; esac
  host="${1#*://}"; host="${host%%/*}"
  case "$1" in
    https://*) [ -n "$host" ] ;;
    http://*) case "$host" in localhost | localhost:* | 127.0.0.1 | 127.0.0.1:*) ;; *) exit 1 ;; esac ;;
    *) exit 1 ;;
  esac
)

# read_connection: sets ADDRESS, TOKEN and, for iOS, ORGANIZATION
read_connection() {
  missing=""
  if [ "$platform" = android ]; then
    read_keychain "$SERVER_ADDRESS" "the address of your SonarQube server"; ADDRESS="$VALUE"
    read_keychain "$SERVER_TOKEN" "the token of your SonarQube server"; TOKEN="$VALUE"
  else
    read_keychain "$CLOUD_ORGANIZATION" "your organization of SonarQube Cloud"; ORGANIZATION="$VALUE"
    read_keychain "$CLOUD_TOKEN" "the token of SonarQube Cloud"; TOKEN="$VALUE"
    ADDRESS="${SONAR_CLOUD_ADDRESS:-https://sonarcloud.io}" # the tests give another one
  fi
  [ -z "$missing" ] || exit 1
  while [ "${ADDRESS%/}" != "$ADDRESS" ]; do ADDRESS="${ADDRESS%/}"; done
  is_safe_address "$ADDRESS" && return
  [ "$platform" = android ] || fail "SONAR_CLOUD_ADDRESS is not an address that starts with https://"
  fail "what the keychain holds as $SERVER_ADDRESS is not an address that starts with https:// and has no name, query or space. Store it again with: $(store_command "$SERVER_ADDRESS")"
}

# The calls to Sonar

setting() { # setting <name> <value>: prints a line of the configuration of curl
  local value="$2"
  value=${value//\\/\\\\}
  value=${value//\"/\\\"}
  printf '%s = "%s"\n' "$1" "$value"
}

request() { # request <GET|POST> <path> [name=value ...]: prints the configuration of curl for this call
  local method="$1" parameter
  setting url "$ADDRESS/api/$2"; shift 2
  setting header "Authorization: Bearer $TOKEN"
  [ "$method" = POST ] || echo get
  for parameter in "$@"; do setting data-urlencode "$parameter"; done
  # A proxy would receive the token in clear.
  case "$ADDRESS" in http://*) setting noproxy "*" ;; esac
}

# call <GET|POST> <path> [name=value ...]: sets CURL_STATUS, HTTP and BODY. False when the call did not succeed.
# curl ignores the settings of the user and follows no redirect, which could give the token to another host.
call() {
  local answer
  CURL_STATUS=0
  answer="$(request "$@" | curl -q --config - --silent --globoff --proto "=${ADDRESS%%:*}" \
    --connect-timeout 10 --max-time 30 --write-out '\n%{http_code}' 2>/dev/null)" || CURL_STATUS=$?
  HTTP="${answer##*$'\n'}"; BODY="${answer%$'\n'*}"
  [ "$CURL_STATUS" = 0 ] || return 1
  case "$HTTP" in 2??) ;; *) return 1 ;; esac
}

json() { printf '%s' "$BODY" | jq -r "$@" 2>/dev/null; } # json <arguments of jq>: reads the last answer

reason() { # says why the last call failed, in words that hold no value
  case "$CURL_STATUS" in
    0) ;;
    6) echo "the name of its host is unknown (curl status 6)"; return ;;
    7) echo "it refuses the connection (curl status 7)"; return ;;
    28) echo "it did not answer in time (curl status 28)"; return ;;
    35 | 60) echo "its certificate is not accepted (curl status $CURL_STATUS)"; return ;;
    *) echo "the call failed (curl status $CURL_STATUS)"; return ;;
  esac
  case "$HTTP" in
    2??) echo "the answer is not the one of Sonar" ;;
    3??) echo "it redirects to another address (HTTP $HTTP)" ;;
    401) echo "it refuses the token (HTTP 401)" ;;
    403) echo "the token does not have this right (HTTP 403)" ;;
    *) echo "it answered HTTP $HTTP" ;;
  esac
}

# Checks, which create nothing

refused_token() { fail "$SONAR refuses the token. Create another one, then store it with: $(store_command "$1")"; }

unreachable() {
  local advice=""
  [ "$platform" != android ] || advice=". If its address is wrong, store it again with: $(store_command "$SERVER_ADDRESS")"
  fail "$SONAR cannot be used: $(reason)$advice"
}

check_server() { # the next steps need an administrator
  if ! call GET users/current; then
    [ "$CURL_STATUS$HTTP" != 0401 ] || refused_token "$SERVER_TOKEN"
    unreachable
  fi
  case "$(json '.permissions.global | arrays | index("admin") != null')" in
    true) ;;
    false) fail "the token of your SonarQube server is not a user token of an administrator. Create one, then store it with: $(store_command "$SERVER_TOKEN")" ;;
    *) unreachable ;;
  esac
}

check_cloud() {
  if ! call GET authentication/validate; then
    [ "$CURL_STATUS$HTTP" != 0401 ] || refused_token "$CLOUD_TOKEN"
    unreachable
  fi
  case "$(json .valid)" in true) ;; false) refused_token "$CLOUD_TOKEN" ;; *) unreachable ;; esac

  call GET organizations/search "organizations=$ORGANIZATION" || unreachable
  case "$(json 'if .organizations | length == 0 then "unknown" else .organizations[0].actions.provision == true end')" in
    true) ;;
    unknown) fail "SonarQube Cloud does not know your organization. Store its key again with: $(store_command "$CLOUD_ORGANIZATION")" ;;
    false) fail "the token of SonarQube Cloud cannot create projects in your organization. Create one with an account that can, then store it with: $(store_command "$CLOUD_TOKEN")" ;;
    *) unreachable ;;
  esac
}

check_access() {
  if [ "$platform" = android ]; then SONAR="your SonarQube server"; else SONAR="SonarQube Cloud"; fi
  read_connection
  if [ "$platform" = android ]; then check_server; else check_cloud; fi
}

# read_project: checks the project and sets platform
read_project() {
  local path choice
  path="$(cd -- "$directory" 2>/dev/null && pwd -P)" || fail "$directory is not a directory that can be read"
  directory="$path"
  platform="$(sed -n 's/^platform: *//p' "$directory/.copier-answers.yml" 2>/dev/null)" || platform=""
  case "$platform" in
    android) choice=server ;;
    ios) choice=cloud ;;
    *) fail "$directory is not a project of new-project.sh: its .copier-answers.yml names no platform" ;;
  esac
  [ -f "$directory/sonar-project.properties" ] ||
    fail "this project did not choose Sonar. Choose it with: cd $(quoted "$directory") && copier update --defaults --data sonar=$choice"
  AGAIN="$(quoted "$HERE/connect-sonar.sh") $(quoted "$directory")"
}

# read_repository: sets repository and key
read_repository() {
  repository="$(github repo view --json nameWithOwner | jq -r .nameWithOwner)" ||
    fail "the GitHub repository of $directory could not be found. \"gh auth status\" says whether gh is signed in"
  LC_ALL=C expr "$repository" : '[A-Za-z0-9._-]\{1,\}/[A-Za-z0-9._-]\{1,\}$' >/dev/null ||
    fail "GitHub gave a name of repository that Sonar would not accept"
  key="${repository/\//_}"
}

# GitHub

github() { (cd "$directory" && GH_PROMPT_DISABLED=1 gh "$@"); } # gh finds the repository from the current directory

write() { # write <secret|variable> <name> <value>
  printf '%s' "$3" | github "$1" set "$2" --repo "$repository" >/dev/null ||
    stop "the $1 $2 could not be written in $repository, for the reason above"
}

# The project in Sonar

# prepare_project: creates it when Sonar does not have it, and applies its settings until its first analysis. A run that
# was stopped is thus finished by the next one, and a project that was analysed belongs to its owner.
prepare_project() {
  local organization
  if ! call GET components/show "component=$key"; then
    [ "$CURL_STATUS$HTTP" = 0404 ] || fail "$SONAR did not say whether it has the project $key: $(reason)"
    create_project
    apply_settings
    echo "Created in Sonar: $key"
    return
  fi
  json -e .component.key >/dev/null || fail "$SONAR did not say whether it has the project $key: $(reason)"
  if [ "$platform" = ios ]; then
    organization="$(json -e .component.organization)" ||
      fail "$SONAR did not say in which organization the project $key is: $(reason)"
    [ "$organization" = "$ORGANIZATION" ] ||
      fail "the project $key is in another organization of SonarQube Cloud than the one of the keychain. Store the key of its organization with: $(store_command "$CLOUD_ORGANIZATION")"
  fi
  if json -e .component.analysisDate >/dev/null; then
    echo "Found in Sonar: $key, with its settings unchanged"
  else
    apply_settings
    echo "Found in Sonar: $key, ${applied:+never analysed. Set now: }${applied:-with its settings unchanged}"
  fi
}

create_project() {
  if [ "$platform" = android ]; then
    call POST projects/create "project=$key" "name=${repository#*/}" visibility=private mainBranch=main
  else
    call POST projects/create "organization=$ORGANIZATION" "project=$key" "name=${repository#*/}" visibility=private \
      newCodeDefinitionType=days newCodeDefinitionValue=30
  fi || stop "$SONAR could not create the project $key: $(reason)"
}

# apply_settings: sets applied, the list of what it changed. On Cloud, the new code period comes with the creation.
apply_settings() {
  local branch
  applied=""
  call GET project_branches/list "project=$key" && branch="$(json -e '.branches[] | select(.isMain) | .name')" ||
    stop "the branches of $key could not be read in Sonar: $(reason)"
  if [ "$branch" != main ]; then # "master", in a new project of Cloud
    call POST project_branches/rename "project=$key" name=main ||
      stop "the main branch of $key could not be named \"main\" in Sonar: $(reason)"
    applied="main as the main branch"
  fi
  [ "$platform" = android ] || return 0
  call POST new_code_periods/set "project=$key" branch=main type=NUMBER_OF_DAYS value=30 ||
    stop "the last 30 days could not be set as the new code of $key: $(reason)"
  applied="$applied${applied:+, }the last 30 days as new code"
  if call POST qualityprofiles/add_project language=kotlin "project=$key" "qualityProfile=$PROFILE"; then
    applied="$applied, the Kotlin profile \"$PROFILE\""
  elif [ "$CURL_STATUS$HTTP" = 0404 ]; then
    echo "Your server has no Kotlin profile \"$PROFILE\": choose it for $key in Sonar after an update of the server."
  else
    stop "the profile \"$PROFILE\" could not be given to $key: $(reason)"
  fi
}

# create_token: sets NEW_TOKEN, which can only analyse this project, and new_name
create_token() {
  new_name="harness-$key-$(date -u +%Y%m%dT%H%M%SZ)"
  call POST user_tokens/generate type=PROJECT_ANALYSIS_TOKEN "projectKey=$key" "name=$new_name" &&
    NEW_TOKEN="$(json -e '.token | strings | select(. != "")')" || stop "the token of $key could not be created: $(reason)"
  BODY=""
}

# revoke_previous_tokens: revokes those that this script made for this project, except the new one. The key of another
# project can start with this one, so the whole name has to match.
revoke_previous_tokens() {
  local names name
  call GET user_tokens/search && names="$(json --arg prefix "harness-$key-" --arg new "$new_name" '.userTokens[].name
    | select(. != $new and startswith($prefix) and (.[$prefix | length:] | test("^[0-9]{8}T[0-9]{6}Z$")))')" ||
    { warn "the previous token of $key may still be valid, because the tokens could not be listed: $(reason). To revoke it, run again: $AGAIN"; return; }
  for name in $names; do
    call POST user_tokens/revoke "name=$name" ||
      warn "the previous token $name is still valid: $(reason). To revoke it, run again: $AGAIN"
  done
}

warn_about_old_hook() {
  grep -q store-coverage.sh "$directory/.githooks/pre-push" 2>/dev/null ||
    warn "the pre-push hook of this project does not store the coverage for Sonar. Update it with: $(quoted "$HERE/templates/ios-setup.sh") $(quoted "$directory")"
}

directory=""; platform=""
case "${1:-}" in
  -h | --help) usage; exit 0 ;;
  --check)
    case "${2:-}" in android | ios) platform="$2" ;; *) wrong_usage "--check needs a platform: android or ios" ;; esac
    [ "$#" = 2 ] || wrong_usage "--check accepts nothing after the platform"
    ;;
  -*) wrong_usage "unknown option: $1" ;;
  '') wrong_usage "the directory of the project is missing" ;;
  *)
    [ "$#" = 1 ] || wrong_usage "only one directory is accepted, not also: $2"
    directory="$1"
    ;;
esac

# 1. Checks, which create nothing

missing=""
for tool in jq curl ${directory:+gh git}; do
  command -v "$tool" >/dev/null 2>&1 && continue
  printf 'error: %s is not installed. Install it, for example with: brew install %s\n' "$tool" "$tool" >&2
  missing=1
done
[ -z "$missing" ] || exit 1
command -v security >/dev/null 2>&1 || fail "the command security is missing. This script reads the keychain of macOS: run it on your Mac"

if [ -n "$directory" ]; then
  # In a git hook, these variables would lead gh to the repository of the hook, which would receive the token.
  # shellcheck disable=SC2046
  unset $(git rev-parse --local-env-vars)
  read_project
fi
check_access
if [ -z "$directory" ]; then echo "Checked: $SONAR accepts the token of the keychain"; exit 0; fi
read_repository

# 2. The project in Sonar, then its connection in GitHub, which changes only when all the rest is ready

prepare_project
if [ "$platform" = android ]; then
  create_token
  write secret SONAR_HOST_URL "$ADDRESS"
else
  NEW_TOKEN="$TOKEN" # the Free plan has no token for a single project
  write variable SONAR_ORGANIZATION "$ORGANIZATION"
fi
write variable SONAR_PROJECT_KEY "$key"
write secret SONAR_TOKEN "$NEW_TOKEN"
[ "$platform" != android ] || revoke_previous_tokens # only now: a failure above leaves the project with a valid token
[ "$platform" != ios ] || warn_about_old_hook
echo "Connected: $repository, to $SONAR. Its CI sends an analysis when a commit reaches main."
