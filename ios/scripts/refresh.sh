#!/bin/bash
# Re-signs and reinstalls the app over the network before its free-Apple-ID profile lapses.
# Usage: scripts/refresh.sh [--force]. Exits non-zero and posts a notification on any failure.
set -euo pipefail
cd "$(dirname "$0")/.."

RENEW_BELOW_DAYS=5
mkdir -p state
log() { printf '%s %s\n' "$(date '+%Y-%m-%dT%H:%M:%S%z')" "$*" | tee -a state/refresh.log; }
moved=()
fail() {
  log "FAILED at line $1 (exit $2)"
  # A failed build leaves no fresh profile, so the cached ones go back where they were and the next build can still sign.
  for pair in ${moved[@]+"${moved[@]}"}; do mv "${pair%%|*}" "${pair#*|}" && log "restored $(basename "${pair#*|}")"; done
  osascript -e 'display notification "Pokemux refresh failed; see state/refresh.log" with title "pokemux-ios"' || true
  exit "$2"
}
trap 'fail $LINENO $?' ERR

[ -f Config/device.env ] || { echo "Config/device.env missing; run scripts/configure.sh --team T --device D" >&2; false; }
# shellcheck source=/dev/null
. Config/device.env
: "${DEVICE_ID:?}" "${BUNDLE_ID:?}" "${TEAM_ID:?}"

force=0
[ "${1:-}" = "--force" ] && force=1

if [ "$force" = 0 ] && [ -f state/expiry_epoch ]; then
  remaining=$(( $(cat state/expiry_epoch) - $(date +%s) ))
  if [ "$remaining" -ge $(( RENEW_BELOW_DAYS * 86400 )) ]; then
    log "no renewal needed: $(( remaining / 3600 ))h left"
    exit 0
  fi
fi

# Xcode reuses a cached profile for the bundle id, which leaves the expiry unchanged; move it aside.
aside=state/old-profiles
mkdir -p "$aside"
for dir in "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles" "$HOME/Library/MobileDevice/Provisioning Profiles"; do
  [ -d "$dir" ] || continue
  for profile in "$dir"/*.mobileprovision; do
    [ -e "$profile" ] || continue
    appid="$(security cms -D -i "$profile" | plutil -extract Entitlements.application-identifier raw -o - -)"
    case "$appid" in *".$BUNDLE_ID"|*".$BUNDLE_ID.control")
      kept="$aside/$(date +%s)-$(basename "$profile")"; mv "$profile" "$kept"; moved+=("$kept|$profile"); log "moved aside $(basename "$profile")" ;; esac
  done
done

app=build/Build/Products/Debug-iphoneos/Pokemux.app
[ ! -e "$app" ] || find "$app" -depth -delete
xcodebuild -project Pokemux.xcodeproj -scheme Pokemux -configuration Debug \
  -destination "id=$DEVICE_ID" -derivedDataPath build -allowProvisioningUpdates POKEMUX_COMMIT="$(git describe --always --dirty --abbrev=8)" build >> state/xcodebuild.log 2>&1

expiry_iso="$(security cms -D -i "$app/embedded.mobileprovision" | plutil -extract ExpirationDate raw -o - -)"
expiry_epoch="$(date -j -u -f '%Y-%m-%dT%H:%M:%SZ' "$expiry_iso" +%s)"

xcrun devicectl device install app --device "$DEVICE_ID" "$app" >> state/devicectl.log 2>&1

echo "$expiry_epoch" > state/expiry_epoch
log "installed; profile expires $expiry_iso"
