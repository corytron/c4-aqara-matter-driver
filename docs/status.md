# Status

The one page about the present, 2026-12-25. Anything older or longer is in the
issues and in [`CHANGELOG.md`](../CHANGELOG.md).

- **Released:** nothing. **On the author's house:** a
  development build of both drivers.
- **Built:** the bridge driver connects to the Matter server and shows its
  sensors and zones
  ([#10](https://github.com/corytron/c4-aqara-matter-driver/issues/10)). On a
  real controller it lists the sensor and its zones, and after a restart of the
  server it is back by itself.
- **Built:** the presence device for the room and each zone
  ([#11](https://github.com/corytron/c4-aqara-matter-driver/issues/11)). On a
  real controller, with people walking about for eleven minutes, every one of
  32 changes of the sensor reached Control4 once. From the server's message to
  Control4's event the driver took at most 11 ms.
- **Built:** people count, light, activity and the sensor's own events
  ([#12](https://github.com/corytron/c4-aqara-matter-driver/issues/12)). On a
  real controller 11 of 11 changes and events arrived within 6 ms in the first
  two minutes. Composer offers all 14 events and the conditions, and its values
  match the sensor's recording to the second.
- **Seen on hardware:** an FP400 (firmware 1.2.0.6) paired over Thread with
  matterjs-server 1.6.2, without an Aqara hub. The server reports the room, a
  zone drawn in the Aqara app, the light level, the number of people, activity,
  and enter and leave events. Live positions come on request.
- **Not seen yet:** a restart of the whole controller with the presence
  devices, an unplugged network cable, and a server address changed to
  a name (C28).

## Next

The driver, in the stages of the approved contract
([`design.md`](design.md) §8). Next: positions
([#13](https://github.com/corytron/c4-aqara-matter-driver/issues/13)).
