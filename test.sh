#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
source Scripts/core.sh
swiftc -D ISOLATED_TESTS "${opts[@]}" -I .build -L .build -lCapyBarCore Sources/IndicatorKeeper.swift Sources/MenuOptions.swift Sources/MetricBadge.swift Sources/NotchMotion.swift Sources/Spacing.swift Sources/Metrics.swift Tests/*.swift -o .build/checks
.build/checks
