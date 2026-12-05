#!/bin/bash
# Builds, installs and launches the app on a simulator against the Pokemux browser fixture
# (node tests/browser-fixture.mjs in the pokemux checkout), so a run never touches your real tabs.
# Usage: scripts/sim.sh [--device UDID] [--shot FILE] [--landscape]
set -euo pipefail
cd "$(dirname "$0")/.."

device=EEA15E3B-87F6-4D7A-A748-C202A5D5DF30 shot="" landscape=0
fixture="${POKEMUX_FIXTURE_INFO:-$HOME/code/pokemux/state/browser-fixture-info.json}"
while [ $# -gt 0 ]; do
  case "$1" in
    --device) device="$2"; shift 2 ;;
    --shot) shot="$2"; shift 2 ;;
    --landscape) landscape=1; shift ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done

origin="$(plutil -extract origin raw -o - "$fixture")"
workspace="$(plutil -extract workspaceId raw -o - "$fixture")"
surface="$(plutil -extract surfaceId raw -o - "$fixture")"
cookie="$(curl -s -i "$origin/fixture" | tr -d '\r' | sed -n 's/^Set-Cookie: pokemux=\([a-f0-9]*\);.*/\1/p')"
[ -n "$cookie" ] || { echo "fixture at $origin gave no session cookie; is tests/browser-fixture.mjs running?" >&2; exit 1; }

xcodebuild -project Pokemux.xcodeproj -scheme Pokemux -configuration Debug -destination "platform=iOS Simulator,id=$device" \
  -derivedDataPath build CODE_SIGNING_ALLOWED=NO build 2>&1 | grep -E "error:|BUILD FAILED" && exit 1 || true

xcrun simctl boot "$device" 2>/dev/null || true
xcrun simctl bootstatus "$device" -b >/dev/null
xcrun simctl terminate "$device" dev.joy13975.pokemux 2>/dev/null || true
xcrun simctl install "$device" build/Build/Products/Debug-iphonesimulator/Pokemux.app
xcrun simctl launch "$device" dev.joy13975.pokemux -PokemuxOrigin "$origin" -PokemuxSession "$cookie" \
  -PokemuxStartWorkspace "$workspace" -PokemuxStartSurface "$surface" >/dev/null
if [ -n "$shot" ]; then
  sleep 5
  xcrun simctl io "$device" screenshot "$shot" >/dev/null
  echo "screenshot: $shot"
fi
