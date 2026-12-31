# Edge cases: the FP400, its zones and Thread

What the sensor itself does that a Control4 programmer would not expect, and
what the driver should make of it. Written 2026-12-25 for
[#4](https://github.com/corytron/c4-aqara-matter-driver/issues/4). The
decisions are in [`design.md`](design.md); where the two disagree,
`design.md` wins.

Marks: **[sensor]**, **[lab]**, **[server code]**, **[reported]** and
**[assumed]** as in
[`edge-cases-matter-server.md`](edge-cases-matter-server.md); **[manual]** is
Aqara's user manual for the FP400 and **[guide]** its Matter pairing guide,
both paraphrased.

All sensor facts are from one FP400 with firmware 1.2.0.6, paired over Thread
without an Aqara hub, watched for about 45 minutes with people in the room.

## 1. What it offers over Matter

| Value | Whole room | Each zone | Notes |
| --- | --- | --- | --- |
| Occupied | yes | yes | The standard occupancy value |
| People | yes | yes | Aqara's own value. It may be empty when counting is off |
| Light level | yes | no | Logarithmic: lux = 10^((value − 1) / 10000). Steps of about 2 lux. A film on a projector moved it between 7 and 14 lux every few seconds [sensor] |
| Activity: active or still | yes | **no** | Aqara's own value |
| Enter and leave, approach and depart | yes | yes | Events, not states |
| Zone type (bed, desk, sofa and so on) | – | yes | The zone's **name is not sent** |
| Positions of people | on request | on request | See P1 to P3 |
| Mounting status and tilt | yes | – | Changes when the sensor is moved |

[sensor]; the meaning of the numbers [server code]. Aqara's guide lists the
people count among the things it does not offer to other platforms [guide], so
a firmware update could remove it. The driver must work without it.

The current firmware does not offer posture (sitting, lying) or fall detection
over Matter: those values are missing on the sensor, although the server knows
them [sensor].

## 2. Presence

| # | Case | What happens | What the driver should do |
| --- | --- | --- | --- |
| F1 | Someone leaves | The people count fell to 0 at once, and occupancy cleared 9.8 seconds later: the sensor's own waiting time. [sensor] | Occupancy is the state to program on. The count is extra. |
| F2 | The waiting time | Room: 10 to 300 seconds, default 10. Zone: 0 to 300 seconds, default 1; this zone had 10. [sensor] It is the Absence Confirmation Period in the Aqara app. [guide] | One setting in one place: the app. The driver shows it. |
| F3 | The room says empty while a zone says occupied | Possible when the room's waiting time is shorter than the zone's. [manual] | Report both as they are. The manual advises equal times. |
| F4 | Someone sleeps or sits very still | The sensor sees breathing, but can miss a person in deep sleep, far away or at the edge. [manual] | Nothing in the driver. The manual advises a longer waiting time for a bed, and against switching things off on one "empty" at night. |
| F5 | A fan, curtain or mirror | Can look like a person, or keep a room occupied. [manual] | Nothing in the driver. The app marks such areas. |
| F6 | The person is detected late | With AI person detection on, a new target takes 2 to 3 seconds to confirm. [manual] | Mention it. An "enter" event can come earlier than "occupied" then. |
| F7 | The whole room clears | With a waiting time of 10 seconds: twice 10 and 12 seconds after the last person left. In another room, with a doorway marked as entry and exit in the app, six times within 0 to 8 seconds of the last position, also away from the marked doorway. Once it was occupied again 6 seconds later. [sensor] The manual says that marked exits clear faster. | The app's waiting time is not a least time. Do not rely on it to keep lights on. |

## 3. People count and activity

| # | Case | What happens | What the driver should do |
| --- | --- | --- | --- |
| F8 | The count is wrong | Aqara calls a deviation of 1 to 3 people normal with several people present. [manual] With two people in the room it moved between 2 and 3 seven times in 17 minutes. [sensor] | Pass it on as it is (decided). The manual says to compare with "more than", not with an exact number. |
| F9 | The count changes briefly | 2, 1 and 2 within 10 seconds in a zone. [sensor] | As F8. Smoothing waits for real use of a 1.0 beta. |
| F10 | Counting is switched off in the app | The sensor has a setting that says so, and the server lists it. The count may then be empty or missing. [assumed; it may be empty by its definition, server code] | Show "Off in the Aqara app". Never show 0. |
| F11 | Activity flips often | About 58 changes in 45 minutes. [sensor] It turns active above about 50 cm of movement. [manual] | A state and two events. The manual warns that they fire often. |

## 4. Enter and leave

The manual gives the rule, and it is not what the words suggest:

- **Enter** is reported only when the **first** person comes into an empty room
  or zone.
- **Leave** is reported only when the **last** person goes.

| # | Case | What happens | What the driver should do |
| --- | --- | --- | --- |
| F12 | A second person walks in | No enter event. [manual] | Say so in the event's text and in the manual. The count is the only sign. |
| F13 | Leave comes early | It came 9.9 seconds before the zone cleared. [sensor] The person can turn round, and then an enter event follows. | Good for a quick reaction, wrong for "everybody has gone". The manual says so. |
| F14 | Leave and enter without a change of occupancy | If the person is back within the waiting time, occupancy never clears. [assumed] | Events and state are independent. Neither is made from the other. |
| F15 | Left and right | With left-right monitoring on, the room reports four other events instead. Zones never do. [manual] | Fire Enter or Leave as well as the one with the side, so programming does not break when the setting changes. |
| F16 | Approach and depart | Reported for the room and for the zone, several in a minute. [sensor] | Offer them as events. |
| F17 | An event is lost | Events can be dropped on the way ([M16](edge-cases-matter-server.md)). | Never build a state from events. |
| F18 | How fast is it? | Arriving in a zone was reported 0.08 to 0.14 s after the position crossed its edge, the people count of the zone left behind dropped after 0.1 s (a handful of cases). "Empty" followed after 7 to 12 s with a waiting time of 10 s. The first sight of a person in an empty room took 0.1 s, and 1.0 s after the app's AI recognition was switched on (one case each). [sensor] The manual names 2 to 3 seconds for AI recognition. | For speed: AI recognition off unless pets or a robot vacuum need it, and a waiting time of 0 or 1 s for zones people walk through. Zones for sleeping or sitting need more, or they may clear under a still person. [assumed] |
| F19 | A fan takes a place in the count | A person's position jumped about 90 cm to the spot of a ceiling fan within 0.3 s and froze there; the person was found again later as a new one. The count was one too high for as long. Fan switched off: the position was removed exactly 60 s after its last movement (one test, #38). With an interference area on the spot it went 300.3 to 300.4 s after it got there, three times in a night. The hundreds digit of its tracking state says why a position goes: 3 for the area, 8 for nearly everybody who walked out of view, and for the fan. [sensor] Aqara does not document it. | Nothing by default. The app's interference area is the right tool; the manual says so. Keep Still People (contract §5.9) is for people who lie in such an area. |
| F20 | One person behind another | Two people lying one behind the other as seen from the sensor: for hours only the nearer one had a position. [sensor] | The manual: mount the sensor where people are side by side. |

## 5. Zones

| # | Case | What happens | What the driver should do |
| --- | --- | --- | --- |
| Z1 | Which zone is it? | Each zone carries a zone number of its own beside its endpoint number. [sensor] | The identity is the sensor's serial number and the zone number. |
| Z2 | A zone without a name | Only the type is sent. [sensor] [guide] | The type can come late: a zone was there for 13 minutes before its type changed from "other" to "bed". [sensor] Suggest a name from the type ("Bed", "Desk"), else "Zone 2". The owner renames it in Composer. |
| Z3 | A zone is drawn but never appears over Matter | [Reported](https://forum.aqara.com/t/fp400-one-zone-not-showing-up-in-home-assistant/365555) on firmware 1.2.0.0 for two sensors. A reset and pairing again did not help. | The sensor lists its zones separately from their endpoints. Compare the two and name the missing one, so nobody searches in Control4. |
| Z4 | A zone is moved or resized | The list of zones changes. The zone number stayed the same for three zones (firmware 1.2.0.6). [seen once, 2026-12-25] | Nothing to do while the number stays. |
| Z5 | A zone is deleted | [M19](edge-cases-matter-server.md): no "cleared" is sent. | Wait a minute in case the app is only saving. Then end its presence once and mark the device. Never delete the Control4 device. |
| Z6 | A deleted zone's number is used for a new one | **Yes.** A zone was deleted and the next one drawn, six minutes later in another room, got the same number. Both had the same type at first. [sensor] | The number alone does not say that it is the same zone. After a zone was given up, its number never brings the device back by itself: the zone is offered as new, and a click links it (D6). |
| Z7 | A new zone is drawn | It appears within seconds, without pairing again. [sensor] | List it as new. Add a device only when the owner clicks. |
| Z8 | Zones exist only after the Aqara app has set them up | Paired directly, without the app first, the sensor offers the room and the light only. [guide] | The manual's first step. A sensor without zones is not an error. |
| Z9 | A zone drawn later is missing from the zone list | The sensor reported the new endpoint and the new zone number, but no change of its zone list (P9). Two days later the server's copy still had four zones, across restarts of the driver, while a read from the sensor gave five ([M24](edge-cases-matter-server.md)). [sensor] | Read the zone list from the sensor itself: after every listing, whenever the sensor's endpoints change, and again while a zone that is offered is missing from it. |

## 6. Positions

| # | Case | What happens | What the driver should do |
| --- | --- | --- | --- |
| P1 | Who gets positions | The sensor sends a steady flow only after a request with a time limit of up to an hour, and then to every connected client. About 40 single reports in 90 minutes came without a request of ours; whether the Aqara app was open then is not known. [sensor] | Use positions only while the driver has asked for them. |
| P2 | The Aqara app is open | It asks as well. A request of 0 seconds ended the reports at once. [sensor] App and driver can probably stop each other's. [assumed] | Never send 0. Let the time run out. |
| P3 | They end late | A window of 20 seconds ended after 18, one of 30 gave its last report after 42. [sensor] | Ignore positions nobody asked for. |
| P4 | What a position is | X and Y in **centimetres** from the sensor (P10 for one in a corner): Y is the distance into the room, X is to the side, positive on one side and negative on the other. Each person also has a number, the zone they are in and how much they move. No height, and no posture (the FP400 does not offer it). [sensor] | Enough to draw areas of our own, if zones are not. |
| P5 | The grid behind the zones | 16 by 20 squares of **half a metre**: 4 m to each side, 10 m deep. All 1,045 positions recorded after a zone was drawn agree with it. [sensor] There can be 8 zones. [manual] | A zone cannot be finer than half a metre. |
| P6 | How often | About three reports a second while people move, up to 0.4 s late, none while everybody sits still. [sensor] Asking again and again for hours is not tried. | Measure a whole day before anything depends on it. |
| P7 | Who is who | The numbers say nothing about the person. They are given again after somebody leaves, and three people were reported when two were in the room. [sensor] | Never build on a person's number. |
| P8 | Radar points | Every position also carries `dynPnts` and `mmsPnts`, two counts of radar points. Their sum falls with the distance from the sensor. A walking person returns about three times as many as a walking cat at the same distance, and a dot that stands still next to none. [sensor: two days in one room. What the two numbers mean is inferred; the maker describes neither] | The size test of the presence engine ([`presence-engine.md`](presence-engine.md) §4.2). |
| P9 | The squares of a zone | Attribute 16 of cluster 0x115FFC0A on the room's endpoint lists each zone with its number, its type and a bitmap of the grid of P5: 20 rows of 16 bits, row r from Y = 50 r, bit b from X = −400 + 50 b. Of 3,641 positions, 3,633 lay in the zone the bitmap gives and 8 on a border between two squares. [sensor] | Read the squares. Never write them (D3). |
| P10 | Where the sensor sits on its grid | Mounted in a corner it sits at a corner of the grid and not at X = 0: at −400, 0 in the recorded room, where the radar points of 12,867 walking samples fall with the distance from that corner. [sensor] Attribute 2 of the same cluster changed from 2 to 3 when the sensor was moved to another corner, and attribute 4 followed the height it hung at, in mm. [seen once] | The owner says where it sits until the attribute is understood. |
| P11 | Silence | With nobody moving, no position comes for 30 to 60 s at a time: 978 times in two days. A request brings one reading at once. [sensor] | Silence is no failure. |
| P12 | A machine is a target | A humidifier running about a metre from the sensor was tracked like a person: about 90 radar points, sample after sample, for 40 minutes (2 of 7,832 samples had under 40), a sample every 0.3 s, its position going to and fro inside 16 × 31 cm. Somebody standing beside it is shown in the machine's dot, and somebody walking away from there can take its number along. [sensor: one evening, one machine] | The presence engine takes a dot that runs on one spot for a thing (`presence-engine.md` E21). The sensor's own interference zone would hide the place, and whoever stands in it. |
| P13 | When a reading was taken | Each positions event carries the sensor's own time stamp: milliseconds since the sensor started (`timestamp_type` 0). All 54,720 readings of three days had one, none had the same twice, and the event numbers always rose. Between two readings it steps 301 ms at the median, 293 to 314 ms for 8 in 10. It starts again with the sensor: it ran backwards 3 times, each time the sensor had been unplugged, and the readings of its first minute or two then came in one burst, up to 77 s of them at one moment. The sensor's clock ran 20 ms an hour behind the recording computer's. **Readings arrive late and in bunches.** Three times in three days one reached the recording computer 3 to 4 s late with five or six behind it. On one controller, timed against the stamps, 11 of 464 readings waited 0.16 to 0.64 s, and the next one came right behind; the same readings reached a computer on the same network at most 0.09 s late, none was lost, and 300 pings to the controller lost nothing. Why the controller holds them is not known. [sensor: one sensor; one controller on one evening] | Time a reading by its stamp, not by its arrival: the presence engine does (D26). Use only the difference of two stamps: a stamp is no clock time, and it means nothing across a restart of the sensor. |
| P14 | The squares marked as entry and exit | Attribute 18 of cluster 0x115FFC0A on the room's endpoint is one bitmap, laid out like a zone's (P9). Ten reports of a change were recorded as somebody edited it in the Aqara app, each with the whole map; with nothing marked it is all zeros. Whether the server's copy can go stale like the zone list (Z9) is not known. [sensor] | Read it, from the sensor as well. Never write it (D3). The presence engine uses it (`presence-engine.md` E29). |

## 7. Power, Thread and firmware

| # | Case | What happens | What the driver should do |
| --- | --- | --- | --- |
| T1 | The sensor is unplugged | About 7 minutes before anyone knows ([M13](edge-cases-matter-server.md)). | Keep the last state, then show offline. |
| T2 | The only Thread border router restarts or is unplugged | The sensor keeps working by itself, but nothing reaches the server. A short restart may pass unnoticed within the 5 min 38 s. [assumed; to test] | As T1. The manual recommends two border routers. |
| T3 | The server's machine loses its route into the Thread network | [Reported](https://community.home-assistant.io/t/matter-over-thread-devices-periodically-go-unavailable-host-has-no-ipv6-route-to-thread-subnet-homepod-mini-tbr-apple-home-unaffected/1011614): devices drop 20 to 30 minutes after each reboot while Apple Home goes on working. | Looks like T1 for all sensors at once. The driver says "all sensors offline: check the server's route to Thread". |
| T4 | A sensor drops some minutes after each server start | [Reported](https://community.home-assistant.io/t/aqara-fp300-goes-offline-in-ha-after-15-minutes-but-still-active-in-apple-home/1022347) for the FP300, a battery model. Not seen with the FP400 in its first 45 minutes, on a server that had not been restarted since. | Watch for it in the first beta. |
| T5 | A firmware update | Values may appear, disappear or change their meaning. [assumed] | Take each value only when it is there and has the expected form. Show the firmware version. |
| T6 | The sensor is reset and paired again | New node number, same serial number. [assumed for the serial number] | The devices follow the serial number by themselves. |
| T7 | The sensor is replaced by another one | New serial number, own zones. | A click re-links a device, so its programming stays. |
| T8 | The sensor is knocked or turned | Its mounting status and tilt change. [sensor] The zones then cover the wrong places. | Show both. A warning can come later. |
| T9 | How many systems can listen | The sensor has room for 5 systems; 3 were in use here. [sensor] | Mention it in the manual. |

## 8. Checks that need the real sensor

In this order, each about a minute:

1. A zone is resized: does its number stay (Z4)?
2. The Thread border router restarts: does the server notice at all (T2)?
