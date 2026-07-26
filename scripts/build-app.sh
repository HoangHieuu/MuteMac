#!/bin/zsh
set -euo pipefail

repo_dir="${0:A:h:h}"
configuration="${CONFIGURATION:-release}"
signing_identity="${CODE_SIGN_IDENTITY:--}"
app_dir="$repo_dir/build/MicMute.app"
contents_dir="$app_dir/Contents"

cd "$repo_dir"
swift build -c "$configuration" --product MicMute -Xswiftc -warnings-as-errors
bin_dir="$(swift build -c "$configuration" --show-bin-path)"

if [[ "$app_dir" != "$repo_dir/build/MicMute.app" ]]; then
  print -u2 "Refusing to replace an unexpected app path: $app_dir"
  exit 1
fi

rm -rf "$app_dir"
mkdir -p "$contents_dir/MacOS" "$contents_dir/Resources"
cp "$bin_dir/MicMute" "$contents_dir/MacOS/MicMute"
cp "$repo_dir/Support/Info.plist" "$contents_dir/Info.plist"
cp "$repo_dir/Assets/AppIcon.icns" "$contents_dir/Resources/AppIcon.icns"
cp "$repo_dir/Sources/MicMute/Resources/PrivacyInfo.xcprivacy" "$contents_dir/Resources/PrivacyInfo.xcprivacy"
print -n "APPL????" > "$contents_dir/PkgInfo"

if [[ "$signing_identity" == "-" ]]; then
  codesign --force --deep --sign - "$app_dir"
elif [[ "$signing_identity" == Developer\ ID\ Application:* ]]; then
  codesign --force --deep --options runtime --timestamp --sign "$signing_identity" "$app_dir"
else
  codesign --force --deep --options runtime --sign "$signing_identity" "$app_dir"
fi
codesign --verify --deep --strict --verbose=2 "$app_dir"
plutil -lint "$contents_dir/Info.plist"
plutil -lint "$contents_dir/Resources/PrivacyInfo.xcprivacy"

print "$app_dir"
