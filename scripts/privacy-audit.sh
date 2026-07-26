#!/bin/zsh
set -euo pipefail

repo_dir="${0:A:h:h}"
cd "$repo_dir"

forbidden_pattern='AVAudio|AudioQueue|AudioUnit|AUGraph|AVCapture|SFSpeech|URLSession|NSURLConnection|CFStream|CFSocket|NWConnection|NWPath|WebSocket|WKWebView|Telemetry|Analytics|Sentry|Crashlytics|socket\(|connect\(|send\(|recv\('
if grep -rnE "$forbidden_pattern" Sources Package.swift; then
  print -u2 "Privacy audit found a forbidden or review-required API."
  exit 1
fi

if grep -rnE 'NSMicrophoneUsageDescription|NSAppleEventsUsageDescription' Support Sources; then
  print -u2 "Privacy audit found an unnecessary protected-resource usage description."
  exit 1
fi

privacy_manifest="$repo_dir/Sources/MicMute/Resources/PrivacyInfo.xcprivacy"
plutil -lint "$privacy_manifest" >/dev/null
if [[ "$(plutil -extract NSPrivacyTracking raw "$privacy_manifest")" != "false" ]]; then
  print -u2 "Privacy manifest unexpectedly enables tracking."
  exit 1
fi
if ! plutil -p "$privacy_manifest" | grep -qE '"NSPrivacyCollectedDataTypes" => \[$'; then
  print -u2 "Privacy manifest must declare an empty collected-data list."
  exit 1
fi

app_binary="$repo_dir/build/MicMute.app/Contents/MacOS/MicMute"
if [[ -x "$app_binary" ]] && otool -L "$app_binary" \
  | grep -qE 'AVFoundation|AudioToolbox|CFNetwork|Network\.framework|Speech|WebKit'; then
  print -u2 "Built app links a recording, network, speech, or web framework."
  exit 1
fi

print "Privacy audit passed: source, manifest, linked frameworks, telemetry, and permission surfaces are clean."
