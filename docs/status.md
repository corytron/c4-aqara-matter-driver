# Status

The one page about the present, 2026-12-25. Anything older or longer is in the
issues and in [`CHANGELOG.md`](../CHANGELOG.md).

- **Released:** nothing. **On the author's house:** nothing of this project.
- **Built:** the project kit and an empty driver that loads and does nothing
  ([#1](https://github.com/corytron/c4-aqara-matter-driver/issues/1)).
- **Seen on hardware:** an FP400 (firmware 1.2.0.6) paired over Thread with
  matterjs-server 1.6.2, without an Aqara hub. The server reports the room, a
  zone drawn in the Aqara app, the light level, the number of people, activity,
  and enter and leave events. Live positions come on request.
- **Built, not in the driver yet:** the code that talks to the Matter server
  and decides what each device is told
  ([#9](https://github.com/corytron/c4-aqara-matter-driver/issues/9)), tested
  against the simulation and the real server, outside Control4.
- **Not seen yet:** a Control4 controller connected to the server.

## Next

The driver, in the stages of the approved contract
([`design.md`](design.md) §8). Next is the bridge driver: connecting from a
controller and listing the sensors
([#10](https://github.com/corytron/c4-aqara-matter-driver/issues/10)).
