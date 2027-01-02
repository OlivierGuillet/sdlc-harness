#!/usr/bin/env bash
# Creates an Android or iOS project from the template, adds the harness to it, commits it, then creates its
# private GitHub repository, connects it to Sonar when this is asked for, and pushes it. "--help" lists the options.
# It runs with bash 3.2.
#
# It checks everything before it creates anything, and asks nothing: what would ask a question fails.
# The answers are checked by Copier, with the rules of copier.yml.
set -euo pipefail
unset CDPATH # it makes cd print the directory
exec </dev/null # for every command below

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
ANDROID_FEATURES="navigation,hilt,room"
IOS_FEATURES="navigation,swiftdata"

usage() {
  cat <<'USAGE'
Usage: ./new-project.sh --platform <android|ios> --name <name> --id <identifier> [option ...] <directory>

  --platform <platform>   platform of the application: android or ios
  --name <name>           name of the application, for example "My App"
  --id <identifier>       application ID for Android, bundle identifier for iOS, for example
                          com.example.myapp
  --with <features>       features to include, separated by commas: navigation, hilt, room for Android,
                          navigation, swiftdata for iOS
  --min-sdk <number>      for Android: minimum SDK, instead of the default one of the template
  --min-ios <version>     for iOS: minimum iOS version, instead of the default one of the template
  --repo <name>           name of the GitHub repository, "name" or "owner/name". By default, the name
                          of the directory
  --sonar                 sends the analyses of the project to Sonar: your SonarQube server for Android,
                          SonarQube Cloud for iOS. "connect-sonar.sh --help" says what to prepare once.
                          Not with --local: the CI of the GitHub repository sends the analyses
  --local                 creates no GitHub repository
  --help                  prints this text

The directory must be empty, or not exist yet.

For tests:
  --template <source>     address or directory of the template repository
  --template-ref <ref>    git reference of the template, instead of its latest version
USAGE
}

fail() { printf 'error: %s\n' "$*" >&2; exit 1; }
wrong_usage() { printf 'error: %s. "%s --help" lists the options.\n' "$*" "$0" >&2; exit 2; }

check_features() { # check_features <list separated by commas>: exits when one is not of the platform
  local rest="$1," feature
  while [ -n "$rest" ]; do
    feature="${rest%%,*}"; rest="${rest#*,}"
    case ",$FEATURES," in *",$feature,"*) continue ;; esac
    case ",$OTHER_FEATURES," in
      *",$feature,"*) wrong_usage "$feature is a feature of $OTHER_PLATFORM, not of $platform" ;;
    esac
    wrong_usage "unknown feature: $feature. The features of $platform are: ${FEATURES//,/, }"
  done
}

refuse_used_directory() { # exits when $directory holds something
  local content
  content="$(ls -A "$directory")" || fail "$directory cannot be read"
  [ -z "$content" ] || fail "$directory is not empty. Give another directory, or an empty one"
}

is_repository_name() ( # is_repository_name <name>: accepts "name" and "owner/name"
  LC_ALL=C
  case "$1" in '' | -* | /* | */ | */*/* | . | .. | */. | */.. | *[!A-Za-z0-9._/-]*) exit 1 ;; esac
)

platform=""; name=""; id=""; features=""; min_sdk=""; min_ios=""; repository=""; is_local=""; with_sonar=""; directory=""
template="https://github.com/OlivierGuillet/sdlc-harness.git"; template_ref=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --platform | --name | --id | --with | --min-sdk | --min-ios | --repo | --template | --template-ref)
      case "${2:-}" in '' | --*) wrong_usage "$1 needs a value" ;; esac
      case "$1" in
        --platform) platform="$2" ;;
        --name) name="$2" ;;
        --id) id="$2" ;;
        --with) features="${features:+$features,}$2" ;;
        --min-sdk) min_sdk="$2" ;;
        --min-ios) min_ios="$2" ;;
        --repo) repository="$2" ;;
        --template) template="$2" ;;
        --template-ref) template_ref="$2" ;;
      esac
      shift
      ;;
    --local) is_local=1 ;;
    --sonar) with_sonar=1 ;;
    -h | --help) usage; exit 0 ;;
    -*) wrong_usage "unknown option: $1" ;;
    '') wrong_usage "the directory is empty text" ;;
    *)
      [ -z "$directory" ] || wrong_usage "only one directory is accepted, not also: $1"
      directory="$1"
      ;;
  esac
  shift
done

case "$platform" in # what depends on it
  android)
    [ -z "$min_ios" ] || wrong_usage "--min-ios is an option of ios, not of android"
    FEATURES="$ANDROID_FEATURES" OTHER_PLATFORM=ios OTHER_FEATURES="$IOS_FEATURES"
    ID_QUESTION=application_id MIN_OPTION=--min-sdk MIN_QUESTION=min_sdk min_version="$min_sdk"
    EDITOR_NAME="Android Studio" SONAR=server
    ;;
  ios)
    [ -z "$min_sdk" ] || wrong_usage "--min-sdk is an option of android, not of ios"
    FEATURES="$IOS_FEATURES" OTHER_PLATFORM=android OTHER_FEATURES="$ANDROID_FEATURES"
    ID_QUESTION=bundle_id MIN_OPTION=--min-ios MIN_QUESTION=min_ios min_version="$min_ios"
    EDITOR_NAME="Xcode" SONAR=cloud
    ;;
  '') wrong_usage "--platform is missing: give android or ios" ;;
  *) wrong_usage "unknown platform: $platform. Give android or ios" ;;
esac
SETUP="$HERE/templates/$platform-setup.sh"; CONNECT="$HERE/connect-sonar.sh"
[ -z "$features" ] || check_features "$features"

[ -n "$name" ] || wrong_usage "--name is missing"
[ -n "$id" ] || wrong_usage "--id is missing"
[ -n "$directory" ] || wrong_usage "the directory of the project is missing"
[ -z "$with_sonar" ] || [ -z "$is_local" ] ||
  wrong_usage "--sonar cannot be used with --local: the CI of the GitHub repository sends the analyses"

# 1. Checks, which create nothing

missing=""
tools="git jq copier"
if [ -z "$is_local" ]; then tools="$tools gh"; fi
for tool in $tools; do
  command -v "$tool" >/dev/null 2>&1 && continue
  printf 'error: %s is not installed. Install it, for example with: brew install %s\n' "$tool" "$tool" >&2
  missing=1
done
[ -z "$missing" ] || exit 1

# git, ssh and gpg ask their questions on the terminal, not on standard input.
export GIT_TERMINAL_PROMPT=0 SSH_ASKPASS=false SSH_ASKPASS_REQUIRE=force
unset GPG_TTY
# In a git hook, these variables would lead git to the repository of the hook.
# shellcheck disable=SC2046
unset $(git rev-parse --local-env-vars)

# From /, because the project will not have the identity set in the repository of the current directory.
# Without a configured name, git takes the one of the account, which is fine. The address that it makes up
# from the name of the computer is not: the first call, with a name, fails when no address is configured.
for identity in GIT_AUTHOR_IDENT GIT_COMMITTER_IDENT; do
  { git -C / -c user.useConfigOnly=true -c user.name=any var "$identity" && git -C / var "$identity"; } >/dev/null 2>&1 ||
    fail 'git has no name or no email address for your commits. Set them with: git config --global user.name "Your Name" && git config --global user.email "you@example.com"'
done

case "$directory" in /*) ;; *) directory="$PWD/$directory" ;; esac
if [ -d "$directory" ]; then
  refuse_used_directory
  directory="$(cd "$directory" && pwd)"
elif [ -e "$directory" ] || [ -L "$directory" ]; then
  fail "$directory exists and is not a directory"
fi
existing="$directory"
while [ ! -e "$existing" ]; do existing="$(dirname "$existing")"; done
[ -d "$existing" ] && [ -w "$existing" ] && [ -x "$existing" ] || fail "$directory cannot be created: $existing is not a directory where you can write"

if [ -z "$is_local" ]; then
  # GitHub accepts no other character, and replaces them in the same way.
  [ -n "$repository" ] || repository="$(basename "$directory" | LC_ALL=C sed 's/[^A-Za-z0-9._-]\{1,\}/-/g')"
  is_repository_name "$repository" ||
    fail "\"$repository\" cannot be the name of a GitHub repository. Give one with --repo, made of letters, digits, \".\", \"-\" and \"_\", after \"owner/\" if it is not yours"
  gh auth status --hostname "${GH_HOST:-github.com}" >/dev/null 2>&1 ||
    fail 'gh is not signed in to GitHub, or cannot reach it. "gh auth status" says why; sign in with: gh auth login. To create no GitHub repository, add --local'
  # The push builds the project.
  "$HERE/project/$platform/scripts/check.sh" env >/dev/null || exit 1
  [ -z "$with_sonar" ] || "$CONNECT" --check "$platform" || exit 1
fi

# The project is first generated elsewhere: Copier checks the answers, and nothing is left when it fails.
work="$(mktemp -d "${TMPDIR:-/tmp}/new-project.XXXXXX")"
trap 'rm -rf "$work"' EXIT

# Copier needs the absolute path of a local template.
[ ! -d "$template" ] || template="$(cd "$template" && pwd -P)"
# The settings of the user can hold other default answers.
echo "{}" > "$work/copier-settings.yml"
export COPIER_SETTINGS_PATH="$work/copier-settings.yml"
answers=(--data "platform=$platform" --data "project_name=$name" --data "$ID_QUESTION=$id")
for feature in ${FEATURES//,/ }; do
  case ",$features," in *",$feature,"*) included=true ;; *) included=false ;; esac
  answers+=(--data "$feature=$included")
done
[ -z "$min_version" ] || answers+=(--data "$MIN_QUESTION=$min_version")
# Only then: a version of the template from before Sonar has no such question. "none" is the default answer.
[ -z "$with_sonar" ] || answers+=(--data "sonar=$SONAR")
[ -z "$template_ref" ] || answers+=(--vcs-ref "$template_ref")

echo "Reading the template: $template"
status=0
copier copy --defaults --quiet "${answers[@]}" "$template" "$work/project" >"$work/output" 2>&1 || status=$?
# Copier reports an error as a Python stack trace, whose last lines hold the reason.
awk '/^Traceback / { trace = 1; next } trace && /^ / { next } { trace = 0; print }' "$work/output" >&2
[ "$status" = 0 ] ||
  fail "Copier could not generate the project, for the reason above. Nothing was created. The answers come from --name, --id and $MIN_OPTION"
version="$(sed -n 's/^_commit: *//p' "$work/project/.copier-answers.yml")"
# Copier ignores the answer to a question that the template does not have.
[ -z "$with_sonar" ] || [ -f "$work/project/sonar-project.properties" ] ||
  fail "the version $version of the template has no Sonar. Nothing was created. Use a later version, or run this again without --sonar"

# 2. The local project

mkdir -p "$directory" && directory="$(cd "$directory" && pwd)" || fail "$directory could not be created"
refuse_used_directory # again: it may have been used since the first time
cp -R "$work/project/." "$directory/" ||
  fail "the project could not be written. Delete what is in $directory, then run this script again"

# stop <step> <message>: keeps the project, and prints the commands of this step and of the next ones
stop() {
  local step="$1" path setup connect
  # In a UTF-8 locale, bash 3.2 cuts the characters that are not ASCII.
  path="$(LC_ALL=C; printf '%q' "$directory")"; setup="$(LC_ALL=C; printf '%q' "$SETUP")"
  connect="$(LC_ALL=C; printf '%q' "$CONNECT")"
  {
    printf 'error: %s\nThe project is kept in %s. When the cause is fixed, run:\n\n' "$2" "$directory"
    [ "$step" -gt 1 ] || echo "  git -C $path init -b main"
    [ "$step" -gt 2 ] || echo "  $setup $path"
    [ "$step" -gt 3 ] || echo "  git -C $path -c core.excludesFile=/dev/null add -A"
    [ "$step" -gt 3 ] || echo "  git -C $path commit -m \"$COMMIT_MESSAGE\""
    if [ -z "$is_local" ]; then
      [ "$step" -gt 4 ] || echo "  gh repo create $repository --private --source $path --remote origin"
      [ "$step" -gt 5 ] || [ -z "$with_sonar" ] || echo "  $connect $path"
      echo "  git -C $path -c credential.helper= -c 'credential.helper=!gh auth git-credential' push -u origin main"
    fi
  } >&2
  exit 1
}

COMMIT_MESSAGE="Create the project"
git -C "$directory" init -q -b main || stop 1 "the git repository could not be created."
# Its output says what to commit, which is done below. Its errors and warnings are shown.
"$SETUP" "$directory" >/dev/null || stop 2 "the harness could not be added."
# The files that the user ignores in every project, often *.jar, must not be missing here.
git -C "$directory" -c core.excludesFile=/dev/null add -A &&
  git -C "$directory" commit -q -m "$COMMIT_MESSAGE" || stop 3 "the project could not be committed."
echo "Created: $directory, from the version $version of the template"

# 3. The GitHub repository

if [ -z "$is_local" ]; then
  # gh writes the address of the remote, for the protocol that the user chose.
  gh repo create "$repository" --private --source "$directory" --remote origin ||
    stop 4 "the GitHub repository $repository could not be created. If the name is taken, change it in the command below."
  # Before the push, so that the first run of the CI finds the connection.
  [ -z "$with_sonar" ] || "$CONNECT" "$directory" ||
    stop 5 "the project could not be connected to Sonar, for the reason above. Its GitHub repository exists."
  echo "Pushing main. The pre-push hook first builds the project and runs its tests, which takes several minutes."
  echo "If it fails, the project and its repository are kept, and the command to run next is printed."
  # With the account of gh, as "gh repo create --push" does: git may not know it. An SSH remote ignores this.
  git -C "$directory" -c credential.helper= -c 'credential.helper=!gh auth git-credential' push -u origin main ||
    stop 6 "main could not be pushed.
- If the check of the project failed, fix the project and commit first.
- If git could not sign in to GitHub over HTTPS, run \"gh auth setup-git\", which your next pushes need too.
- If GitHub refused the workflow for lack of the \"workflow\" scope, run \"gh auth refresh -s workflow\".
- If your SSH key has a passphrase, add the key to the agent with ssh-add."
  echo "Pushed: main, to the private repository $repository"
fi
echo "Next: open $directory in $EDITOR_NAME, or start Claude Code from there."
