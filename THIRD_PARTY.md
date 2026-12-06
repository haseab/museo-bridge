# Third-party components

Museo Bridge uses [MuseoKit](https://github.com/its4ff/museo-kit) by the ring manufacturer. This repository contains Bridge source, the custom Mac adapter and integration patches. It does not contain the manufacturer's full kit source, firmware archives, recordings, or built app bundles.

The setup script fetches the manufacturer's files directly from its original repository. The base is kit 0.3.2 (`d58a6ca8517bbe2f3fb629e660978fda16a95c47`); the firmware updater and button-map feature come from 0.5.1 (`bc9a4ff62d733afc5a25573afd40cc602406c388`). This is a targeted integration, not the complete upstream 0.5.1 kit.

The manufacturer's repository states that it has no license yet and retains all rights. Public availability is not a license grant. The setup script and patches do not grant rights to redistribute its code or firmware; consult the manufacturer for those permissions. Nothing here relicenses third-party components.

The Bluetooth updater depends on Nordic Semiconductor's [nRF Connect Device Manager](https://github.com/NordicSemiconductor/IOS-nRF-Connect-Device-Manager), pinned to 1.14.6. Its dependencies and licenses remain governed by their upstream repositories and are resolved by Swift Package Manager. The signed/encrypted 1.73 ring image stays in the manufacturer's repository and is retrieved only for the local build.

BlackHole and Superwhisper are separate applications; they are not bundled or distributed here.
