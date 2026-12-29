# The presence engine: measured history

Moved out of [`../presence-engine.md`](../presence-engine.md) §6, which keeps
what was measured under the rules as they are. Each part below sets the rules
of its day against the ones before them; section numbers are those of that
page.

## The first rules against those of 2026-12-28, on 48 recorded hours (§6.1)

Every spell of a door's signal starts at the step it started at before (53 and
30 spells). Of the 159 starts of "somebody is up", 147 come within 0.5 s of
where they were, 7 come 0.75 to 12.5 s later and 5 are gone. Each difference
was looked up in the raw readings:

- **A dot frozen on an empty floor** held "up" for 155 min, and the path door
  with it for 84 min: a path door stays lit while somebody is up, and when the
  sensor dropped the dot at last, it stood by that door and was counted in.
  Now the dot is ended after 2 min and "up" 60 s later, and the door is lit
  for the two visits of 4 min that took place (E16).
- **A closet went dark for 30 s over the person inside,** whose dot a cat had
  walked off with. It stays lit through the visit (E17).
- **The 5 starts that are gone** were raised by something at the bathroom door
  that never returned like a person: four times while somebody was counted
  inside, three of them in the 50 minutes of E18 with a second person in bed,
  and once while a count was stuck. That morning two person-sized dots went
  into the bathroom and two came out: the weak dots in between were pets.
  Between 23:00 and 08:00 "up" now starts 18 times in the recording, each
  time for a dot that returns like a person.
- **The 7 later starts** are people walking out of a door. They used to be
  taken for a person at first sight; now "up" waits until they have come away
  from where they were first seen and returned like a person, about a second
  after the first step into the room. One of them stood in the bathroom's
  doorway for 12 s first.

## With a machine in the room: before and with E21 (§6.2)

**With a machine in the room.** The recorded machine was put into the scenes
as one more dot, its samples as they came, at six places and once switching on
and off, in 4,096 scenes of each set or more. Starts of "up" with everybody
asleep that the machine adds, per 30 nights:

| The machine stands | Rules before E21 | With E21 |
| --- | --- | --- |
| between the two doors, where it stood (113 nights; 29 for the other rows) | 1.6 | none |
| there, 150 s on and 60 s off | 3.1 | none |
| in the room door's strip | on in every scene | none |
| in the path door's strip | 1.0, and the path door 1.0 | none |
| on the open floor | 1.0 | none |
| in the rest zone's ring, or far out | none | none |

A scene lasts 400 s, and where it stood the machine took 5 minutes to pass
for a person under the rules before: the table shows less of what it did to
them than the evening of §6.1. With E21 every walk and every door's signal
is as without a machine, at every place but one. In the room door's strip
the door lights for the machine each time it starts, for 93 s (median) until
it is a thing, and it ends within 10 s of somebody leaving in 46 / 68 / 76 %
of the stays, against 69 / 72 / 80 % in the same scenes without a machine.

With people who share the machine's dot, the machine between the doors
(somebody first seen within 80 cm of it comes out in its dot and takes the
number along; while somebody stands within 40 cm the dot returns nothing):

| | Rules before E21 | With E21 | No machine |
| --- | --- | --- | --- |
| Path door ends within 60 s of back in bed | 93.7 / 81.1 / 91.2 % | 97.8 / 96.0 / 96.9 % | 98.3 / 96.3 / 97.2 % |
| "Up" ends within 60 s of back in bed | 77.4 / 61.7 / 70.5 % | 83.4 / 78.8 / 80.5 % | 87.2 / 81.3 / 81.6 % |
| Room door lit within 1 s | 99.7 / 99.8 / 99.7 % | 98.0 / 97.5 / 97.2 % | 98.0 / 98.2 / 98.0 % |
| Room door ends within 10 s of leaving | 28.4 / 25.9 / 51.6 % | 43.2 / 64.5 / 75.5 % | 71.2 / 74.1 / 78.9 % |
| Room door never dark during a stay | 100 / 99.7 / 99.9 % | 100 / 99.5 / 99.5 % | 99.8 / 99.6 / 99.6 % |

(one person / two, apart / two, together). Before E21 the room door lit
sooner because the machine by it passed for a person. It gains least:
somebody who leaves it in the machine's dot is often not counted out in time
(§8).

## Late readings on the recording: three ways of timing (§6.3)

**On the recording.** 55 hours with 665 changes of a signal or a count were
played through the reference 24 times with such stalls added by chance: a
reading is the first of a stall as often as on the controller and waits as
long as one of the 11 did, and the readings behind it arrive right after it.
Each way of timing is compared with itself on the readings as recorded:

| Stalls | In 24 runs | Timed by arrival | By the stamp | By the stamp, every reading looked at |
| --- | --- | --- | --- | --- |
| as measured | runs with a change gained or lost | 21 | 7 | 0 |
| | changes gained or lost, per run | 31.0 | 3.8 | 0 |
| | time a signal or a count was another, per run | 36 min | 5 min | 8 s |
| three times as many | runs with a change gained or lost | 24 | 12 | 2 |
| | changes gained or lost, per run | 89.8 | 11.0 | 0.2 |
| | time a signal or a count was another, per run | 128 min | 11 min | 25 s |

Timed by arrival, three quarters of that time is a count behind the path
door: somebody who came out and was not counted out, until the count is
forgotten. The stamp alone left the cases in which two readings arrive
together and the step saw only the second. With stalls three times as many
and twice as long, the two rules gain or lose 0.6 changes a run (72 s), and
timing by arrival 207 (4.6 h).

With no stall added the look changes nothing on the recording, and timing by
the stamp instead of the recorder's arrival changes one of the 665 changes:
somebody who steps out of the bathroom with weak returns is counted out by
arrival and not by the stamp (§8, the speed window).

## Late readings in the simulation (§6.3)

**In the simulation.** 4,096 scenes of each set, the sensor stamping a reading
every 0.25 s and a controller delivering them with the same stalls: 4.7 % of
the readings arrive late, 13.6 % with three times as many. One person / two,
apart / two, together:

| | On time | Stalls as measured, by arrival | with D26 | Three times as many, by arrival | with D26 |
| --- | --- | --- | --- | --- | --- |
| "Up" within 1 s of the start of a walk from the bed | 66.0 / 78.3 / 80.8 % | 64.0 / 76.8 / 79.8 % | 65.0 / 77.4 / 80.2 % | 59.6 / 73.8 / 76.7 % | 62.2 / 75.5 / 78.4 % |
| Path door lit before the person reaches it | 99.9 / 99.9 / 100 % | 99.3 / 99.7 / 100 % | 99.9 / 99.9 / 100 % | 98.7 / 98.3 / 98.9 % | 99.9 / 99.9 / 100 % |
| Path door dark, share of the time somebody is inside | 0.04 / 0.06 / 0.00 % | 0.40 / 0.27 / 0.04 % | 0.04 / 0.06 / 0.00 % | 1.14 / 1.35 / 0.65 % | 0.04 / 0.06 / 0.00 % |
| Path door ends within 60 s of back in bed | 98.3 / 96.2 / 97.4 % | 98.0 / 96.2 / 97.3 % | 98.3 / 96.2 / 97.4 % | 97.0 / 95.0 / 96.3 % | 98.3 / 96.2 / 97.4 % |
| Room door lit within 1 s | 98.9 / 98.6 / 98.4 % | 98.9 / 98.0 / 98.4 % | 98.9 / 98.6 / 98.4 % | 98.0 / 98.0 / 98.1 % | 98.9 / 98.6 / 98.4 % |
| Room door ends within 10 s of leaving | 69.3 / 72.3 / 79.5 % | 68.7 / 72.0 / 78.9 % | 69.3 / 72.3 / 79.5 % | 68.7 / 70.3 / 78.4 % | 69.3 / 72.3 / 79.5 % |
| Scenes of 16,384 in which a signal gained or lost a spell | | 199 | 4 | 608 | 18 |

With no stall the two rules give the signals of the rules before them on
every step of every scene. With the measured stalls and D26, what a late
reading shows is still told late by as much: that is the first light's loss.
A hold that runs out within that fraction of a second ends a step early or
goes on: the 4 scenes, and one more whose path door stayed lit 30 s longer.
In every other scene no edge of a signal moved by more than 0.75 s. With
everybody asleep "up" starts as often as on time (7.3 times per 30 nights in
these 29 nights; timed by arrival 6.3 and 5.3).

## The evening with the machine (§6.1)

**The evening with the machine** came after those 48 hours, with the zones as
they are now. Under the rules before E21, "somebody is up" started 5 minutes
after the machine did and stayed for the 35 minutes it went on running alone.
With E21 its dot is a thing 91 s after its first sample, and nothing starts
while it is alone. On the 48 hours E21 moves 7 of the 101 starts of "up", six
by 0.25 to 1 s and one by 9.25 s, all of them people stepping out of the
bathroom, and no start of a door's signal; a person-sized dot was nobody for
not having come away yet for 18 s in all, never for more than 1.8 s. Later
that evening people stood beside the running machine, and under either set of
rules one count was left standing: 1 behind the path door for 39 min before,
1 behind the room door for 7 min with E21, until somebody walked away from
the machine's side (§8).
