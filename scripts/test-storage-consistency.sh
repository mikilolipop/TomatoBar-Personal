#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
qa_dir=$(mktemp -d -t tomatobar-storage-consistency)
trap 'rm -rf "$qa_dir"' EXIT
xcrun swiftc TomatoBar/State.swift TomatoBar/TaskPlanning.swift TomatoBar/Log.swift TomatoBar/Analytics.swift \
    TomatoBar/TomyPetModel.swift TomatoBar/BridgeContract.swift \
    Tests/StorageConsistency/main.swift -o "$qa_dir/storage-checks"
"$qa_dir/storage-checks" "$qa_dir"
