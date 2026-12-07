#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
TASK_TMP="$(mktemp -d)"
trap 'rm -rf "$TASK_TMP"' EXIT
swiftc -lsqlite3 Sources/MuseoBridge/BatteryHistory.swift Sources/MuseoBridge/BatteryGraphData.swift Sources/MuseoBridge/BatteryArchive.swift Sources/MuseoBridge/BatteryChartModel.swift scripts/check-battery-archive.swift -o "$TASK_TMP/check-archive"
"$TASK_TMP/check-archive"
