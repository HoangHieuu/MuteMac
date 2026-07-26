#!/bin/zsh
set -euo pipefail

repo_dir="${0:A:h:h}"
app_dir="$repo_dir/build/MicMute.app"
app_executable="$app_dir/Contents/MacOS/MicMute"

if pgrep -f "^${app_executable}$" >/dev/null; then
  print -u2 "MicMute is already running. Quit it from the menu bar, then run this command again."
  exit 1
fi

signing_identity="${CODE_SIGN_IDENTITY:-}"
if [[ -z "$signing_identity" ]]; then
  signing_identity="$(
    security find-identity -v -p codesigning 2>/dev/null \
      | sed -nE 's/.*"(Apple Development: [^"]+)".*/\1/p' \
      | sed -n '1p'
  )"
fi

if [[ -n "$signing_identity" ]]; then
  CODE_SIGN_IDENTITY="$signing_identity" "$repo_dir/scripts/build-app.sh"
  print "Built with stable local identity: $signing_identity"
else
  "$repo_dir/scripts/build-app.sh"
  print -u2 "No Apple Development identity was found; this build is ad-hoc signed."
  print -u2 "Hold-to-mute needs Input Monitoring granted again after every ad-hoc rebuild."
fi

open "$app_dir"
print "Opened $app_dir"
