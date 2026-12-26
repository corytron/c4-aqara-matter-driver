# Status

The one page about the present, 2026-12-25. Anything older or longer is in the
issues and in [`CHANGELOG.md`](../CHANGELOG.md).

- **Released:** nothing. **On the author's house:** nothing of this project.
- **Built:** the bridge driver connects to the Matter server and shows its
  sensors and zones
  ([#10](https://github.com/corytron/c4-aqara-matter-driver/issues/10)). Tested
  with the real server, but on a simulated controller only.
- **Seen on hardware:** an FP400 (firmware 1.2.0.6) paired over Thread with
  matterjs-server 1.6.2, without an Aqara hub. The server reports the room, a
  zone drawn in the Aqara app, the light level, the number of people, activity,
  and enter and leave events. Live positions come on request.
- **Not seen yet:** a Control4 controller connected to the server.

## Next

The driver, in the stages of the approved contract
([`design.md`](design.md) §8). Next: the bridge on a real controller, then the
presence device that programming uses
([#11](https://github.com/corytron/c4-aqara-matter-driver/issues/11)).
