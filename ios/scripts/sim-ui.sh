#!/bin/bash
# Types into the Pokemux fixture terminal through the simulator's real keyboard (UI test), then reads the
# fixture surface back to prove what was delivered. Usage: scripts/sim-keyboard.sh OUTDIR [DEVICE_UDID]
set -euo pipefail
cd "$(dirname "$0")/.."

# The Simulator copies the Mac's clipboard into the phone, so anything copied while a test runs replaces what its paste step pastes.
[ "$(defaults read com.apple.iphonesimulator PasteboardAutomaticSync 2>/dev/null)" = 0 ] || {
  echo "Simulator syncs its pasteboard with the Mac; turn it off and restart Simulator.app: defaults write com.apple.iphonesimulator PasteboardAutomaticSync -bool false" >&2; exit 1; }

out="${1:?usage: sim-keyboard.sh OUTDIR [DEVICE_UDID]}" device="${2:-EEA15E3B-87F6-4D7A-A748-C202A5D5DF30}"
fixture="${POKEMUX_FIXTURE_INFO:-$HOME/code/pokemux/state/browser-fixture-info.json}"
origin="$(plutil -extract origin raw -o - "$fixture")"
workspace="$(plutil -extract workspaceId raw -o - "$fixture")" surface="$(plutil -extract surfaceId raw -o - "$fixture")"
cookie="$(curl -s -i "$origin/fixture" | tr -d '\r' | sed -n 's/^Set-Cookie: pokemux=\([a-f0-9]*\);.*/\1/p')"
[ -n "$cookie" ] || { echo "fixture at $origin gave no session cookie; is tests/browser-fixture.mjs running?" >&2; exit 1; }
mkdir -p "$out"
shell="$(plutil -extract shellSurfaceId raw -o - "$fixture")" || { echo "the fixture has no shell tab; start it with POKEMUX_CANARY_SHELL=1" >&2; exit 1; }

# Saved app state (a text size left by an earlier pinch) would change the layout under test.
xcrun simctl uninstall "$device" dev.joy13975.pokemux 2>/dev/null || true
# The simulator's one-time "slide to type" sheet would cover the keys.
xcrun simctl boot "$device" 2>/dev/null || true
xcrun simctl bootstatus "$device" -b >/dev/null
for key in DidShowGestureKeyboardIntroduction DidShowContinuousPathIntroduction; do
  xcrun simctl spawn "$device" defaults write com.apple.keyboard.preferences "$key" -bool true
done
# English first, then the Japanese kana keyboard: a simulator that last used another keyboard shows its keys and the typing tests find none, and KeyboardTests switches to kana with the Next keyboard key, which a single-keyboard setup removes.
xcrun simctl spawn "$device" defaults write -g AppleKeyboards -array "en_US@sw=QWERTY;hw=Automatic" "ja_JP-Kana@sw=Kana12Key;hw=Automatic"
xcrun simctl spawn "$device" defaults write -g AppleLanguages -array en
# KeyboardTests leaves the kana keyboard as the last one used, and the next launch would open on it, which the typing tests cannot use.
for key in KeyboardLastUsed KeyboardLastUsedForLanguage HardwareKeyboardLastSeen KeyboardHardwareKeyboardsSeen; do
  xcrun simctl spawn "$device" defaults delete com.apple.keyboard.preferences "$key" 2>/dev/null || true
done
# With the Mac keyboard attached to the Simulator window, the kana keyboard shows no keys and KeyboardTests cannot type.
[ "$(defaults read com.apple.iphonesimulator ConnectHardwareKeyboard 2>/dev/null)" = 0 ] || {
  echo "Simulator.app has the Mac keyboard connected; run 'defaults write com.apple.iphonesimulator ConnectHardwareKeyboard -bool false' and restart Simulator.app" >&2; exit 1; }

# Each test starts from a clear shell tab: no running program, no mouse modes, primary screen.
cmux send --workspace "$workspace" --surface "$shell" $'\x03' >/dev/null
cmux send --workspace "$workspace" --surface "$shell" $'printf \'\\033[?1000l\\033[?1006l\\033[?1049l\'; clear\n' >/dev/null

printf '%s' "pasted_clip_ok" | xcrun simctl pbcopy "$device"
# A web server that records the links Safari opens, so a link test can compare the exact address.
link_log="$(cd "$out" && pwd)/link-sink.log"; : > "$link_log"
python3 scripts/link-sink.py 4599 "$link_log" & sink=$!
trap 'kill $sink 2>/dev/null' EXIT
# ONLY holds one or more space-separated Class or Class/test names, run in one xcodebuild so the app builds once. NO_BUILD=1 runs
# what scripts/regress.sh built already.
action=test; [ -z "${NO_BUILD:-}" ] || action=test-without-building
only=(); for name in ${ONLY:?name the test classes to run, e.g. ONLY=KeyboardTests}; do only+=(-only-testing:PokemuxUITests/$name); done
TEST_RUNNER_PMX_LINK_LOG="$link_log" TEST_RUNNER_PMX_LINK_PORT=4599 \
TEST_RUNNER_PMX_ORIGIN="$origin" TEST_RUNNER_PMX_SESSION="$cookie" TEST_RUNNER_PMX_WORKSPACE="$workspace" TEST_RUNNER_PMX_SURFACE="$surface" \
TEST_RUNNER_PMX_SHELL_SURFACE="$shell" TEST_RUNNER_PMX_DESKTOP_LOG="${PMX_FAKE_ENGINE_LOG:-}" \
TEST_RUNNER_PMX_TEST_STATUS_FILE="${POKEMUX_TEST_STATUS_FILE:-}" \
TEST_RUNNER_PMX_SHOT_DIR="$(cd "$out" && pwd)" \
xcodebuild "$action" -project Pokemux.xcodeproj -scheme PokemuxUI "${only[@]}" -destination "platform=iOS Simulator,id=$device" \
  -derivedDataPath build CODE_SIGNING_ALLOWED=NO 2>&1 | grep --line-buffered -E "error:|XCTAssert|TEST (SUCCEEDED|FAILED)|Test Case.*(passed|failed)" || true



# A UI test that creates workspaces names them PmxTest…; remove them whatever the result so none is left in the user's cmux.
cmux workspace list 2>/dev/null | sed -n 's/^[ *]*\(workspace:[0-9]*\)  PmxTest.*/\1/p' | while read -r ref; do
  cmux workspace close --workspace "$ref" --force >/dev/null 2>&1 || echo "could not close test workspace $ref" >&2
done
