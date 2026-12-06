#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
TASK_TMP="$(mktemp -d)"
trap 'rm -rf "$TASK_TMP"' EXIT
swiftc Sources/MuseoBridge/InputSwitch.swift scripts/check-input-switch.swift -o "$TASK_TMP/check-input-switch"
"$TASK_TMP/check-input-switch"
