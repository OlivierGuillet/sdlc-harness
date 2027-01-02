#!/usr/bin/env bash
# Tests for connect-sonar.sh, with stand-ins for security, gh and curl. No case reads a real keychain or contacts a
# Sonar or GitHub: the PATH holds no other command with these names, and the cases do not start when it does.
#
# After each run, run_script looks for the token, the address and the organization in the output, in the arguments
# and the environment of the commands, and in the files that the script could have written.
. "$(dirname "$0")/lib.sh"

SCRIPT="$REPO/connect-sonar.sh"
# Fake values, assembled here like SECRET. The marks in the tokens are those that a configuration of curl, a shell or a
# form would change.
MARKS='"\%26&+\n #'"'"'$x'
SERVER_CORE="$(printf '%s%s%s' sq u_0f1e2d3c4b5a69788 796a5b4c3d2e1f00123)"; SERVER_TOKEN="$SERVER_CORE$MARKS"
CLOUD_CORE="$(printf '%s%s' 9a8b7c6d5e4f30211203 f4e5d6c7b8a90a1b2c3d)"; CLOUD_TOKEN="$CLOUD_CORE$MARKS"
PROJECT_CORE="$(printf '%s%s%s' sq p_77665544332211009 988aabbccddeeff0011)"; PROJECT_TOKEN="$PROJECT_CORE$MARKS"
SERVER=https://quality.private.example:9443/sonar
CLOUD=https://cloud.test # public, as the one of the real Cloud
ORGANIZATION=jane-private-org
KEY=jane_my-app

# The commands of the system, without the ones that reach the keychain, GitHub or Sonar.
SYSTEM_BIN="$TMP_ROOT/system bin"; mkdir "$SYSTEM_BIN"
ln -s /usr/bin/* /bin/* "$SYSTEM_BIN" 2> /dev/null # the names that are in both directories fail
[ -e "$SYSTEM_BIN/jq" ] || ln -s "$(command -v jq)" "$SYSTEM_BIN/jq"
rm -f "$SYSTEM_BIN/security" "$SYSTEM_BIN/gh" "$SYSTEM_BIN/curl"

BIN="$TMP_ROOT/stand-ins"; mkdir "$BIN"

# What each stand-in does first: it keeps its arguments and its environment, and says when the script left a file.
cat > "$SYSTEM_BIN/keep-call" <<'KEEP'
#!/usr/bin/env bash
{ printf '%s' "$1"; printf '|%s' "${@:2}"; echo; } >> "$CASE/arguments"
env >> "$CASE/environment"
[ -z "$(ls -A "$TMPDIR")" ] || echo "$1: $(ls -A "$TMPDIR")" >> "$CASE/temporary"
KEEP

# The keychain is a directory with a file per entry.
cat > "$BIN/security" <<'SECURITY'
#!/usr/bin/env bash
keep-call security "$@"
[ "$#" = 6 ] && [ "$1 $2 $3 $4 $6" = "find-generic-password -a $USER -s -w" ] || { echo "security: $*" >> "$CASE/refused"; exit 1; }
[ ! -f "$CASE/locked" ] || { echo "User interaction is not allowed." >&2; exit 36; }
[ -f "$CASE/keychain/$5" ] || { echo "The specified item could not be found in the keychain." >&2; exit 44; }
cat "$CASE/keychain/$5"; echo
SECURITY

# GitHub is two directories with a file per name. GH_FAILS is the name that it refuses. Like the real one, it removes
# the line ends after a value.
cat > "$BIN/gh" <<'GH'
#!/usr/bin/env bash
keep-call gh "$@"
case "$*" in
  "repo view --json nameWithOwner")
    [ "$(pwd -P)" = "$P" ] && [ -n "$REPOSITORY" ] || { echo "no git remotes found" >&2; exit 1; }
    [ -z "${GIT_DIR:-}${GIT_WORK_TREE:-}" ] || REPOSITORY=jane/another # as the real one, which asks git
    printf '{"nameWithOwner":"%s"}\n' "$REPOSITORY" ;;
  "secret set "*" --repo $REPOSITORY" | "variable set "*" --repo $REPOSITORY")
    echo "gh $1 set $3" >> "$CASE/requests"
    [ "${GH_FAILS:-}" != "$3" ] || { echo "HTTP 403: Resource not accessible" >&2; exit 1; }
    value="$(cat)"; [ -n "$value" ] || { echo "gh: no value for $3" >> "$CASE/refused"; exit 1; }
    printf '%s' "$value" > "$CASE/github/$1/$3"; echo "Set $3" ;;
  *) echo "gh: $*" >> "$CASE/refused"; exit 1 ;;
esac
GH

# Sonar, as curl shows it. It reads the configuration as curl does, and keeps each request in the form
# "POST api/projects/create name=my-app project=jane_my-app", with the parameters in the order of their names.
#   $CASE/sonar/projects, tokens    what Sonar holds, one key or name per line
#   $CASE/sonar/analysed            the projects that were analysed, in the same way
#   $CASE/sonar/main                the main branch of the project, "master" in a new one unless the creation says it
#   $CASE/sonar/organization        the organization of the project on Cloud
#   $CASE/answers/<path, with _>    the status and the body that a case gives to this path, instead of the normal ones
#   $CASE/curl.status               the status of a curl that reaches nothing
cat > "$BIN/curl" <<'CURL'
#!/usr/bin/env perl
use strict; use warnings;
my $case = $ENV{CASE};
system("keep-call", "curl", @ARGV);
sub add { my ($file, $line) = @_; open my $out, ">>", "$case/$file" or die; print $out "$line\n"; close $out }
sub refuse { add("refused", "curl: $_[0]"); exit 99 }
sub lines { open my $in, "<", "$case/sonar/$_[0]" or return (); my @lines = <$in>; chomp @lines; @lines }
sub keep { my ($file, @lines) = @_; open my $out, ">", "$case/sonar/$file" or die; print $out "$_\n" for @lines; close $out }

my @arguments = @ARGV; my $limits = 0;
refuse("-q is not the first argument, so the settings of the user count") if (shift(@arguments) // "") ne "-q";
my $has_config = 0;
while (defined(my $name = shift @arguments)) {
  if ($name eq "--config") { refuse("another configuration") if shift(@arguments) ne "-"; $has_config = 1 }
  elsif ($name eq "--write-out") { refuse("another format") if shift(@arguments) ne '\n%{http_code}' }
  elsif ($name eq "--connect-timeout" || $name eq "--max-time") { shift @arguments; $limits++ }
  elsif ($name eq "--proto") { refuse("other protocols") if shift(@arguments) !~ /^=https?$/ }
  elsif ($name ne "--silent" && $name ne "--globoff") { refuse("unexpected argument") }
}
refuse("no time limit") if $limits != 2;
refuse("no configuration on the standard input") if !$has_config || !-p STDIN; # a here-document is a file with bash 3.2

my ($url, $method, %headers, %parameters) = ("", "GET");
while (my $line = <STDIN>) {
  chomp $line;
  if ($line =~ /^(get)$/) { $method = "get"; next }
  $line =~ /^([a-z-]+) = "((?:[^"\\]|\\.)*)"$/ or refuse("unreadable line of configuration");
  my ($name, $value) = ($1, $2);
  $value =~ s/\\(.)/$1 eq "n" ? "\n" : $1 eq "r" ? "\r" : $1 eq "t" ? "\t" : $1 eq "v" ? "\x0b" : $1/ge;
  if ($name eq "url") { $url = $value }
  elsif ($name eq "header") { $value =~ /^([^:]+): (.*)$/s or refuse("header"); $headers{$1} = $2 }
  elsif ($name eq "data-urlencode") { $value =~ /^([a-zA-Z]+)=(.*)$/s or refuse("parameter"); $parameters{$1} = $2 }
  elsif ($name ne "noproxy") { refuse("unexpected setting $name") }
}
$method = $method eq "get" ? "GET" : %parameters ? "POST" : "GET";
my $status = -f "$case/curl.status" ? `cat "$case/curl.status"` : 0;
if ($status) { print STDERR "curl: ($status) Could not reach $url\n"; print "\n000"; exit $status }

my $is_server = index($url, "$ENV{FAKE_SERVER}/api/") == 0;
refuse("unknown address") if !$is_server && index($url, "$ENV{FAKE_CLOUD}/api/") != 0;
my $path = substr($url, length($is_server ? $ENV{FAKE_SERVER} : $ENV{FAKE_CLOUD}) + 5);
add("requests", join " ", $method, "api/$path", map { "$_=$parameters{$_}" } sort keys %parameters);

sub answer { print $_[1], "\n", $_[0]; exit 0 }
# Sonar can quote anything in its errors.
my $error = qq({"errors":[{"msg":"no: $ENV{FAKE_ERROR} $url"}]});
(my $name = $path) =~ s|/|_|g;
if (open my $in, "<", "$case/answers/$name") { my ($code, @body) = <$in>; chomp $code; answer($code, @body ? join("", @body) : $error) }
my $good = ($headers{Authorization} // "") eq "Bearer " . ($is_server ? $ENV{FAKE_SERVER_TOKEN} : $ENV{FAKE_CLOUD_TOKEN});
answer(200, $good ? '{"valid":true}' : '{"valid":false}') if $path eq "authentication/validate" && !$is_server;
answer(401, "") if !$good;

my $key = $parameters{project} // $parameters{component} // $parameters{projectKey} // "";
my $exists = grep { $_ eq $key } lines("projects");
my $main = (lines("main"))[0] // "master";
answer(404, $error) if $path =~ /^project_branches/ && !$exists;
answer(200, '{"branches":[{"name":"feature","isMain":false},{"name":"' . $main . '","isMain":true}]}')
  if "$method $path" eq "GET project_branches/list";
if ("$method $path" eq "POST project_branches/rename") { keep("main", $parameters{name}); answer(204, "") }
if ($is_server) {
  answer(200, '{"login":"jane","permissions":{"global":["scan","admin"]}}') if "$method $path" eq "GET users/current";
  if ("$method $path" eq "POST new_code_periods/set") {
    my $known = $exists && $parameters{branch} eq $main;
    answer($known ? 204 : 404, $known ? "" : $error);
  }
  if ("$method $path" eq "POST qualityprofiles/add_project") { answer($exists ? 204 : 404, $exists ? "" : $error) }
  if ("$method $path" eq "POST user_tokens/generate") {
    answer(400, $error) if !$exists || grep { $_ eq $parameters{name} } lines("tokens");
    add("sonar/tokens", $parameters{name});
    (my $token = $ENV{FAKE_PROJECT_TOKEN}) =~ s/(["\\])/\\$1/g;
    answer(200, qq({"login":"jane","name":"$parameters{name}","token":"$token"}));
  }
  answer(200, '{"login":"jane","userTokens":[' . join(",", map { qq({"name":"$_"}) } lines("tokens")) . "]}")
    if "$method $path" eq "GET user_tokens/search";
  if ("$method $path" eq "POST user_tokens/revoke") { keep("tokens", grep { $_ ne $parameters{name} } lines("tokens")); answer(204, "") }
} else {
  if ("$method $path" eq "GET organizations/search") {
    answer(200, '{"organizations":[]}') if $parameters{organizations} ne $ENV{FAKE_ORGANIZATION};
    answer(200, '{"organizations":[{"key":"x","actions":{"provision":true}}]}');
  }
}
if ("$method $path" eq "GET components/show") {
  answer(404, $error) if !$exists;
  my $organization = $is_server || -f "$case/sonar/no-organization" ? "" : ',"organization":"' . ((lines("organization"))[0] // $ENV{FAKE_ORGANIZATION}) . '"';
  my $date = (grep { $_ eq $key } lines("analysed")) ? ',"analysisDate":"2027-01-01T10:00:00+0000"' : "";
  answer(200, qq({"component":{"key":"$key"$organization$date}}));
}
if ("$method $path" eq "POST projects/create") { answer(400, $error) if $exists; add("sonar/projects", $key); keep("main", $parameters{mainBranch} // "master"); answer(200, '{"project":{}}') }
refuse("unknown request $method $path");
CURL
# The name of a token holds the time. Here, each run has its own second, as in real life.
cat > "$BIN/date" <<'DATE'
#!/usr/bin/env bash
[ "$*" = "-u +%Y%m%dT%H%M%SZ" ] || { echo "date: $*" >> "$CASE/refused"; exit 1; }
echo >> "$CASE/runs"; printf '20270102T0304%02dZ\n' "$(grep -c '' "$CASE/runs")"
DATE
chmod +x "$SYSTEM_BIN/keep-call" "$BIN"/*
PATH="$BIN:$SYSTEM_BIN"
for command in security gh curl; do
  [ "$(command -v "$command")" = "$BIN/$command" ] || { echo "FAIL $(basename "$0"): $command is not the stand-in"; exit 1; }
done

# setup <android|ios>: sets P, a project of this platform that chose Sonar, whose GitHub repository is jane/my-app, and
# fills the keychain. Sonar holds only what belongs to others.
setup() {
  PLATFORM="$1"; P="$(real "$(new_project)")"; CASE="$(dirname "$P")"
  export CASE P HOME="$CASE/home" TMPDIR="$CASE/tmp dir" USER=jane REPOSITORY=jane/my-app
  HIDDEN="" # one more value of the case to look for
  export FAKE_SERVER="$SERVER" FAKE_CLOUD="$CLOUD" FAKE_ORGANIZATION="$ORGANIZATION" FAKE_SERVER_TOKEN="$SERVER_TOKEN" \
    FAKE_CLOUD_TOKEN="$CLOUD_TOKEN" FAKE_PROJECT_TOKEN="$PROJECT_TOKEN" FAKE_ERROR="$SERVER_CORE $CLOUD_CORE"
  export SONAR_CLOUD_ADDRESS="$CLOUD"
  unset GH_FAILS
  mkdir -p "$HOME" "$TMPDIR" "$CASE/keychain" "$CASE/github/secret" "$CASE/github/variable" "$CASE/sonar" "$CASE/answers"
  touch "$CASE/requests" "$CASE/arguments"
  printf '# Written by Copier\n_commit: v1.2.0\nplatform: %s\nproject_name: My App\n' "$PLATFORM" > "$P/.copier-answers.yml"
  echo "sonar.sources=App" > "$P/sonar-project.properties"
  mkdir "$P/.githooks"; cp "$REPO/templates/githooks/pre-push" "$P/.githooks/"
  store harness-sonar-server-url "$SERVER"; store harness-sonar-server-token "$SERVER_TOKEN"
  store harness-sonar-cloud-organization "$ORGANIZATION"; store harness-sonar-cloud-token "$CLOUD_TOKEN"
  echo jane_my-app-two > "$CASE/sonar/projects"
  # Of another project, whose name starts in the same way, of this project but made by hand, and of a person.
  printf '%s\n' harness-jane_my-app-two-20260101T000000Z harness-jane_my-app-mine laptop > "$CASE/sonar/tokens"
}
store() { printf '%s' "$2" > "$CASE/keychain/$1"; } # store <entry> <value>
answers() { printf '%s\n' "$2" ${3:+"$3"} > "$CASE/answers/$(printf '%s' "$1" | tr / _)"; } # answers <path> <status> [body]

run_script() { # run_script <command> ...: sets STATUS and OUT, which holds both outputs. The values are nowhere.
  local text place
  : > "$CASE/requests"; : > "$CASE/arguments"; : > "$CASE/environment"; STATUS=0
  OUT="$(cd "$CASE" && "$@" 2>&1 < /dev/null)" || STATUS=$?
  [ ! -s "$CASE/refused" ] || fail "a stand-in refused a call: $(cat "$CASE/refused"), output: $OUT"
  [ ! -s "$CASE/temporary" ] && [ -z "$(ls -A "$TMPDIR")" ] || fail "temporary files: $(cat "$CASE/temporary"; ls -A "$TMPDIR")"
  sed -i.bak '/^FAKE_/d' "$CASE/environment" 2> /dev/null # what the stand-ins need
  for text in "$SERVER_CORE" "$CLOUD_CORE" "$PROJECT_CORE" private.example "$ORGANIZATION" ${HIDDEN:-}; do
    case "$OUT" in *"$text"*) fail "\"$text\" is in the output: $OUT" ;; esac
    place="$(grep -rlF -e "$text" "$CASE/arguments" "$CASE/environment" "$P" "$HOME" "$TMPDIR")" && fail "\"$text\" is in $place"
  done
}
connect() { run_script "$SCRIPT" "${@:-$P}"; }

assert_success() { [ "$STATUS" = 0 ] || fail "status $STATUS: $OUT"; }
assert_output() { printf '%s\n' "$OUT" | grep -qF -e "$1" || fail "no \"$1\" in the output: $OUT"; }
assert_line() { printf '%s\n' "$OUT" | grep -qxF -e "$1" || fail "no line \"$1\" in the output: $OUT"; }
requests() { sed 's/-[0-9]\{8\}T[0-9]\{6\}Z/-<date>/' "$CASE/requests"; }
assert_requests() { # assert_requests <line> ...: these requests and no other, in this order
  local expected; expected="$(printf '%s\n' "$@")"
  [ "$(requests)" = "$expected" ] || fail "requests: $(requests)
instead of: $expected
output: $OUT"
}
assert_github() { # assert_github <secret|variable> <name> <value>
  [ "$(cat "$CASE/github/$1/$2" 2>&1)" = "$3" ] || fail "$1 $2 is $(cat "$CASE/github/$1/$2" 2>&1)"
}
assert_names() { # assert_names <secret|variable> <name> ...: these names and no other
  local kind="$1"; shift
  [ "$(ls "$CASE/github/$kind")" = "$(printf '%s\n' "$@")" ] || fail "names of each $kind: $(ls "$CASE/github/$kind")"
}
tokens() { sort "$CASE/sonar/tokens"; }
AGAIN() { printf '%s %s' "$(printf '%q' "$SCRIPT")" "$(printf '%q' "$P")"; }

assert_nothing_created() { # the script failed and only read
  [ "$STATUS" != 0 ] || fail "status 0: $OUT"
  ! grep -v '^GET ' "$CASE/requests" || fail "something was created, output: $OUT"
  [ -z "$(ls -A "$CASE/github/secret" "$CASE/github/variable" | grep SONAR)" ] || fail "something is in GitHub"
}
refuses() { # refuses <text> [argument ...]: fails with the text before it creates anything
  local text="$1"; shift
  connect "$@"; assert_nothing_created; assert_output "$text"
}
store_command() { printf 'security add-generic-password -U -a "$USER" -s %s -w' "$1"; }

SERVER_CHECK="GET api/users/current"
CLOUD_CHECK="GET api/authentication/validate
GET api/organizations/search organizations=$ORGANIZATION"
SHOW="GET api/components/show component=$KEY"
GENERATE="POST api/user_tokens/generate name=harness-$KEY-<date> projectKey=$KEY type=PROJECT_ANALYSIS_TOKEN"
CREATE_ON_SERVER="POST api/projects/create mainBranch=main name=my-app project=$KEY visibility=private"
BRANCHES="GET api/project_branches/list project=$KEY"
RENAME="POST api/project_branches/rename name=main project=$KEY"
SET_ON_SERVER="POST api/new_code_periods/set branch=main project=$KEY type=NUMBER_OF_DAYS value=30
POST api/qualityprofiles/add_project language=kotlin project=$KEY qualityProfile=Sonar way comprehensive"
CREATE_ON_CLOUD="POST api/projects/create name=my-app newCodeDefinitionType=days newCodeDefinitionValue=30 organization=$ORGANIZATION project=$KEY visibility=private"
SET_ON_CLOUD="$BRANCHES
$RENAME"
WRITE_SERVER="gh secret set SONAR_HOST_URL
gh variable set SONAR_PROJECT_KEY
gh secret set SONAR_TOKEN"
WRITE_CLOUD="gh variable set SONAR_ORGANIZATION
gh variable set SONAR_PROJECT_KEY
gh secret set SONAR_TOKEN"

REQ_sonar_6_2_creates_the_project_and_its_connection() {
  setup android; connect; assert_success
  assert_requests "$SERVER_CHECK" "$SHOW" "$CREATE_ON_SERVER" "$BRANCHES" "$SET_ON_SERVER" "$GENERATE" "$WRITE_SERVER" "GET api/user_tokens/search"
  assert_names secret SONAR_HOST_URL SONAR_TOKEN; assert_names variable SONAR_PROJECT_KEY
  assert_github secret SONAR_TOKEN "$PROJECT_TOKEN"; assert_github secret SONAR_HOST_URL "$SERVER"
  assert_github variable SONAR_PROJECT_KEY "$KEY"
  assert_line "Created in Sonar: $KEY"; assert_output jane/my-app

  setup ios; connect; assert_success
  assert_requests "$CLOUD_CHECK" "$SHOW" "$CREATE_ON_CLOUD" "$SET_ON_CLOUD" "$WRITE_CLOUD"
  assert_names secret SONAR_TOKEN; assert_names variable SONAR_ORGANIZATION SONAR_PROJECT_KEY
  assert_github secret SONAR_TOKEN "$CLOUD_TOKEN"; assert_github variable SONAR_ORGANIZATION "$ORGANIZATION"
  assert_github variable SONAR_PROJECT_KEY "$KEY"
  ! printf '%s\n' "$OUT" | grep -i warning || fail "a warning for a project that is up to date"
}

in_sonar() { echo "$KEY" >> "$CASE/sonar/projects"; } # the project exists, and was never analysed
analysed() { in_sonar; echo "$KEY" >> "$CASE/sonar/analysed"; }
connected() { # what an earlier run and an analysis left
  analysed; echo "harness-$KEY-20260102T030405Z" >> "$CASE/sonar/tokens"
  echo old > "$CASE/github/secret/SONAR_TOKEN"; echo old > "$CASE/github/variable/SONAR_PROJECT_KEY"
}
assert_settings_kept() { # the script changed no setting of the project, and says nothing else
  ! grep -e '^POST .*\(create\|set\|add_project\|rename\) ' "$CASE/requests" || fail "a setting was changed"
  assert_line "Found in Sonar: $KEY, with its settings unchanged"
  ! printf '%s\n' "$OUT" | grep -i created || fail "nothing was created"
}

REQ_sonar_6_2_replaces_an_existing_connection() {
  setup android; connected; echo old > "$CASE/github/secret/SONAR_HOST_URL"
  connect; assert_success; assert_settings_kept
  assert_requests "$SERVER_CHECK" "$SHOW" "$GENERATE" "$WRITE_SERVER" "GET api/user_tokens/search" \
    "POST api/user_tokens/revoke name=harness-$KEY-<date>"
  grep -qxF "POST api/user_tokens/revoke name=harness-$KEY-20260102T030405Z" "$CASE/requests" || fail "another token: $(cat "$CASE/requests")"
  assert_github secret SONAR_TOKEN "$PROJECT_TOKEN"; assert_github secret SONAR_HOST_URL "$SERVER"

  setup ios; connected; echo old > "$CASE/github/variable/SONAR_ORGANIZATION"
  connect; assert_success; assert_settings_kept
  assert_requests "$CLOUD_CHECK" "$SHOW" "$WRITE_CLOUD"
  assert_github secret SONAR_TOKEN "$CLOUD_TOKEN"; assert_github variable SONAR_ORGANIZATION "$ORGANIZATION"
}

# An analysed project belongs to its owner, whoever created it and whatever GitHub holds.
REQ_sonar_6_2_leaves_the_settings_of_an_analysed_project() {
  local platform
  for platform in android ios; do
    # Made by hand, and a first run that GitHub stopped.
    setup "$platform"; analysed; GH_FAILS=SONAR_TOKEN connect
    [ "$STATUS" != 0 ] || fail "$platform: status 0: $OUT"
    assert_settings_kept; connect; assert_success; assert_settings_kept
    # Connected long ago, and disconnected in GitHub.
    setup "$platform"; connected; rm "$CASE/github/secret/SONAR_TOKEN"; connect; assert_success; assert_settings_kept
  done
}

# Until the first analysis, each run applies the settings: one that was stopped is finished by the next one.
REQ_sonar_6_2_finishes_an_interrupted_run() {
  local platform path step token
  for step in android:projects/create android:project_branches/list android:new_code_periods/set android:qualityprofiles/add_project android:user_tokens/generate \
    ios:projects/create ios:project_branches/list ios:project_branches/rename; do
    for token in "" old; do # GitHub can hold a connection whose project is not in Sonar any more
      platform="${step%%:*}"; path="${step#*:}"
      setup "$platform"; [ -z "$token" ] || echo "$token" > "$CASE/github/secret/SONAR_TOKEN"
      answers "$path" 503; connect
      [ "$STATUS" != 0 ] || fail "$path: status 0: $OUT"
      assert_output "HTTP 503"; assert_output "$(AGAIN)"
      ! grep '^gh' "$CASE/requests" || fail "$path: GitHub was changed before the project was ready"
      rm "$CASE/answers/"*; : > "$CASE/requests"
      OUT="$(eval "$(AGAIN)" 2>&1)" || fail "$path: the printed command failed: $OUT"
      grep -q " api/$path " "$CASE/requests" || fail "$path: still missing"
      [ "$(cat "$CASE/sonar/main")" = main ] || fail "$path: the main branch is not main"
      [ "$path" = projects/create ] || assert_output "Found in Sonar: $KEY, never analysed. Set now: "
      [ "$(cat "$CASE/github/secret/SONAR_TOKEN")" != "$token" ] || fail "$path: no connection"
    done
  done
  setup ios; in_sonar; echo main > "$CASE/sonar/main"; connect; assert_success
  assert_requests "$CLOUD_CHECK" "$SHOW" "$BRANCHES" "$WRITE_CLOUD"; assert_settings_kept
  setup ios; answers project_branches/list 200 '{"branches":[]}'; connect
  [ "$STATUS" != 0 ] || fail "status 0 without a main branch: $OUT"
  assert_output "not the one of Sonar"
}

# Made by hand and never analysed: the output names what was set, and nothing else.
REQ_sonar_6_2_says_which_settings_it_applied() {
  local found="Found in Sonar: $KEY, never analysed. Set now: " days="the last 30 days as new code"
  setup ios; in_sonar; connect; assert_success
  assert_requests "$CLOUD_CHECK" "$SHOW" "$SET_ON_CLOUD" "$WRITE_CLOUD"; assert_line "${found}main as the main branch"

  setup android; in_sonar; connect; assert_success # the server knows no branch "main" before the change of name
  assert_requests "$SERVER_CHECK" "$SHOW" "$BRANCHES" "$RENAME" "$SET_ON_SERVER" "$GENERATE" "$WRITE_SERVER" "GET api/user_tokens/search"
  assert_line "${found}main as the main branch, $days, the Kotlin profile \"Sonar way comprehensive\""
  setup android; in_sonar; echo main > "$CASE/sonar/main"; answers qualityprofiles/add_project 404; connect; assert_success
  assert_line "$found$days"
}

REQ_sonar_6_5_refuses_the_project_of_another_organization() {
  setup ios; analysed; echo another-private-one > "$CASE/sonar/organization"
  HIDDEN=another-private-one; refuses "another organization"; assert_store_command harness-sonar-cloud-organization
  rm "$CASE/sonar/organization"; touch "$CASE/sonar/no-organization"; refuses "did not say in which organization"
  ! printf '%s\n' "$OUT" | grep "another organization" || fail "not the cause"
}

# In a git hook, these variables lead gh to the repository of the hook.
REQ_sonar_6_2_ignores_the_repository_of_a_hook() {
  setup ios; export GIT_DIR="$CASE/other/.git" GIT_WORK_TREE="$CASE/other"; connect; assert_success
  assert_github variable SONAR_PROJECT_KEY "$KEY"
}

REQ_sonar_6_2_takes_the_key_from_github() {
  setup ios; export REPOSITORY=Jane-Org/My.App_2; connect; assert_success
  assert_github variable SONAR_PROJECT_KEY Jane-Org_My.App_2
  setup ios; REPOSITORY="" refuses "gh auth status"
  REPOSITORY='jane/my app' refuses "GitHub"
}

REQ_sonar_6_3_reads_the_keychain() {
  setup android; connect; assert_success
  [ "$(grep '^security' "$CASE/arguments" | sort)" = "security|find-generic-password|-a|jane|-s|harness-sonar-server-token|-w
security|find-generic-password|-a|jane|-s|harness-sonar-server-url|-w" ] || fail "calls: $(grep '^security' "$CASE/arguments")"
  # What a paste can add around a value, and the "/" at the end of an address.
  store harness-sonar-server-token " 	$SERVER_TOKEN
"
  store harness-sonar-server-url "  $SERVER//
"
  connect; assert_success
  assert_github secret SONAR_HOST_URL "$SERVER"

  setup ios; store harness-sonar-cloud-token "$CLOUD_TOKEN
"
  store harness-sonar-cloud-organization " $ORGANIZATION "
  connect; assert_success
  assert_github secret SONAR_TOKEN "$CLOUD_TOKEN"; assert_github variable SONAR_ORGANIZATION "$ORGANIZATION"
  [ "$(grep '^security' "$CASE/arguments" | sort)" = "security|find-generic-password|-a|jane|-s|harness-sonar-cloud-organization|-w
security|find-generic-password|-a|jane|-s|harness-sonar-cloud-token|-w" ] || fail "calls: $(grep '^security' "$CASE/arguments")"
}

assert_store_command() { # assert_store_command <entry>: a line of the output ends with the command that stores it
  printf '%s\n' "$OUT" | grep -F -e "$(store_command "$1")" | grep -q -e ' -w$' || fail "no command for $1: $OUT"
}

REQ_sonar_6_4_says_how_to_store_a_missing_value() {
  local platform entry
  for entry in android:server-url android:server-token ios:cloud-organization ios:cloud-token; do
    platform="${entry%%:*}"; entry="harness-sonar-${entry#*:}"
    setup "$platform"; rm "$CASE/keychain/$entry"
    refuses "is not in the keychain"; assert_store_command "$entry"; assert_requests ""
    refuses "is not in the keychain" --check "$platform"; assert_store_command "$entry"
    store "$entry" "  "; refuses "is not in the keychain"; assert_store_command "$entry"
  done
  # Both are said at once, to be stored at once.
  setup android; rm "$CASE/keychain/"*; connect; assert_nothing_created
  assert_store_command harness-sonar-server-url; assert_store_command harness-sonar-server-token
  setup android; touch "$CASE/locked"; refuses "security unlock-keychain"
  # A value that is cut by a line end is not one value.
  setup ios; store harness-sonar-cloud-token "$CLOUD_CORE
second line"; refuses "line"; assert_store_command harness-sonar-cloud-token
}

REQ_sonar_6_5_stops_when_sonar_refuses() {
  local platform mode status address target
  for platform in android:server ios:cloud; do
    for mode in directory check; do
      setup "${platform%%:*}"; target=("$P"); [ "$mode" = directory ] || target=(--check "$PLATFORM")
      store "harness-sonar-${platform#*:}-token" wrong; refuses "refuses the token" "${target[@]}"
      assert_store_command "harness-sonar-${platform#*:}-token"
      for status in 6 7 28 60 35 3; do
        echo "$status" > "$CASE/curl.status"; refuses "curl status $status" "${target[@]}"
      done
    done
  done

  # The rights of the token.
  setup android; answers users/current 200 '{"login":"jane","permissions":{"global":["scan","provisioning"]}}'
  refuses "administrator"; assert_store_command harness-sonar-server-token
  setup ios; answers organizations/search 200 '{"organizations":[{"key":"x","actions":{"provision":false}}]}'
  refuses "create projects"
  setup ios; store harness-sonar-cloud-organization private-unknown; HIDDEN=private-unknown; refuses "organization"; HIDDEN=""
  assert_store_command harness-sonar-cloud-organization

  # What answers is not Sonar, or not now.
  setup android; answers users/current 302 '<a href="https://login.private.example">'; refuses "HTTP 302"
  setup android; answers users/current 200 '<html>Sign in</html>'; refuses "not the one of Sonar"
  setup ios; answers authentication/validate 503; refuses "HTTP 503"
  setup ios; answers organizations/search 200 '<html>'; refuses "not the one of Sonar"
  setup android; answers components/show 200 '<html>'; refuses "not the one of Sonar"
  setup android; answers components/show 403; refuses "HTTP 403"

  for address in http://quality.private.example http://localhost.private.example:9000 http://localhost@quality.private.example \
    http://127.0.0.1.private.example quality.private.example ftp://quality.private.example https:// "https://private.example/?id=1" \
    'https://quality.private.example/"x' "https://jane:word@private.example" 'https://private.example\x' "https://private.example/a b"; do
    setup android; store harness-sonar-server-url "$address"; refuses "https://"; assert_requests ""
    assert_store_command harness-sonar-server-url
  done
  for address in http://localhost:9000 http://127.0.0.1:9000/sonar http://localhost; do
    setup android; export FAKE_SERVER="$address"; store harness-sonar-server-url "$address"
    HIDDEN="$address"; connect; HIDDEN=""; assert_success; assert_github secret SONAR_HOST_URL "$address"
    setup ios; export SONAR_CLOUD_ADDRESS="$address" FAKE_CLOUD="$address"; connect; assert_success
  done
  setup ios; export SONAR_CLOUD_ADDRESS=http://cloud.test; refuses SONAR_CLOUD_ADDRESS
}

REQ_sonar_6_5_checks_the_access_only() {
  setup android; connect --check android; assert_success; assert_requests "$SERVER_CHECK"; assert_output SonarQube
  setup ios; connect --check ios; assert_success; assert_requests "$CLOUD_CHECK"; assert_output SonarQube
  ! grep -q '^gh' "$CASE/arguments" || fail "gh was called"
}

# run_script looks for the values after each run of this file. This case adds the ways to run a script that show more.
REQ_sonar_6_6_never_shows_a_value() {
  local platform text
  for platform in android ios; do
    setup "$platform"
    run_script bash -x "$SCRIPT" "$P"; assert_success
    run_script bash -xv "$SCRIPT" "$P"; assert_success
    run_script env SHELLOPTS=xtrace "$SCRIPT" "$P"; assert_success
    # Every process of the user can read the environment of another one. A name that is already exported stays so.
    export TOKEN=x ADDRESS=x VALUE=x BODY=x NEW_TOKEN=x token=x value=x answer=x organization=x parameter=x
    run_script bash -a "$SCRIPT" "$P"; assert_success
  done
  # The configuration of the user could send the token elsewhere, or write the exchange in a file.
  setup android; echo 'proxy = "http://127.0.0.1:1"' > "$HOME/.curlrc"; connect; assert_success
  ! grep -e '|-L' -e '|--location' -e '|--trace' "$CASE/arguments" || fail "curl follows a redirect, or writes what it sends"
  # Sonar quotes the address and the token in its errors, at each step.
  for text in components/show projects/create new_code_periods/set qualityprofiles/add_project user_tokens/generate; do
    setup android; answers "$text" 500; connect
    [ "$STATUS" != 0 ] || fail "$text: status 0: $OUT"
    assert_output "HTTP 500"
  done
}

REQ_sonar_6_2_revokes_the_previous_token_last() {
  local name previous others
  for name in SONAR_HOST_URL SONAR_PROJECT_KEY SONAR_TOKEN; do
    setup android; connected; previous="harness-$KEY-20260102T030405Z"
    GH_FAILS="$name" connect
    [ "$STATUS" != 0 ] || fail "$name: status 0: $OUT"
    assert_output "Resource not accessible"; assert_output "$name"; assert_output "$(AGAIN)"
    ! grep -q revoke "$CASE/requests" || fail "$name: a token was revoked"
    grep -qxF -e "$previous" "$CASE/sonar/tokens" || fail "$name: the previous token is gone"
  done
  # The next run also revokes the token that the failed one made.
  others="$(printf '%s\n' harness-jane_my-app-two-20260101T000000Z harness-jane_my-app-mine laptop)"
  connect; assert_success
  [ "$(tokens | grep -vxF -e "$others" | wc -l | tr -d ' ')" = 1 ] || fail "tokens: $(tokens)"
  [ "$(tokens | grep -xF -e "$others" | wc -l | tr -d ' ')" = 3 ] || fail "a token of something else was revoked: $(tokens)"

  # Without an answer that holds the token, nothing changes.
  setup android; connected; answers user_tokens/generate 200 '{"login":"jane"}'; connect
  [ "$STATUS" != 0 ] || fail "status 0: $OUT"
  assert_output "$(AGAIN)"; ! grep -q '^gh' "$CASE/requests" || fail "GitHub was changed"

  # The connection works all the same when the previous token stays.
  for name in user_tokens/search user_tokens/revoke; do
    setup android; connected; answers "$name" 500; connect; assert_success
    assert_output "warning: "; assert_output "$(AGAIN)"; assert_github secret SONAR_TOKEN "$PROJECT_TOKEN"
  done
}

REQ_sonar_6_2_refuses_a_project_without_sonar() {
  setup android; rm "$P/sonar-project.properties"; refuses "copier update --defaults --data sonar=server"; assert_requests ""
  setup ios; rm "$P/sonar-project.properties"; refuses "copier update --defaults --data sonar=cloud"; assert_requests ""
  rm "$P/.copier-answers.yml"; refuses "$P"
  refuses "$CASE/nothing" "$CASE/nothing"
}

REQ_sonar_6_2_warns_about_an_old_hook() {
  setup ios; echo '#!/usr/bin/env bash' > "$P/.githooks/pre-push"; connect; assert_success
  assert_output "warning: "; assert_output "$(printf '%q' "$REPO/templates/ios-setup.sh") $(printf '%q' "$P")"
  rm "$P/.githooks/pre-push"; connect; assert_success; assert_output "warning: "
  setup android; rm "$P/.githooks/pre-push"; connect; assert_success # its coverage comes from the CI
  ! printf '%s\n' "$OUT" | grep warning || fail "a warning for Android"
}

REQ_sonar_6_2_goes_on_without_the_profile() {
  setup android; answers qualityprofiles/add_project 404; connect; assert_success
  [ "$(printf '%s\n' "$OUT" | grep -c 'Sonar way comprehensive')" = 1 ] || fail "output: $OUT"
  printf '%s\n' "$OUT" | grep 'Sonar way comprehensive' | grep -q update || fail "it does not say when: $OUT"
  assert_github secret SONAR_TOKEN "$PROJECT_TOKEN"
}

REQ_sonar_6_2_refuses_wrong_arguments() {
  local arguments
  setup android; connect --help; assert_success; assert_output --check; assert_output connect-sonar.sh
  for arguments in "--check" "--check windows" "--check android more" "--wrong" "one two"; do
    # shellcheck disable=SC2086
    run_script "$SCRIPT" $arguments; [ "$STATUS" = 2 ] || fail "$arguments: status $STATUS: $OUT"
  done
  run_script "$SCRIPT"; [ "$STATUS" = 2 ] || fail "no argument: status $STATUS: $OUT"
  run_script "$SCRIPT" ""; [ "$STATUS" = 2 ] || fail "empty text: status $STATUS: $OUT"
}

REQ_sonar_6_4_says_which_tool_is_missing() {
  local tool directory; setup android
  for tool in gh curl jq git security; do
    directory="$BIN"; case "$tool" in jq | git) directory="$SYSTEM_BIN" ;; esac
    mv "$directory/$tool" "$CASE/away"; connect; mv "$CASE/away" "$directory/$tool"
    assert_nothing_created; assert_output "$tool"
  done
}

run_case REQ_sonar_6_2_creates_the_project_and_its_connection
run_case REQ_sonar_6_2_replaces_an_existing_connection
run_case REQ_sonar_6_2_leaves_the_settings_of_an_analysed_project
run_case REQ_sonar_6_2_finishes_an_interrupted_run
run_case REQ_sonar_6_2_says_which_settings_it_applied
run_case REQ_sonar_6_2_takes_the_key_from_github
run_case REQ_sonar_6_2_ignores_the_repository_of_a_hook
run_case REQ_sonar_6_3_reads_the_keychain
run_case REQ_sonar_6_4_says_how_to_store_a_missing_value
run_case REQ_sonar_6_4_says_which_tool_is_missing
run_case REQ_sonar_6_5_stops_when_sonar_refuses
run_case REQ_sonar_6_5_checks_the_access_only
run_case REQ_sonar_6_5_refuses_the_project_of_another_organization
run_case REQ_sonar_6_6_never_shows_a_value
run_case REQ_sonar_6_2_revokes_the_previous_token_last
run_case REQ_sonar_6_2_refuses_a_project_without_sonar
run_case REQ_sonar_6_2_warns_about_an_old_hook
run_case REQ_sonar_6_2_goes_on_without_the_profile
run_case REQ_sonar_6_2_refuses_wrong_arguments
finish
