#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
TASK_TMP="$(mktemp -d)"
trap 'rm -rf "$TASK_TMP"' EXIT
swiftc Sources/MuseoBridge/BatteryHistory.swift Sources/MuseoBridge/BatteryGraphData.swift scripts/check-battery-history.swift -o "$TASK_TMP/check-battery"
"$TASK_TMP/check-battery"
