#!/bin/bash
# Package only the tagged source. The installed copy and local overrides stay untouched.
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(./Scripts/version.sh)
tag="v$version"
[[ -z "$(git status --porcelain --untracked-files=normal)" ]] || { echo "Commit pending changes first." >&2; exit 1; }
[[ "$(git rev-parse HEAD)" == "$(git rev-parse --verify "refs/tags/$tag^{commit}")" ]] || {
    echo "Expected $tag at HEAD." >&2
    exit 1
}
name="NotchShelf-$version"
mkdir -p .build dist
work=$(mktemp -d "$PWD/.build/package.XXXXXX")
out="$PWD/dist/$tag"
mkdir -p "$out"
git archive --format=zip --prefix="$name/" -o "$work/$name-source.zip" "$tag"
ditto -x -k "$work/$name-source.zip" "$work"
(
    cd "$work/$name"
    [[ ! -e .notchshelf-bundle-id ]]
    unset NOTCHSHELF_OUTPUT
    ./build.sh
    ./test.sh > "$work/tests.log" || { tail -40 "$work/tests.log"; exit 1; }
    tail -1 "$work/tests.log"
    cmp Vendor/CapyBar-LICENSE .build/NotchShelf.app/Contents/Resources/CapyBar-LICENSE
    cmp NOTICE.md .build/NotchShelf.app/Contents/Resources/NOTICE.md
    ditto -c -k --norsrc --keepParent .build/NotchShelf.app "$work/$name-macOS-$(uname -m).zip"
)
ditto -x -k "$work/$name-macOS-$(uname -m).zip" "$work/check"
codesign --verify --strict "$work/check/NotchShelf.app"
cp "$work/"*.zip "$out/"
(
    cd "$out"
    shasum -a 256 "$name-source.zip" "$name-macOS-$(uname -m).zip" > SHA256SUMS
    shasum -a 256 -c SHA256SUMS
)
echo "$out"
