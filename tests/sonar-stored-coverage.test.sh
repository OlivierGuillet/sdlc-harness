#!/usr/bin/env bash
# Tests of ci/stored-coverage.sh, which turns the coverages that the Mac stored into the reports of Sonar. Each
# coverage is made from the files of a temporary project, in the form that scripts/check.sh writes. GitHub is a bare
# repository under $TMP_ROOT, behind a stand-in of the transport of git.
. "$(dirname "$0")/lib.sh"

SCRIPT="$REPO/ci/stored-coverage.sh"
JANUARY=20270101T080000Z FEBRUARY=20270201T080000Z MARCH=20270301T080000Z

# setup: sets P (an iOS project that chose Sonar, with two application files and a test file) and R (the reports)
setup() {
  isolate_git
  unset GH_TOKEN GITHUB_REPOSITORY GITHUB_SERVER_URL
  export GIT_ALLOW_PROTOCOL=file GIT_AUTHOR_NAME=harness GIT_AUTHOR_EMAIL=harness@localhost
  export GIT_COMMITTER_NAME=harness GIT_COMMITTER_EMAIL=harness@localhost
  P="$(new_project)"; R="$P/../the reports"; git_repo "$P"
  project_settings sonar.sources=App sonar.tests=AppTests
  swift "App/É t.swift" 1; swift App/B.swift 1; swift AppTests/ATests.swift 1
  commit_all "$P" files
}
project_settings() { printf '%s\n' "$@" > "$P/sonar-project.properties"; }
swift() { # swift <path> <content>: a file of 5 lines
  mkdir -p "$(dirname "$P/$1")"; printf 'import Foundation\n\nlet value = "%s"\n\nprint(value)\n' "$2" > "$P/$1"
}
# measure <date> [jq filter]: stores a coverage of the files as they are now. The line 3 of each is covered and the
# line 5 is not, and one test passed, unless the filter changes them.
measure() {
  local file
  (cd "$P" && git ls-files -co --exclude-standard -- '*.swift' | git hash-object --stdin-paths > .git/blobs &&
    git -c core.quotePath=false ls-files -co --exclude-standard -- '*.swift' | jq -Rnc --rawfile blobs .git/blobs "
      ([inputs] | to_entries | map({key: .value, value: {blob: (\$blobs | split(\"\n\"))[.key], lines: \"3:1,5:0\"}})
        | from_entries) as \$files
      | {version: 1, \$files, unplaced: 0, tests: [{file: \"AppTests/ATests.swift\", result: \"Passed\", ms: 12,
          blob: \$files[\"AppTests/ATests.swift\"].blob, name: \"works()\"}]}
      | ${2:-.}") > "$TMP_ROOT/measure" || fail "no measure"
  store "$1" coverage.json "$TMP_ROOT/measure"
}
store() { # store <date> <name> <file>
  local blob tree
  blob="$(git -C "$P" hash-object -w --no-filters "$3")"
  tree="$(printf '100644 blob %s\t%s\n' "$blob" "$2" | git -C "$P" mktree)"
  git -C "$P" update-ref "refs/harness/coverage/$1-$tree" "$(git -C "$P" commit-tree -m Coverage "$tree")" || fail "not stored"
}
convert() { # from any directory. The status has to be $1, 0 by default.
  STATUS=0
  OUT="$(cd / && "$SCRIPT" "$P" "$R" 2>&1)" || STATUS=$?
  [ "$STATUS" = "${1:-0}" ] || fail "status $STATUS: $OUT"
  [ "$(ls -A "$R")" = "coverage.xml
missing.txt
tests.xml" ] || fail "in the directory of the reports: $(ls -A "$R")"
  # As JSON: {path: "3:1,5:0"}, and {path: [[name, duration, element]]}
  python3 -I -c '
import json, sys, xml.etree.ElementTree as xml
coverage, tests = (xml.parse(sys.argv[1] + name).getroot() for name in ("/coverage.xml", "/tests.xml"))
assert (coverage.tag, tests.tag) == ("coverage", "testExecutions")
assert coverage.get("version") == tests.get("version") == "1"
covered = {"true": "1", "false": "0"}
pairs = [(f.get("path"), ",".join(l.get("lineNumber") + ":" + covered[l.get("covered")] for l in f)) for f in coverage]
assert len(pairs) == len(dict(pairs)), "a file comes twice"
json.dump([dict(pairs), {f.get("path"): [[t.get("name"), t.get("duration"), *(e.tag for e in t if e.get("message"))]
  for t in f] for f in tests}], sys.stdout)' "$R" > "$TMP_ROOT/reports.json" || fail "the reports are not valid: $(cat "$R"/*.xml)"
}
assert_coverage() { # assert_coverage <path> <lines>...: these files have a coverage, and no other one
  jq -e '.[0] == ([$ARGS.positional | range(0; length; 2) as $i | {key: .[$i], value: .[$i + 1]}] | from_entries)' --args "$@" \
    < "$TMP_ROOT/reports.json" > /dev/null || fail "coverage: $(jq -c '.[0]' "$TMP_ROOT/reports.json"), log: $OUT"
}
assert_tests() { # assert_tests <JSON>
  jq -e --argjson expected "$1" '.[1] == $expected' "$TMP_ROOT/reports.json" > /dev/null ||
    fail "tests: $(jq -c '.[1]' "$TMP_ROOT/reports.json"), log: $OUT"
}
assert_log() { printf '%s\n' "$OUT" | grep -qxF "stored-coverage.sh: $1" || fail "no \"$1\" in the log: $OUT"; }
assert_missing() { # assert_missing [path]...
  [ "$(cat "$R/missing.txt")" = "$(printf '%s\n' "$@")" ] || fail "missing: $(cat "$R/missing.txt"), log: $OUT"
}

REQ_sonar_5_5_uses_the_coverage_of_an_identical_file() {
  setup; measure "$JANUARY"; convert
  assert_coverage "App/É t.swift" 3:1,5:0 App/B.swift 3:1,5:0; assert_missing
  # The reports of an earlier run do not stay.
  git -C "$P" for-each-ref --format='delete %(refname)' refs/harness | git -C "$P" update-ref --stdin; convert
  assert_coverage; assert_missing App/B.swift "App/É t.swift"; assert_tests '{}'
}

REQ_sonar_5_5_ignores_a_changed_file() {
  setup; measure "$JANUARY"; swift App/B.swift 2; commit_all "$P" two; convert
  assert_coverage "App/É t.swift" 3:1,5:0; assert_missing App/B.swift
}

REQ_sonar_5_5_prefers_the_same_commit() {
  setup; measure "$JANUARY" '.files[].lines = "3:0"'
  swift App/B.swift 2; measure "$FEBRUARY"; swift App/B.swift 1; convert
  assert_coverage "App/É t.swift" 3:0 App/B.swift 3:0
  # With as many identical files, the newest one, by its name: the dates of git say the opposite.
  GIT_COMMITTER_DATE="2001-01-01T00:00:00Z" measure "$MARCH" '.files[].lines = "3:1"'; convert
  assert_coverage "App/É t.swift" 3:1 App/B.swift 3:1
}

REQ_sonar_5_5_completes_with_another_one() {
  setup; swift App/C.swift 1; swift App/B.swift 0; measure "$JANUARY" '.files[].lines = "3:0"'
  swift App/B.swift 1; swift App/C.swift 2; measure "$FEBRUARY"
  swift App/B.swift 2; measure "$MARCH"
  swift App/B.swift 1; swift App/C.swift 1; swift App/D.swift 1; convert
  assert_coverage "App/É t.swift" 3:1,5:0 App/B.swift 3:1,5:0 App/C.swift 3:0; assert_missing App/D.swift
}

REQ_sonar_5_5_follows_a_file_that_moved_only_with_its_path() {
  setup; measure "$JANUARY"; git -C "$P" mv App/B.swift App/Moved.swift; convert
  assert_coverage "App/É t.swift" 3:1,5:0; assert_missing App/Moved.swift
}

# Either the file has nothing to run, or it is in no tested target. Sonar decides: without an element, and not excluded,
# it counts at 0 % the lines that it finds executable.
REQ_sonar_5_5_leaves_to_sonar_a_file_without_measured_lines() {
  setup; measure "$JANUARY" '.files["App/B.swift"].lines = ""'; convert
  assert_coverage "App/É t.swift" 3:1,5:0; assert_missing
  assert_log "0 application files without coverage, 1 with one, 1 in which Xcode measured nothing."
}

# Sonar stops at a line that the file does not have. The coverage of another day can still be right.
REQ_sonar_5_5_ignores_lines_that_are_not_in_the_file() {
  setup; measure "$JANUARY" '.files[].lines = "3:0"'
  local lines
  for lines in '"3:1,6:1"' '"0:1"' '"3:2"' '"3"' '"nan:1"' '"<a>:1"' 7 null '{}'; do
    measure "$FEBRUARY" ".files[\"App/B.swift\"].lines = $lines"; convert
    assert_coverage "App/É t.swift" 3:1,5:0 App/B.swift 3:0
    git -C "$P" for-each-ref --format='delete %(refname)' "refs/harness/coverage/$FEBRUARY-*" | git -C "$P" update-ref --stdin
  done
  # As numbers that Sonar reads.
  measure "$FEBRUARY" '.files["App/B.swift"].lines = "3.0:1,1e0:0"'; convert
  assert_coverage "App/É t.swift" 3:1,5:0 App/B.swift 3:1,1:0
}

REQ_sonar_5_5_names_only_the_application_files() {
  setup; swift Tools/gen.swift 1; swift App/Old.swift 1; swift Application/C.swift 1; echo "let a = 1" > "$P/../out.swift"
  ln -s ../../out.swift "$P/App/Link.swift"
  measure "$JANUARY" '.files["../out.swift"] = .files["App/B.swift"] | .files["/etc/hosts"] = .files["App/B.swift"]'
  rm "$P/App/Old.swift" "$P/App/Link.swift"; convert
  assert_coverage "App/É t.swift" 3:1,5:0 App/B.swift 3:1,5:0; assert_missing
}

# ci/sonar.sh gives the settings to the scanner as it reads them here.
REQ_sonar_5_5_reads_the_settings_as_sonar_does() {
  setup; swift "Packages/a,b/C.swift" 1; swift "Packages/a,b/Tests/CTests.swift" 1; swift Other/D.swift 1
  measure "$JANUARY"
  project_settings 'sonar.sources=Other' '# sonar.sources=Other' ' sonar\.sources : ./App/ , \' '   "P\u0061ckages/a,b"' \
    'sonar.tests=AppTests,"Packages/a,b/Tests"' 'sonar.exclusions=Packages/a?b/Tests/**'; convert
  assert_coverage "App/É t.swift" 3:1,5:0 App/B.swift 3:1,5:0 "Packages/a,b/C.swift" 3:1,5:0
  project_settings 'sonar.sources=.' 'sonar.tests=AppTests'; convert
  [ "$(jq '.[0] | length' "$TMP_ROOT/reports.json")" = 5 ] || fail "the whole project: $(cat "$TMP_ROOT/reports.json")"
}

REQ_sonar_5_6_lists_the_files_without_coverage() {
  setup; convert
  assert_coverage; assert_tests '{}'; assert_missing App/B.swift "App/É t.swift"
  assert_log "2 application files without coverage, 0 with one, 0 in which Xcode measured nothing."
  assert_log "0 stored coverages were found."
  rm -r "$P/App" "$P/AppTests"; convert; assert_coverage; assert_missing
}

REQ_sonar_5_6_leaves_out_what_the_project_excludes() {
  setup; swift App/Main.View/a.swift 1; swift App/Main.View/b/c.swift 1; swift App/MainXView/a.swift 1
  local patterns expected
  while IFS='|' read -r patterns expected; do
    project_settings sonar.sources=App sonar.coverage.exclusions=Nothing "sonar.coverage.exclusions=$patterns"; convert
    [ "$(tr '\n' ' ' < "$R/missing.txt")" = "$expected" ] || fail "$patterns leaves $(cat "$R/missing.txt")"
  done <<'CASES'
App/*|App/Main.View/a.swift App/Main.View/b/c.swift App/MainXView/a.swift 
App/**|
**/*|
**/a.swift, App/?.swift|App/Main.View/b/c.swift App/É t.swift 
/App/Main.View/*.swift,App/B|App/B.swift App/Main.View/b/c.swift App/MainXView/a.swift App/É t.swift 
App/**/*.swift,|
App/Main.View/**/*.swift,App/É t.swift|App/B.swift App/MainXView/a.swift 
CASES
  # What Sonar does not analyse at all is not without coverage either.
  project_settings sonar.sources=App 'sonar.exclusions=App/Main*/**'; convert; assert_missing App/B.swift "App/É t.swift"
}

REQ_sonar_4_3_gives_the_tests_of_the_best_coverage() {
  setup; swift AppTests/BTests.swift 1; swift AppTests/CTests.swift 1
  measure "$JANUARY" '.tests = [
    {file: "AppTests/ATests.swift", name: "a <b> \"c\" & \u0027d\u0027 é\u0001\n]]>", result: "Passed", ms: 12},
    {file: "AppTests/BTests.swift", name: "changed", result: "Passed", ms: 1},
    {file: "AppTests/CTests.swift", name: "fails", result: "Failed", ms: 2},
    {file: "AppTests/ATests.swift", name: "skipped", result: "Skipped", ms: 0},
    {file: "AppTests/ATests.swift", name: "expected", result: "Expected Failure", ms: 1.5},
    {file: "AppTests/ATests.swift", name: "odd", result: null, ms: -1},
    {file: "AppTests/ATests.swift", name: 5, result: "Passed", ms: 1},
    {file: "App/B.swift", name: "not a test file", result: "Passed", ms: 1},
    {file: "../out.swift", name: "outside", result: "Passed", ms: 1}, 7
  ] | .files as $files | .tests[:-1][] |= (.blob = $files[.file].blob)'
  swift AppTests/BTests.swift 2; swift App/B.swift 2
  measure "$FEBRUARY" '.tests[].name = "of another coverage" | .files["AppTests/CTests.swift"].blob = "0123"
    | .files["App/É t.swift"].blob = "0123"'
  swift App/B.swift 1; convert
  assert_tests '{"AppTests/ATests.swift": [["a <b> \"c\" & \u0027d\u0027 é  ]]>", "12"], ["skipped", "0", "skipped"],
    ["expected", "1"], ["odd", "0"]], "AppTests/CTests.swift": [["fails", "2", "failure"]]}'
}

REQ_sonar_5_5_survives_an_unreadable_coverage() {
  setup; measure "$JANUARY" '.files[].lines = "3:0"'
  local content
  for content in '{"version":1,"files":' '' '[]' '7' '{"version":1}' '{"version":1,"files":[],"tests":{}}' \
    '{"version":1,"files":{"App/B.swift":7},"tests":[7]}' 'a\0b' '\377\376' '[[[\n\n'; do
    printf "$content" > "$TMP_ROOT/content"; store "$FEBRUARY" coverage.json "$TMP_ROOT/content"
  done
  measure "$MARCH" '.version = 2'
  echo a > "$TMP_ROOT/content"; store "$MARCH" another.json "$TMP_ROOT/content"
  git -C "$P" update-ref "refs/harness/coverage/$MARCH-0123" "$(git -C "$P" hash-object -w "$TMP_ROOT/content")"
  # A name that the Mac does not give.
  measure later; measure 20271301T080000Z
  convert; assert_coverage "App/É t.swift" 3:0 App/B.swift 3:0; assert_missing
  # The two that are read: the first one, and the one in which only the value of a file is wrong.
  assert_log "14 stored coverages were found. 12 were left out: 0 too big, 0 beyond the total size, 12 unreadable."

  # On several lines, as an editor would leave it.
  measure "$FEBRUARY"; jq . "$TMP_ROOT/measure" > "$TMP_ROOT/content"
  git -C "$P" for-each-ref --format='delete %(refname)' refs/harness | git -C "$P" update-ref --stdin
  store "$FEBRUARY" coverage.json "$TMP_ROOT/content"; convert
  assert_coverage "App/É t.swift" 3:1,5:0 App/B.swift 3:1,5:0
}

REQ_sonar_5_5_ignores_a_huge_coverage() {
  setup; measure "$JANUARY" '.files[].lines = "3:0"'
  measure "$FEBRUARY" '.more = ("0123456789" * 1000000)'; convert
  assert_coverage "App/É t.swift" 3:0 App/B.swift 3:0
  assert_log "2 stored coverages were found. 1 were left out: 1 too big, 0 beyond the total size, 0 unreadable."
}

# The newest ones are read, and the one that is too big does not count.
REQ_sonar_5_5_reads_no_more_than_the_total_size() {
  setup; swift App/B.swift 2; measure "$JANUARY"; measure "$FEBRUARY"; swift App/B.swift 1; measure "$MARCH"
  measure 20270401T080000Z '.more = ("0123456789" * 1000000)'
  local size; size="$(wc -c < "$TMP_ROOT/measure")"; size=$((size - 10000000))
  export STORED_COVERAGE_TOTAL_LIMIT=$((size + size / 2)); swift App/B.swift 2; convert
  assert_coverage "App/É t.swift" 3:1,5:0; assert_missing App/B.swift
  assert_log "4 stored coverages were found. 3 were left out: 1 too big, 2 beyond the total size, 0 unreadable."
  export STORED_COVERAGE_TOTAL_LIMIT=$((size * 2 + size / 2)); convert
  assert_coverage "App/É t.swift" 3:1,5:0 App/B.swift 3:1,5:0
}

# github: the references of the project go to GITHUB, a bare repository that answers for fake://github.example. The
# transport asks git for the password of this address, as the one of https does, and for the one of another address.
github() {
  GITHUB="$P/../github.git" FAKE="$P/../fake"; export GITHUB FAKE; mkdir "$FAKE"
  git init -q --bare "$GITHUB"; git -C "$P" push -q "$GITHUB" 'refs/harness/*:refs/harness/*'
  git -C "$P" for-each-ref --format='delete %(refname)' refs/harness | git -C "$P" update-ref --stdin
  cat > "$FAKE/git-remote-fake" <<'TRANSPORT'
#!/usr/bin/env bash
echo "$2" > "$FAKE/address"
while read -r command; do
  case "$command" in
    capabilities) printf 'connect\n\n' ;;
    "connect git-upload-pack")
      printf 'protocol=fake\nhost=github.example\n\n' | git credential fill > "$FAKE/credential" 2>&1
      printf 'protocol=fake\nhost=other.example\n\n' | git credential fill > "$FAKE/other" 2>&1
      echo; exec env -u GIT_DIR git upload-pack "$GITHUB" ;;
    *) exit 1 ;;
  esac
done
TRANSPORT
  cat > "$FAKE/git" <<TRANSPORT
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "$FAKE/calls"
exec "$(command -v git)" "\$@"
TRANSPORT
  chmod +x "$FAKE/git-remote-fake" "$FAKE/git"; PATH="$FAKE:$PATH"
  export GIT_ALLOW_PROTOCOL=fake GITHUB_SERVER_URL=fake://github.example GITHUB_REPOSITORY=jane/my-app GH_TOKEN="$SECRET"
}

REQ_sonar_7_1_writes_no_token_in_the_git_configuration() {
  setup; measure "$JANUARY"; github; convert
  assert_coverage "App/É t.swift" 3:1,5:0 App/B.swift 3:1,5:0; assert_missing
  [ "$(cat "$FAKE/address")" = fake://github.example/jane/my-app ] || fail "address: $(cat "$FAKE/address")"
  grep -qxF "password=$SECRET" "$FAKE/credential" || fail "git does not receive the token: $(cat "$FAKE/credential")"
  ! grep -F "$SECRET" "$FAKE/other" || fail "another address receives the token"
  ! grep -F "$SECRET" "$FAKE/calls" || fail "the token is an argument of git"
  ! grep -rF "$SECRET" "$P" "$R" || fail "the token is in a file"
  case "$OUT" in *"$SECRET"*) fail "the token is in the log" ;; esac
}

REQ_sonar_5_6_says_when_the_coverage_cannot_be_fetched() {
  setup; measure "$JANUARY"; github; mv "$GITHUB" "$GITHUB.away"; convert 1
  assert_coverage; assert_missing App/B.swift "App/É t.swift"
  case "$OUT" in *"could not be fetched from fake://github.example/jane/my-app"*) ;; *) fail "log: $OUT" ;; esac
  case "$OUT" in *"$SECRET"*) fail "the token is in the log" ;; esac
  mv "$GITHUB.away" "$GITHUB"; unset GITHUB_REPOSITORY; convert 1
  case "$OUT" in *GITHUB_REPOSITORY*) ;; *) fail "log: $OUT" ;; esac
  # No coverage was ever stored.
  git -C "$GITHUB" for-each-ref --format='delete %(refname)' | git -C "$GITHUB" update-ref --stdin
  export GITHUB_REPOSITORY=jane/my-app; convert 0
}

# ci/sonar.sh takes the presence of missing.txt for complete reports.
REQ_sonar_5_6_leaves_no_report_when_it_fails() {
  setup; measure "$JANUARY"; convert; rm "$P/sonar-project.properties"; STATUS=0
  OUT="$("$SCRIPT" "$P" "$R" 2>&1)" || STATUS=$?
  [ "$STATUS" = 1 ] && [ -z "$(ls -A "$R")" ] || fail "status $STATUS, $(ls -A "$R"): $OUT"
  case "$OUT" in *sonar-project.properties*) ;; *) fail "log: $OUT" ;; esac
}

run_case REQ_sonar_5_5_uses_the_coverage_of_an_identical_file
run_case REQ_sonar_5_5_ignores_a_changed_file
run_case REQ_sonar_5_5_prefers_the_same_commit
run_case REQ_sonar_5_5_completes_with_another_one
run_case REQ_sonar_5_5_follows_a_file_that_moved_only_with_its_path
run_case REQ_sonar_5_5_leaves_to_sonar_a_file_without_measured_lines
run_case REQ_sonar_5_5_ignores_lines_that_are_not_in_the_file
run_case REQ_sonar_5_5_names_only_the_application_files
run_case REQ_sonar_5_5_reads_the_settings_as_sonar_does
run_case REQ_sonar_5_5_survives_an_unreadable_coverage
run_case REQ_sonar_5_5_ignores_a_huge_coverage
run_case REQ_sonar_5_5_reads_no_more_than_the_total_size
run_case REQ_sonar_5_6_lists_the_files_without_coverage
run_case REQ_sonar_5_6_leaves_out_what_the_project_excludes
run_case REQ_sonar_5_6_says_when_the_coverage_cannot_be_fetched
run_case REQ_sonar_5_6_leaves_no_report_when_it_fails
run_case REQ_sonar_4_3_gives_the_tests_of_the_best_coverage
run_case REQ_sonar_7_1_writes_no_token_in_the_git_configuration
finish
