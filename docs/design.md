# Design contract: the first version

Status: **approved by the maintainer**, 2026-12-25 (#5); D19 to D27, the
presence engine, from 2026-12-28 (#47, #52, #55). A change to a rule changes
this page in the same pull request. The reasons are in the edge cases:
[server](edge-cases-matter-server.md) (M), [sensor](edge-cases-fp400.md) (F, Z,
P, T) and [Control4](edge-cases-control4.md) (C). Where they disagree with this
page, this page wins.

## 1. What it does

An Aqara FP400 presence sensor appears in Control4 as normal motion sensors:
one for the whole room and one for each zone drawn in the Aqara app. It works
over the home network through a
[Matter server](https://github.com/matter-js/matterjs-server) that the owner
runs. No cloud, no Aqara hub, no Home Assistant.

```
FP400 ── Thread ── border router ── Matter server ── WebSocket ── Aqara Matter (bridge driver)
                                                                       │ Control4 binding
                                                       Aqara Presence Sensor: room, zone, zone …
```

## 2. Decided in the review

Q1 to Q3 of the draft became D12 to D14.

## 3. Decided

| # | Decision | Why |
| --- | --- | --- |
| D1 | Two packages: the bridge `aqara_matter.c4z` ("Aqara Matter") and `aqara_presence.c4z` ("Aqara Presence Sensor"). The second serves rooms and zones as two kinds of one driver. | Maintainer: one bridge and a device per room or zone. One driver with two kinds is Hue's way (C1). |
| D2 | The presence device's only proxy is `contactsingle_motionsensor`: occupied is `OPENED`, empty is `CLOSED`. **It can never change** (C2). | Stock icon, programming, Locks & Sensors and history without any binding by hand. |
| D3 | Zones are drawn in the Aqara app. The driver never writes to the sensor. The one exception is the request for positions (D13), which changes no setting. | Maintainer. One place for each setting. |
| D4 | The people count is passed on as reported, without smoothing, until a 1.0 beta has been used in a real room. The one exception is D17. | Maintainer. |
| D5 | A device is added, re-linked or forgotten only by a click. | C14, C19. |
| D6 | A sensor's identity is its serial number, a zone's is the serial number and the zone number. Node and endpoint numbers are looked up afresh. A zone number is given again after a zone is deleted, so it counts only until the zone is given up (60 s, §5.5). | M20, M21, Z1, Z6. |
| D7 | Only states change the contact. Events never do, and events are never made from states. | M16, F13, F14. |
| D8 | One clock per sensor. It starts when the server is lost or says that the sensor is not available, and stops only when the server calls the sensor available. A sensor is offline after 60 s in which the server says so, or after 5 minutes in all. | A restarted server lists a sensor as not available until it has answered. "At once" would fire Offline each time ([simulation](simulation.md) §3). The 5 minutes are the Hue driver's. |
| D9 | The server is found by the address the owner enters. No search. | M8. |
| D10 | Lowest OS: 3.3.0. | The same as the author's other drivers. Nothing here needs more. |
| D11 | Tests are GPU first: rules are simulated before their code is written, as far as a GPU can test them. | Maintainer. What is worth it and what is not: [`simulation.md`](simulation.md). |
| D12 | When the sensor or the server cannot be reached, a device **keeps its last state**, turns Online off and fires Offline. It never reports "empty" because of a failure. | Maintainer (was Q1). Lights may stay on in an empty room until the sensor is back; the other way they go off over someone's head ([simulated](simulation.md)). |
| D13 | Programming by where people are uses the zones first. Positions are available to Control4 programming as well: commands, variables and an event on the room's device (§5.6). | Maintainer (was Q2). The sensor has mains power, so asking often costs no battery. |
| D14 | **Speed first.** The driver adds no delay to anything the sensor reports while it is connected: no smoothing, no holding back, no polling. "Occupied" is never delayed by any setting. The only waiting time is Empty Delay, for "empty" alone, and it is 0 until the owner sets it (§5.7). | Maintainer: automations as close to real time as the technology allows (settles Q3). |
| D15 | The bridge's icon is a low-poly square Aqara hub like the figures of the author's other drivers, with the real Matter mark on its top. The sensor's is the FP400, softly shaded, with its light lit blue (§5.8, #35). | Maintainer. He knows that the mark is a trademark of the Connectivity Standards Alliance and takes that risk. The manuals name the owner of the mark and say that the project is not affiliated with it. |
| D16 | **No borders of its own.** The driver is for anybody's home: it knows no lines, areas or rules that belong to one house. It hands on the zones, the other signals and the positions; the rest is programming (#31). | Maintainer. Zones are drawn in the Aqara app (D3); whoever needs a finer border compares the position variables (§5.6). |
| D17 | **Keep Still People: off by default.** After 300 s in an interference area the sensor drops a position from the count. That is right for a fan and wrong for a person, and the driver cannot tell which it was (F19, #38). Set to On, the driver keeps it in the people count until the sensor finds it again or the place is empty (§5.9, #34). Nothing is delayed, and the contact is not touched. | Maintainer: with the fan off, nobody asleep vanished from the count (#38). |
| D18 | **How long something has lasted is a condition with the time in the line,** answered at the moment a script asks (#40). It starts nothing and waits for nothing, so D14 holds. First: Dark For. | Maintainer (#33). In Composer the same takes two variables, a repeating timer and two event blocks. |
| D19 | **A presence engine in the bridge, in shadow first.** From the positions it works out who is up in the room and who is behind a door (§5.10). Off by default. In Shadow it writes what it would report to the log and to one property, and changes no variable, event or contact. | Maintainer (#47). Zones and the people count cannot say who got out of bed, and they lose a person behind a door (#33). |
| D20 | **The engine's rules hold with two or more people in the room.** Every dot is judged on its own, doors count bodies in and out, and no rule reads the people count of a bed. | Maintainer (#47). Two people in a bed are often one dot to the sensor. |
| D21 | **The engine's margins are worked out by rule** from the zones the owner gave a role: the ring around a bed, the floor in front of a door. The same rule serves every room, so this is no border of one house (D16), and the owner draws nothing but zones (D3). | On two days of recording the rule gave the same signals as margins drawn by hand. The other way is four more zones to draw in every room. |
| D22 | **`tools/presence_ref.py` is the engine's contract in code.** The Lua engine gives the same signals and counts on every step of the test vectors that file writes. A rule changes there first. | D11. The simulator runs that very file on its scenes, and the Lua engine matches it on every step of two recorded days. |
| D23 | **The engine tells a person from a pet by the radar points of a walking dot.** It uses neither the sensor's target type nor AI person detection, so it works with that switched on or off. Nothing is a person at first sight, not even at a door somebody is counted behind. | With it on, the sensor called a person who left the bed interference; with it off, a pet is a person (`presence-engine.md` E1, E18). |
| D24 | **The engine's signals hold rather than dip, and a dot nobody stands behind lets go.** "Somebody is up" ends 60 s after the last walker, 3 min while somebody is counted behind a door. A dot that a reading shows outside a rest zone 2 min after its last sign of life, or in a room door's zone 10 s after it last moved, is ended as if the sensor had dropped it. | In two recorded days the signal dipped 36 times with a 20 s hold, 7 times with these; the sensor left a dot on an empty floor for two hours (`presence-engine.md` §4.6, §4.7). |
| D25 | **Nobody before it has come away, and a dot that runs on one spot is a thing.** A dot first seen outside a rest zone counts for nothing until it is 50 cm from there; a room door's own zone still lights for it. A dot that stays on one spot without a pause, 300 new samples of 40 points or more, is ended and counted nowhere; who leaves its spot is a new dot. | A humidifier on wheels held "somebody is up" for 35 minutes (`presence-engine.md` E21); the sensor's own interference zone hides whoever stands in it. |
| D26 | **A reading is timed by the sensor, and every reading is looked at.** A dot is timed by the difference of the sensor's own stamps; a reading's arrival decides only which step sees it. Of readings that arrive together, the rules look at each before the next counts. | Maintainer (#52): a busy controller must not change a verdict. One reading in 42 came up to 0.6 s late (P13); what that changed is in `presence-engine.md` E22 and §6.3. |
| D27 | **In On the engine's signals go to programming.** The room's device says whether somebody is up; the device of a door's zone, whether the door is in use and how many people are behind it (§5.3, §5.4). The engine, its log and Engine State are as in Shadow. A signal is off whenever no engine speaks for its device, and one that was on ends with its event. | Maintainer (#55), while the engine is still being measured (`presence-engine.md` §6). No signal is named for one house (D16). |

## 4. The bridge: Aqara Matter

### 4.1 Properties

| Property | Kind | Notes |
| --- | --- | --- |
| Driver Version | read-only | |
| Status | read-only | One sentence, §4.4 |
| Server Address | text, empty | Address or host name |
| Server Port | number, 5580 | |
| Server Version | read-only | "1.6.2 (schema 15)" |
| Sensors | read-only | "1 sensor, 3 zones; 1 new zone" |
| Attention | read-only | What the owner should look at, §4.5 |
| Last Action | read-only | The result of the last click |
| Debug Mode | Off, On | |

### 4.2 Actions

- **Add Sensor:** pick a sensor and a Control4 room. Adds the room's device
  and one for each zone, in that room. What exists already is left alone, so
  the same action adds zones drawn later.
  The devices are called "Presence", "Zone 2 Presence", or "Bed Presence" for
  a zone the app calls a bed.
- **Add One Zone:** pick a zone and a room, for a sensor that sees two rooms.
- **Re-link Device:** pick a device and the room or zone it should follow. Its
  programming, Empty Delay and Keep Still People stay (C19). A place another
  device follows is refused, and a room's device follows only a room, a zone's
  only a zone: the two offer different conditions.
- **Forget Device:** the driver lets go of it. The owner deletes it in
  Composer.
- **Log Positions (60 s):** writes them to the log, to check mounting and
  zones.
- **Log Diagnostics:** the server's version, each sensor's values and the
  connection's counters. Serial numbers, names and addresses are left out, so
  that the text can go into an issue.

### 4.3 The connection

One dynamic network connection (binding 6001, plain TCP), with Director's own
reconnecting and monitoring switched off (C20, C21).

1. Connect. Not open within **2 s**, or no first message within **10 s** of
   opening, is a failure (M5, C22).
2. Ask for the WebSocket. Anything but a proper 101 answer: "not a Matter
   server" (M6).
3. Read `server_info`. The driver is written for schema 15 and refuses a
   server whose lowest supported schema is above that, or whose schema is
   below 11 (M7).
4. Send `start_listening`. The answer is compared with what the devices show
   (M10, M11). From here on events are followed. No answer within **30 s** is a
   failure too: a server may accept a connection and never answer.

| Rule | Value |
| --- | --- |
| Pings from the server | answered at once |
| Nothing received at all | after 40 s a ping of our own, 15 s later the connection is given up (M3) |
| Delay before the next try | 0.1 s, doubling to 5 s; back to 0.1 s after a complete answer to `start_listening` |
| The driver ends a connection itself | the next try waits until Director reports the end, at most 1 s: a late report must not end the new connection (C23). The end of one that never opened is reported at once or not at all, so nothing waits for it (C22) |
| Largest message | 8 MB; above that the connection is dropped and Status says so |
| Status shows an outage | after 60 s |
| Devices go offline | after 300 s without a complete answer to `start_listening`; being connected is not enough (D8) |
| A sensor's zone list (P9) | read from the sensor itself (`read_attribute`) after every complete answer to `start_listening` and whenever the sensor's endpoints or the list change; again with the next round of §5.6 while a zone that is offered is missing from it. The server's copy can be days old (Z9, M24). The answer counts until the server reports a change of the list. Nothing is written (D3) |

A frame is put together from any split. Frames in several parts are accepted
although the server sends none today. 64-bit numbers are never used (C26).
Values are checked for their type, because an empty value arrives as an empty
table (C24).

### 4.4 Status texts

"Enter the Matter server's address", "Connecting", "Connected; 1 sensor",
"Connected; no Aqara presence sensor",
"Matter server not answering since 14:02", "Not a Matter server at that
address", "Matter server too old: schema 9, needs 11", "The Matter server sent more than
the driver can take".

### 4.5 Attention

- A sensor is offline, since when.
- All sensors are offline while the server answers: check the server's way
  into the Thread network (T3).
- A zone has no device yet (Z7).
- A zone is drawn in the app but not offered over Matter (Z3).
- A zone was deleted in the app (Z5), or its number now belongs to a zone of
  another type (Z6).
- Two devices claim the same zone (C18).

Something is mentioned once it has lasted a minute, so a restart of the server
is not.

## 5. The device: Aqara Presence Sensor

### 5.1 `driver.xml`

- Proxy `contactsingle_motionsensor` on 5001 (type 2, class `CONTACT_SENSOR`),
  its own icon (§5.8), Composer category Sensors, no capabilities.
- Connection 1: consumer, class `AQARA_MATTER`, "Aqara Matter". The bridge has
  the provider with the same number and class.

### 5.2 Properties

| Property | Room | Zone | Notes |
| --- | --- | --- | --- |
| Driver Version, Status, Online | yes | yes | |
| Kind | yes | yes | "Room" or "Zone 2 (bed)" |
| Occupied | yes | yes | "Yes since 14:02" |
| People Count | yes | yes | "2", "2 (1 lying still)" or "Off in the Aqara app" |
| Keep Still People | yes | yes | Off (default): the count as the sensor gives it. On: §5.9 |
| Activity | yes | – | "Moving", "Still", "Unknown" |
| Light Level | yes | – | "123 lux" |
| Dark | yes | – | "Yes since 22:41", "No" (§5.5) |
| Dark Below (lux) | yes | – | 3 (default), 1 to 1000 |
| Absence Confirmation | yes | yes | The app's waiting time, "10 s" |
| Mounting | yes | – | Status and tilt |
| Empty Delay (s) | yes | yes | 0 (default) to 3600, §5.7 |
| Track Positions | yes | – | Off (default), On: all the time (§5.6) |
| Positions | yes | – | "2 people: 332, 97; 221, 280", or "Not tracking" |
| Presence Engine | yes | – | Off (default), Shadow, On: §5.10 |
| Sensor Position (cm) | yes | – | where the sensor sits on its grid: "0, 0" (default), in a corner "-400, 0" or "400, 0" |
| Engine State | yes | – | "Up: yes. Zone 4: in use, 1 person. Zone 5: off", or why it does not run |
| Zone Role | – | yes | None (default), Rest, Path Door, Room Door: §5.10 |
| Model, Firmware | yes | yes | |
| Last Action, Debug Mode | yes | yes | |

Rows that do not apply are hidden. A row comes with the stage that fills it.

### 5.3 Variables

Created in this order. The numbers stay for ever (C3).

| # | Name | Type | Notes |
| --- | --- | --- | --- |
| 1 | Online | BOOL | |
| 2 | People Count | INT | as the sensor gives it, or with those who are kept (§5.9); −1 while the sensor gives none (F10) |
| 3 | Light Level | INT | lux; room only |
| 4 | Moving | BOOL | room only |
| 5 | Somebody Up | BOOL | room only; the engine in On (§5.10) |
| 6 | Door In Use | BOOL | a zone with a door's role; the engine in On |
| 7 | People Behind Door | INT | that zone; 0 when no engine says |
| 8 | Tracking Positions | BOOL | room only; positions are being asked for |
| 9 | People Tracked | INT | room only; −1 without a current reading |
| 10 | Positions | STRING | room only; "332,97;221,280", nearest first |
| 11 to 18 | Person 1 X, Person 1 Y, … Person 4 Y | INT | room only; centimetres, Person 1 is the nearest to the sensor; −9999 when there is none |

While a device is offline its variables keep their last value.

### 5.4 Events

The proxy brings "senses motion" (occupied) and "stops sensing motion"
(empty). These are added. The numbers stay for ever.

| Id | Name | Kind | Fires |
| --- | --- | --- | --- |
| 1 | Entered | both | the first person came in (F12) |
| 2 | Left | both | the last person went; the room is not confirmed empty yet (F13) |
| 3 | People Count Changed | both | |
| 4 | Light Level Changed | room | moved by at least 2 lux since the last time; by at least 10 lux and 10 % while the device's room watches a video source (§5.5) |
| 5 | Started Moving | room | |
| 6 | Became Still | room | |
| 7 | Approached | both | |
| 8 | Moved Away | both | |
| 9 | Entered From Left | room | with left-right monitoring; Entered fires too (F15) |
| 10 | Entered From Right | room | |
| 11 | Left To Left | room | with left-right monitoring; Left fires too |
| 12 | Left To Right | room | |
| 13 | Offline | both | |
| 14 | Online | both | |
| 15 | Positions Updated | room | a new reading, about three a second while people move (§5.6) |
| 16 | Somebody Is Up | room | the engine in On (§5.10) |
| 17 | Nobody Is Up | room | that signal ends |
| 18 | Door In Use | zone | the engine in On; a door's zone |
| 19 | Door Free | zone | that signal ends |

Conditionals: Online (0), Moving (1), People Count (2), Light Level (3), Dark For
(4), later Tracking Positions and People Tracked. The numbers stay for ever.
Composer can compare the other variables as they are. Dark For reads "Room
A->Presence Dark For >= 60 s", 0 to 86400.

### 5.5 Behaviour

- **First state after a start.** Nothing goes to the proxy until the server's
  value is known. The same as the last one sent: `STATE_OPENED` or
  `STATE_CLOSED`, which fires nothing. Different: `OPENED` or `CLOSED`, once
  (C5, C8). While Empty Delay holds "empty" back, it is `STATE_OPENED`.
- **Later** only a real change is sent.
- **A value counts only while the server calls the sensor available** (M12).
  After a restart the server lists old values: this rule is what keeps it from
  clearing an occupied room.
- **Failure** (offline by the clock of D8): the contact and
  the values stay, Online turns off, Offline fires once, and Status says since
  when and which of the two is missing (D12, C11). The bridge says it once for
  all of a sensor's devices.
- **Recovery:** Online turns on, Online fires once, and a changed state goes
  out as a change. Online is stored like the last state, so a restart of the
  controller fires neither Online nor Offline by itself.
- **Deliberate end** (zone deleted for more than 60 s, counted only while the
  server and the sensor can be reached; device forgotten or unbound): `CLOSED` once if it was open, Online
  off, Status says why (C12, Z5). A zone that comes back within the 60 s goes
  on as if nothing had happened. Later, a zone with that number is a new zone
  (Z6): it is offered in Attention, and Re-link Device connects it.
- **Sensor events** are passed on when they arrive live. An event more than
  10 s late, judged by the sensor's own time stamps, is logged and fires
  nothing (M17). A stamp counts from the sensor's start, so the bridge keeps the
  moment of that start: taken from each live event, set anew from the sensor's
  running time after it has restarted, and stored with its restart count.
  While the moment is not known, events in the first 60 s after the sensor came
  back fire nothing. Two late ones that agree within 1 s, more than 3 s apart,
  are live: the controller's clock was set. `aqara/stamps.lua`, simulation G4.
  Missed events are not made up.
- **People, light and activity:** the variable changes first, then the event
  fires. The first value a new device hears fires nothing. While counting is off
  or a value is missing, its variable is -1 (Moving: 0) and no comparison of it
  is true. "Unknown" between two activities is no news. A zone's device has the
  room's variables and events too, since both are one driver; they stay unused.
- **Light while a film runs.** A picture changes the light in the room
  [sensor], so Light Level Changed takes a larger step while the room has a video source on. That is
  so when the room's variables CURRENT_SELECTED_DEVICE (1000) and
  CURRENT_VIDEO_DEVICE (1002) name the same device, not 0. [controller] The room is
  the one the device is in. Not known counts as off. The Light Level variable
  follows every change either way.
- **Dark For** (D18): the seconds since the light level went below Dark Below, on
  the room's device. Brighter is 0 seconds. The moment is taken from every value of
  the sensor, also while a film runs, and stored: after a restart, and after the
  sensor was away, it stands if the next value is still dark. A light level that is
  not known ends it, and no comparison is true then. A new Dark Below keeps the
  moment if it is dark by both. If the controller's clock was set back behind the
  moment, it counts from then on. Lights that reach the sensor end it as daylight
  does. (#40)
- **Test Programming** (action): sends the opposite of the current state and
  puts the real one back after 30 s.

### 5.6 Positions

X and Y in centimetres, seen from the sensor (P4 of
[`edge-cases-fp400.md`](edge-cases-fp400.md)). Room device only.

| Command | What it does |
| --- | --- |
| Get Positions | one reading: the variables change, then Positions Updated fires. No answer within 5 s: People Tracked turns −1 and nothing fires |
| Track Positions | for a time in seconds, 1 to 3600 |
| Stop Tracking Positions | the driver stops asking; tracking ends by itself within two minutes, and what still arrives is ignored |

- **Track Positions On** asks for 120 seconds and asks again every 60, so
  tracking comes back by itself when the Aqara app has ended it (P2). Each
  request also brings a reading, even when nobody moves. The setting is kept
  over restarts.
- All variables of a reading are set before Positions Updated fires. Every
  reading is passed on at once. If Director falls behind, only the newest one
  counts. What this costs the controller is measured in stage 5.
- "Someone is between X 100 and 200 and Y 50 and 150" is four comparisons on
  the variables of a person. A Control4 condition holds one value only, so there
  is no single condition for an area. For areas, zones are the better tool.
- **Person 1 is a place in the list, not a person** (P7). Reflections can add
  people who are not there. Nothing is filtered in the first version.
- Positions never change the contact or a zone. The people count uses them only
  for §5.9.

### 5.7 Speed

Measured from the moment a position crosses the edge of a zone until the
server has told its clients (F18):

| | Fastest signal | Time | The contact |
| --- | --- | --- | --- |
| Somebody arrives | contact opens, Entered | 0.1 s | the same |
| Somebody leaves | Left, People Count | 0.1 s | closes after the sensor's own waiting time: 7 to 12 s with 10 s set |

- The driver's own share, from the message to Director's event, should stay
  under 50 ms on the controller. Log Diagnostics shows it.
- The manual tells the owner which signal is the fastest, and which settings of
  the Aqara app cost time (F18).
- **Empty Delay** is for rooms where lights should stay on longer. It holds back
  only the contact's change to empty. Entered, Left, the people count, positions
  and "occupied" are not touched. Somebody coming back cancels it. If it runs
  out while there is any doubt, "empty" waits: the server cannot be reached, our
  ping is unanswered, the sensor is not available or the zone is missing. The
  next good answer decides (D12). A deleted zone is not given up during an
  unanswered ping either.

### 5.8 Icons

Composer shows a driver's icon at 16 px in the project tree and at 32 px in the
list. Both drivers bring a pair of their own under `www/images/`, drawn by
`tools/make_icons.py` for exactly these sizes and committed.

| Driver | Icon |
| --- | --- |
| Aqara Matter | a square hub with round corners, seen from the front and above: dark top, glossy black band, warm grey base. The Matter mark lies on its top, large and light (D15) |
| Aqara Presence Sensor | the FP400 as it hangs on a wall: a round white puck turned a little to the side, the small badge on the front, the darker base behind it, and at the top the window of its light, lit |

- **The hub's look** is that of the author's projector and receiver drivers: few
  flat facets in one colour each, mirrored left and right, a soft light from the
  upper left; no gradient, grain, gloss or shadow.
- **The sensor's look** is smooth, not faceted (#35). Its light shines by itself: a nearly white core, cyan to
  violet towards its edge, and a blue glow on the white around it. It is always
  lit; it does not show whether somebody is there (see below).
- Each size is drawn on its own, never scaled. The models are numbers in the
  tool; no picture is traced.
- The sensor's pair is on the driver and on its proxy, so the device in the tree
  has it too. In Control4's apps the proxy decides: the stock motion sensor.
- **A device made before its driver had an icon of its own keeps the stock one**
  (seen in Composer). An update does not change that; only a
  device added again gets the new icon.
- **Occupied and empty have no picture of ours.** Composer's List View draws a
  sensor's state from the stock file of the proxy (D2), a person or an empty
  panel, and ignores the `<states>` of our `driver.xml`, also on a device
  added afterwards (seen in Composer, #27, #29). They stay the stock ones. The
  tree shows our icon whatever the state.
- No name or lettering of Aqara is in the picture.

### 5.9 People who lie still

The sensor drops a position after 300 s in an interference area drawn in the
Aqara app (F19). Where a person lies in such an area that is wrong, and the
sensor cannot be told to keep them; with Keep Still People On the bridge does. It
is Off by default, because what the area drops is more often a fan (D17). `aqara/still.lua`:

- While a device with Keep Still People On follows a sensor that can be reached,
  the bridge asks for positions as in §5.6: for 120 s, again every 60 s.
- **Kept:** a position says "dropped" (hundreds digit 3 of its tracking
  state) and the count falls within 2 s. That person stays counted, in the zone
  and in the room.
- **Found again:** a new position turns up within 1.5 m, and the count rises
  within 5 s: they are the sensor's again. If the new position is in another
  zone, they are taken out of the old one at once. With several to choose from
  it is the nearest. One that went without a reason, as when the app saves its
  settings, is remembered for 10 minutes for this choice only and not counted.
- **Given up:** the zone or the room turns empty, the zone is deleted, the server
  or the sensor was out of reach, or no positions came for 3 minutes. Then the
  sensor's count alone is true, in the zone and in the room: too few for a while
  is better than too many for good.
- Everybody else who goes is gone at once. Nothing waits, so D14 holds.
- **Limits.** Somebody kept who is first seen again more than 1.5 m away stays
  counted in the old zone until it is empty. The sensor may find one person and
  the driver take them for another. With AI person detection off a pet is a
  person to the sensor. A fan that was counted and is dropped by the area made
  for it is kept too.
- **Better than any rule:** no interference area where somebody lies or sits. The
  manual says so.

### 5.10 The presence engine (experimental)

What it answers, its rules and their numbers, and what was measured:
[`presence-engine.md`](presence-engine.md). `aqara/engine.lua` is the rules,
`aqara/shadow.lua` runs one engine for each sensor.

- **Setup.** Each zone's device gets a Zone Role: Rest for a bed or a sofa,
  drawn over all of it; Path Door for the floor in front of a door people walk
  to at night; Room Door for the door of a small room such as a closet. The
  room's device gets Presence Engine: Shadow or On, and the sensor's place on
  its grid.
  Nothing is written to the sensor (D3).
- **It runs** while Presence Engine is Shadow or On and Sensor Position is a place on
  the grid (X -400 to 400, Y 0 to 1000; Engine State says so otherwise), with
  whatever roles there are. The bridge then asks for positions as in §5.6 and
  takes each zone's squares from the sensor's zone list (P9, read as in
  §4.3); a zone with a role whose squares it does not get is named in Engine
  State and left out. When a role,
  the squares of a zone with a role or the sensor's place change, it starts
  again with nobody counted. A role belongs to the device: it follows a
  re-link, and the role of a device whose zone was deleted counts for nothing.
- **Signals:** somebody is up, for the room; for each door, in use (lit, in
  `presence-engine.md`), and how many people and unknown bodies are counted
  behind it.
- **Time.** A reading is timed by the sensor, and every reading is looked at
  (D26, `presence-engine.md` §4.8). The rules run in steps
  of 0.25 s, driven by a timer that runs only while a signal is on, somebody is
  counted or a reading has not been looked at; an idle engine costs nothing.
  The engine adds up to 0.25 s to what it reports and nothing to the sensor's
  own signals (D14). A step runs a millisecond after it is due, so that a
  reading of that millisecond counts first, as in the reference. The engine's
  time never runs backwards, and a step that comes over a minute late
  counts as one step: nobody is
  forgotten for it.
- **Shadow.** Every change of a signal or a count goes to the log with what
  caused it, and so does every dot the engine ends itself; Engine
  State shows where things stand. In Shadow no variable, event,
  condition or contact knows about it (D19). With Debug Mode on, the log
  also names each reading the engine is given: the event's number, the
  engine's time and the sensor's stamp, so that the reference can be run on
  what this controller saw (#52).
- **On** (D27). The same, and programming hears the signals: Somebody Up on
  the room's device, Door In Use and People Behind Door on a door zone's, each
  signal with two events. The variable first, then the event, in
  the step of the change and before the log (D14); a count has no event.
  Changing between Shadow and On restarts nothing. A
  signal is off whenever no engine in On speaks for its device (Off, Shadow,
  no door's role, an engine that started again or stopped on an error, a
  device that has ended), and one that was on ends with its event, once: what
  it started can end. A device stores what it told Control4: its own restart
  fires nothing, and the first word it hears of a signal is no news.
- **Failure.** Silence means nothing: a sensor with nobody moving sends nothing.
  While a sensor is out of reach the signals and counts stay (D12); once it
  counts as offline (D8) its dots are dropped without being counted anywhere.
  After a restart of the bridge the engine starts with nobody counted, and
  Engine State says "Waiting for the sensor" until it has one. An
  error inside the engine stops that sensor's engine, Engine State and the log
  say so once, and the sensor's own signals go on: they are told first, behind a
  barrier. A changed setting starts it again.
- **Limits:** [`presence-engine.md`](presence-engine.md) §3 and §8. Two people
  the sensor shows as one dot are one person to the engine.

## 6. Between the bridge and a device

Through `C4:SendToDevice` with text values. Every message carries `key`.

| Message | Direction | Content |
| --- | --- | --- |
| `AQARA_HELLO` | device → bridge | device id, key if known, its settings (Empty Delay, Keep Still People, Presence Engine, Sensor Position, Zone Role). At each start, when bound, when one is changed, and when the bridge names others (twice at most) |
| `AQARA_CONFIGURE` | bridge → device | after a re-link the key it had before; zone number and type, model, firmware, the settings the bridge has kept |
| `AQARA_STATE` | bridge → device | the whole state: occupied, online; offline since when and why (server, sensor, or not on the server); or the deliberate end and why; people, lux, activity, absence time, mounting |
| `AQARA_EVENT` | bridge → device | the number of one of the sensor's events (§5.4) |
| `AQARA_TRACK` | device → bridge | once, for a time, always, or stop |
| `AQARA_POSITIONS` | bridge → device | a reading |
| `AQARA_ENGINE` | bridge → device | the room's device: the text of Engine State, whether somebody is up; a zone's: whether its door is in use, the people behind it; off unless the engine runs in On (§5.10). At each change, after a hello and at the bridge's start |
| `AQARA_FORGOTTEN` | bridge → device | the device has no room or zone |
| `AQARA_GOODBYE` | device → bridge | removed from the project |
| `AQARA_TOLD` | device → bridge | milliseconds from the server's message to Director's event (§5.7) |

A device ignores a message with another key, unless it names the device's own as
the one before. A device that was not running at the re-link says hello with its
old key and is told then.

- **A message to a driver that is not running is lost**, and the bridge and its
  devices start in any order. So `AQARA_STATE` is always complete, and hearing
  it twice changes nothing. The bridge sends it after its own start, after every
  `AQARA_HELLO` and after adding, as soon as the server's word is known, never
  before.
- **The bridge decides what is true** (`presence.lua`), **the device decides what
  is news.** It stores what it told Control4 last.
- **Unbound:** the binding can be invisible for a while after a restart of
  Director, so a device looks for 60 s before it takes itself for unbound. A
  real unbinding counts at once.
- **"Exists already"** counts only devices that are still bound to the bridge: the
  goodbye of one that was deleted while the bridge was not running is lost.

## 7. Code

| File | Job |
| --- | --- |
| `src/common/` | log, dispatch, numbers, the development loop; as they are. `driver.lua`: what both drivers do the same way |
| `src/aqara_matter/aqara/frames.lua` | WebSocket handshake and frames, both ways. Pure |
| `src/aqara_matter/aqara/net.lua` | Director's network connection, as the client wants it |
| `src/aqara_matter/aqara/client.lua` | the connection of §4.3: timers, reconnecting, requests and answers |
| `src/aqara_matter/aqara/model.lua` | from the server's nodes to sensors, zones and values. Pure |
| `src/aqara_matter/aqara/presence.lua` | one device's rules of §5.5 and §5.7: last state, Online, Offline, Empty Delay, giving a zone up. No Control4 calls |
| `src/aqara_matter/aqara/stamps.lua` | whether a sensor's event is live or an old one (§5.5). No Control4 calls |
| `src/aqara_matter/aqara/still.lua` | who lies still and stays counted (§5.9). No Control4 calls |
| `src/aqara_matter/aqara/engine.lua` | the presence engine's rules (§5.10), equal to `tools/presence_ref.py` on every step of `tests/fixtures/presence_vectors.jsonl`. Pure |
| `src/aqara_matter/aqara/shadow.lua` | one engine for each sensor: its zones and roles, its steps, what it logs and shows (§5.10). No Control4 calls |
| `src/aqara_matter/aqara/registry.lua` | which device follows which key, stored; what each is told. No Control4 calls |
| `src/aqara_matter/aqara/adding.lua` | Add Sensor, Add One Zone and Re-link Device: the lists, the devices one after the other |
| `src/aqara_matter/aqara/bridge.lua` | Status, Sensors, Attention, diagnostics; tells the registry what the server says |
| `src/aqara_matter/driver.lua` | properties and actions |
| `src/aqara_presence/driver.lua` | §5 |

Anything taken from the Hue driver is adapted and named in the file's head.
Control4's own library code and documentation are never copied.

## 8. Stages

Each is one issue and one pull request, tested before the next starts.

| Stage | Content | Shown by |
| --- | --- | --- |
| 0 | linksim (G1) as a proper tool, with recorded histories | each deliberate mistake is caught |
| 1 | frames, client, model | the recorded histories, framefuzz (G2), unit tests, and a run against the server with a virtual sensor |
| 2 | the bridge connects and lists sensors and zones | the controller reaches the real server (C27), survives its restart and an unplugged cable; how long the FP400 takes to be available again is measured |
| 3 | the presence device, adding, occupied and Online | the recorded histories, zonesim (G3) for adding and first values; walking in and out; the driver's own delay (§5.7); restart of the controller without a false event |
| 4 | people count, light, activity, events | late events in stampsim (G4); the Aqara app and Composer side by side |
| 5 | positions (§5.6) | a day of tracking without a gap or a slower sensor (P6); the Aqara app opened in between |
| 6 | re-link, forget, deleted zones, Attention, diagnostics, Test Programming | zonesim (G3) in full; the checks of [`edge-cases-fp400.md`](edge-cases-fp400.md) §8 |
| 7 | the manual in Composer, then the first beta | installed in the house |
| 8 | the presence engine in shadow (§5.10, #47) | the test vectors; two days of recording through the Lua engine; days in the house beside the reference |
| 9 | the engine's signals in programming (D27, #55) | the reference's scenes through both drivers; nights in the house |

The maintainer had the first beta cut on 2026-12-26, before stages 5 and 6 (#15).
They come in later betas; until then the notes name what is missing.

G1 to G4 are described in [`simulation.md`](simulation.md). At most two rounds
of simulation per stage; then the driver goes on.

## 9. Not in the first version

Posture and falls (the sensor does not offer them), drawing zones from
Control4, areas drawn anywhere but in the Aqara app (D16, for good; the
engine's margins follow from the zones by rule, D21),
visitor statistics, smoothing of the people count beyond D17, history entries of our own, warnings when the sensor is moved, and Aqara devices other than the
FP400. Another Aqara presence sensor over Matter may work for its room; that is
not promised.

## 10. Still unknown

- Whether a zone always keeps its number when it is resized (Z4). It did when
  two zones were resized and one shortened (firmware 1.2.0.6, 2026-12-25). If it
  ever does not, D6 needs another answer.
- Whether the sensor stands being asked for positions all day (P6), and what
  that does to the Thread network.
- Whether a short restart of the only border router is noticed (T2).
- Which attribute tells where the sensor sits on its grid, how the sensor shows
  two people side by side, and how often it misses somebody walking out of a
  door ([`presence-engine.md`](presence-engine.md) §8).
