#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
TASK_TMP="$(mktemp -d)"
trap 'rm -rf "$TASK_TMP"' EXIT
swiftc Sources/MuseoBridge/LiveAudioBuffer.swift Sources/MuseoBridge/AudioOutput.swift scripts/check-routing.swift -o "$TASK_TMP/check-routing"
"$TASK_TMP/check-routing"
