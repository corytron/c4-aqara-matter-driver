## {version} "{codename}" (build {build})

{codename_note}

Released {date}.

Install every `.c4z` file of the release through Driver ▸ "Add or Update Driver or Agent…" in Composer Pro, updating every Aqara Matter device in place; never delete and re-add one (that loses its settings and every connection and programming line that names it). When the changes below say the driver's capabilities changed, reboot the controller from System Manager afterwards: on OS 3.x, Composer's "Restart Director?" does not load them.

### New in build {build}

{this_build}

### What you get

- **Aqara Matter** driver: brings an Aqara presence sensor into Control4 programming over the local network: the room, each zone drawn in the Aqara app, the light level and the number of people. What it does in detail, its properties and what it needs are in the owner's manual on its Documentation tab.

The driver's Documentation tab ends with the full list of releases.

### Requirements

- A Control4 controller on OS 3.3.0 or newer, managed with Composer Pro.
- An Aqara presence sensor that speaks Matter (FP400), a Thread border router such as an Apple TV 4K with Thread, and a [matterjs-server](https://github.com/matter-js/matterjs-server) on the controller's network with the sensor paired to it. The driver talks to that server only: no internet access, no Aqara hub and no Home Assistant are needed.

### Verify a download

```sh
sha256sum -c SHA256SUMS.txt
for f in *.c4z; do gh attestation verify "$f" --repo corytron/c4-aqara-matter-driver --signer-workflow corytron/c4-aqara-matter-driver/.github/workflows/release.yml; done
```

`gh` 2.102.0 or newer, in the folder that holds every file of the release. `manifest.json` names the build, the commit and each package's sha256.

### Earlier builds of {version}

{history}

Every release so far: [CHANGELOG.md](https://github.com/corytron/c4-aqara-matter-driver/blob/main/CHANGELOG.md).

### License

Apache License 2.0 (LICENSE and NOTICE travel inside each `.c4z`). Aqara is a trademark of Lumi United Technology Co., Ltd. Matter is a trademark of the Connectivity Standards Alliance and Thread of the Thread Group, Inc. Control4, Composer and DriverWorks are trademarks of Snap One, LLC. This project is not affiliated with, endorsed by or supported by any of them.
