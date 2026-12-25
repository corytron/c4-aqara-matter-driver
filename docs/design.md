# Design contract

**Not written yet.** This page becomes the contract for the driver's first
version: what the driver shows in Composer, how it reads the sensor through the
Matter server, and what it does when something is missing. It is written after
the edge cases are and is reviewed by the maintainer before any driver code.

Decided so far:

- The first device is the Aqara FP400. The first version covers the room, each
  zone, the light level, the number of people, activity, and enter and leave
  events.
- Zones are drawn in the Aqara app. The driver reads them and never changes
  them.
- The Matter server is a stock
  [matterjs-server](https://github.com/matter-js/matterjs-server). No cloud, no
  Aqara hub and no Home Assistant.
- The people count is passed on as the sensor reports it, without smoothing,
  until a 1.0 beta has been used in a real room.
