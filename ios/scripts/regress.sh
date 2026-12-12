#!/bin/bash
# Runs the iOS unit tests and UI tests of the checked-out commit and records the outcome where the Mac's server serves it as
# GET /api/test-status, which the app shows as a dot on the sidebar logo. Usage: scripts/regress.sh
# Not run: DesktopTests, which needs a server with the fake relay engine. LoginTests and ConnectionTests are special: see below.
# Unit tests always run. UI classes run only when a commit since the last passing run can break them (scripts/affected-ui-classes.sh);
# `--full` runs every class. The run records its scope in the status file. A run in which every class reported moves state/ios-verified-commit to
# this commit; the classes that failed are listed in state/ios-failing-classes and run again next time until they pass.
set -euo pipefail
cd "$(dirname "$0")/.."
root="$(cd "$(git rev-parse --git-common-dir)/.." && pwd)"
status="$root/state/ios-test-status.json"
# The commit under test, fixed at the start: a commit made while the run goes on has not been tested.
tested="$(git rev-parse HEAD)"
commit="${tested:0:8}"
started="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
work="$(mktemp -d)"
all_classes="$(grep -ho 'final class [A-Za-z]*: XCTestCase' PokemuxUITests/*.swift | awk '{print substr($3, 1, length($3) - 1)}' | grep -vxE 'DesktopTests|ConnectionTests' | tr '\n' ' ')"
verified="$root/state/ios-verified-commit"
scope=full; classes="$all_classes"; connection=1
if [ "${1:-}" != --full ] && [ -f "$verified" ] && git merge-base --is-ancestor "$(cat "$verified")" HEAD 2>/dev/null; then
  picked="$(bash scripts/affected-ui-classes.sh "$(cat "$verified")")"
  if [ "$picked" != ALL ]; then
    classes=""; connection=0
    # A class that failed last time runs again until it passes, whatever changed since.
    for class in $picked $(cat "$root/state/ios-failing-classes" 2>/dev/null); do
      if [ "$class" = ConnectionTests ]; then connection=1; elif [ "$class" = DesktopTests ]; then echo "DesktopTests is named but not run here; it needs the fake relay engine" >&2; elif [[ " $classes " == *" $class "* ]]; then :; elif [[ " $all_classes " == *" $class "* ]]; then classes+="$class "; else echo "unknown UI test class '$class' in a Tests: line or the map" >&2; exit 1; fi
    done
    scope="affected since $(cut -c1-8 "$verified"): $(echo ${classes}$([ "$connection" = 1 ] && echo ConnectionTests) | sed 's/^$/unit tests only/')"
  fi
fi
echo "scope: $scope"


# record STATE TOTAL [FAILED_NAME...]: replaces the status file in one rename so a poll never reads half a file.
record() {
  local state="$1" total="$2"; shift 2
  STATE="$state" TOTAL="$total" COMMIT="$commit" STARTED="$started" SCOPE="$scope" node -e '
    const e = process.env, done = e.STATE !== "running";
    process.stdout.write(JSON.stringify({ state: e.STATE, commit: e.COMMIT, scope: e.SCOPE, startedAt: e.STARTED, ...(done && { finishedAt: new Date().toISOString().slice(0, 19) + "Z" }), total: +e.TOTAL, failed: process.argv.slice(1) }, null, 2) + "\n");
  ' "$@" > "$status.tmp"
  mv "$status.tmp" "$status"
}

finished=0 fixture=""
cleanup() {
  code=$?
  [ -z "$fixture" ] || { kill -TERM "$fixture" 2>/dev/null && wait "$fixture" 2>/dev/null || true; }
  [ "$finished" = 1 ] || record failed 0 "regress.sh stopped early (exit $code); see $work"
  exit "$code"
}
trap cleanup EXIT

record running 0

device="$(xcrun simctl list devices booted | grep -o '[0-9A-F-]\{36\}' | head -1)"
: "${device:?no booted simulator}"
export POKEMUX_FIXTURE_INFO="$root/state/browser-fixture-info.json"
: > "$work/results.log"

xcodebuild test -project Pokemux.xcodeproj -scheme Pokemux -only-testing:PokemuxTests -destination "platform=iOS Simulator,id=$device" 2>&1 \
  | grep --line-buffered -E "^Test Case.*(passed|failed)|error:" >> "$work/results.log" || true

if [ -n "$classes" ] || [ "$connection" = 1 ]; then
  if pgrep -f tests/browser-fixture.mjs >/dev/null; then
    echo "another browser fixture is running (pid $(pgrep -f tests/browser-fixture.mjs | head -1)); stop it first" >&2; exit 1
  fi
  export POKEMUX_TEST_STATUS_FILE="$work/fixture-test-status.json"
  # Each class gets a fixture of its own, because what one class leaves in the workspace (tabs, terminal text) changes the next one.
  start_fixture() {
    rm -f "$root"/state/browser-fixture-*
    (cd "$root" && POKEMUX_CANARY_SHELL=1 POKEMUX_CANARY_GLYPHS=1 exec /opt/homebrew/bin/node tests/browser-fixture.mjs > "$work/fixture-$1.log" 2>&1) & fixture=$!
    for _ in $(seq 60); do [ -f "$root/state/browser-fixture-info.json" ] && break; kill -0 "$fixture" || { cat "$work/fixture-$1.log" >&2; exit 1; }; sleep 1; done
    [ -f "$root/state/browser-fixture-info.json" ] || { echo "the fixture published no info file in 60 s" >&2; exit 1; }
  }
  stop_fixture() { [ -z "$fixture" ] || { kill -TERM "$fixture" 2>/dev/null; wait "$fixture" 2>/dev/null || true; fixture=""; }; }


# The app is built once; every class then runs on a fresh install, because what one test leaves behind (a saved sign-in, a text size, an
# answered paste prompt) changes the next one.
xcodebuild build-for-testing -project Pokemux.xcodeproj -scheme PokemuxUI -destination "platform=iOS Simulator,id=$device" \
  -derivedDataPath build CODE_SIGNING_ALLOWED=NO > "$work/build.log" 2>&1 || { record failed 0 "the UI tests did not build; see $work/build.log"; finished=1; exit 1; }
for class in $classes; do
  start_fixture "$class"
  NO_BUILD=1 ONLY="$class" bash scripts/sim-ui.sh "$work/ui/$class" "$device" >> "$work/results.log" || true
  stop_fixture
  cp -R "$(ls -dt build/Logs/Test/*.xcresult | head -1)" "$work/ui/$class/" # the failure screenshots and view hierarchies live in it
done

# ConnectionTests waits for the server to go away and tells us so by writing this file; it runs last because it ends the fixture.
if [ "$connection" = 1 ]; then
  rm -f /tmp/pmx/connection-ready; mkdir -p /tmp/pmx
  start_fixture ConnectionTests
  NO_BUILD=1 ONLY=ConnectionTests bash scripts/sim-ui.sh "$work/ui/ConnectionTests" "$device" >> "$work/results.log" & connection_run=$!
  while kill -0 "$connection_run" 2>/dev/null && [ ! -f /tmp/pmx/connection-ready ]; do sleep 1; done
  [ ! -f /tmp/pmx/connection-ready ] || stop_fixture
  wait "$connection_run" || true
fi
fi

# A run that reports nothing must not look green.
total="$(grep -c "^Test Case.*\(passed\|failed\)" "$work/results.log" || true)"
[ "$total" -gt 0 ] || { record failed 0 "no test reported a result; see $work/results.log"; finished=1; exit 1; }
missing=(); for class in $classes $([ "$connection" = 1 ] && echo ConnectionTests); do grep -q "^Test Case '-\[PokemuxUITests\.$class " "$work/results.log" || missing+=("$class reported no result"); done
failed=(${missing[@]+"${missing[@]}"}); while IFS= read -r name; do failed+=("$name"); done < <(sed -n "s/^Test Case '-\[\(.*\) \(.*\)\]' failed.*/\1.\2/p" "$work/results.log" | sed 's/^[A-Za-z]*\.//')
grep -q "error:" "$work/results.log" && [ "${#failed[@]}" = 0 ] && failed=("an error with no failing case; see $work/results.log")
if [ "${#failed[@]}" = 0 ]; then
  record passed "$total"; echo "$tested" > "$verified"; rm -f "$root/state/ios-failing-classes"
else
  record failed "$total" "${failed[@]}"
  printf '%s\n' "${failed[@]}" | cut -d. -f1 | grep -xE "$(echo $all_classes ConnectionTests | tr ' ' '|')" | sort -u > "$root/state/ios-failing-classes" || true
  # Every class ran, so all but the failed ones are verified at this commit and the failed ones run again until they pass.
  if [ "${#missing[@]}" = 0 ] && [ "${failed[0]}" != "an error with no failing case; see $work/results.log" ]; then echo "$tested" > "$verified"; fi
fi
finished=1
echo "recorded $(node -e 'console.log(require(process.argv[1]).state)' "$status") for $commit: $total tests, ${#failed[@]} failed; logs in $work"
