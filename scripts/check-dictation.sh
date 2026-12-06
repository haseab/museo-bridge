#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
TASK_TMP="$(mktemp -d)"
trap 'rm -rf "$TASK_TMP"' EXIT
swiftc Sources/MuseoBridge/InputSwitch.swift Sources/MuseoBridge/RingDictation.swift scripts/check-dictation.swift -o "$TASK_TMP/check-dictation"
"$TASK_TMP/check-dictation"
