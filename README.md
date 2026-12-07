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
- Plot live battery history with five-minute time labels; scroll older readings or follow the newest automatically.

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

Battery status and percentages are the ring's reported values, not direct current/voltage measurements. Trends use fresh readings spanning at least one minute and cannot cross reconnects, charging-state changes or gaps over three minutes. History is bounded and pruned on fresh readings. Cached/stale readings are labeled. The graph shows a 30-minute viewport across the retained history, with five-minute time labels. It plots every fresh reading, breaks lines at gaps/session/state changes, and follows new readings unless you turn off **Follow latest**. **Latest** jumps back to the newest window. Select the graph to inspect a reading’s exact time and percentage.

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

Builds and behavior checks have been exercised on macOS with Apple silicon. UI automation could not reach the menu-bar-only app for the latest battery layout/manual-refresh verification; live battery collection and rising readings were independently observed in runtime logs.
