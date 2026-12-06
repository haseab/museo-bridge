#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
TASK_TMP="$(mktemp -d)"
trap 'rm -rf "$TASK_TMP"' EXIT
swiftc ../museo-kit/Sources/MuseoCore/TreatyProtocol.swift ../museo-kit/Sources/MuseoCore/RingButtonMap.swift scripts/check-button-map.swift -o "$TASK_TMP/check-buttons"
"$TASK_TMP/check-buttons"
