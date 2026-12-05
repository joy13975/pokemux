#!/bin/bash
# Runs the iOS unit tests and UI tests of the checked-out commit and records the outcome where the Mac's server serves it as
# GET /api/test-status, which the app shows as a dot on the sidebar logo. Usage: scripts/regress.sh
# Not run: DesktopTests, which needs a server with the fake relay engine.
set -euo pipefail
cd "$(dirname "$0")/.."
root="$(cd "$(git rev-parse --git-common-dir)/.." && pwd)"
status="$root/state/ios-test-status.json"
commit="$(git rev-parse --short=8 HEAD)"
started="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
work="$(mktemp -d)"
classes="$(grep -ho 'final class [A-Za-z]*: XCTestCase' PokemuxUITests/*.swift | awk '{print substr($3, 1, length($3) - 1)}' | grep -vx DesktopTests | tr '\n' ' ')"

# record STATE TOTAL [FAILED_NAME...]: replaces the status file in one rename so a poll never reads half a file.
record() {
  local state="$1" total="$2"; shift 2
  STATE="$state" TOTAL="$total" COMMIT="$commit" STARTED="$started" node -e '
    const e = process.env, done = e.STATE !== "running";
    process.stdout.write(JSON.stringify({ state: e.STATE, commit: e.COMMIT, startedAt: e.STARTED, ...(done && { finishedAt: new Date().toISOString().slice(0, 19) + "Z" }), total: +e.TOTAL, failed: process.argv.slice(1) }, null, 2) + "\n");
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

if pgrep -f tests/browser-fixture.mjs >/dev/null; then
  echo "another browser fixture is running (pid $(pgrep -f tests/browser-fixture.mjs | head -1)); stop it first" >&2; exit 1
fi
rm -f "$root"/state/browser-fixture-*
export POKEMUX_TEST_STATUS_FILE="$work/fixture-test-status.json"
(cd "$root" && POKEMUX_CANARY_SHELL=1 POKEMUX_CANARY_GLYPHS=1 /opt/homebrew/bin/node tests/browser-fixture.mjs > "$work/fixture.log" 2>&1) & fixture=$!
for _ in $(seq 60); do [ -f "$root/state/browser-fixture-info.json" ] && break; kill -0 "$fixture" || { cat "$work/fixture.log" >&2; exit 1; }; sleep 1; done
[ -f "$root/state/browser-fixture-info.json" ] || { echo "the fixture published no info file in 60 s" >&2; exit 1; }

device="$(xcrun simctl list devices booted | grep -o '[0-9A-F-]\{36\}' | head -1)"
: "${device:?no booted simulator}"
{
  xcodebuild test -project Pokemux.xcodeproj -scheme Pokemux -only-testing:PokemuxTests -destination "platform=iOS Simulator,id=$device" 2>&1 | grep --line-buffered -E "^Test Case.*(passed|failed)|error:"
  ONLY="$classes" POKEMUX_FIXTURE_INFO="$root/state/browser-fixture-info.json" bash scripts/sim-ui.sh "$work/ui" "$device"
} > "$work/results.log" || true

# A run that reports nothing must not look green.
total="$(grep -c "^Test Case.*\(passed\|failed\)" "$work/results.log" || true)"
[ "$total" -gt 0 ] || { record failed 0 "no test reported a result; see $work/results.log"; finished=1; exit 1; }
failed=(); while IFS= read -r name; do failed+=("$name"); done < <(sed -n "s/^Test Case '-\[\(.*\) \(.*\)\]' failed.*/\1.\2/p" "$work/results.log" | sed 's/^[A-Za-z]*\.//')
grep -q "TEST FAILED\|error:" "$work/results.log" && [ "${#failed[@]}" = 0 ] && failed=("the build or a test run failed with no failing case; see $work/results.log")
if [ "${#failed[@]}" = 0 ]; then record passed "$total"; else record failed "$total" "${failed[@]}"; fi
finished=1
echo "recorded $(node -e 'console.log(require(process.argv[1]).state)' "$status") for $commit: $total tests, ${#failed[@]} failed"
