# Status

The one page about the present, 2026-12-25. Anything older or longer is in the
issues and in [`CHANGELOG.md`](../CHANGELOG.md).

- **Released:** nothing. **On the author's house:** nothing of this project.
- **Built:** the project kit and an empty driver that loads and does nothing
  ([#1](https://github.com/corytron/c4-aqara-matter-driver/issues/1)).
- **Seen on hardware:** an FP400 (firmware 1.2.0.6) paired over Thread with
  matterjs-server 1.6.2, without an Aqara hub. The server reports the room, a
  zone drawn in the Aqara app, the light level, the number of people, activity,
  and enter and leave events. Live positions come only on request.
- **Not seen yet:** the whole room reported empty, and a Control4 controller
  connected to the server.

## Next

1. The edge cases of the sensor, Thread, the server and Control4, written down
   in `docs/`.
2. The design contract ([`design.md`](design.md)), for the maintainer's review.
3. The driver, in stages.
