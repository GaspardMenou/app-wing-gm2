#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
action="${1:-check}"
if [[ "$action" == status || "$action" == restart || "$action" == update ]]; then
    shift
    exec python3 Support/pc.py "$action" "$@"
fi
if [[ "$(uname -s)" != Darwin ]] || ! xcrun --find xcodebuild >/dev/null 2>&1; then
    echo "Utilise un Mac avec Xcode complet sélectionné dans Settings → Locations." >&2
    exit 1
fi

derived="$PWD/.build/Xcode"
base=(-project Wing.xcodeproj -scheme Wing -configuration Debug -derivedDataPath "$derived")
mkdir -p .build
case "$action" in
    open) open Wing.xcodeproj ;;
    devices) xcrun devicectl list devices ;;
    check)
        xcodebuild -version
        plutil -lint Support/Wing-Info.plist
        xcodebuild "${base[@]}" -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO -quiet build
        app="$derived/Build/Products/Debug-iphoneos/Wing.app"
        test -x "$app/Wing"
        /usr/libexec/PlistBuddy -c 'Print :NSBonjourServices:0' "$app/Info.plist" | grep -Fx '_wing-gm2._tcp'
        /usr/libexec/PlistBuddy -c 'Print :NSLocalNetworkUsageDescription' "$app/Info.plist"
        { echo 'import Foundation'; sed -n '/^enum DeskLine {/,/^}/p' Wing.swiftpm/Link.swift; cat Tests/Panel.swift; } | xcrun swift -
        { sed '/^import Network/d; /^import SwiftUI/d' Wing.swiftpm/Link.swift; cat Wing.swiftpm/Playback.swift Tests/Reconnect.swift; } | xcrun swift -
        echo "Wing iPad et tests Swift OK"
        ;;
    install)
        device="${2:-}"
        if [[ -z "$device" ]]; then
            tmp="$(mktemp -d)"
            trap 'rm -f "$tmp/devices.json"; rmdir "$tmp"' EXIT
            xcrun devicectl list devices --json-output "$tmp/devices.json" >/dev/null
            device="$(python3 Support/ipad.py "$tmp/devices.json")"
        fi
        [[ "$device" =~ ^[0-9A-Fa-f-]+$ ]] || { echo "UDID iPad invalide." >&2; exit 1; }
        xcodebuild "${base[@]}" -destination "platform=iOS,id=$device" -allowProvisioningUpdates -quiet build
        app="$derived/Build/Products/Debug-iphoneos/Wing.app"
        bundle="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")"
        xcrun devicectl device install app --device "$device" "$app"
        xcrun devicectl device process launch --device "$device" --terminate-existing "$bundle"
        ;;
    *) echo "bash Support/mac.sh [check|open|devices|install [UDID]|status|restart|update --tag TAG]" >&2; exit 2 ;;
esac
