# The presence engine: who is up, who is behind a door

Status: **draft for the maintainer's review** (#47, design contract §5.10, D19
to D24). The engine runs in **shadow mode** only: it writes to the log what it
would report and changes nothing in Control4.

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
the sensor, two people and cats, and from simulated scenes built from that
recording (§6).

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

## 4. The rules

The numbers are in `tools/presence_ref.py`, which is the contract in code
(D22). Times are counted in steps of 0.25 s.

### 4.1 Dots

A dot lasts from the reading it first appears in to the reading its number is
missing from. Its speed is measured against its oldest sample of the last
0.6 s. **Has walked** means 75 cm or more from where it was first seen. A
reading that repeats a dot's last sample, place and points, adds to no score.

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

A dot **counts as a person** when it is big; or when it has no verdict yet and
one of these speaks for it:

- **far trust:** it was seen beyond 4.5 m out on the floor, did not lean small,
  and has walked since (somebody who came in by a far door). Kept until it is
  shown small or lies in a rest zone;
- **off the far side:** E6.

The quick score is enough in two places: in the strip of a room door; and at a
door, strip or apron, for a dot first seen there while somebody was counted
behind it, until it is credited or shown small. A dot the engine had ended
itself gets neither (§4.7). Whoever comes out of a door is not taken for a
person at first sight: a pet turns up there as well (E18).

**Somebody is up** when a dot that counts is anywhere but in a rest zone or its
ring; or a dot in the ring is big by the bed-side score or came off the far
side. Standing at the bedside is not being up; the first step away is.

### 4.5 Doors

Two kinds, chosen by the owner for each door zone:

| | Path door (bathroom) | Room door (closet) |
| --- | --- | --- |
| Meant for | a room people walk to at night | a small room whose light disturbs nobody |
| Lit by | a dot that counts, in the strip | a dot that counts or has walked, in the strip; or somebody counted in |
| Went in | a dot that counts is lost in strip or apron: people + 1 | the same; a dot that has walked and does not count, lost in the strip: unknown + 1 |
| Came out | a dot first seen in strip or apron while somebody is counted behind, once it is big: people − 1 | the same, and first seen on the near floor; big: people − 1, or unknown − 1 when no person is counted; has walked, and only unknown bodies are behind: unknown − 1 |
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

Two kinds of dot are ended by the engine as if the sensor had dropped them.
Only a reading does it: while the sensor is silent, nothing is ended (E14).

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

The sensor's number for that dot is ignored from then on, until it returns 30
points or stands 30 cm from where it was ended. Then it is a new dot, and one
**without credit:** it is not taken for the unknown body walking out of a
door, and the quick score is not enough for it at a room door. It has to show
its size like any dot on the open floor.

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
same file.

### 6.1 The recording

| | Rules as first built | Rules now |
| --- | --- | --- |
| "Somebody is up": spells, minutes, the longest | 159, 384, 155 min | 101, 342, 27 min |
| ended and came back within 30 s | 36 times | 7 times |
| Path door lit: spells, minutes, the longest | 53, 408, 84 min | 54, 331, 77 min |
| Room door lit: spells, minutes, the longest | 30, 61, 37 min | 29, 61, 37 min |

Every spell of a door's signal starts at the step it started at before (53 and
30 spells). Of the 159 starts of "somebody is up", 148 come within 0.5 s of
where they were, 6 come 0.75 to 4.25 s later and 5 are gone. Each difference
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
- **The 6 later starts** are people walking out of a door. They used to be
  taken for a person at first sight; now "up" waits for a person-sized return,
  about a second after the first step into the room, sooner when they stand
  in the doorway first.

The walks of the 31 hours that the sensor's own AI detection had labelled
were cut out of the recording. A walk from the bed starts when its dot last
stood still at the bed. "Up" came within 1 / 2 / 3 s of that in 84 / 98 /
100 % of 91 walks; of the 36 that began with the signal off, in 58 / 94 /
100 %. The path door was lit when a walker was lost at it, 66 times of 66. The
room door lit within 1 s of a dot reaching its strip 34 times of 35; the one
was a weak dot first seen at the door.

### 6.2 The simulation

| | Wanted | One person | Two, apart | Two, together |
| --- | --- | --- | --- | --- |
| "Up" within 1 s of the start of a walk from the bed | 99 % | 63.5 % | 78.3 % | 80.4 % |
| within 2 s | | 94.1 % | 96.6 % | 97.3 % |
| "Up" ends on a person in view, per 1,000 walks | under 1 | 22 | 30 | 23 |
| Path door lit before the person reaches it | 98 % | 99.9 % | 100 % | 100 % |
| Path door dark, share of the time somebody is inside | | 0.02 % | 0.04 % | 0.00 % |
| Path door ends within 60 s of back in bed | 95 % | 98.3 % | 96.3 % | 97.2 % |
| Room door lit within 1 s | 99 % | 98.0 % | 98.2 % | 98.0 % |
| Room door ends within 10 s of leaving | 95 % | 70.8 % | 74.0 % | 78.7 % |
| Room door never dark during a stay | 99.5 % | 99.8 % | 99.6 % | 99.6 % |
| Two behind a path door, one leaves: dark over the other | | | 0 of 544 | 0 of 1,301 |
| Two behind a room door, one leaves: dark over the other | | | 0 of 49 | 3 of 521 |

With everybody asleep (113 nights): "up" started 4.8 times per 30 nights,
the path door 0.5 times, the room door 11.7 times.

Not met, and why:

- **"Up" within 1 s:** the radar needs the first steps to tell a person from a
  pet (E2). A second walker helps: one of the two is usually seen sooner.
- **"Up" ending on a person in view:** walkers whose returns stay weak all the
  way (E3, E7). As first built it was 44 to 75 per 1,000.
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

## 7. Reference and vectors

`tools/presence_ref.py` is the rules as a program; the simulator of §6 runs
that very file. It writes `tests/fixtures/presence_vectors.jsonl`: scenes with
a known story (two people in a closet, a person and a cat, a pile carried in, a
dot left behind on the floor and at a door, a dot a cat walks off with, a cat
that comes out of the bathroom while somebody is in there, a sensor out of
reach), one scene for each number that scenes nobody planned do not already
pin down, and scenes nobody planned: 74 in all.
`src/aqara_matter/aqara/engine.lua` must give the same signals and counts on
every step of every scene. A mistake put into any of the 40 numbers on
purpose changes at least one scene; a test makes sure of it. The vectors hold
made-up rooms, never a recording.

The Lua engine also gives the same result as the reference on every step of 51
recorded hours (731,453 steps), in whatever order the dots of a reading are
handed to it (the driver sorts them by distance), and on 1,200 simulated scenes
with one and two people, pets and sleepers. `aqara/shadow.lua`, which runs the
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
- Whether 2 min and 10 s are the right waits before the engine ends a dot
  itself (§4.7). In the 48 hours it ended 16 dots for showing no life and 13
  for standing still at the closet door, and the closet's minutes did not
  change.
- Which attribute tells where the sensor sits on its grid. Attribute 2 of
  cluster 0x115FFC0A changed from 2 to 3 when the sensor was moved to another
  corner, and attribute 4 followed the height it was mounted at (1670, 2400).
  Seen on one sensor; a sensor on a wall has not been looked at.
- Names and form of the signals in Control4, once the shadow run is good.
