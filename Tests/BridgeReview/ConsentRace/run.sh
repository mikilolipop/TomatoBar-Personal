#!/bin/bash
# TOMATOBAR_BUILD_DIR must contain the Release SwiftPM modules from the QA build.
set -euo pipefail
umask 077
cd "$(dirname "$0")/../../.."
products="${TOMATOBAR_BUILD_DIR:?Set QA DerivedData}/Build/Products/Release"
suite=Tests/BridgeReview/ConsentRace
base=$(mktemp -d /tmp/muse-qa.XXXXXXXX)
trap 'rm -rf "$base"' EXIT
export HOME="$base/home" CFFIXED_USER_HOME="$base/home" TMPDIR="$base/tmp/"
export CLANG_MODULE_CACHE_PATH="$base/cache" PYTHONDONTWRITEBYTECODE=1
mkdir -p "$HOME" "$TMPDIR" "$base/old"
git archive 8ca6ab1e3e9337ea79df3bf394709922fa07552a TomatoBar | tar -xf - -C "$base/old"
build_host() {
    local src=$1 name=$2
    local sources=()
    for file in "$src"/TomatoBar/*.swift; do
        if [[ $file != */App.swift ]]; then sources+=("$file"); fi
    done
    sed '/^@main$/d' "$src/TomatoBar/App.swift" > "$base/App.swift"
    printf '<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>com.dilyar.TomatoBarPersonal.QAW11.%s</string></dict></plist>\n' "$name" > "$base/info.plist"
    xcrun swiftc -target "$(uname -m)-apple-macosx12.0" -I "$products" "${sources[@]}" "$base/App.swift" "$suite/main.swift" \
        "$products/KeyboardShortcuts.o" "$products/LaunchAtLogin.o" -Xlinker -sectcreate -Xlinker __TEXT \
        -Xlinker __info_plist -Xlinker "$base/info.plist" -o "$base/$name-host"
}
build_host "$base/old" old
build_host . new
for mode in race mix fault; do
    python3 "$suite/race.py" "$base/new-host" "$base/old-host" "$mode"
done
