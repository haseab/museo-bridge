#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
TASK_TMP="$(mktemp -d)"
trap 'rm -rf "$TASK_TMP"' EXIT
swiftc -package-name MuseoKit ../museo-kit/Sources/MuseoCore/ConnectionAttemptDeadline.swift Sources/MuseoBridge/ConnectionDiagnostics.swift scripts/check-connection-controls.swift -o "$TASK_TMP/check-connection"
"$TASK_TMP/check-connection"
