# Control4 drivers for Aqara devices that use Matter

[![CI](https://github.com/corytron/c4-aqara-matter-driver/actions/workflows/ci.yml/badge.svg)](https://github.com/corytron/c4-aqara-matter-driver/actions/workflows/ci.yml)
[![Changelog](https://img.shields.io/badge/changelog-CHANGELOG.md-blue)](CHANGELOG.md)
[![License](https://img.shields.io/github/license/corytron/c4-aqara-matter-driver)](LICENSE)

**Documents:** [Current state](docs/status.md) · [Changelog](CHANGELOG.md) ·
[Design notes](docs/README.md) · [Contributing](CONTRIBUTING.md) ·
[Security policy](SECURITY.md) · [Code of conduct](CODE_OF_CONDUCT.md) ·
[License](LICENSE) and [notice](NOTICE)

**Status: beta.** The first version, 1.0, is being tested. Its prereleases are on the
[Releases page](https://github.com/corytron/c4-aqara-matter-driver/releases);
each one says what is in it, what it cannot do yet, how to install it and how to
remove it.

These drivers connect Aqara devices that speak Matter to Control4 over the
local network. The first device is the Aqara Spatial Multi-Sensor FP400, a radar
presence sensor: the whole room and each zone you draw become sensors that
Composer Pro programming can use.

## How it works

1. The Aqara device joins your Thread network through a border router you already
   own, such as an Apple TV 4K with Thread.
2. [matterjs-server](https://github.com/matter-js/matterjs-server), an open-source
   Matter controller, runs unmodified in a container on your network.
3. A Control4 driver talks to that server over the local network and passes
   presence, zones and light level to Composer Pro.

You set the device up, and draw its zones, in the Aqara Home app. After that,
the Control4 side needs no Home Assistant and no cloud service.

The Matter server has no login of its own, so keep it on your home network and
never open its port to the internet ([Security policy](SECURITY.md)).

## What it does

- Presence for the whole room and for each zone
- Light level, and for how long it has been dark
- People count, activity, and enter and leave events

Positions of people for programming are planned for a later beta.

## License

Apache License 2.0; see [LICENSE](LICENSE) and [NOTICE](NOTICE). An independent
personal project, offered as is. It is not affiliated with, endorsed by or
supported by Aqara, Snap One (Control4), Apple or the Connectivity Standards
Alliance.
