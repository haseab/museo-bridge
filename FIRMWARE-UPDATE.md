# Firmware integration

See the manufacturer's [firmware guide](https://github.com/its4ff/museo-kit/blob/bc9a4ff62d733afc5a25573afd40cc602406c388/docs/firmware.md) and [button guide](https://github.com/its4ff/museo-kit/blob/bc9a4ff62d733afc5a25573afd40cc602406c388/docs/buttons.md).

The setup script retrieves the official 11.18 / 1.73 nRF54L15 image and updater from a pinned commit; neither is vendored here. Adapter patches expose package-level attachment/resource verification, locate the resource in the signed macOS bundle and preserve full error messages. The custom Mac adapter owns one Treaty manager; Nordic temporarily opens SMP for upload.

Before updating, Bridge requires a linked ring reporting an older version, no live/memory recording, sync or button write, and an explicit install action. It stops routing and restores the microphone before transfer. Competing controls are disabled while busy. Update phases, progress and post-restart version are logged. Upload completion is distinguished from verification of the installed version.

Button-map writes are read back before reporting success. Five-click mapping is not offered. The live-only client has no per-file deletion or tidy operations, so its writer has no deletion-wait branch.

The manufacturer notes that this image is optimized for newer rings and older models may show different battery readings. Do not infer hardware compatibility from the chipset alone.
