# Museo Bridge

A macOS menu-bar app that connects a Museo ring to [Superwhisper](https://superwhisper.com/) through [BlackHole 2ch](https://existential.audio/blackhole/).

## Features

- Receive the ring's live Bluetooth audio and decode it to 16 kHz mono PCM.
- Temporarily switch the system microphone to BlackHole during ring streaming, start Superwhisper, then restore the previous microphone after audio drains.
- White background when routing is armed; red while receiving ring audio.
- Cancel pending Bluetooth connections, inspect timestamped diagnostics, and retry explicitly.
- Update supported nRF54L15 rings through the manufacturer's Bluetooth firmware updater, with progress and version verification.
- Map click gestures to streaming, media controls, memory recording, or nothing on firmware 1.73+. Hold-to-stream remains fixed in firmware.
- Show reported charging status, reading age, battery history and charge trend, with manual refresh.
- Plot archived battery history with selectable 1-minute to 1-hour averages; scroll left to load older data or follow the newest automatically.

This is an independent preview application, not an official Museo product.

## Build

Requires an Apple silicon Mac, Swift 6.2+ with a macOS SDK, Git and Python 3. The current code targets macOS 14+. Ring hardware/firmware compatibility depends on the manufacturer.

```sh
git clone https://github.com/haseab/museo-bridge.git
cd museo-bridge
python3 scripts/setup-kit.py
bash scripts/build.sh
```

The setup script fetches the pinned manufacturer repository into a sibling `museo-kit` folder, retrieves the required files from pinned commits, applies the integration patches and verifies their SHA-256 hashes. It never overwrites a different existing kit checkout. The manufacturer’s source and firmware are not vendored in this repository. Build output is `dist/Museo Bridge.app`, ad-hoc signed locally and not notarized.

See [THIRD_PARTY.md](THIRD_PARTY.md) for provenance and [integration/kit-lock.json](integration/kit-lock.json) for exact revisions and checksums.

## Use

1. Install BlackHole 2ch and Superwhisper. Choose **Use system default** as Superwhisper's input.
2. Open Bridge and allow Bluetooth access if prompted. It starts as a menu-bar waveform icon, without a Dock icon or an initial window.
3. Choose **Show Museo Bridge…**, then **Find ring** and connect through Bridge. System Bluetooth pairing is not required for streaming.
4. Routing arms automatically when BlackHole appears. Hold the ring to stream, or use a click gesture mapped to streaming. Automatic dictation switches the input, starts Superwhisper, plays buffered audio, stops capture and restores the previous input.
5. Closing the window leaves Bridge running. Quit from its menu to stop it normally and restore any temporary microphone selection.

Disable **Ring controls Superwhisper** for manual recording; in that mode select BlackHole explicitly in Superwhisper. Avoid controlling Superwhisper manually at the same time as automatic dictation.

### Firmware and buttons

The pinned firmware is build 11.18, reported by the ring as 1.73. Update only a supported nRF54L15 ring, keep it charged and close, and disconnect other ring apps. Bridge pauses audio during the update and reads the installed version afterward. The manufacturer cautions that battery calibration can differ on older rings.

Button changes are only sent after a user selection, and success requires reading them back. Click-started streams stop on another click or after the configured 1–30 minute limit. Hold ends on release. Six clicks (forget) and ten clicks (restart) are firmware-defined and not customizable here.

### Battery and diagnostics

Battery status and percentages are the ring's reported values, not direct current/voltage measurements. Trends use fresh readings spanning at least one minute and cannot cross reconnects, charging-state changes or gaps over three minutes. Cached/stale readings are labeled.

Raw battery readings are archived locally in `~/Library/Application Support/Museo Bridge/BatteryHistory.sqlite3`, with no automatic age/count deletion. The previous version's retained history is imported transactionally once; its original defaults remain as a backup. Readings discarded by earlier versions cannot be reconstructed. A small, bounded recent cache remains for the status/trend display, separate from the complete archive.

Choose **Each point**: 1 min, 5 min, 15 min, 30 min, or 1 hour. Each point is the arithmetic average of the recorded percentages in that interval; selecting it shows the observed range and sample count. An unfinished current interval updates as readings arrive. **Mixed** means charging status changed inside the interval. These are sample averages, not time-weighted measurements.

The graph displays six intervals at a time (one hour per point gives a six-hour viewport). Scroll left with the trackpad to fetch older pages automatically; scrolling pauses **Follow latest**. **Latest** returns to current readings; the arrow buttons also move Older/Newer by one viewport. Horizontal trackpad scrolling is handled only within the graph; vertical scrolling continues to move the window. Only the current page and neighboring intervals are held by the graph, so memory use does not grow with archive age. Empty periods stay empty; line segments break around missing data, reconnects, or state changes. Scrolling stops at the beginning of saved history, not at a fixed 24-hour limit.

Connection logs live in `~/Library/Logs/Museo Bridge/connection.log`, rotate around 1 MB and include device identifiers. Review them before sharing. Audio payloads, pairing keys and transcriptions are not written to these logs. **Start fresh** clears the app's selection; it cannot remove macOS's saved Bluetooth pairing.

## Data and limitations

- Bridge does not upload audio. Live WAV files are saved locally by the kit under `~/Documents/MuseBuildCaptures/` until you remove them.
- Offline recording sync and automatic ring clearing are disabled.
- Output is restricted to a selected virtual audio device. The system output remains unchanged.
- Changing the system input also affects other apps that follow the default input. A manual input change during recording is preserved on cleanup. Force Quit cannot run cleanup.
- Superwhisper URL actions have no microphone-readiness acknowledgement. Startup uses bounded audio buffering and a warmup interval.
- The ring supports one active Bluetooth link. Handoff between multiple devices is not established by this app.

## Checks

Run the kit setup first. These checks use generated data and transport stand-ins; they do not establish radio connectivity or verify a hardware firmware upload.

```sh
bash scripts/check-battery-history.sh
bash scripts/check-battery-archive.sh
bash scripts/check-button-map.sh
bash scripts/check-connection-controls.sh
bash scripts/check-input-switch.sh
bash scripts/check-dictation.sh
bash scripts/check-recording-route.sh
bash scripts/check-routing.sh
bash scripts/check-audio.sh # also requires ffmpeg with libopus
bash scripts/build.sh
"dist/Museo Bridge.app/Contents/MacOS/MuseoBridge" --check-firmware-package
```

Builds and behavior checks have been exercised on macOS with Apple silicon. Normal Quit finishes queued archive writes and microphone cleanup before terminating. Opening an already-running Bridge again from Finder reveals its controls. Live battery collection and rising readings were independently observed in runtime logs. Historical archive, migration, aggregation and paging checks use the real SQLite store on macOS. Hardware/UI verification is documented separately; automated data checks do not establish visual layout correctness.

### Interaction verification

On-device checks verified leftward horizontal scrolling, automatic pause of Follow latest, Older/Newer paging, hourly averages and Latest. Rightward wheel events did not move the viewport in the native automation check; use Newer/Latest if affected. Controller checks cover positive and negative wheel deltas, continuous scrolling, reverse-to-cache cleanup and interval changes.
