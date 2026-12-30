#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/notch-v3 Preview .build/modules
cat Sources/NotchPanel.swift Scripts/Preview.swift > .build/notch-v3/Renderer.swift
swiftc -swift-version 6 -module-cache-path .build/modules -parse-as-library -package-name NotchShelf -I .build -L .build -lCapyBarCore Sources/MenuOptions.swift Sources/MetricBadge.swift Sources/Metrics.swift Sources/NotchMotion.swift Sources/Panel.swift .build/notch-v3/Renderer.swift -o .build/notch-v3/renderer
.build/notch-v3/renderer
