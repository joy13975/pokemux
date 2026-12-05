#!/bin/bash
# Saves portrait and both landscape screenshots from a simulator, against the Pokemux browser fixture.
# Usage: scripts/sim-shots.sh OUTDIR [DEVICE_UDID]
set -euo pipefail
cd "$(dirname "$0")/.."

out="${1:?usage: sim-shots.sh OUTDIR [DEVICE_UDID]}" device="${2:-EEA15E3B-87F6-4D7A-A748-C202A5D5DF30}"
fixture="${POKEMUX_FIXTURE_INFO:-$HOME/code/pokemux/state/browser-fixture-info.json}"
origin="$(plutil -extract origin raw -o - "$fixture")"
cookie="$(curl -s -i "$origin/fixture" | tr -d '\r' | sed -n 's/^Set-Cookie: pokemux=\([a-f0-9]*\);.*/\1/p')"
[ -n "$cookie" ] || { echo "fixture at $origin gave no session cookie; is tests/browser-fixture.mjs running?" >&2; exit 1; }
mkdir -p "$out"
xcrun simctl uninstall "$device" dev.joy13975.pokemux 2>/dev/null || true

TEST_RUNNER_PMX_ORIGIN="$origin" TEST_RUNNER_PMX_SESSION="$cookie" \
TEST_RUNNER_PMX_WORKSPACE="$(plutil -extract workspaceId raw -o - "$fixture")" \
TEST_RUNNER_PMX_SURFACE="$(plutil -extract surfaceId raw -o - "$fixture")" \
TEST_RUNNER_PMX_SHOT_DIR="$(cd "$out" && pwd)" \
xcodebuild test -project Pokemux.xcodeproj -scheme PokemuxUI -only-testing:PokemuxUITests/SafeAreaScreenshotTests -destination "platform=iOS Simulator,id=$device" \
  -derivedDataPath build CODE_SIGNING_ALLOWED=NO 2>&1 | grep -E "error:|TEST (SUCCEEDED|FAILED)|Test Case.*(passed|failed)"
