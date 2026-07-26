#!/bin/zsh
set -euo pipefail

repo_dir="${0:A:h:h}"
app_dir="$repo_dir/build/MicMute.app"
release_dir="$repo_dir/build/release"
version="$(plutil -extract CFBundleShortVersionString raw "$repo_dir/Support/Info.plist")"

if [[ ! "$version" =~ '^[0-9]+([.][0-9]+){1,3}([+-][A-Za-z0-9.-]+)?$' ]]; then
  print -u2 "Refusing to package an invalid version: $version"
  exit 1
fi

archive_name="MicMute-$version-macos-arm64.zip"
archive_path="$release_dir/$archive_name"
checksum_path="$archive_path.sha256"

CONFIGURATION=release "$repo_dir/scripts/build-app.sh"

binary_architectures="$(lipo -archs "$app_dir/Contents/MacOS/MicMute")"
if [[ "$binary_architectures" != "arm64" ]]; then
  print -u2 "Refusing to label a non-arm64 app as arm64: $binary_architectures"
  exit 1
fi

mkdir -p "$release_dir"

if [[ -e "$archive_path" ]]; then
  rm -f "$archive_path"
fi
if [[ -e "$checksum_path" ]]; then
  rm -f "$checksum_path"
fi

ditto -c -k --keepParent "$app_dir" "$archive_path"
unzip -tq "$archive_path"
(
  cd "$release_dir"
  shasum -a 256 "$archive_name" > "$archive_name.sha256"
)

if [[ -z "${CODE_SIGN_IDENTITY:-}" ]]; then
  print -u2 "Created a local ad-hoc archive. It is not a distributable release."
fi
print "$archive_path"
print "$checksum_path"
