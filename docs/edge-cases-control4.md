# Edge cases: Control4

What Director, Composer and the motion sensor proxy do that the driver has to
live with. Written 2026-12-25 for
[#4](https://github.com/corytron/c4-aqara-matter-driver/issues/4). The
decisions are in [`design.md`](design.md); where the two disagree,
`design.md` wins.

Most of this was learned in the author's
[Hue driver](https://github.com/corytron/c4-hue-driver), which has the same
shape: one bridge driver and one device per sensor, with the same proxy. Its
documents hold the detail. This page keeps what matters here and what differs.

Marks:

- **[SDK]**: Control4's DriverWorks documentation, named by topic and
  paraphrased.
- **[Hue]**: seen on a real controller by the Hue driver, OS 3.4.x.
- **[controller]**: seen with this driver on a real controller, OS 3.4.x,
  2026-12-25.
- **[assumed]**: not confirmed. To be tested.

## 1. The motion sensor device

| # | Fact or case | What it means here | Mark |
| --- | --- | --- | --- |
| C1 | A driver can itself be a stock motion sensor, by naming `contactsingle_motionsensor` as its proxy. | Each room and zone appears as a normal Control4 motion sensor: icon, "senses motion" and "stops sensing motion", a place in Locks & Sensors. No second device and no binding by hand. | [SDK] [Hue] |
| C2 | A driver's proxy can never change after release. New ones need a new driver file. | The most expensive decision of the first version. | [SDK] |
| C3 | Events, variables and commands can be added later but not removed, renamed or renumbered. | Their numbers are fixed in the contract before the first beta. | [SDK] |
| C4 | The proxy knows open and closed only. There is no "unknown". | Occupied is open, empty is closed. "Offline" needs a value and events of our own. | [SDK] |
| C5 | Four messages: `OPENED` and `CLOSED` report a change, `STATE_OPENED` and `STATE_CLOSED` a state that goes on. | A change fires programming. The first state after a restart must not, unless it differs from the last one sent. | [SDK]; that `STATE_*` fires nothing is [assumed] |
| C6 | The stock words say "motion". | A person who sits still counts as motion. The manual explains it once. | – |
| C7 | The proxy has its own Invert and Debounce settings. | They are the owner's. The driver cannot see them, and the manual says to leave Invert off. | [SDK], [assumed] for "cannot see" |

## 2. Losing and regaining the state

| # | Case | What the driver should do | Mark |
| --- | --- | --- | --- |
| C8 | Director or the controller restarts | Send nothing until the server has answered. Then compare with the last state sent, which is stored: same → `STATE_*`; different → `OPENED` or `CLOSED`, once. | [Hue] |
| C9 | The driver is updated in place | As C8. Stored values survive. | [Hue] |
| C10 | The child starts before the bridge, or the bridge before the child | The child asks when it is ready. The bridge also tells every child when it has the data. Either order works. | [Hue] |
| C11 | The state is lost by a failure | Keep the last state and turn Online off. A failure must not look like an empty room: it would switch off the lights over someone's head. | the Hue driver's decision |
| C12 | The state ends for good (zone deleted, device forgotten or unbound) | Send `CLOSED` once. It would otherwise show "occupied" for ever. | the Hue driver's decision |
| C13 | A restored project backup holds an old state | As C8: the first answer from the server corrects it. | [assumed] |

## 3. Life in Composer

| # | Case | What the driver should do | Mark |
| --- | --- | --- | --- |
| C14 | Adding devices | `C4:AddDevice` is meant for a user's action, so only a click adds devices, never a new zone by itself. | [SDK] |
| C15 | A device is deleted in Composer | It tells the bridge, which remembers the zone and does not offer it as new again, only under Add. | [Hue] |
| C16 | A device is moved or renamed | Nothing. Names and rooms in Control4 are the owner's. | – |
| C17 | A device is added by hand from Composer's driver list | It waits, says so in Status, and is linked by a click. | [Hue] |
| C18 | Two devices claim the same zone | Neither is served until one is removed. | [Hue] |
| C19 | A zone or sensor is replaced | Re-link the device to the new one, so that its programming stays. Never delete and add again. | [Hue] |

## 4. The controller's network and Lua

| # | Case | What the driver should do | Mark |
| --- | --- | --- | --- |
| C20 | A connection that stays open for weeks | Use a dynamic network connection, not a web transfer: Director runs only four web transfers at a time for all drivers together. | [Hue] |
| C21 | Director's own keep-connection and monitoring | Off. A quiet connection would count as down. The driver has its own checks ([M3](edge-cases-matter-server.md)). | [SDK] |
| C22 | A failed connect may say nothing | A timer of 2 seconds until the connection is open. While the server's container was away, an attempt got no answer, and when it was given up Director reported its end at once or not at all, never late (9 attempts). A connection that works opened in about 5 ms. | [Hue] for refused TLS connections; [controller] |
| C28 | The server's address changes from an address to a name | `SetBindingAddress` is documented for addresses only. To be tried on a controller. | [SDK] |
| C23 | A status report may belong to the previous connection | Count connects, and ignore reports while none is pending. | [Hue] |
| C24 | JSON `null` arrives as an empty table | Check the type of every value. An empty people count must not become 0. | [Hue] |
| C25 | JSON is decoded in one go on Director's thread | Large answers block other drivers for a moment. Decode an event only when it concerns a known sensor, and measure the big first answer. | [assumed] |
| C26 | Large whole numbers lose digits | Do not use the 64-bit values at all. | – |
| C27 | The controller cannot reach the server | On the same home network it can: sensor and zones listed at once. Separate networks are not tested. | [controller] |

## 5. What differs from Hue

- A Hue sensor belongs to one bridge that also speaks for it. Here a failure
  has two places: the connection to the server, and the sensor's own link to
  it. Status has to say which.
- The server already waits almost six minutes before it calls a sensor
  offline ([M13](edge-cases-matter-server.md)). The driver adds no more
  waiting to that. It does wait after losing the server, because a server
  update takes only moments.
- One FP400 is several devices in Control4: the room and up to eight zones.
  When the sensor fails, they all go offline together, but the bridge reports
  it once.
