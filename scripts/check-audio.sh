#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build --build-system native --product MuseoBridge
TASK_TMP="$(mktemp -d)"
trap 'rm -rf "$TASK_TMP"' EXIT
ffmpeg -hide_banner -loglevel error -f lavfi -i 'sine=frequency=440:duration=1:sample_rate=16000' \
  -c:a libopus -application lowdelay -b:a 24k -vbr off -frame_duration 10 -cutoff 8000 "$TASK_TMP/tone.opus"
python3 - "$TASK_TMP" <<'PY'
from pathlib import Path
import sys
folder = Path(sys.argv[1])
data = (folder / 'tone.opus').read_bytes()
offset = 0
held = b''
packets = []
while offset < len(data):
    assert data[offset:offset + 4] == b'OggS'
    count = data[offset + 26]
    lengths = data[offset + 27:offset + 27 + count]
    position = offset + 27 + count
    for length in lengths:
        held += data[position:position + length]
        position += length
        if length < 255:
            packets.append(held)
            held = b''
    offset = position
frames = [p for p in packets if not p.startswith((b'OpusHead', b'OpusTags'))]
assert all(len(p) == 30 and p[0] == 0xb0 for p in frames)
(folder / 'frames.bin').write_bytes(b''.join(frames))
# Loss of one frame plus partial corruption must permit resynchronization.
(folder / 'damaged.bin').write_bytes(b''.join(frames[:30]) + b'\x00\x01\x02' + b''.join(frames[31:]))
(folder / 'empty.bin').write_bytes(b'')
PY
.build/debug/MuseoBridge --check-audio-fixture "$TASK_TMP/frames.bin"
.build/debug/MuseoBridge --check-audio-fixture "$TASK_TMP/frames.bin" --fixture-headers
.build/debug/MuseoBridge --check-audio-fixture "$TASK_TMP/frames.bin" --chunk-size 47
.build/debug/MuseoBridge --check-audio-fixture "$TASK_TMP/damaged.bin"
if .build/debug/MuseoBridge --check-audio-fixture "$TASK_TMP/empty.bin"; then
  echo 'Empty audio was incorrectly accepted' >&2
  exit 1
fi
echo 'Audio fixtures passed: raw, prefixed, fragmented, damaged, and empty.'
