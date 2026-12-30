#!/bin/bash
# Info.plist is the single source for the version, build and prerelease channel.
set -euo pipefail
cd "$(dirname "$0")/.."
read_key() { plutil -extract "$1" raw -o - Info.plist; }
base=$(read_key CFBundleShortVersionString)
build=$(read_key CFBundleVersion)
suffix=$(read_key NotchShelfPrerelease)
if ! [[ "$base" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ &&
        "$build" =~ ^[1-9][0-9]*$ && "$suffix" =~ ^dev\.[1-9][0-9]*$ ]]; then
    echo 'Invalid development version. Expected X.Y.Z, a positive build and dev.N.' >&2
    exit 1
fi
printf '%s-%s\n' "$base" "$suffix"
