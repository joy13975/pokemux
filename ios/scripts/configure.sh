#!/bin/bash
# Writes Config/Local.xcconfig (and Config/device.env when a device is given). Usage:
#   scripts/configure.sh [--team TEAM_ID] [--device DEVICE_ID] [--bundle-id ID]
# The Pokemux host comes from the Pokemux checkout's state/server.json, the single source of it.
set -euo pipefail
cd "$(dirname "$0")/.."

server_json="${POKEMUX_SERVER_JSON:-$HOME/code/pokemux/state/server.json}"
team="" device="" bundle="dev.joy13975.pokemux"
while [ $# -gt 0 ]; do
  case "$1" in
    --team) team="$2"; shift 2 ;;
    --device) device="$2"; shift 2 ;;
    --bundle-id) bundle="$2"; shift 2 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done

origin="$(plutil -extract origin raw -o - "$server_json")"
case "$origin" in https://*) host="${origin#https://}" ;; *) echo "origin is not https: $origin" >&2; exit 1 ;; esac

# xcconfig treats // as a comment, so only the host is stored; the app prepends https://.
cat > Config/Local.xcconfig <<EOF
POKEMUX_HOST = $host
POKEMUX_BUNDLE_ID = $bundle
POKEMUX_TEAM_ID = $team
EOF

if [ -n "$device" ]; then
  [ -n "$team" ] || { echo "--device requires --team" >&2; exit 2; }
  cat > Config/device.env <<EOF
DEVICE_ID=$device
BUNDLE_ID=$bundle
TEAM_ID=$team
EOF
fi
echo "wrote Config/Local.xcconfig for $host"
