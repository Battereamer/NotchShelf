# Shared by build.sh and test.sh from the repository root.
mkdir -p .build/modules
opts=(-swift-version 6 -package-name NotchShelf -module-cache-path .build/modules
      -target "$(uname -m)-apple-macosx27.0" -file-prefix-map "$PWD=.")
core=.build/libCapyBarCore.a
if [[ ! -e "$core" || ! -e .build/CapyBarCore.swiftmodule || Scripts/core.sh -nt "$core" ||
      -n "$(find Vendor -name '*.swift' -newer "$core" -print -quit)" ]]; then
    swiftc "${opts[@]}" -O -emit-library -static -emit-module -module-name CapyBarCore \
        -emit-module-path .build/CapyBarCore.swiftmodule Vendor/CapyBarCore/*.swift -o "$core"
fi
