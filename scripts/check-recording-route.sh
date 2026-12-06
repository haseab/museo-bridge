#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
TASK_TMP="$(mktemp -d)"
trap 'rm -rf "$TASK_TMP"' EXIT
swiftc Sources/MuseoBridge/InputSwitch.swift Sources/MuseoBridge/RecordingRoute.swift scripts/check-recording-route.swift -o "$TASK_TMP/check-route"
"$TASK_TMP/check-route"
