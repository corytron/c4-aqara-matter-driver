# The presence engine: who is up, who is behind a door

Status: **approved by the maintainer**, 2026-12-28 (#47, design contract
§5.10, D19 to D25; D26, the sensor's time, with #52). The engine runs in
**shadow mode** only: it writes to the
log what it would report and changes nothing in Control4.

## 1. What it answers

The sensor reports where every dot is, four times a second. Zones and the
people count turn that into "the bed zone is occupied" and "2 people". They
cannot say who got out of bed, and they lose a person as soon as a door hides
them. The engine answers three questions instead:

| Signal | True while |
| --- | --- |
| **Somebody is up** (room) | a person walks about the room: not a sleeper turning over, not a pet |
| **Lit** (each door zone) | somebody is at that door or counted behind it |
| **People** and **unknown** behind a door | how many went in and have not come out: people, and bodies that never looked person-sized (a pet, a person carrying a pile) |

A **door zone** is the strip of floor in front of a door to a room the sensor
cannot see. A **rest zone** is a bed or a sofa, drawn over all of it. Both are
ordinary zones drawn in the Aqara app (D3); the owner only says which zone
plays which role.

## 2. What it is given

| Input | Where it comes from |
| --- | --- |
| Every positions reading: for each dot its number, x and y in cm, `dynPnts` and `mmsPnts` | the positions event of cluster 0x115FFC0C, as the Matter server reports it [sensor]. The driver already asks for it (design §5.6). While nobody moves the sensor sends nothing (978 gaps of more than 30 s in two days), but every request brings one reading, so with the engine on there is one at least every 60 s |
| The sensor's own time for each reading | the time stamp of that event: milliseconds since the sensor started. Every one of 54,720 recorded readings had one, 301 ms after the one before at the median. It starts again with the sensor [sensor]. A stamp of another kind counts as none (§4.8) |
| The squares of each zone | attribute 16 of cluster 0x115FFC0A on the room's endpoint: one entry per zone with its number and a bitmap of 20 rows of 16 squares of 50 cm, as base64 [sensor]. Row r is y from 50 r; bit b is x from −400 + 50 b. Of 3,641 positions recorded after the last change of the zones, 3,633 lay in the zone the bitmap gives; the other 8 lay exactly on a border between two squares |
| Which zones are rest zones and doors | properties of the room's device (design §5.10) |
| Where the sensor sits on its own grid | a property of the room's device, x and y in cm. A sensor mounted in a corner sits at a corner of its grid: at −400, 0 in the recorded room, where the points of 12,867 walking samples fall with the distance from that corner and would rise with the distance from 0, 0 [sensor]. Which attribute reports it is not verified (§8) |

`dynPnts` and `mmsPnts` are the numbers of radar points a dot returned, moving
and nearly still. Their sum is what the engine calls **points**. That meaning
is inferred from the recording: nothing published by the maker describes them.

The engine reads a dot's square from its x and y, not from the zone the sensor
names for it, because the margins of §4.3 are squares the sensor has no zone
for.

## 3. Edge cases

From two days recorded in a bedroom with a bathroom door and a closet door near
the sensor, two people and cats, from an evening with a machine running beside
those doors, and from simulated scenes built from those recordings (§6).

| | What happens | What the engine does |
| --- | --- | --- |
| E1 | **A pet is a dot like a person.** With AI person detection off the sensor calls everything a person; with it on it calls a person who leaves the bed an interference dot | Its own size test (§4.2). The sensor's target type is not used |
| E2 | **Size shows only while a dot walks.** Between 0.5 m and 3 m from the sensor a walking person returns 90 to 120 points and a cat 30 to 40; a dot that stands still returns next to nothing | Only moving samples are scored. A verdict stays until the opposite one is reached |
| E3 | **Beyond 3.8 m nothing can be told:** a person returns about 35 points there | Far trust (§4.4): cats are hardly ever held as a dot beyond 4.5 m (4 of about 600 samples, against 2,450 of people) |
| E4 | **A sleeper's legs make a dot of their own** at the foot of the bed, and a cat that jumps off can leave with a sleeper's dot | What a dot showed of its size is forgotten once it has been in a rest zone for 10 s (§4.2); within 60 cm of the zone the first 30 cm do not count |
| E5 | **Next to the bed a walking person returns more** than out on the floor (median 162 points against 94) | A second score that also counts beside the rest zone, so the first steps out of bed are enough |
| E6 | **The far side of a bed is beyond the judged range** in many rooms | Whoever leaves a rest zone there and comes 75 cm within 4 s is taken for a walker; a dot that creeps out is not |
| E7 | **A person carrying a pile looks like a cat** | A room door lights for anything that walked in (§4.5), and counts it as unknown |
| E8 | **People are first seen up to 1 m from a door** when they come out, sometimes 2 m | The apron and the near floor (§4.3) |
| E9 | **A dot at a door is not always somebody coming out:** a cat can turn up there while a person is inside | A come-out counts only once the dot looks person-sized; one that only walked counts against unknown bodies, and only when nobody proven is inside |
| E10 | **A walk out of a room is sometimes missed altogether:** the person is first seen again metres away. Seen once in about 18 closet visits | The counts are forgotten some time after the last activity at the door (§4.5). Until then the light stays on: too long is better than dark over somebody |
| E11 | **A dot that stands still is dropped** after 10 to 13 s and comes back as a new dot. Not always: E16 | A new dot starts with no verdict. Somebody standing in the room without a dot is not seen: no rule can help |
| E12 | **Two people in a bed are often one dot,** and the people count of a bed follows | No rule reads a bed's count or asks how many are in a rest zone (D20) |
| E13 | **Two people who walk close together** may be one dot. Not known: in 43 hours two person-sized dots were up at once for 8 minutes | If they pass a door as one dot, one is counted. The shadow run is to show how often |
| E14 | **The readings stop** (server, Thread, sensor) | Silence alone means nothing: a sensor with nobody moving is silent too. The signals and counts stay as they are (D12). When the sensor counts as offline (design D8), every dot is dropped without being counted anywhere |
| E15 | **The sensor moves a dot at a stroke** | A jump of more than 2 m between two readings ends the dot and starts a new one |
| E16 | **The tracker leaves a dot behind where nobody is:** on the floor after a person has walked out of view, and at a door a person has gone through. It stays for minutes or hours with next to no points. Seen twice in one afternoon: one on the floor for over two hours, one at a door for 128 s while its person was inside | A dot outside a rest zone that a reading shows 2 min after its last sign of life is ended as if the sensor had dropped it (§4.7) |
| E17 | **A person goes through a room door and their dot stays in the doorway,** until a pet or nothing at all walks off with it. Seen once: the dot stood at a closet door for 23 s and then crept away along the wall, while its person was inside | A dot that a reading shows in a room door's strip 10 s after it last moved is ended there as if the sensor had dropped it, so its body is counted in. What moves that dot next is a new dot, and gets no credit (§4.7) |
| E18 | **A pet turns up at a door while a person is behind it.** Seen four times in one morning: cats came out of a bathroom, or sat down at its door and walked on, during the 50 minutes one person spent in there | Nothing is taken for a person at first sight. A dot first seen at a door somebody is counted behind needs less proof there, not none (§4.4) |
| E19 | **A walker cuts the corner of a rest zone** | Size is forgotten after 10 s in the zone, not on entering it (§4.2) |
| E20 | **A reading can repeat a dot's last sample** exactly (place and points): 0.1 % of the strong samples | It is no new measurement: no score counts it (§4.1) |
| E21 | **A machine is a dot like a person.** A humidifier on wheels beside two doors returned about 90 points, sample after sample, for the 40 minutes it ran alone in the room (2 of its 7,832 samples had under 40), and its dot went to and fro inside 16 × 31 cm. That passed for a person: the room was "up" for 35 of those minutes. The sensor shows whoever stands beside the machine in the machine's dot, and whoever walks away from there can take its number along | Nobody before it has come away from where it was first seen (§4.4). A dot that stays on one spot and never pauses is a thing: the engine ends it and counts it nowhere, and somebody can step into its dot and out of it (§4.7) |
| E22 | **Readings reach the engine late and in bunches.** On one controller 11 of 464 readings waited 0.16 to 0.64 s and the next came right behind; three times in three days a reading reached the recording computer 3 to 4 s late, with five or six behind it. None was lost. Timed by its arrival, a reading that waited makes a dot slow and the next one fast, and of readings that arrive together a step saw only the last: the door a dot was first seen at, or a dot's last reading at a door, was passed over | A reading is timed by the sensor's stamp, and every reading is looked at before the next one counts (§4.8, D26) |

## 4. The rules

The numbers are in `tools/presence_ref.py`, which is the contract in code
(D22). Times are counted in steps of 0.25 s, a dot's own times by the
sensor's clock (§4.8).

### 4.1 Dots

A dot lasts from the reading it first appears in to the reading its number is
missing from. Its speed is measured against its oldest sample of the last
0.6 s. **Has walked** means 75 cm or more from where it was first seen. **Has
come away** means 50 cm or more from there; a dot first seen inside a rest
zone has come away from the start. A reading that repeats a dot's last sample,
place and points, adds to no score.

### 4.2 Person-sized

Each moving sample adds (points − 60) / 25 to a score, at least −1 and at most
1; the score stays within ±3. One sample of 130 points or more clear of the
rest zone settles "big" at once.

| Score | Counts samples | Big at | Small at |
| --- | --- | --- | --- |
| Main | walking (over 40 cm/s), 0.5 to 3.8 m from the sensor, 60 cm clear of a rest zone | 2 | −3 |
| Bed-side | the same, and beside the rest zone out to 4.5 m once the dot has come 30 cm | 2 | – |
| Quick | moving at all (over 8 cm/s), otherwise as the main score | 1 | −3 |
| Lean | as quick, the points scaled to what a person returns at that range | below 0: "leans small" | |

"Big" from the main score stays until the dot rests; "small" needs more proof
than "big", because a person called small gets no light. The main, quick and
lean scores start again at the first reading 10 s or more after the dot went
into a rest zone, if no reading has shown it outside in between: on its way
across a corner of one it keeps what it showed, and a sleeper's dot that
something else walks off with starts from nothing. The bed-side score starts
again inside a rest zone, and when the dot has stood still for 10 s within
60 cm of one.

### 4.3 The map

Worked out from the drawn zones by rule, for any room (D21):

| Square | Rule |
| --- | --- |
| Rest, door strip | the squares of the zones with those roles |
| Ring | free squares touching a rest zone, corners included |
| Apron of a door | free squares that share an edge with its strip |
| Near floor | free squares within four squares of a door |
| Floor | the rest |

### 4.4 Who counts, and who is up

**Nobody before it has come away** (§4.1). A machine's dot is first seen where
the machine stands, and stays there (E21); a person's is first seen in a rest
zone, or walks. A dot that has come away **counts as a person** when it is
big; or when it has no verdict yet and one of these speaks for it:

- **far trust:** it was seen beyond 4.5 m out on the floor, did not lean small,
  and has walked since (somebody who came in by a far door). Kept until it is
  shown small or lies in a rest zone;
- **off the far side:** E6.

The quick score is enough in two places. At a door, strip or apron, for a dot
first seen there while somebody was counted behind it: once it has come away,
until it is credited or shown small. And in the strip of a room door, come
away or not: the strip is the owner's own drawing, and what is good enough in
it lights that door (up is another matter: that takes a dot that has come
away). A dot the engine had ended itself gets neither (§4.7). Whoever comes
out of a door is not taken for a person at first sight: a pet turns up there
as well (E18).

**Somebody is up** when a dot that counts and has come away is anywhere but in
a rest zone or its ring; or a dot in the ring that has come away is big by the
bed-side score or came off the far side. Standing at the bedside is not being
up; the first step away is.

### 4.5 Doors

Two kinds, chosen by the owner for each door zone:

| | Path door (bathroom) | Room door (closet) |
| --- | --- | --- |
| Meant for | a room people walk to at night | a small room whose light disturbs nobody |
| Lit by | a dot that counts, in the strip | a dot that counts or has walked, in the strip; or somebody counted in |
| Went in | a dot that counts is lost in strip or apron: people + 1 | the same; a dot that has walked and does not count, lost in the strip: unknown + 1 |
| Came out | a dot first seen in strip or apron while somebody is counted behind, once it is big and has come away: people − 1 | the same, and first seen on the near floor; big: people − 1, or unknown − 1 when no person is counted; has walked, and only unknown bodies are behind: unknown − 1 |
| Ends | nobody behind and nobody up for 20 s | strip empty for 3 s and nobody behind |
| Forgotten | people: 30 min after the last dot at the door | people: 30 min, unknown: 5 min after the last activity |

A dot waiting to be credited does not count as going in when it is lost at the
door. A dot that came out of a room door without being credited and is lost in
its strip again adds nobody while somebody is still counted behind: it is the
one who looked out. A door counts at most two of a kind.

### 4.6 The room

"Somebody is up" ends when no walker has been seen for 60 s, or for 3 min while
a person is counted behind any door: somebody in the bathroom will come back.
With 20 s the signal ended and came back within 30 s 36 times in the recording;
with these holds, 7 times (§6.1).

### 4.7 Dots the engine ends itself

The engine ends three kinds of dot itself. Only a reading does it: while the
sensor is silent, nothing is ended (E14). The first two are ended as if the
sensor had dropped them; the third is counted nowhere.

- **No sign of life:** a dot outside a rest zone that a reading shows 2 min
  after its last sign of life. A sign of life is a new sample of more than 5
  points, or a place more than 10 cm from where the quiet began. At a door it
  has gone in (§4.5), anywhere else it counts nowhere. In the 49 hours no dot
  of a person on the floor was quiet for 2 min: 91 of 140 quiet spells ended
  within 20 s, the longest of a person was about 110 s.
- **Still at a room door:** a dot in a room door's strip that a reading shows
  10 s after it last moved (a sample counts as moving above 8 cm/s). Somebody
  who stands there in view keeps the dot moving; a dot that readings show
  without any movement is a body out of view behind the door, or one standing
  dead still in the doorway. It has gone in like any dot lost there: a person
  if it counted as one, unknown if it had walked.
- **A thing:** a dot outside a rest zone that has stayed on one spot without a
  pause: 300 new samples of 40 points or more, each within 50 cm of where the
  count began. A weaker sample takes 30 off the count; 50 cm away, or inside a
  rest zone, the count starts again. A machine never pauses and a body does:
  alone in the room the humidifier of E21 went 4,663 samples (23 min) without
  one under 40 points and was a thing 91 s after it started, while the highest
  count a person or a pet reached in the 48 hours was 152. A thing has gone in
  nowhere, not even when it stands at a door. One kind has: a dot that had come
  away and counted as a person when its count ran full. The sensor left
  somebody's dot on a machine, and that person has ended there like any dot the
  sensor drops: at a door, gone in.

The sensor's number for a dot of the first two kinds is ignored from then on,
until it returns 30 points or stands 30 cm from where it was ended. Then it is
a new dot, and one **without credit:** it is not taken for the unknown body
walking out of a door, and the quick score is not enough for it at a room
door. It has to show its size like any dot on the open floor.

A thing's number is ignored until it is 50 cm from the spot. What leaves then
is a new dot with every credit: somebody who stood beside the machine walks
away with its number, and the sensor gives the machine another. They were
hidden in the thing's dot, so the door they may have come out of (§4.5) is the
one whose ground the new dot is first seen on, or else the one whose ground
the spot is on. Back within 50 cm of the spot before it has come away from
where it started anew, it is the thing again: the sensor moves a machine's dot
about too.

### 4.8 The sensor's time (D26)

Two clocks meet in the engine. The **steps** run on the engine's own: every
hold, every wait at a door and the forgetting of a count is a number of steps.
A **dot's times** are times between readings: its speed (§4.1), how long it
has been still, quiet or inside a rest zone (§4.2, §4.7). Those are the
sensor's. Each reading is timed by the difference between its stamp and the
stamp of the reading before; the moment it arrives decides only which step
sees it.

The engine's own clock says the time between two readings where one of them
has no stamp, where the stamp ran backwards (the sensor started again), and
where the two clocks differ about that time by more than 60 s.

**Every reading is looked at.** When a reading arrives and no step has run
since the one before, the two came in a bunch. The rules then look at the one
before first, as a step would, but no time passes: no hold and no wait moves
on. A change that look finds is told with the number of the step that is due
next.

Readings that arrive as the sensor sends them, 0.3 s apart, always have a
step between them: after the first reading the look never runs. With stamps
that agree with the arrival the times are the same.

## 5. Two or more people (D20)

- Every dot is judged on its own; nothing asks how many people there are.
- Doors count. Two people behind a room door keep it lit until the second one
  has come out. A person and a pet behind it: the pet is unknown and is
  forgotten 5 minutes after the last activity at the door.
- What counting costs: when a walk out is missed (E10), a count stays one too
  high until it is forgotten. A rule for one person only would have switched
  the light off at the next come-out.
- What it cannot do: E13. Two people the sensor shows as one dot are one to the
  engine.

## 6. What was measured

**The recording:** 48 hours of one bedroom between two changes of its zones
(two people, cats, a bathroom door and a closet door near the sensor), played
through the reference reading by reading. The rest zone is the bed as its
owner drew it at the end of those hours, 16 squares; while they ran, the zone
had 10 of them. Nobody wrote down what happened in those hours. What a dot was
is read from the dots themselves, and from how many person-sized dots went
through a door each way. **The simulation:** 40,960 scenes put together from
the tracks of that recording (one person, two people on their own ways, two
people together, nights with everybody asleep and pets about), run through the
same file. **The machine:** the 40 minutes the humidifier of E21 ran alone in
that room, about a metre from the sensor between its two doors, played through
the reference as recorded and put into the simulated scenes as one more dot.

### 6.1 The recording

| | Rules as first built | Rules now |
| --- | --- | --- |
| "Somebody is up": spells, minutes, the longest | 159, 384, 155 min | 101, 342, 27 min |
| ended and came back within 30 s | 36 times | 7 times |
| Path door lit: spells, minutes, the longest | 53, 408, 84 min | 54, 331, 77 min |
| Room door lit: spells, minutes, the longest | 30, 61, 37 min | 29, 61, 37 min |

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

The walks of the 31 hours that the sensor's own AI detection had labelled
were cut out of the recording. A walk from the bed starts when its dot last
stood still at the bed. "Up" came within 1 / 2 / 3 s of that in 84 / 98 /
100 % of 91 walks; of the 36 that began with the signal off, in 58 / 94 /
100 %. The path door was lit when a walker was lost at it, 66 times of 66. The
room door lit within 1 s of a dot reaching its strip 34 times of 35; the one
was a weak dot first seen at the door.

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

### 6.2 The simulation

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

With everybody asleep (113 nights): "up" started 4.8 times per 30 nights,
the path door 0.5 times, the room door 11.7 times.

Not met, and why:

- **"Up" within 1 s:** the radar needs the first steps to tell a person from a
  pet (E2). A second walker helps: one of the two is usually seen sooner.
- **"Up" ending on a person in view:** walkers whose returns stay weak all the
  way (E3, E7). As first built it was 44 to 75 per 1,000. Of the 24 to 33, 1 to
  4 come from E21: somebody the sensor finds standing in a room door's strip
  is not up before they have come away from that spot (§8).
- **The room door ending in time:** a walk out that is not seen as a person
  leaves the count standing until it is forgotten (E10).
- **A room door dark over the second of two people:** they went in as one dot
  (E13).
- **"Up" with everybody asleep:** about half of the starts come from one
  recorded track that is labelled a cat and returns like a person, the rest
  from far trust in a stray dot. The two recorded nights had none. A room door
  lights for a pet on purpose (§4.5).

The simulator has no scene with a pet at a door while a person is behind it:
E18 comes from the recording alone.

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

### 6.3 Late readings (D26)

**On a controller.** With the trace of #52, the readings one controller's
engine was given on one evening, 464 in 19 minutes, were set against the same
readings as a computer on the same network recorded them. The controller lost
none. Against the sensor's stamps it got them 6 ms late at the median and
22 ms at the 90th percentile, much as the computer did (6 and 15 ms), but
0.5 s at the 99th (the computer: 0.03 s): 11 readings, 1 in 42, waited 0.16 to
0.64 s, and what the sensor sent meanwhile came right behind. Given those
readings at the controller's moments, the reference told the same 4 changes
at the same steps as the controller.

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

## 7. Reference and vectors

`tools/presence_ref.py` is the rules as a program; the simulator of §6 runs
that very file. It writes `tests/fixtures/presence_vectors.jsonl`: scenes with
a known story (two people in a closet, a person and a cat, a pile carried in, a
dot left behind on the floor and at a door, a dot a cat walks off with, a cat
that comes out of the bathroom while somebody is in there, a sensor out of
reach, a machine beside a door, one that starts while somebody is behind that
door, one in a closet's doorway, somebody who comes out of a door in a
machine's dot, somebody whose dot stays on a machine in a doorway, a
controller that holds the readings for 2.6 s as somebody gets up, goes into
the bathroom and comes out, a sensor that starts again), one scene
for each number that scenes nobody planned do not already pin down, and scenes
nobody planned, twelve of them with readings that arrive late: 97 in all.
`src/aqara_matter/aqara/engine.lua` must give the same signals and counts on
every step of every scene. A mistake put into any of the 44 numbers on
purpose changes at least one scene; a test makes sure of it, and of the two
rules of §4.8: without the stamps, without the look, or with the stamps
believed across a restart, a scene tells another story, and a table holds
both engines to the time of each reading, to the millisecond. The vectors
hold made-up rooms, never a recording.

The Lua engine also gives the same result as the reference on every step of 81
recorded hours (1,175,931 steps, every reading with its stamp, three restarts
of the sensor and the evening with the machine among them), as recorded and
with stalls added, up to ten times as many and four times as long as measured;
in whatever order the dots of a reading are handed to it (the driver sorts them
by distance); and on 1,200 simulated scenes with one and two people, pets and
sleepers, their readings stamped and delivered with three times the measured
stalls. `aqara/shadow.lua`, which runs the
engine on the controller's clock with a timer for each step, shows the same
changes at the same steps in every scene (`tests/spec/shadow_spec.lua`).

## 8. Open

- How the sensor shows two people side by side (E13), and how often a walk out
  of a door is missed (E10): the shadow run.
- "Up" within a second of the first step, the room door ending in time, and a
  light raised over sleepers (§6.2). The simulator's pet tracks need a second
  look: one of them returns like a person.
- **A body dead still in a room door's strip for 10 s** that then walks away
  without ever returning like a person stays counted behind that door until it
  is forgotten (§4.7): 5 min for a cat that sat in the doorway. A person in
  view keeps the dot moving, and one who returns like a person is seen coming
  away: in 300 made-up cases each, nobody stayed counted with a person's
  returns, 220 did with those of a person carrying a pile.
- **A dot handed over at a door** from a person to a pet within 10 s, or at a
  path door at any time, is not covered (E17). Neither is a dot handed from
  one walker to another.
- **A door beyond 3.8 m:** the quick score does not reach it, so whoever comes
  out counts by far trust or once they are nearer. Not measured: both doors of
  the recorded room are within 2.5 m of the sensor.
- The first light for somebody who comes in by a far door: far trust waits for
  75 cm of travel, 1.5 s after the dot was first seen on the one walk logged.
- **Beside a machine** the sensor shows a person in the machine's dot, and the
  engine cannot see them there. Whoever steps from its side straight through a
  path door within a metre is not seen going in. Whoever walks up to it and
  stays is up for a minute or two more and no longer. Whoever leaves its side is
  taken for the one counted behind the door it stands by, if anybody is. On
  the evening of E21 that ended a count 7 min after it began; whether the
  right person was counted out is not known.
- **Somebody who moves on one spot without a pause** for a minute and a half,
  as on an exercise machine, is taken for a thing until they are 50 cm from
  that spot. In the 48 hours the highest count was 152 of the 300. How often
  the engine names a thing, and what it was: the shadow run.
- **Somebody the sensor finds standing,** in a doorway or on the floor, is
  nobody until they are 50 cm from there. So is somebody whose dot the sensor
  drops and starts anew where they stand. In the simulation that costs 1 to 4
  walks in 1,000 their "up" (§6.2); in the 48 hours it made one start 9 s
  late, for somebody standing in the bathroom's doorway (§6.1).
- **A machine in a room door's strip** lights that door each time it starts,
  for the minute and a half until it is a thing. One that stops sooner has
  gone in like anything the sensor drops there, and one that returns under 40
  points now and then is never a thing: the door stays lit. **A machine whose
  dot the sensor moves 50 cm** by itself has come away like a person, and if
  that happens more often than every 300 samples it is never a thing. The
  recorded machine's dot stayed within 31 cm for 40 minutes. A machine at the
  edge of a rest zone, or inside one, has not been tried: inside, the count
  does not run, and a dot first seen there has come away from the start.
- **Late readings** (§6.3). Why a controller holds 1 reading in 42 for up to
  0.6 s is not known: the network lost nothing, and the driver's log shows
  nothing else at those moments. What a late reading shows is told late by as
  much, and a hold that runs out within that time ends early or goes on (5 of
  the 12,288 simulated scenes with people up): the holds count steps from the
  moment the engine saw a walker, not from the sensor's time for them.
- **The speed window sits on the sensor's pace.** A dot's speed is measured
  against its oldest sample of the last 0.6 s (§4.1), and the sensor takes a
  reading every 0.301 s: the window holds one earlier sample or two, depending
  on a few milliseconds. The simulator's sensor reads every 0.25 s, where the
  window always holds two, so the simulation does not show it. Not changed
  with D26.
- **A come-out that looks small at first is not counted out later.** Somebody
  who steps out of a door with weak returns in the first samples is scored
  small, the come-out that was waiting is dropped, and the count stays until
  it is forgotten. Seen twice in three days: once under either way of timing,
  and once only when timed by the stamp (§6.3).
- **A sensor that starts again** and has by its next reading run longer than
  before is believed, up to a minute's difference between the clocks (§4.8):
  a dot's times can be off by that much, once. The readings of its first
  minute or two arrive in one burst and are taken as they come.
- **A controller that stands still for over a minute** is timed by arrival
  like before (§4.8): a dot then looks still for as long. One that was
  crossing a room door's strip is ended there and counted in, in the
  reference with a stall of 61 s and not with one of 59 s. Not seen on a
  running sensor.
- Whether 2 min and 10 s are the right waits before the engine ends a dot
  itself (§4.7). In the 48 hours it ended 16 dots for showing no life and 13
  for standing still at the closet door, and the closet's minutes did not
  change.
- Which attribute tells where the sensor sits on its grid. Attribute 2 of
  cluster 0x115FFC0A changed from 2 to 3 when the sensor was moved to another
  corner, and attribute 4 followed the height it was mounted at (1670, 2400).
  Seen on one sensor; a sensor on a wall has not been looked at.
- Names and form of the signals in Control4, once the shadow run is good.
