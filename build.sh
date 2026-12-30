#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
version=$(./Scripts/version.sh)
app="${NOTCHSHELF_OUTPUT:-$PWD/.build/NotchShelf.app}"
source Scripts/core.sh
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
swiftc "${opts[@]}" -O -whole-module-optimization -I .build -L .build -lCapyBarCore \
    Sources/*.swift Engine/*.swift -o "$PWD/.build/NotchShelf"
plist="$app/Contents/Info.plist"
cp Info.plist "$plist"
# A private local build can keep its existing preferences domain.
if [[ -f .notchshelf-bundle-id ]]; then
    local_id=$(cat .notchshelf-bundle-id)
    [[ "$local_id" =~ ^[a-zA-Z0-9-]+(\.[a-zA-Z0-9-]+)+$ ]] || exit 1
    plutil -replace CFBundleIdentifier -string "$local_id" "$plist"
fi
plutil -insert CFBundleGetInfoString -string "NotchShelf $version · 开发版" "$plist"
cp Vendor/CapyBar-LICENSE NOTICE.md AppIcon.icns "$app/Contents/Resources/"
install -m 755 "$PWD/.build/NotchShelf" "$app/Contents/MacOS/NotchShelf"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict "$app"
printf 'NotchShelf %s · 开发版\n%s\n' "$version" "$app"
