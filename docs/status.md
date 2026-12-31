# Status

The one page about the present, 2026-12-29. Anything older or longer is in the
issues and in [`CHANGELOG.md`](../CHANGELOG.md).

- **Released:** no stable release. The first prerelease is 1.0 beta 1, on the
  [Releases page](https://github.com/corytron/c4-aqara-matter-driver/releases).
  It comes before stages 5 and 6 of the contract; what is missing is under Known
  limits in [`CHANGELOG.md`](../CHANGELOG.md). **On the author's house:** a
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
- **Built:** Keep Still People, off by default
  ([#38](https://github.com/corytron/c4-aqara-matter-driver/issues/38)), and the
  condition Dark For
  ([#40](https://github.com/corytron/c4-aqara-matter-driver/issues/40)). Dark For
  has not switched anything on a real walk yet.
- **Built, driving programming on one controller since 2026-12-29** (in shadow
  mode there the day before): the presence engine, off by default
  ([#47](https://github.com/corytron/c4-aqara-matter-driver/issues/47)). From
  the sensor's positions the bridge works out whether somebody is up and
  walking about, and who is behind a door. In Shadow it only shows that; set
  to On, programming hears it as two signals with their events
  ([#55](https://github.com/corytron/c4-aqara-matter-driver/issues/55)). How
  long a door keeps somebody nobody saw come out is a setting of its zone, 30
  minutes by default
  ([#71](https://github.com/corytron/c4-aqara-matter-driver/issues/71)). Whoever
  appears at an entrance marked in the Aqara app is up at once
  ([#81](https://github.com/corytron/c4-aqara-matter-driver/issues/81)), and
  whoever comes out of a door weakly is counted out beside a rest zone
  ([#84](https://github.com/corytron/c4-aqara-matter-driver/issues/84), not run
  on a controller yet). Its code gives
  the same result as its reference on every step of a two-day recording, and
  the first visit it logged on the controller matched the reference change for
  change ([`presence-engine.md`](presence-engine.md)). Not measured yet: whole
  nights in On, and two people walking at once.
- **Seen on hardware:** an FP400 (firmware 1.2.0.6) paired over Thread with
  matterjs-server 1.6.2, without an Aqara hub. The server reports the room, a
  zone drawn in the Aqara app, the light level, the number of people, activity,
  and enter and leave events. Live positions come on request.
- **Not seen yet:** a restart of the whole controller with the presence
  devices, an unplugged network cable, and a server address changed to
  a name (C28).

## Next

Testing the beta, and where the sensor sees two people apart. Then the stages of
the approved contract ([`design.md`](design.md) §8) that are left: positions
([#13](https://github.com/corytron/c4-aqara-matter-driver/issues/13)), and
re-link, forget and deleted zones
([#14](https://github.com/corytron/c4-aqara-matter-driver/issues/14)).
