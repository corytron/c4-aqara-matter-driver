# Control4 drivers for Aqara devices that use Matter

**Status: design stage. There is no driver to download yet.**

These drivers will connect Aqara devices that speak Matter to Control4 over the
local network. The first device is the Aqara Spatial Multi-Sensor FP400, a radar
presence sensor: the whole room and each zone you draw become sensors that
Composer Pro programming can use.

## How it will work

1. The Aqara device joins your Thread network through a border router you already
   own, such as an Apple TV 4K with Thread.
2. [matterjs-server](https://github.com/matter-js/matterjs-server), an open-source
   Matter controller, runs unmodified in a container on your network.
3. A Control4 driver talks to that server over the local network and passes
   presence, zones and light level to Composer Pro.

You set the device up, and draw its zones, in the Aqara Home app. After that,
the Control4 side needs no Home Assistant and no cloud service.

## Planned for the first version

- Presence for the whole room and for each zone
- Light level
- People count, activity, and enter and leave events

## License

Apache License 2.0; see [LICENSE](LICENSE) and [NOTICE](NOTICE). An independent
personal project, offered as is. It is not affiliated with, endorsed by or
supported by Aqara, Snap One (Control4), Apple or the Connectivity Standards
Alliance.
