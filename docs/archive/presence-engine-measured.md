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

## The simulation at 0.25 s and at the sensor's 0.30 s (§6.2, §6.4, §6.5; #62)

Until 2026-12-29 the simulator fed the engine a reading every 0.25 s and laid
each recorded track on that grid by taking the last reading at every grid
step. The sensor's stamps on the recording show a reading every 0.30 s (92 %
of the intervals between readings with dots are 0.28 to 0.32 s) and about one
reading in twenty left out for the whole room: after a reading the next one
comes after 1 / 2 / 3 / 4 intervals in about 94.6 / 3.3 / 1.3 / 0.8 %, at
every walking speed alike. On the grid one sample in six was played twice and
every track ran 20 % too fast for a speed test that looks 0.6 s back. Since
then one tick of the simulator is one reading of 0.30 s, the engine steps
every 0.25 s and acts on a reading at its next step, a reading left out
inside a recorded track is filled in on the straight line, and readings are
left out for the whole room as often as the sensor leaves them out. Five
recorded tracks that had been played as stray dots in the nights are people
(walking out of a far door, coming in by it, leaving the far side of the bed)
and are no longer played so.

**What §6.2 said at 0.25 s** (40,960 scenes, the rules before E23 and E24):

| | Wanted | One person | Two, apart | Two, together |
| --- | --- | --- | --- | --- |
| "Up" within 1 s of the start of a walk from the bed | 99 % | 63.5 % | 78.2 % | 80.4 % |
| within 2 s | | 94.1 % | 96.6 % | 97.3 % |
| "Up" ends on a person in view, per 1,000 walks | under 1 | 25 | 33 | 24 |
| Path door lit before the person reaches it | 98 % | 99.9 % | 100 % | 100 % |
| Path door dark, share of the time somebody is inside | | 0.02 % | 0.04 % | 0.00 % |
| Path door ends within 60 s of back in bed | 95 % | 98.3 % | 96.3 % | 97.2 % |
| Room door lit within 1 s | 99 % | 98.0 % | 98.2 % | 98.0 % |
| Room door ends within 10 s of leaving | 95 % | 71.2 % | 74.1 % | 78.9 % |
| Room door never dark during a stay | 99.5 % | 99.8 % | 99.6 % | 99.6 % |
| Two behind a path door, one leaves: dark over the other | | | 0 of 544 | 0 of 1,301 |
| Two behind a room door, one leaves: dark over the other | | | 0 of 49 | 3 of 521 |

With everybody asleep (113 nights): "up" started 4.8 times per 30 nights, the
path door 0.5 times, the room door 11.7 times. About half of those starts came
from one recorded pet track that counted as walking person-sized only on the
grid, the rest from far trust in the stray dots that were people. "Up" ending
on a person in view was 44 to 75 per 1,000 as first built; of the 24 to 33, 1
to 4 came from E21.

**What §6.4 said at 0.25 s** (E23; 4,096 scenes of each set, one person / two,
apart / two, together): the path door ends within 60 s of back in bed in 99.0
/ 98.3 / 98.5 % instead of 98.3 / 96.2 / 97.4 %, and "up" in 87.8 / 84.0 /
82.7 % instead of 87.1 / 82.1 / 81.7 %. First light, the path door lit before
the person reaches it and dark over somebody inside (0.04 / 0.06 / 0.00 % of
the time), the room door and the nights with everybody asleep are the same to
the last digit. "Up" ends on a person in view in 26.2 instead of 25.7 of 1,000
walks of two people together.

**What §6.5 said at 0.25 s** (E24): "up" within 1 s of the start of a walk
from the bed in 71.7 / 83.2 / 85.4 % instead of 66.0 / 78.3 / 80.8 %; "up"
ends within 60 s of back in bed in 87.5 / 83.9 / 82.4 % instead of 87.8 / 84.0
/ 82.7 %; nights asleep 7.3 starts per 30 nights under either set of rules.

**At 0.30 s** (16,384 scenes; the rules with E24, and in brackets those before
it where they differ):

| | One person | Two, apart | Two, together |
| --- | --- | --- | --- |
| "Up" within 0.5 s of the start of a walk from the bed | 27.9 % (25.9) | 55.8 % (54.9) | 58.2 % (56.3) |
| within 1 s | 62.6 % (49.0) | 78.2 % (68.6) | 79.9 % (71.1) |
| within 1.5 s | 82.1 % (75.2) | 90.6 % (86.6) | 91.8 % (87.7) |
| within 2 s | 93.9 % (91.1) | 95.6 % (94.0) | 96.8 % (95.5) |
| within 3 s | 98.8 % (98.1) | 98.9 % (98.4) | 98.8 % (98.1) |
| "Up" ends on a person in view | 38 of 1,560 | 80 of 2,122 (82) | 61 of 2,039 (63) |
| "Up" ends within 60 s of back in bed | 85.5 % (85.8) | 79.2 % (79.6) | 80.7 % (81.5) |
| Path door lit before the person reaches it | 99.6 % (99.4) | 99.0 % (98.4) | 99.4 % (99.3) |
| Path door dark, share of the time somebody is inside | 0.28 % (0.48) | 0.72 % (1.06) | 0.55 % (0.63) |
| Path door ends within 60 s of back in bed | 97.4 % (97.5) | 94.7 % | 95.0 % (95.1) |
| Room door lit within 1 s | 96.4 % | 97.9 % | 96.8 % |
| Room door ends within 10 s of leaving (timed as in #64, below) | 87.5 % | 82.7 % | 92.4 % |

The recording, for one person (30 walks that begin with "up" off): within 0.5
/ 1 / 1.5 / 2 s in 17 / 67 / 90 / 93 % with E24 and 10 / 50 / 83 / 93 % before.

Of the people who go behind the room door in the simulation, the door is dark
within 10 s of their leaving for 80 to 86 %, and stays lit to the end of the
scene, four to six minutes later, for 13 to 20 %: most of them went in
counted as a person and came out returning like a pet. Of those who only walk
by, it is dark within 10 s for 93 to 98 %.

The nights (34 of a normal household, 124 walks of a pet): 8 starts of "up",
5 of them one recorded pet of 15 and 3 made-up pets leaving the bed; 6 starts
of the path door, 5 of them that pet; 12 of the room door, for 7 s at the
median, every one a pet in its strip.

## A room door's light after a visit: how it is timed (§6.2; #64)

Up to #62 the simulation timed "room door ends within 10 s of leaving" to the
last moment the door's signal was on in the whole scene. A later walk through
the doorway counted as a light that had stayed on: 72.3 / 68.8 / 77.5 % at the
sensor's pace. It is now timed to the first dark moment after the visitor left,
over the visits where the door was lit in the 12 s before: 87.5 / 82.7 / 92.4
%. The scenes and the engine's signals are the same, scored again, and no other
figure changed. Every figure for that row from before #64, in the tables of
this file for the machine and for 0.25 s, is by the old timing and too low.

## A person nobody saw walk to the door (E25; #64)

One recorded evening a dot showed in the closet door's strip: seven samples in
1.6 s of 47 to 117 points, none more than 40 cm from the first, then about 14 s
on one spot with fading points, where the engine ended it and counted it in
(§4.7). The only other dot in the room was on the bed. The door counted a
person. In the next half hour somebody went into the closet four times, for 3 s
to 2 min. The first two times they went in and came out returning like a pet:
an unknown body in, and a walk out that counts nobody out before it looks like
a person, which the first never did and the second after 101 s. The door's
signal was on for 37 minutes without a break.

With E25 on the same recording the dot is an unknown body, forgotten after 5
min, and the four visits light the door for 73, 146, 76 and 24 s: it is dark 1,
3, 23 and 7 s after the walker is first seen coming out. The third time they
went in person-sized and came out returning 30 to 89 points. On 58 hours every
other spell of the door's signal is the same. Of 24 dots that walked out with
somebody counted behind the door, 22 are counted out within 6 s and two after
23 and 33 s (before: 20 within 6 s, three after 23 to 101 s, one never).

In the simulation at the sensor's pace E25 changes one scene of 16,384: with
two people together, a door that stayed lit to the end of the scene is dark 3 s
after the walk out, and "up" ends two minutes sooner. Every figure of §6.2 is
the same.

On the 48 hours of §6.1 the room door is lit for 39 min in 33 spells, the
longest 11 min (before: 66 min in 29 spells, the longest 37 min). "Up" is on
for 339 min instead of 340: one spell lasts 98 s instead of 184 s, because
nobody is counted behind the door to hold it, and the walker who then came out
returning little walked 102 s without "up" instead of 64 s. What §6.1's table
said before, by the rules of 2026-12-28: "up" 101 spells, 342 min, the longest
27 min; path door 54, 331, 77 min; room door 29, 61, 37 min.

Not built: counting the person out at once when a dot that walks away from the
door has not been called small after six judged samples. In the simulation that
takes "room door ends within 10 s of leaving" from 87.5 / 82.7 / 92.4 % to 92.6
/ 89.6 / 95.9 % and ends "up" within 60 s of back in bed 2 to 4 points more
often. But a pet that walks away from the door then counts out the person
inside: no scene has such a pet, about 24 small or unsized dots were first seen
at that door in 58 hours, and with two people together the door went dark
during a stay in 0.2 % more of the stays. The owner decides (#51).

## Detail moved here from the edge cases (#64)

E21: 2 of the machine's 7,832 samples had under 40 points. E22: on one
controller 11 of 464 readings waited 0.16 to 0.64 s and the next came right
behind; three times in three days a reading reached the recording computer 3 to
4 s late, with five or six behind it. E23: in 57 hours the size test called 47
dots small, and 9 of them returned like a person 2 to 49 s later; of the 14
judged small between 23:00 and 08:00, when the small dots are pets, one turned:
the one person who came back from the bathroom that night.

## Told with the reading (E26; #68)

Until E26 the engine took a reading when it arrived and acted on it at the
next step. On 86 recorded hours, replayed with the arrival times and the
sensor's stamps, every start of a signal was made by a reading and none by
time alone:

| | Starts | Told after its reading, on average | At most |
| --- | --- | --- | --- |
| "Up" | 180 | 127 ms | 246 ms |
| Path door | 90 | 129 ms | 247 ms |
| Room door | 45 | 133 ms | 247 ms |

The 30 recorded walks from a bed of §6.5, timed to the millisecond from when
the dot last stood still to when "up" is told:

| "Up" within | 0.5 s | 0.75 s | 1 s | 1.25 s | 1.5 s | 2 s | Median | Mean |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Before E24, told at the step | 7 % | 10 % | 37 % | 63 % | 77 % | 93 % | 1.18 s | 1.24 s |
| E24, told at the step | 10 % | 33 % | 50 % | 73 % | 83 % | 93 % | 1.08 s | 1.10 s |
| E24, told with the reading (E26) | 20 % | 43 % | 67 % | 77 % | 90 % | 93 % | 0.89 s | 0.97 s |

What §6.5 said before, 17 / 67 / 90 / 93 % within 0.5 / 1 / 1.5 / 2 s instead
of 10 / 50 / 83 / 93 % and a median of 1.0 s instead of 1.25 s, was counted
in whole steps from the step nearest the start of the walk.

**What else changes.** The rules now look twice at a reading that a step used
to see once: when it arrives, and at the step that is due next. What takes
two looks comes one step sooner. A dot that has stood still in a room door's
strip is ended by the engine (§4.7) only once a look has found it there: on
the recording that is two happenings in 842 changes, an unknown body counted
and forgotten one step sooner. 534 of the 842 changes are told at their
reading. One signal goes one way and back within a second, a room door dark
for 0.7 s, as before.

Of the 108 scenes of the vectors three change. In two a room door is dark one
step later, after somebody went in with readings in a bunch: the entry counts
from the step that is due next, where the look for a bunch had counted it a
step early. In one a count is told with its reading and the door's end at the
step, where both came with the step.

In the simulation at the sensor's pace 24 of 16,384 scenes differ, each in a
room door's signal for one reading, and every figure of §6.2 is the same.

Moved here from §8 (#68): when the controller of §6.3 held readings, its
driver's log showed nothing else. From §6.3: with three times as many stalls
a signal gained or lost a spell in 608 scenes timed by arrival and in 18 with
D26, and "up" within 1 s of the start of a walk falls by 0.6 to 1 point with
the stalls as measured.

## Moved here with the first light in two steps (E27; #70)

Section numbers and "now" are those of the rules before E27.

**From §6.3, late readings (D26).**

**On a controller.** With the trace of #52, the 464 readings one controller's
engine was given in 19 minutes of one evening were set against the same
readings as a computer on the same network recorded them. The controller lost
none. Against the sensor's stamps it got them 6 ms late at the median but
0.5 s at the 99th percentile (the computer: 0.03 s): 11
readings, 1 in 42, waited 0.16 to 0.64 s, and what the sensor sent meanwhile
came right behind. Given those readings at the controller's moments, the
reference told the same 4 changes at the same steps as the controller.

**On the recording,** 55 hours with 665 changes of a signal or a count,
played 24 times with such stalls added by chance: timed by arrival a run
gained or lost 31 changes, and a signal or a count was another for 36 min; by
the stamp alone 3.8 changes and 5 min; with every reading looked at as well
none, and 8 s. With three times as many stalls: 90, 11 and 0.2 changes a run.

**In the earlier simulation** with those stalls (4.7 % of the readings late)
a signal gained or lost a spell in 199 of 16,384 scenes timed by arrival and
in 4 with D26. Both tables are in the archive.

**From §6.4, coming out small (E23).**

**On the recording,** 57 hours with the zones as they are now: the path door's
signal is on for 422 min instead of 508. Three spells of 31, 77 and 56 min,
each a count left standing until it was forgotten, become 1.4, 23 and 48, and
4 min. The room door's spells are the same, and "up" is on for 444 min instead
of 458: it is no longer held for those counts.

**In the earlier simulation** (archive) the path door ended within 60 s of
back in bed in 0.7 to 2.1 % more of the walks, "up" in 0.7 to 1.9 % more, and
0.5 more of 1,000 walks of two people together lost their "up": weak walkers
whom a standing count no longer covers. Nothing else changed, and in the
2,181 visits with a cat at the path door the door's signal was the same on
every step while the person was inside.

**From §6.5, first light with E24 and E26.**

**On the recording,** 58 hours at the sensor's own pace, the 30 walks from the
bed that begin with "up" off and leave the bedside, timed to the millisecond
from when the dot last stood still to when "up" is told: within 0.5 / 1 /
1.5 / 2 s in 20 / 67 / 90 / 93 %, at the median after 0.89 s. Told at the
next step, as before E26, it was 10 / 50 / 83 / 93 % and 1.08 s, and before
E24 7 / 37 / 77 / 93 % and 1.18 s. E26 changes no spell: 534 of the
recording's 842 changes are told at their reading, and §6.2 stands (archive).
With E24 13 walks are up sooner, by 0.38 s on average, and none later; those
that take longest return little all the way, on the far side of the bed (E6).
"Up" has the same 136 spells: no start is new. With the
rest zone as it was drawn for the first two days, 10 squares that leave the
bed's edges out, one start is new: somebody standing at the bedside in the
evening. With zones drawn too small on purpose one start is new in three
replays: somebody who moved 34 cm out of a head-half zone and back.

A gate of 15 cm gives the same first light with less protection, and with no
gate a sleeper's turn at the edge of the 10-square zone is a start (#60).

**In the simulation,** 4,096 scenes of each set (one person / two, apart /
two, together): "up" within 1 s of the start of a walk from the bed in 62.6 /
78.2 / 79.9 % instead of 49.0 / 68.6 / 71.1 %, for one person much as on the
recording; the earlier simulation gave 66 % for the rules that have 50 %
there. "Up" ends within 60 s of back in bed in 85.5 / 79.2 / 80.7 % instead
of 85.8 / 79.6 / 81.5 %: somebody who settles into bed with a turn 30 cm out
of the zone is up once more. On no step of 16,384 scenes is "up" off where it
was on. No more walkers are lost, the path door is lit
in time in 0.1 to 0.6 % more of the visits, the room door and the nights
asleep are the same, but simulated sleepers never leave their zone: for what
the gate protects, the recording is the evidence.

**From §6.1, what changed between the first rules and those before E27.**

Of the 83 spells of a door's signal under the first rules, 82 start at the same
step now; six are new, four of them the visits of E25. What changed, each
difference looked up in the raw readings: a dot frozen on an empty floor (E16),
a pet that walked off with a person's dot (E17), something at the bathroom door
that never returned like a person (E18), a person counted behind the closet
door whom nobody saw walk there (E25), and seven starts for people walking out
of a door that come about a second later. Each of them:
first part of this page.

**From §6.1, the labelled walks (told at the step, before E26).**

The walks of the 31 hours that the sensor's own AI detection had labelled
were cut out of the recording. A walk from the bed starts when its dot last
stood still at the bed. "Up" came within 1 / 2 / 3 s of that in 84 / 98 /
100 % of 91 walks; of the 36 that began with the signal off, in 58 / 94 /
100 %. The path door was lit when a walker was lost at it, 66 times of 66. The
room door lit within 1 s of a dot reaching its strip 34 times of 35; the one
was a weak dot first seen at the door.

**From §6.2, "up" with everybody asleep.**

- **"Up" with everybody asleep:** 5 of the 8 starts are one recorded pet of
  15 that returns 64 to 101 points for five samples from the bedside to the
  path door, which it lights too; 3 are made-up pets leaving the bed with a
  real pet's strongest returns. On the recording that pet started nothing: the
  sensor left out a reading among those samples. One of three recorded nights
  had a start that nothing proves (§8). A room door lights for a pet on
  purpose (§4.5).

**From §7, the Lua engine against the reference before E27.**

The Lua engine also gives the same result as the reference on every step of 85
recorded hours (1,218,869 steps, every reading with its stamp, three restarts
of the sensor and the evening with the machine among them), as recorded and
with stalls added, up to ten times as many and four times as long as measured;
in whatever order the dots of a reading are handed to it (the driver sorts them
by distance); and on 1,200 simulated scenes with one and two people, pets and
sleepers, their readings stamped and delivered with three times the measured
stalls. 

**From §8, the speed window.**

- **First light** (§6.5). The speed window of 0.6 s, twice the sensor's pace
  of 0.30 s, is not what holds it back: 0.45 and 0.7 s give the same starts
  on the recording.

**From §6.1, the evening with the machine.**

**The evening with the machine** came after those 48 hours: with E21 its dot
is a thing 91 s after its first sample and nothing starts while it is alone;
on the 48 hours E21 moves 7 of the 101 starts of "up", six by 0.25 to 1 s and
one by 9.25 s (archive).

**From §6.2, the room door ending in time.**

- **The room door ending in time:** somebody who went in person-sized and
  walks out returning like a pet leaves the count standing until it is
  forgotten (E10): one simulated visit in five to eight. On the recording, of
  24 dots that walked out with somebody counted behind the door, 22 were
  counted out within 6 s and two after 23 and 33 s. The time runs to the
  first dark moment after the visitor left, where the door was lit before
  (#64).

**From §6.2, pets at the doors in the scenes.**

In two simulated visits in five a cat is at the path door while the person is
inside (11 recorded tracks). No scene has a pet at a room door while somebody
is behind it.

**From §6, the recording.**

**The recording:** 48 hours of one bedroom between two changes of its zones
(two people, cats, a bathroom door and a closet door near the sensor), played
through the reference reading by reading. The rest zone is the bed as its
owner drew it at the end of those hours, 16 squares; while they ran, the zone
had 10 of them. Nobody wrote down what happened in those hours. What a dot was
is read from the dots themselves, and from how many person-sized dots went
through a door each way.

**From §6.2, with a machine in the room.**

**With a machine in the room,** at six places and once switching on and off,
"up" never starts for it, and every walk and door is as without it, except in
a room door's strip: there the door lights for 93 s (median) each time it
starts, and somebody who leaves in its dot is often not counted out in time
(§8, archive).

**From §6.5, E27 in the simulation (before E28).**

**In the simulation,** 4,096 scenes of each set (one person / two, apart /
two, together): "up" within 1 s in 70.0 / 82.6 / 84.8 % instead of 62.6 / 78.2
/ 79.9 %. "Up" ends within 60 s of back in bed in 85.1 / 78.4 / 79.6 % instead
of 85.3 / 79.0 / 80.6 %. No more walkers are lost, and the doors are the same
or a little better. The nights asleep are the same, 7.0 starts of "up" per 30,
but simulated sleepers never leave their zone: for what E27 lets through, the
recording is the evidence.

**From design.md, the reason for D21.**

On two days of recording the rule gave the same signals as margins drawn by hand. The other way is four more zones to draw in every room.

**From design.md, the reason for D24.**

In two recorded days the signal dipped 36 times with a 20 s hold, 7 times with 60 s; the sensor left a dot on an empty floor for two hours (`presence-engine.md` §4.6, §4.7).

**From design.md, the reason for D26.**

One reading in 42 came up to 0.6 s late (P13); what that changed is in `presence-engine.md` E22 and §6.3.

**From §4.7, how long a dot is quiet.**

In the 49 hours no dot
  of a person on the floor was quiet for 2 min: 91 of 140 quiet spells ended
  within 20 s, the longest of a person was about 110 s.

**From §4.7, the steady count of a machine.**

A machine never pauses and a body does:
  alone in the room the humidifier of E21 went 4,663 samples (23 min) without
  one under 40 points and was a thing 91 s after it started, while the highest
  count a person or a pet reached in the 48 hours was 152. A thing

**From design.md, the reason for D22.**

The simulator runs that very file on its scenes, and the Lua engine matches it on every step of two recorded days.

**From §8, where the sensor sits.**

- Which attribute tells where the sensor sits on its grid. Attribute 2 of
  cluster 0x115FFC0A changed from 2 to 3 when the sensor was moved to another
  corner, and attribute 4 followed the height it was mounted at (1670, 2400).
  Seen on one sensor; a sensor on a wall has not been looked at.

**From §8, beside a machine.**

Whoever leaves the machine's side is taken for the one counted behind the door it
stands by. On the evening of E21 that ended a count 7 min after it began; whether
the right person was counted out is not known.

**From §8, the dots the engine ended itself.**

In the 48 hours it ended 16 dots for showing no life and 13
  for standing still at the closet door, and the closet's minutes did not
  change.

**From §8, pets on the far side of a bed.**

No pet was
  recorded leaving on the far side of a bed; of made-up ones two in three are
  up, with E27 as before it (68.3 and 67.7 %).

**From §5, what counting costs.**

A rule for one person only would have switched
  the light off at the next come-out.

**From §8, a body dead still in a room door's strip.**

One who returns like a person is seen coming
  away: in 300 made-up cases each, nobody stayed counted with a person's
  returns, 220 did with those of a person carrying a pile.

**From §6.5, what the two steps beside the bed let through (E27).**

64 times in 92 recorded hours
a dot met their condition. 58 went on to walk, 60 cm clear of the zone or 75
cm from where they left it; 6 went back to rest, each with "up" already on. 17
of the 64 started "up", and all 17 walked on. So the price named in §4.2 was
not paid there once; three nights cannot show how rare it is.

**From §6.7, 45 s instead of 60 s (D29).**

The same scenes and recording for both, one person / two, apart / two, together:

| | 60 s | 45 s |
| --- | --- | --- |
| "Up" ends on a person in view, walking or not, per 1,000 walks | 18.6 / 25.4 / 26.0 | 17.9 / 27.8 / 31.9 |
| Somebody walks and "up" has just ended, seconds per 1,000 walks | 121 / 232 / 128 | 184 / 329 / 175 |
| "Up" ends within 100 s of back in bed | 94.8 / 88.6 / 91.2 % | 94.8 / 88.6 / 91.2 % |
| "Up" within 1 s | 70.0 / 82.6 / 84.8 % | 70.0 / 81.9 / 84.8 % |
| 48 recorded hours: spells of "up", minutes | 101, 339 | 108, 317 |
| ended and came back within 30 s | 7 times | 11 times |

On 92 recorded hours 12 of the 199 spells became two or more, 14 starts in all;
no start was lost, and 166 spells end exactly 15 s sooner.

**From §6.1, the doors in the labelled hours.**

In the 31 hours that the sensor's own AI detection had labelled, the path door
was lit when a walker was lost at it 66 times of 66, and the room door within
1 s of a dot reaching its strip 34 times of 35; the one was a weak dot first
seen at the door.

**From §6.4, coming out small (E23).**

On 57 recorded hours the path door's signal is on for 422 min instead of 508:
three counts that stood until they were forgotten end with the visit or
nearly so. "Up" is on for 444 min instead of 458, and the room door is the
same.

**From §6.1, the evening with the machine.**

In the 40 minutes the humidifier of E21 ran
alone, its dot is a thing after 91 s, and nothing starts.

**From §6.3, late readings (D26).**

One controller got 11 of 464 readings 0.16 to 0.64 s late and lost none. With
such stalls added by chance to 55 recorded hours, a run timed by arrival
gained or lost 31 of 665 changes and had a signal or a count wrong for 36 min;
with D26 it was no change and 8 s.

## Moved here with the marked entrance (E29; #81)

**From §6.6, back into view (E28).**

Without the rule and with it, at a wait of 60 s, on the same 4,096 scenes of
each set (one person / two, apart / two, together):

| | Without E28 | With it |
| --- | --- | --- |
| "Up" ends on somebody who walks (100 cm within 5 s), per 1,000 walks | 3.2 / 9.0 / 3.4 | 0 / 0 / 1.5 |
| on a person in view, walking or not | 24 / 38 / 30 | 19 / 25 / 26 |
| "Up" ends within 60 s of back in bed | 85.1 / 78.4 / 79.6 % | 84.8 / 77.8 / 79.2 % |

Both doors and the nights asleep are the same at every tick. On 92 hours of
recording the doors are the same and "up" has the same 199 spells, four of
them 0.25 to 13 s longer, 22 s in all. What counts as walking was chosen on
these scenes. Whether a dot that stands far out is a person is not known.

**From §6.7, 45 s instead of 60 s (D29).**

| | 60 s | 45 s |
| --- | --- | --- |
| 92 recorded hours: spells of "up", minutes | 199, 1,207 | 213, 1,163 |
| ended and came back within 30 s | 20 times | 25 times |
| "Up" ends on somebody who walks, per 1,000 walks | 0 / 0 / 1.5 | 0 / 0.9 / 1.0 |
| "Up" ends within 60 s of back in bed | 84.8 / 77.8 / 79.2 % | 92.9 / 86.1 / 89.0 % |

The walker rates rest on 3 walks at 60 s and 4 at 45 s, of 5,721: too few
to rank the waits. The doors are the same at every tick, and so are the starts
with everybody asleep (archive).

**From §8, open.**

- **Late readings** (§6.3). Why a controller holds readings is not known: the
  network lost nothing. What a late reading shows is told as late, and a hold
  that runs out meanwhile ends early or goes on (5 of the 12,288 simulated
  scenes with people up): holds count steps from when the engine saw a
  walker, not from the sensor's time.
- **A sensor that starts again** and has by its next reading run longer than
  before is believed, up to a minute's difference between the clocks (§4.8):
  a dot's times can be off by that much, once. The readings of its first
  minute or two arrive in one burst and are taken as they come.
- **A controller that stands still for over a minute** is timed by arrival
  like before (§4.8): a dot then looks still for as long. One that was
  crossing a room door's strip is ended there and counted in, in the
  reference with a stall of 61 s and not with one of 59 s. Not seen on a
  running sensor.
- **At a room door a small verdict still ends the wait** (E23). Waiting on
  would end "up" in time in 0.2 to 0.8 % more of the simulated walks and
  change nothing else there, but no scene has a pet at a room door while
  somebody is behind it. The cats at the path door are 11 recorded tracks:
  how often a pet that came out small returns like a person, the shadow run
  and On will show.

**From §6.5, a rest zone drawn too small.**

**A rest zone drawn too small** makes starts of its own: with E27, 0 / 1 / 1 /
3 new ones on the recording with 12 / 10 / 8 / 6 squares instead of 16.

**From §7, the Lua engine against the reference before E29.**

The Lua engine also gives the reference's result on every step of 92 recorded
hours (1,330,827 steps, every reading with its stamp) and on 3,000 made-up
scenes that crowd a bed and both doors, two in three of them with forget times
of their own and most with waits that change on the way. Before E27 it did so too with stalls up
to ten times as many and four times as long as measured, and in whatever order
the dots of a reading are handed to it (archive).

## Moved here with the bed-side score at a door (E30; #84)

**From §6.5, first light off a bed (E27).** The 30 recorded walks from the bed
that begin with "up" off and leave the bedside, timed to the millisecond from
when the dot last stood still to when "up" is told:

| "Up" within | 0.5 s | 0.75 s | 1 s | 1.25 s | 1.5 s | 2 s | Median |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Without E27 | 20 % | 43 % | 67 % | 77 % | 90 % | 93 % | 0.89 s |
| With it | 37 % | 50 % | 77 % | 87 % | 93 % | 93 % | 0.79 s |

**The two steps beside the bed** started "up" 17 times in those 92 hours, and
all 17 walked on.

**From §6.1, the recording.** Of the 83 spells of a door's signal under the
first rules, 82 start at the same step under the rules before E27; six are new,
four of them the visits of E25.

**What E30 changes.** On one house's recording the path door's spells are
unchanged and three room-door spells end 1 to 3 s sooner: correct credits,
given earlier. In simulated scenes a path door is free within a minute of the
person being back at rest slightly more often.
