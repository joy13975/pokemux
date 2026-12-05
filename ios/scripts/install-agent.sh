#!/bin/bash
# Installs (or with --uninstall removes) the launchd agent that runs scripts/refresh.sh every 6 hours.
set -euo pipefail
cd "$(dirname "$0")/.."

label=dev.joy13975.pokemux-ios-refresh
plist="$HOME/Library/LaunchAgents/$label.plist"
domain="gui/$(id -u)"

launchctl bootout "$domain/$label" 2>/dev/null || true
if [ "${1:-}" = "--uninstall" ]; then
  [ ! -e "$plist" ] || unlink "$plist"
  echo "uninstalled $label"
  exit 0
fi

mkdir -p state "$HOME/Library/LaunchAgents"
cat > "$plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key><string>$label</string>
	<key>ProgramArguments</key>
	<array><string>/bin/bash</string><string>$PWD/scripts/refresh.sh</string></array>
	<key>StartInterval</key><integer>21600</integer>
	<key>RunAtLoad</key><true/>
	<key>EnvironmentVariables</key>
	<dict><key>PATH</key><string>/usr/bin:/bin:/usr/sbin:/sbin:/Applications/Xcode.app/Contents/Developer/usr/bin</string></dict>
	<key>StandardOutPath</key><string>$PWD/state/launchd.log</string>
	<key>StandardErrorPath</key><string>$PWD/state/launchd.log</string>
</dict>
</plist>
EOF
plutil -lint "$plist"
launchctl bootstrap "$domain" "$plist"
echo "installed $label"
