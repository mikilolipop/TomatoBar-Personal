#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
# Build first: real SwiftPM modules and link objects, no mocks of TBTimer or SwiftUI.
products="${TOMATOBAR_BUILD_DIR:-/tmp/TomatoBar-personal-build}/Build/Products/Release"
probe_dir=$(mktemp -d -t tomatobar-bridge-checks)
trap 'rm -rf "$probe_dir"' EXIT
case "${1:-}" in
  "") suite=Tests/BridgeReview/main.swift ;;
  --consent)
    suite=Tests/BridgeReview/ConsentLifecycle/main.swift
    export TOMATOBAR_QA_ROOT="$probe_dir/consent"
    mkdir -m 700 "$TOMATOBAR_QA_ROOT"
    ;;
  *) echo "Usage: sh scripts/test-bridge.sh [--consent]" >&2; exit 2 ;;
esac
# Keep every App.swift implementation; replace only the executable entry point.
sed '/^@main$/d' TomatoBar/App.swift > "$probe_dir/App.swift"
xcrun swiftc -I "$products" \
  TomatoBar/State.swift TomatoBar/TaskPlanning.swift TomatoBar/Log.swift TomatoBar/Analytics.swift \
  TomatoBar/TomyPetModel.swift TomatoBar/BridgeContract.swift TomatoBar/FocusSheets.swift TomatoBar/BridgeCoordinator.swift TomatoBar/BridgeViews.swift TomatoBar/ChatGPTFocusBridge.swift TomatoBar/TomyDesktopPet.swift \
  TomatoBar/Timer.swift TomatoBar/View.swift TomatoBar/MainWindow.swift TomatoBar/TaskWorkspace.swift \
  TomatoBar/FocusCharts.swift TomatoBar/Notifications.swift TomatoBar/LaunchContext.swift \
  "$probe_dir/App.swift" "$suite" \
  "$products/KeyboardShortcuts.o" "$products/LaunchAtLogin.o" -o "$probe_dir/probe"
"$probe_dir/probe"
