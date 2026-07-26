#!/bin/zsh
set -euo pipefail

repo_dir="${0:A:h:h}"
cd "$repo_dir"

xcrun swift-format lint --recursive Sources Tests Package.swift
swift test --parallel -Xswiftc -warnings-as-errors
"$repo_dir/scripts/build-app.sh"
plutil -lint "$repo_dir/Sources/MicMute/Resources/PrivacyInfo.xcprivacy"
swift run micmute-probe list
"$repo_dir/scripts/privacy-audit.sh"
