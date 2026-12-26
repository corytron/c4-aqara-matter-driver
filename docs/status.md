# Status

The one page about the present, 2026-12-25. Anything older or longer is in the
issues and in [`CHANGELOG.md`](../CHANGELOG.md).

- **Released:** nothing. **On the author's house:** a
  development build of the bridge driver.
- **Built:** the bridge driver connects to the Matter server and shows its
  sensors and zones
  ([#10](https://github.com/corytron/c4-aqara-matter-driver/issues/10)). On a
  real controller it lists the sensor and its zones, and after a restart of the
  server it is back by itself.
- **Built, not yet on a controller:** the presence device for the room and each
  zone ([#11](https://github.com/corytron/c4-aqara-matter-driver/issues/11)).
- **Seen on hardware:** an FP400 (firmware 1.2.0.6) paired over Thread with
  matterjs-server 1.6.2, without an Aqara hub. The server reports the room, a
  zone drawn in the Aqara app, the light level, the number of people, activity,
  and enter and leave events. Live positions come on request.
- **Not seen yet:** an unplugged network cable, and a server address changed to
  a name (C28).

## Next

The driver, in the stages of the approved contract
([`design.md`](design.md) §8). Next: the presence device on the controller,
then people count, light, activity and events
([#12](https://github.com/corytron/c4-aqara-matter-driver/issues/12)).
