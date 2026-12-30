#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/modules .build/notch-v3
swiftc -O -swift-version 6 -module-cache-path .build/modules -parse-as-library Sources/Metrics.swift Sources/MetricBadge.swift Scripts/MeasureMetrics.swift -o .build/notch-v3/measure-metrics
.build/notch-v3/measure-metrics
