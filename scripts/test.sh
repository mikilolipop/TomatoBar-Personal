#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
test_binary=$(mktemp -t tomatobar-tests)
trap 'rm -f "$test_binary"' EXIT
xcrun swiftc TomatoBar/State.swift TomatoBar/TaskPlanning.swift TomatoBar/Log.swift TomatoBar/Analytics.swift TomatoBar/TomyPetModel.swift TomatoBar/BridgeContract.swift Tests/main.swift -o "$test_binary"
"$test_binary"
