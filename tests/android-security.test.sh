#!/usr/bin/env bash
# Tests of the security checks of Android projects (ci/), with fake tools: a fake writes the report,
# the errors and the status that the case gives it. Nothing is downloaded and nothing is built.
. "$(dirname "$0")/lib.sh"

SCRIPT="$REPO/ci/android-security.sh"
INSTALLER="$REPO/ci/install-security-tools.sh"
INIT_SCRIPT="$REPO/ci/release-lockfiles.init.gradle.kts"
TOOLS="gitleaks mobsfscan semgrep osv-scanner"
HARDENING="android_certificate_transparency android_prevent_screenshot android_root_detection
  android_safetynet android_ssl_pinning android_tapjacking"
# Assembled here, so that this file holds no string that looks like a secret. It never was one.
SECRET="$(printf '%s%s%s' gh p_q8Zr3LmX7cVb2NtY5w Kd9PsF4hJa6GeU1oTi)"

display_name() {
  case "$1" in semgrep) echo Semgrep ;; osv-scanner) echo OSV-Scanner ;; *) echo "$1" ;; esac
}

# setup: sets P (a committed project with two modules), FAKE (what the fake tools do and what they
# were called with) and SUMMARY, and puts the fake tools first on the PATH.
setup() {
  isolate_git
  local bin tool module
  FAKE="$(mktemp -d "$TMP_ROOT/fake.XXXXXX")"; export FAKE
  SUMMARY="$FAKE/summary.md"; export GITHUB_STEP_SUMMARY="$SUMMARY"
  export TMPDIR="$FAKE/tmp dir"; mkdir "$TMPDIR"
  unset GITLEAKS_CONFIG GITLEAKS_CONFIG_TOML JAVA_HOME ANDROID_HOME ANDROID_SDK_ROOT

  P="$(new_project)"; git_repo "$P"
  mkdir -p "$P/scripts" "$P/app/src"
  printf 'build/\n' > "$P/.gitignore"
  printf 'class Main\n' > "$P/app/src/Main.kt"
  printf '# none\n' | tee "$P/.gitleaks.toml" "$P/osv-scanner.toml" "$P/.semgrep-exceptions" > "$P/.mobsf"
  cat > "$P/scripts/check.sh" <<'CHECK'
#!/usr/bin/env bash
[ "$1" = env ] || exit 2
[ ! -f "$FAKE/no-jdk" ] || { echo "check.sh: no JDK" >&2; exit 1; }
printf 'JAVA_HOME=%s\nANDROID_HOME=%s\n' "/a jdk" "/an sdk"
CHECK
  cat > "$P/gradlew" <<'GRADLE'
#!/usr/bin/env bash
{ printf 'gradlew'; printf '|%s' "$@"; printf '|JAVA_HOME=%s|ANDROID_HOME=%s\n' "${JAVA_HOME:-}" "${ANDROID_HOME:-}"; } >> "$FAKE/log"
[ ! -f "$FAKE/gradlew.err" ] || cat "$FAKE/gradlew.err" >&2
[ ! -f "$FAKE/gradlew.status" ] || exit "$(cat "$FAKE/gradlew.status")"
[ ! -f "$FAKE/no-lockfile" ] || exit 0
for module in app "feature a"; do
  mkdir -p "$RELEASE_LOCKFILES/$module"
  echo "group:$module:1.0=releaseRuntimeClasspath" > "$RELEASE_LOCKFILES/$module/gradle.lockfile"
done
GRADLE
  chmod +x "$P/scripts/check.sh" "$P/gradlew"
  commit_all "$P" project

  bin="$FAKE/bin"; mkdir "$bin"
  cat > "$bin/fake" <<'TOOL'
#!/usr/bin/env bash
tool="$(basename "$0")"; report=/dev/stdout; previous=""
{ printf '%s' "$tool"; printf '|%s' "$@"; printf '|\n'; } >> "$FAKE/log"
find . -type f > "$FAKE/$tool.files"
if [ "$tool" = gitleaks ]; then
  echo "${GITLEAKS_CONFIG-${GITLEAKS_CONFIG_TOML-unset}}" > "$FAKE/gitleaks.config"
  git log -p HEAD > "$FAKE/gitleaks.gitlog"
fi
for argument in "$@"; do
  case "$argument" in */gradle.lockfile) cat "$argument" >> "$FAKE/lockfiles" ;; esac
  [ "$previous" != --report-path ] || report="$argument"
  previous="$argument"
done
[ ! -f "$FAKE/$tool.err" ] || cat "$FAKE/$tool.err" >&2
# The fakes do not know where the script put the export: @ROOT@ in a report is the current directory.
[ ! -f "$FAKE/$tool.json" ] || sed "s|@ROOT@|$PWD|g" "$FAKE/$tool.json" > "$report"
[ ! -f "$FAKE/$tool.status" ] || exit "$(cat "$FAKE/$tool.status")"
TOOL
  chmod +x "$bin/fake"
  for tool in $TOOLS; do ln -s fake "$bin/$tool"; clean "$tool"; done
  PATH="$bin:$PATH"
}

tool_reports() { # tool_reports <tool> <status> <report>
  printf '%s' "$2" > "$FAKE/$1.status"; printf '%s' "$3" > "$FAKE/$1.json"
}
clean() { # clean <tool>: the tool finds nothing
  case "$1" in
    gitleaks) tool_reports gitleaks 0 '[]' ;;
    mobsfscan) tool_reports mobsfscan 0 '{"errors": [], "results": {}}' ;;
    semgrep) tool_reports semgrep 0 '{"errors": [], "results": []}' ;;
    osv-scanner) tool_reports osv-scanner 0 '{"results": []}' ;;
  esac
}
finding() { # finding <tool>: the tool finds one thing. Every field that can quote the code holds the secret.
  case "$1" in
    gitleaks) tool_reports gitleaks 42 '[{"RuleID": "github-pat", "Description": "'"$SECRET"'", "StartLine": 7,
      "Match": "'"$SECRET"'", "Secret": "'"$SECRET"'", "File": "app/src/Main.kt", "Commit": "0123abcd", "Message": "'"$SECRET"'"}]' ;;
    mobsfscan) tool_reports mobsfscan 0 '{"errors": [], "results": {"android_logging": {"metadata": {"severity": "INFO",
      "description": "'"$SECRET"'"}, "files": [{"file_path": "@ROOT@/app/src/Main.kt", "match_lines": [8, 9], "match_string": "'"$SECRET"'"}]}}}' ;;
    semgrep) tool_reports semgrep 0 '{"errors": [], "results": [{"check_id": "kotlin.use-of-md5", "path": "@ROOT@/app/src/Main.kt",
      "start": {"line": 9}, "extra": {"severity": "INFO", "lines": "'"$SECRET"'", "message": "'"$SECRET"'"}}]}' ;;
    osv-scanner) tool_reports osv-scanner 1 '{"results": [{"source": {"path": "/x/gradle.lockfile"}, "packages": [{"package": {"name":
      "org.yaml:snakeyaml", "version": "1.26"}, "vulnerabilities": [{"id": "GHSA-0000", "aliases": ["CVE-1111"], "details": "'"$SECRET"'"}]}]}]}' ;;
  esac
}
hardening_report() { # the report of mobsfscan with the six hardening rules, which have no file
  local rule results=""
  for rule in $HARDENING; do results="$results${results:+, }\"$rule\": {\"metadata\": {\"severity\": \"INFO\"}}"; done
  tool_reports mobsfscan 0 "{\"errors\": [], \"results\": {$results}}"
}

check() { STATUS=0; : > "$SUMMARY"; : > "$FAKE/log"; OUT="$("$SCRIPT" "$P" 2>&1)" || STATUS=$?; }
calls_of() { grep -c "^$1|" "$FAKE/log" || true; }
call_of() { grep "^$1|" "$FAKE/log"; }
assert_status() { [ "$STATUS" = "$1" ] || fail "${2:-}: status $STATUS instead of $1: $OUT"; }
assert_shows() { # in the output and in the summary
  printf '%s' "$OUT" | grep -qF -e "$1" || fail "no '$1' in the output: $OUT"
  grep -qF -e "$1" "$SUMMARY" || fail "no '$1' in the summary: $(cat "$SUMMARY")"
}
assert_call() { # assert_call <tool> <text>: the call of the tool holds the text
  case "$(call_of "$1")" in *"$2"*) ;; *) fail "no '$2' in the call: $(cat "$FAKE/log")" ;; esac
}
assert_could_not_run() { # assert_could_not_run <tool> <what the case did>
  assert_status 1 "$1, $2"
  assert_shows "$(display_name "$1") could not run"
}

REQ_android_template_5_3_runs_the_four_tools() {
  setup; check; assert_status 0
  local tool; for tool in $TOOLS; do [ "$(calls_of "$tool")" = 1 ] || fail "$tool: $(cat "$FAKE/log")"; done
  assert_call gitleaks 'gitleaks|git|'
  for tool in '|--redact|' '|--no-banner|' '|--exit-code|42|' '|--report-format|json|' '|--log-level|error|' \
    '|--log-opts=--no-textconv --text --diff-merges=remerge HEAD|' "|--config|$(real "$P")/.gitleaks.toml|"; do assert_call gitleaks "$tool"; done
  assert_call mobsfscan 'mobsfscan|--type|android|--json|'
  assert_call semgrep 'semgrep|scan|--metrics=off|--disable-version-check|--json|--config|p/kotlin|--config|p/security-audit|'
  assert_call osv-scanner "osv-scanner|scan|source|--format|json|--config|$(real "$P")/osv-scanner.toml|-L|"
  [ -z "$(git -C "$P" status --porcelain)" ] || fail "the project changed: $(git -C "$P" status --porcelain)"
  [ -z "$(ls -A "$TMPDIR")" ] || fail "temporary files are left: $(ls -A "$TMPDIR")"
}

REQ_android_template_5_3_scans_committed_files_only() {
  setup
  mkdir -p "$P/app/build" "$P/app/src/build"
  echo "class Generated" > "$P/app/build/Generated.kt"; echo "class Draft" > "$P/app/src/Draft.kt"
  # Attributes that git archive would obey, and a package whose name .gitignore matches.
  printf 'app/src/Hidden.kt export-ignore\n' > "$P/.gitattributes"; echo "class Hidden" > "$P/app/src/Hidden.kt"
  echo "class Built" > "$P/app/src/build/Built.kt"
  git -C "$P" add -f .gitattributes app/src/Hidden.kt app/src/build/Built.kt
  git -C "$P" -c user.name=t -c user.email=t@t commit -q -m more
  check; assert_status 0
  local tool file
  for tool in mobsfscan semgrep; do
    for file in app/src/Main.kt app/src/Hidden.kt app/src/build/Built.kt .mobsf; do
      grep -qxF "./$file" "$FAKE/$tool.files" || fail "$tool: no $file in: $(cat "$FAKE/$tool.files")"
    done
    ! grep -q -e Generated -e Draft "$FAKE/$tool.files" || fail "$tool: $(cat "$FAKE/$tool.files")"
  done
}

# Without a .semgrepignore, Semgrep skips every directory named build, test or vendor, packages included.
REQ_android_template_5_3_replaces_the_default_ignore_list_of_semgrep() {
  setup; check; assert_status 0
  grep -qxF ./.semgrepignore "$FAKE/semgrep.files" || fail "no .semgrepignore: $(cat "$FAKE/semgrep.files")"
  [ ! -e "$P/.semgrepignore" ] || fail "the project changed"
}

REQ_android_template_5_3_ignores_the_gitleaks_configuration_of_the_environment() {
  setup; export GITLEAKS_CONFIG=/other.toml GITLEAKS_CONFIG_TOML=x
  git -C "$P" rm -q .gitleaks.toml; commit_all "$P" "no configuration"
  check; assert_status 0
  [ "$(cat "$FAKE/gitleaks.config")" = unset ] || fail "gitleaks gets the configuration of the environment"
  case "$(call_of gitleaks)" in *'|--config|'*) fail "a configuration that does not exist: $(cat "$FAKE/log")" ;; esac
}

# gitleaks reads the output of git log.
REQ_android_template_5_3_the_git_configuration_does_not_change_the_scan() {
  setup; export GIT_CONFIG_GLOBAL="$FAKE/gitconfig"
  git config --global color.ui always; git config --global format.pretty oneline; git config --global log.showRoot false
  check; assert_status 0
  grep -qxF "+class Main" "$FAKE/gitleaks.gitlog" || fail "$(cat "$FAKE/gitleaks.gitlog")"
  grep -qxF "commit $(git -C "$P" rev-list --max-parents=0 HEAD)" "$FAKE/gitleaks.gitlog" || fail "$(cat "$FAKE/gitleaks.gitlog")"
}

REQ_android_template_5_4_fails_on_any_finding() {
  setup
  local tool
  for tool in $TOOLS; do finding "$tool"; check; assert_status 1 "$tool"; clean "$tool"; done
  check; assert_status 0 "no finding"
}

REQ_android_template_5_4_accepts_the_default_hardening_rules() {
  setup; hardening_report; check; assert_status 0
  # The two forms of YAML, a key of the same item, then of another item.
  local overrides
  for overrides in $'- ignore-rules:\n  - other\n  severity-overrides:\n    android_ssl_pinning: INFO' \
    $'- severity-overrides: {"android_ssl_pinning": WARNING}' \
    $'severity-overrides:\r\n  other: ERROR\r\n\r\n  # Asked by the client\r\n  android_ssl_pinning: WARNING\r'; do
    printf -- '---\n%s\n' "$overrides" > "$P/.mobsf"; commit_all "$P" override
    check; assert_status 1 "$overrides"
    assert_shows '| android_ssl_pinning |'
    ! grep -q android_tapjacking "$SUMMARY" || fail "another rule is reported: $(cat "$SUMMARY")"
  done
}

REQ_android_template_5_4_reads_only_the_severity_overrides() {
  setup; hardening_report
  printf -- '---\n- severity-overrides:\n    # android_tapjacking: INFO\n    other: INFO\n  ignore-rules:\n  - android_ssl_pinning\n' > "$P/.mobsf"
  commit_all "$P" override; check; assert_status 0
}

# What mobsfscan prints for a .mobsf without any exception left.
REQ_android_template_5_4_accepts_a_mobsf_file_without_exceptions() {
  setup
  local warning ignored='\033[33mInvalid YAML, ignoring config from .mobsf\033[0m\n'
  for warning in "" '\033[33mThe value `None` for the config `ignore-rules` is invalid. Only list of value(s) are supported.\033[0m\n'; do
    printf "$warning$ignored" > "$FAKE/mobsfscan.err"; check; assert_status 0 "$warning"
  done
  for warning in '\033[31mFailed to parse YAML\033[0m\n' '\033[33mThe config `ignore-rule` is not supported.\033[0m\n' \
    '\033[33mThe value `x` for the config `ignore-rules` is invalid. Only list\033[0m\n'; do
    printf "$warning$ignored" > "$FAKE/mobsfscan.err"; check; assert_could_not_run mobsfscan "$warning"
  done
}

REQ_android_template_5_4_passes_semgrep_exceptions() {
  setup
  printf '# A reason\nfirst.rule\n\n  # Another reason\n  second.rule  # inline\r\nlast.rule' > "$P/.semgrep-exceptions"
  check; assert_status 0
  assert_call semgrep '|--exclude-rule|first.rule|--exclude-rule|second.rule|--exclude-rule|last.rule|'
  [ "$(call_of semgrep | tr '|' '\n' | grep -cx -e --exclude-rule)" = 3 ] || fail "$(call_of semgrep)"
}

REQ_android_template_5_5_runs_every_tool_after_a_failure() {
  setup; tool_reports gitleaks 1 ''; check; assert_status 1
  local tool; for tool in $TOOLS; do [ "$(calls_of "$tool")" = 1 ] || fail "$tool: $(cat "$FAKE/log")"; done
  assert_shows 'gitleaks could not run'
}

REQ_android_template_5_5_a_tool_that_cannot_run_fails_the_check() {
  setup
  local tool other
  for tool in $TOOLS; do
    tool_reports "$tool" 3 ''; check; assert_could_not_run "$tool" "a crash"
    for other in $TOOLS; do
      [ "$other" = "$tool" ] || ! grep -qF "$(display_name "$other") could not run" "$SUMMARY" || fail "$other after a crash of $tool"
    done
    tool_reports "$tool" 0 ''; check; assert_could_not_run "$tool" "an empty report"
    tool_reports "$tool" 0 'Traceback'; check; assert_could_not_run "$tool" "a report that is not JSON"
    tool_reports "$tool" 0 '{"message": "x"}'; check; assert_could_not_run "$tool" "a report of another form"
    clean "$tool"
    mv "$FAKE/bin/$tool" "$FAKE/$tool.away"; PATH="$FAKE/bin:/usr/bin:/bin:/usr/sbin:/sbin" check
    assert_could_not_run "$tool" "a missing tool"; mv "$FAKE/$tool.away" "$FAKE/bin/$tool"
  done
  check; assert_status 0 "every tool runs"
}

# Reports that look clean although the scan is incomplete.
REQ_android_template_5_5_an_incomplete_scan_fails_the_check() {
  setup
  echo 'ERR [git] fatal: bad object' > "$FAKE/gitleaks.err"
  check; assert_could_not_run gitleaks "an error with status 0"; rm "$FAKE/gitleaks.err"
  tool_reports gitleaks 42 '[]'; check; assert_could_not_run gitleaks "a finding that is not in the report"; clean gitleaks
  tool_reports mobsfscan 0 '{"errors": ["semgrep not found"], "results": {}}'
  check; assert_could_not_run mobsfscan "errors in the report"; clean mobsfscan
  printf '\033[33mFailed to parse XML: app/src/main/AndroidManifest.xml\033[0m\n' > "$FAKE/mobsfscan.err"
  check; assert_could_not_run mobsfscan "a file it could not read"; rm "$FAKE/mobsfscan.err"
  tool_reports semgrep 2 '{"errors": [], "results": []}'; check; assert_could_not_run semgrep "a status with a clean report"; clean semgrep
  tool_reports osv-scanner 1 '{"results": []}'; check; assert_could_not_run osv-scanner "a finding that is not in the report"
}

# Their parsers refuse some valid Kotlin code, for example a guard in a when in the Semgrep of mobsfscan.
REQ_android_template_5_5_names_the_files_scanned_in_part() {
  setup
  local tool type results
  for tool in mobsfscan semgrep; do
    [ "$tool" = semgrep ] && results='[]' || results='{}'
    for type in '["PartialParsing", []]' '"Syntax error"'; do
      tool_reports "$tool" 0 '{"errors": [{"type": '"$type"', "path": "@ROOT@/app/src/AFileWithALongNameInKotlin.kt",
        "message": "`'"$SECRET"'` was unexpected"}], "results": '"$results"'}'
      check; assert_status 0 "$tool, $type"
      assert_shows "$(display_name "$tool") scanned these files only in part, because it does not understand all their code: app/src/AFileWithALongNameInKotlin.kt"
      assert_shows "Nothing to report."
    done
    clean "$tool"
  done
}

REQ_android_template_5_5_other_errors_of_a_report_fail_the_check() {
  setup
  local tool error results
  for tool in mobsfscan semgrep; do
    [ "$tool" = semgrep ] && results='[]' || results='{}'
    for error in '{"type": "Out of memory", "message": "the reason"}' '{"type": "Syntax error", "message": "the reason"}' \
      '{"type": "Timeout", "path": "app/src/Main.kt", "message": "the reason"}' '"the reason"'; do
      tool_reports "$tool" 0 '{"errors": [{"type": ["PartialParsing", []], "path": "a.kt"}, '"$error"'], "results": '"$results"'}'
      check; assert_could_not_run "$tool" "$error"
      printf '%s' "$OUT" | grep -qF 'the reason' || fail "$tool: the reason is not shown: $OUT"
    done
    clean "$tool"
  done
}

REQ_android_template_5_5_an_error_without_a_message_fails_the_check() {
  setup
  local tool error
  for tool in mobsfscan semgrep; do
    for error in '{"type": "Out of memory", "message": ""}' '{"type": "Out of memory"}' '{"message": ""}' '""' '{}'; do
      jq ".errors = [$error]" "$FAKE/$tool.json" > "$FAKE/new.json"; cp "$FAKE/new.json" "$FAKE/$tool.json"
      check; assert_could_not_run "$tool" "$error"
      case "$error" in *type*) printf '%s' "$OUT" | grep -qF 'Out of memory' || fail "$tool, $error: $OUT" ;; esac
    done
    clean "$tool"
  done
}

REQ_android_template_5_5_shows_the_findings_of_an_incomplete_scan() {
  setup
  local tool
  for tool in $TOOLS; do finding "$tool"; done
  echo 'ERR [git] fatal: bad object' > "$FAKE/gitleaks.err"
  for tool in mobsfscan semgrep; do
    jq '.errors = ["no more memory"]' "$FAKE/$tool.json" > "$FAKE/new.json" && mv "$FAKE/new.json" "$FAKE/$tool.json"
  done
  echo 127 > "$FAKE/osv-scanner.status"
  check; assert_status 1
  for tool in $TOOLS; do assert_shows "$(display_name "$tool") could not run"; done
  for tool in github-pat android_logging kotlin.use-of-md5 GHSA-0000; do assert_shows "$tool"; done
}

REQ_android_template_5_5_says_that_jq_is_missing() {
  setup
  local command path="$FAKE/no jq"; mkdir "$path"
  for command in bash env git sed grep awk tr find sort cat mktemp dirname basename rm mkdir tail; do
    ln -s "$(command -v "$command")" "$path/$command"
  done
  PATH="$FAKE/bin:$path" check
  assert_status 1; assert_shows 'jq is not installed'
}

REQ_android_template_5_5_a_shallow_history_fails_the_check() {
  setup; local full="$P"
  P="$FAKE/shallow project"; git clone -q --depth 1 "file://$(printf '%s' "$full" | sed 's/ /%20/g')" "$P"
  check; assert_could_not_run gitleaks "a shallow history"
}

REQ_android_template_5_5_a_dependency_list_that_fails_fails_the_check() {
  setup
  touch "$FAKE/no-lockfile"; check; assert_could_not_run osv-scanner "no lock file"; rm "$FAKE/no-lockfile"
  echo 1 > "$FAKE/gradlew.status"; echo "Could not resolve x:y:1" > "$FAKE/gradlew.err"
  check; assert_could_not_run osv-scanner "a failed Gradle call"
  printf '%s' "$OUT" | grep -qF "Could not resolve x:y:1" || fail "the reason is not shown: $OUT"
  rm "$FAKE/gradlew.status" "$FAKE/gradlew.err"
  touch "$FAKE/no-jdk"; check; assert_could_not_run osv-scanner "no JDK"
}

REQ_android_template_5_6_shows_the_tool_the_rule_and_the_file() {
  setup
  local tool; for tool in $TOOLS; do finding "$tool"; done
  check; assert_status 1
  assert_shows '| github-pat | app/src/Main.kt | 7 | 0123abcd |'
  assert_shows '| android_logging | INFO | app/src/Main.kt | 8 |'
  assert_shows '| kotlin.use-of-md5 | INFO | app/src/Main.kt | 9 |'
  assert_shows '| org.yaml:snakeyaml | 1.26 | GHSA-0000, CVE-1111 |'
  for tool in $TOOLS; do assert_shows "### $(display_name "$tool")"; done
  [ "$(grep -c '^|---' "$SUMMARY")" = 4 ] || fail "tables: $(cat "$SUMMARY")"

  for tool in gitleaks semgrep osv-scanner; do clean "$tool"; done
  tool_reports mobsfscan 0 '{"errors": [], "results": {"no_file": {"metadata": {"severity": "INFO"}},
    "empty_list": {"metadata": {"severity": "INFO"}, "files": []},
    "odd": {"metadata": {"severity": "INFO"}, "files": [{"file_path": "a|b\nc.kt", "match_lines": [1, 1]}]}}}'
  check; assert_status 1
  assert_shows '| no_file | INFO | - | - |'
  assert_shows '| empty_list | INFO | - | - |'
  assert_shows '| odd | INFO | a\|b c.kt | 1 |'
  [ "$(grep -c '^|---' "$SUMMARY")" = 1 ] || fail "tables: $(cat "$SUMMARY")"
}

REQ_android_template_5_6_writes_to_the_output_without_a_summary_file() {
  setup; finding gitleaks; unset GITHUB_STEP_SUMMARY
  STATUS=0; OUT="$("$SCRIPT" "$P" 2>&1)" || STATUS=$?
  assert_status 1; printf '%s' "$OUT" | grep -qF github-pat || fail "$OUT"
}

REQ_android_template_5_6_never_shows_a_secret() {
  setup
  local tool round
  for round in findings failures; do
    for tool in $TOOLS; do
      finding "$tool"
      # The errors quote the code or the configuration, over several lines too.
      printf 'error: `key = "a\n%s"` was unexpected\nnear %s\n' "$SECRET" "$SECRET" > "$FAKE/$tool.err"
      [ "$round" = findings ] || echo 3 > "$FAKE/$tool.status"
    done
    [ "$round" = findings ] ||
      tool_reports mobsfscan 1 '{"errors": [{"message": "Syntax error: `x\n'"$SECRET"'` was unexpected"}, "'"$SECRET"'"], "results": {}}'
    check; assert_status 1 "$round"
    ! grep -qF "$SECRET" "$SUMMARY" || fail "$round: the secret is in the summary"
    case "$OUT" in *"$SECRET"*) fail "$round: the secret is in the output" ;; esac
  done
}

# expect_hidden <value> ...: hides each value in every line of the standard input, VALUE standing for it, and
# keeps the lines around
expect_hidden() {
  local line value
  while IFS= read -r line; do
    for value in "$@"; do
      printf 'the reason\n%s\nthe end\n' "${line//VALUE/$value}" > "$FAKE/semgrep.err"; check
      case "$OUT" in *"$value"*) fail "shown, in: ${line//VALUE/$value}" ;; esac
      case "$OUT" in *"the reason"*"the end"*) ;; *) fail "$line hides the other lines: $OUT" ;; esac
    done
  done
}

REQ_android_template_5_6_hides_the_quoted_values_of_an_error() {
  setup; echo 3 > "$FAKE/semgrep.status"
  # Assembled here, like the token.
  expect_hidden "$(printf '%s%s' hunter2 secret)" "$SECRET" <<'LINES'
password = "VALUE"
"password": "VALUE",
storePassword='VALUE'
regex = '''(VALUE'''
key = """VALUE"""
key = "a \" VALUE"
ids = ["other", 'VALUE']
error="bad value in id = 'VALUE'"
the code `VALUE` was unexpected
re2.cc:237] Error parsing '(VALUE': missing ): (VALUE
key = "VALUE
Could not GET 'https://repo.example.org/maven2/a.pom?user=x&token=VALUE'.
LINES
}

REQ_android_template_5_6_hides_the_long_tokens_of_an_error() {
  setup; echo 3 > "$FAKE/semgrep.status"
  local hex="0a1b2c3d" upper="QZ7RXK4M" aws
  aws="$(printf '%s/%s/%s%s' wJalrXUtnFEMI K7MDENG bPxRfiCY EXAMPLEKEY)" # the example of the documentation
  expect_hidden "$SECRET" "$aws" "$hex$hex$hex$hex" "$hex$hex$hex$hex$hex" "$upper$upper$upper" \
    "$(printf '%s-%s-%s' xoxb 123456789012 abCdefGhijKlmnOpqrStuv)" "$(printf 'QWERTYUIOPAS%s' DFGHJKLZXCVBNM)" <<'LINES'
near VALUE, and more
Failed to load config error="VALUE: both |regex| and |path| are empty, this rule will have no effect"
parsing time "VALUE" as "2006-01-02"
unknown keys in config file: VALUE
https://host.example.org/services/VALUE/x.json
/VALUE
key:VALUE.
LINES
}

REQ_android_template_5_6_keeps_the_reason_of_an_error_readable() {
  setup; echo 3 > "$FAKE/semgrep.status"
  cat > "$FAKE/semgrep.err" <<'LINES'
> Could not resolve org.jetbrains.kotlinx:kotlinx-coroutines-core:1.9.0.
Not resolved in :app:writeReleaseLockfile: [androidx.hilt:hilt-lifecycle-viewmodel-compose:1.3.0-alpha08]
> Could not find com.google.dagger:hilt-android-gradle-plugin:2.61.
Could not GET 'https://repo.maven.apache.org/maven2/com/example/library-core/library-core-1.0.pom'.
Execution failed for task ':app:compileReleaseUnitTestKotlinWithJavac'.
Failed to parse XML: app/src/main/kotlin/com/example/myapp/ui/NavigationStateHolderTest.kt
/home/runner/work/my-app/harness/ci/release-lockfiles.init.gradle.kts:12:3: error
The config `severity-overides` is not supported.
Invalid severity `HIGH` for rule `android_task_hijacking2` in severity-overrides.
error="failed to load the configuration"
LINES
  check
  local line
  while IFS= read -r line; do
    # Not a rule name: any other quotation is hidden.
    line="${line//\`HIGH\`/\`REDACTED\`}"
    printf '%s' "$OUT" | grep -qF -e "$line" || fail "changed: $line in: $OUT"
  done < "$FAKE/semgrep.err"
}

REQ_android_template_5_3_finds_a_secret_that_git_log_hides() { # real gitleaks
  local real; real="$(command -v gitleaks)"
  setup; ln -sf "$real" "$FAKE/bin/gitleaks"
  printf '[extend]\nuseDefault = true\n' > "$P/.gitleaks.toml"; commit_all "$P" rules
  check; assert_status 0 "no secret"
  printf '*.json binary\n' > "$P/.gitattributes"; printf '{"key": "%s"}\n' "$SECRET" > "$P/config.json"; commit_all "$P" binary
  check; assert_status 1 binary; assert_shows '| github-pat | config.json | 1 |'
  git -C "$P" reset -q --hard HEAD~1; git -C "$P" switch -q -c side; echo a > "$P/a"; commit_all "$P" side
  git -C "$P" switch -q -; echo b > "$P/b"; commit_all "$P" other
  git -C "$P" -c user.name=t -c user.email=t@t merge -q --no-commit side > /dev/null 2>&1
  printf 'key = "%s"\n' "$SECRET" > "$P/merged.txt"; commit_all "$P" merge
  check; assert_status 1 merge; assert_shows '| github-pat | merged.txt | 1 |'
}

REQ_android_template_5_7_lists_the_release_dependencies() {
  setup
  mkdir -p "$P/build/old"; echo "group:stale:1.0=releaseRuntimeClasspath" > "$P/build/old/gradle.lockfile"
  check; assert_status 0
  [ "$(calls_of gradlew)" = 1 ] || fail "$(cat "$FAKE/log")"
  assert_call gradlew '|--no-configuration-cache|'
  assert_call gradlew "|-I|$INIT_SCRIPT|writeReleaseLockfile|--write-locks|"
  assert_call gradlew '|JAVA_HOME=/a jdk|ANDROID_HOME=/an sdk'
  [ "$(call_of osv-scanner | tr '|' '\n' | grep -cx -e -L)" = 2 ] || fail "$(call_of osv-scanner)"
  [ "$(sort "$FAKE/lockfiles")" = $'group:app:1.0=releaseRuntimeClasspath\ngroup:feature a:1.0=releaseRuntimeClasspath' ] || fail "$(cat "$FAKE/lockfiles")"
}

# fake_download <system> <machine>: the installer sees this platform, and downloads files that are not the real ones
fake_download() {
  D="$(new_project)/tools"; FAKE="$(mktemp -d "$TMP_ROOT/fake.XXXXXX")"; export FAKE
  mkdir "$FAKE/bin"
  printf '#!/bin/sh\n[ "$1" = -s ] && echo "%s" || echo "%s"\n' "$1" "$2" > "$FAKE/bin/uname"
  cat > "$FAKE/bin/curl" <<'CURL'
#!/usr/bin/env bash
previous=""
for argument in "$@"; do
  [ "$previous" != --output ] || printf 'not the real file' > "$argument"
  case "$argument" in https:*) echo "$argument" >> "$FAKE/urls" ;; esac
  previous="$argument"
done
CURL
  # A Python that only knows how to make an environment. The mobsfscan of an environment shows its Semgrep.
  cat > "$FAKE/bin/python3.12" <<'PYTHON'
#!/usr/bin/env bash
case "$1" in
  -c) exit 0 ;;
  -m)
    [ "$2" = venv ] || { echo "$*" >> "$FAKE/pip"; exit 0; }
    # Like venv: --clear empties an environment that exists, which an earlier Python or an earlier file filled.
    environment="${*: -1}"
    case " $* " in *" --clear "*) rm -rf "$environment" ;; esac
    mkdir -p "$environment/bin"; cp "$0" "$environment/bin/python"
    # The start of mobsfscan calls the Semgrep of the PATH, as mobsfscan does.
    printf '#!/bin/sh\n[ "$1" != -I ] || shift 2\nexec semgrep "$@"\n' > "$environment/bin/python.start"
    printf '#!/bin/sh\necho "$0"; printf "%%s|" "$@"\n' > "$environment/bin/semgrep"
    chmod +x "$environment/bin/python.start" "$environment/bin/semgrep" ;;
  -I) exec "$0.start" "$@" ;;
esac
PYTHON
  chmod +x "$FAKE/bin/uname" "$FAKE/bin/curl" "$FAKE/bin/python3.12"
  PATH="$FAKE/bin:$PATH"
}
accept_downloads() { # the files of the fake curl pass the check, which notes the checksums it was asked for
  printf '#!/bin/sh\ncat >> "$FAKE/sums"\n' > "$FAKE/bin/shasum"
  printf '#!/bin/sh\nwhile [ "$1" != -C ]; do shift; done; echo gitleaks > "$2/gitleaks"\n' > "$FAKE/bin/tar"
  chmod +x "$FAKE/bin/shasum" "$FAKE/bin/tar"
}
install_tools() { STATUS=0; OUT="$("$INSTALLER" "$D" 2>&1)" || STATUS=$?; }

PLATFORMS="Linux|x86_64|gitleaks_8.30.1_linux_x64.tar.gz|551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb|osv-scanner_linux_amd64|57f5f728d1d2e5fe74c38e9e900d3ce707316b206360cfc3a798eb997d183b1f
Darwin|arm64|gitleaks_8.30.1_darwin_arm64.tar.gz|b40ab0ae55c505963e365f271a8d3846efbc170aa17f2607f13df610a9aeb6a5|osv-scanner_darwin_arm64|93c32a5854767fe0d99a5065ee082d9d9f62a20499b3dae2d0d7d21e62d84fe5"

REQ_android_template_5_9_installs_exact_versions() {
  local system machine gitleaks gitleaks_sum osv osv_sum tool
  while IFS='|' read -r system machine gitleaks gitleaks_sum osv osv_sum; do
    fake_download "$system" "$machine"
    accept_downloads
    install_tools; [ "$STATUS" = 0 ] || fail "$system: $OUT"
    [ "$(cat "$FAKE/urls")" = "https://github.com/gitleaks/gitleaks/releases/download/v8.30.1/$gitleaks
https://github.com/google/osv-scanner/releases/download/v2.8.1/$osv" ] || fail "$system: $(cat "$FAKE/urls")"
    [ "$(cut -d ' ' -f 1 "$FAKE/sums")" = "$gitleaks_sum
$osv_sum" ] || fail "$system: $(cat "$FAKE/sums")"
    for tool in $TOOLS; do [ -x "$D/bin/$tool" ] || fail "$system: no $tool: $(ls "$D/bin")"; done
    [ "$(sed 's/.* --requirement //' "$FAKE/pip")" = "$REPO/ci/semgrep-requirements.txt
$REPO/ci/mobsfscan-requirements.txt" ] || fail "$system: $(cat "$FAKE/pip")"
    # Without them, pip accepts a package that has no hash, or runs the code of a source package to build it.
    [ "$(grep -F -e --require-hashes "$FAKE/pip" | grep -cF -e '--only-binary :all:')" = 2 ] || fail "$system: $(cat "$FAKE/pip")"
    # A second run, over an environment made by another Python and filled by an earlier installation, starts from nothing.
    for tool in semgrep mobsfscan; do touch "$D/environments/$tool/left-by-an-earlier-run"; done
    install_tools; [ "$STATUS" = 0 ] || fail "$system, second run: $OUT"
    for tool in semgrep mobsfscan; do
      [ ! -e "$D/environments/$tool/left-by-an-earlier-run" ] || fail "$system: the environment of $tool was not made again"
    done
  done <<< "$PLATFORMS"
}

# The files hold a line per package, "name==version \" or "name==version ; condition \", then its hashes.
REQ_android_template_5_9_pins_every_python_package() {
  local tool file wrong
  for tool in semgrep==1.190.0 mobsfscan==1.2.0; do
    file="$REPO/ci/${tool%%==*}-requirements.txt"
    [ -f "$file" ] || fail "no $file"
    # Without --no-strip-extras, the pip that comes with Python 3.10 refuses the file: "pyjwt" does not pin "pyjwt[crypto]".
    [ "$(sed -n 's/^#    //p' "$file")" = "uv pip compile --universal --python-version 3.10 --generate-hashes \
--only-binary :all: --no-annotate --no-strip-extras --output-file ci/${file##*/} -" ] || fail "$file: another command: $(sed -n 2p "$file")"
    grep -qxF "$tool \\" "$file" || fail "$file does not install $tool"
    wrong="$(awk '
      /^#/ || /^$/ { next }
      /^    --hash=sha256:[0-9a-f]+( \\)?$/ && length($1) == 78 { if (!/\\$/) { package = "" }; next }
      package != "" { print package " has no hash" }
      { package = $1 }
      !/^[a-z0-9-]+(\[[a-z0-9,-]+\])?==[0-9][0-9a-z.]*( ; .*)? \\$/ { print; package = "" }
      END { if (package != "") print package " is not complete" }
    ' "$file")"
    [ -z "$wrong" ] || fail "$file: $wrong"
  done
  # The files are the only place for the versions of these tools.
  ! grep -nE '(semgrep|mobsfscan)=+"?[0-9]' -i "$INSTALLER" || fail "the installer holds a version too"
}

# The packages have wheels for Python 3.10 to 3.14 only.
REQ_android_template_5_9_uses_a_python_that_the_packages_support() {
  local minor command
  fake_download Linux x86_64; accept_downloads
  # Every other Python of this machine is hidden. The fake one runs the test of the installer on its version.
  cat > "$FAKE/python" <<'PYTHON'
#!/usr/bin/env bash
[ "$1" != -c ] || exec "$REAL_PYTHON" -c "import sys; sys.version_info = (3, $(cat "$FAKE/minor"), 1); exec(sys.argv[1])" "$2"
exec "$FAKE/environment python" "$@"
PYTHON
  REAL_PYTHON="$(command -v python3)"; export REAL_PYTHON
  mv "$FAKE/bin/python3.12" "$FAKE/environment python"; chmod +x "$FAKE/python"
  for minor in 9 10 11 12 13 14 15 16; do
    echo "$minor" > "$FAKE/minor"; rm -rf "$D" "$FAKE/pip"
    for command in python3.10 python3.11 python3.12 python3.13 python3.14 python3.15 python3; do
      cp "$FAKE/python" "$FAKE/bin/$command"
    done
    install_tools
    case "$minor" in
      9 | 15 | 16)
        [ "$STATUS" != 0 ] && [ ! -e "$D" ] || fail "Python 3.$minor: status $STATUS: $OUT"
        printf '%s' "$OUT" | grep -qF 'no Python 3.10 to 3.14' || fail "Python 3.$minor: message: $OUT"
        printf '%s' "$OUT" | grep -qF 'Install one, for example with "brew install python@3.12"' || fail "Python 3.$minor: no hint: $OUT" ;;
      *) [ "$STATUS" = 0 ] || fail "Python 3.$minor: $OUT" ;;
    esac
  done
}

REQ_android_template_5_9_refuses_a_wrong_checksum() {
  local system machine rest
  while IFS='|' read -r system machine rest; do
    fake_download "$system" "$machine"; install_tools
    [ "$STATUS" != 0 ] || fail "$system: a wrong checksum was accepted: $OUT"
    printf '%s' "$OUT" | grep -qF 'wrong checksum' || fail "$system: message: $OUT"
    [ -z "$(find "$D" -type f)" ] || fail "$system: files are left: $(find "$D" -type f)"
    [ ! -f "$FAKE/pip" ] || fail "$system: Python packages were installed"
  done <<< "$PLATFORMS"
}

REQ_android_template_5_9_refuses_another_platform() {
  fake_download Linux riscv64; install_tools
  [ "$STATUS" != 0 ] && [ ! -f "$FAKE/urls" ] && [ ! -e "$D" ] || fail "status $STATUS: $OUT"
}

# mobsfscan scans less, and only says so in its report, with a Semgrep that is not its own.
REQ_android_template_5_9_mobsfscan_uses_its_own_semgrep() {
  fake_download Linux x86_64; accept_downloads; install_tools; [ "$STATUS" = 0 ] || fail "$OUT"
  # From another directory, with the Semgrep of the other environment first on the PATH.
  local out; out="$(cd / && PATH="$D/bin:$PATH" mobsfscan "a b" c)"
  [ "$out" = "$(real "$D")/environments/mobsfscan/bin/semgrep
a b|c|" ] || fail "$out"
}

# mobsfscan takes a Semgrep that stops without a word for a Semgrep that found nothing.
REQ_android_template_5_5_the_semgrep_of_mobsfscan_never_fails_silently() {
  fake_download Linux x86_64; accept_downloads; install_tools; [ "$STATUS" = 0 ] || fail "$OUT"
  local end status err
  for end in 'kill -9 $$' 'exit 0' 'echo "{}"; exit 2'; do
    printf '#!/bin/sh\n%s\n' "$end" > "$D/environments/mobsfscan/bin/semgrep"
    status=0; err="$("$D/bin/mobsfscan" x 2>&1 >"$FAKE/out")" || status=$?
    [ "$status" != 0 ] && [ ! -s "$FAKE/out" ] || fail "$end: status $status: $(cat "$FAKE/out")"
    case "$err" in *"Semgrep stopped without a report"*) ;; *) fail "$end: message: $err" ;; esac
  done
}

# mobsfscan skips the paths that hold one of these words, such as "spec" in AspectRatio.kt.
REQ_android_template_5_3_mobsfscan_ignores_no_path_by_itself() {
  fake_download Linux x86_64; accept_downloads; install_tools; [ "$STATUS" = 0 ] || fail "$OUT"
  # A package with the names that the start script uses, in place of the real one.
  local package="$FAKE/package/mobsfscan" status
  start() {
    python3 -B -I -c 'import runpy, sys; sys.path.insert(0, sys.argv[1]); sys.argv = sys.argv[2:]; runpy.run_path(sys.argv[0], run_name="__main__")' \
      "$FAKE/package" "$D/environments/mobsfscan/start-mobsfscan.py" "$@"
  }
  mkdir -p "$package"; : > "$package/__init__.py"
  echo "IGNORE_PATHS = {'spec'}" > "$package/settings.py"
  printf 'from mobsfscan import settings\ndef get_config(paths, config):\n    return {"ignore_paths": set(settings.IGNORE_PATHS)}\n' > "$package/utils.py"
  printf 'import sys\nfrom mobsfscan import utils\ndef main():\n    print(sorted(utils.get_config(["."], False)["ignore_paths"]), sys.argv[1:])\n' > "$package/__main__.py"
  [ "$(start --json . 2>&1)" = "[] ['--json', '.']" ] || fail "$(start --json . 2>&1)"
  # Another version: without the setting, then with a setting that nothing reads any more.
  echo "OTHER = 1" > "$package/settings.py"; status=0; start . > "$FAKE/out" 2>/dev/null || status=$?
  [ "$status" != 0 ] && [ ! -s "$FAKE/out" ] || fail "it runs without the setting: $(cat "$FAKE/out")"
  echo "IGNORE_PATHS = {'spec'}" > "$package/settings.py"
  sed -i.bak 's/set(settings.IGNORE_PATHS)/{"spec"}/' "$package/utils.py"; status=0; start . > "$FAKE/out" 2>/dev/null || status=$?
  [ "$status" != 0 ] && [ ! -s "$FAKE/out" ] || fail "it runs with a setting that has no effect: $(cat "$FAKE/out")"
}

run_case REQ_android_template_5_3_runs_the_four_tools
run_case REQ_android_template_5_3_scans_committed_files_only
run_case REQ_android_template_5_3_replaces_the_default_ignore_list_of_semgrep
run_case REQ_android_template_5_3_ignores_the_gitleaks_configuration_of_the_environment
run_case REQ_android_template_5_3_the_git_configuration_does_not_change_the_scan
run_case REQ_android_template_5_4_fails_on_any_finding
run_case REQ_android_template_5_4_accepts_the_default_hardening_rules
run_case REQ_android_template_5_4_reads_only_the_severity_overrides
run_case REQ_android_template_5_4_accepts_a_mobsf_file_without_exceptions
run_case REQ_android_template_5_4_passes_semgrep_exceptions
run_case REQ_android_template_5_5_runs_every_tool_after_a_failure
run_case REQ_android_template_5_5_a_tool_that_cannot_run_fails_the_check
run_case REQ_android_template_5_5_an_incomplete_scan_fails_the_check
run_case REQ_android_template_5_5_names_the_files_scanned_in_part
run_case REQ_android_template_5_5_other_errors_of_a_report_fail_the_check
run_case REQ_android_template_5_5_an_error_without_a_message_fails_the_check
run_case REQ_android_template_5_5_shows_the_findings_of_an_incomplete_scan
run_case REQ_android_template_5_5_says_that_jq_is_missing
run_case REQ_android_template_5_5_a_shallow_history_fails_the_check
run_case REQ_android_template_5_5_a_dependency_list_that_fails_fails_the_check
run_case REQ_android_template_5_6_shows_the_tool_the_rule_and_the_file
run_case REQ_android_template_5_6_writes_to_the_output_without_a_summary_file
run_case REQ_android_template_5_6_never_shows_a_secret
run_case REQ_android_template_5_6_hides_the_quoted_values_of_an_error
run_case REQ_android_template_5_6_hides_the_long_tokens_of_an_error
run_case REQ_android_template_5_6_keeps_the_reason_of_an_error_readable
run_real_case REQ_android_template_5_3_finds_a_secret_that_git_log_hides
run_case REQ_android_template_5_7_lists_the_release_dependencies
run_case REQ_android_template_5_9_installs_exact_versions
run_case REQ_android_template_5_9_pins_every_python_package
run_case REQ_android_template_5_9_uses_a_python_that_the_packages_support
run_case REQ_android_template_5_9_refuses_a_wrong_checksum
run_case REQ_android_template_5_9_refuses_another_platform
run_case REQ_android_template_5_9_mobsfscan_uses_its_own_semgrep
run_case REQ_android_template_5_5_the_semgrep_of_mobsfscan_never_fails_silently
run_case REQ_android_template_5_3_mobsfscan_ignores_no_path_by_itself
finish
