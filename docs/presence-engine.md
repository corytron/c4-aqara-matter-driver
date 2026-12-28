# The presence engine: who is up, who is behind a door

Status: **draft for the maintainer's review** (#47, design contract §5.10, D19
to D23). The engine runs in **shadow mode** only: it writes to the log what it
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

From 43 hours recorded in a bedroom with a bathroom door and a closet door near
the sensor, two people and cats, and from 139,264 simulated scenes built from
that recording.

| | What happens | What the engine does |
| --- | --- | --- |
| E1 | **A pet is a dot like a person.** With AI person detection off the sensor calls everything a person; with it on it calls a person who leaves the bed an interference dot | Its own size test (§4.2). The sensor's target type is not used |
| E2 | **Size shows only while a dot walks.** Between 0.5 m and 3 m from the sensor a walking person returns 90 to 120 points and a cat 30 to 40; a dot that stands still returns next to nothing | Only moving samples are scored. A verdict stays until the opposite one is reached |
| E3 | **Beyond 3.8 m nothing can be told:** a person returns about 35 points there | Far trust (§4.4): cats are hardly ever held as a dot beyond 4.5 m (4 of about 600 samples, against 2,450 of people) |
| E4 | **A sleeper's legs make a dot of their own** at the foot of the bed, and a cat that jumps off can leave with a sleeper's dot | Everything a dot showed inside a rest zone is forgotten when it leaves; within 60 cm of the zone the first 30 cm do not count |
| E5 | **Next to the bed a walking person returns more** than out on the floor (median 162 points against 94) | A second score that also counts beside the rest zone, so the first steps out of bed are enough |
| E6 | **The far side of a bed is beyond the judged range** in many rooms | Whoever leaves a rest zone there and comes 75 cm within 4 s is taken for a walker; a dot that creeps out is not |
| E7 | **A person carrying a pile looks like a cat** | A room door lights for anything that walked in (§4.5), and counts it as unknown |
| E8 | **People are first seen up to 1 m from a door** when they come out, sometimes 2 m | The apron and the near floor (§4.3) |
| E9 | **A dot at a door is not always somebody coming out:** a cat can turn up there while a person is inside | A come-out counts only once the dot looks person-sized; one that only walked counts against unknown bodies, and only when nobody proven is inside |
| E10 | **A walk out of a room is sometimes missed altogether:** the person is first seen again metres away. Seen once in about 18 closet visits | The counts are forgotten some time after the last activity at the door (§4.6). Until then the light stays on: too long is better than dark over somebody |
| E11 | **A dot that stands still is dropped** after 10 to 13 s and comes back as a new dot | A new dot starts with no verdict. Somebody standing in the room without a dot is not seen: no rule can help |
| E12 | **Two people in a bed are often one dot,** and the people count of a bed follows | No rule reads a bed's count or asks how many are in a rest zone (D20) |
| E13 | **Two people who walk close together** may be one dot. Not known: in 43 hours two person-sized dots were up at once for 8 minutes | If they pass a door as one dot, one is counted. The shadow run is to show how often |
| E14 | **The readings stop** (server, Thread, sensor) | Silence alone means nothing: a sensor with nobody moving is silent too. The signals and counts stay as they are (D12). When the sensor counts as offline (design D8), every dot is dropped without being counted anywhere |
| E15 | **The sensor moves a dot at a stroke** | A jump of more than 2 m between two readings ends the dot and starts a new one |

## 4. The rules

The numbers are in `tools/presence_ref.py`, which is the contract in code
(D22). Times are counted in steps of 0.25 s.

### 4.1 Dots

A dot lasts from the reading it first appears in to the reading its number is
missing from. Its speed is measured against its oldest sample of the last
0.6 s. **Has walked** means 75 cm or more from where it was first seen.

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

"Big" from the main score stays until the dot rests again; "small" needs more
proof than "big", because a person called small gets no light. All scores start
again inside a rest zone; the bed-side score also when the dot has stood still
for 10 s within 60 cm of one.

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
- **came-out trust:** it was first seen at a door somebody is counted behind;
- **off the far side:** E6.

In the strip of a room door the quick score is enough.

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

"Somebody is up" ends when no walker has been seen for 20 s, or for 60 s while
a person is counted behind any door: somebody in the bathroom will come back.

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

On the 43 hours (31 of them with labels from the sensor's AI detection), with
the rules for one body behind a room door; and on the simulated scenes.

| | Recording | Simulation |
| --- | --- | --- |
| "Up" within 1 / 2 / 3 s of a walk from the bed | 79 / 97 / 99 % of 112 | 73 / 97 / 99 % of 30,766 |
| "Up" with everybody asleep | 0 in 11 hours of night | 1.3 per 30 nights |
| Path door lit when the person reaches it | 61 of 61 | 99.9 % |
| stays lit through the stay | 59 of 61 | 100 % |
| Room door lit within 1 s | 11 of 11 | 99.5 % |
| ends within 10 s of leaving | 9 of 11 within 15 s | 72 % |
| stays lit over a person inside | – | 99.3 % |

Not met yet: "up" within 1 s (the radar needs the first steps to tell a person
from a pet), and the room door ending within 10 s (a walk out that is not seen
as a person keeps the count until it is forgotten). The door counts of §4.5
are newer than these runs. They gave the same lights on the whole recording
except in two afternoons of carrying clothes to a closet, where the light
stayed on up to 5 minutes longer (E10).

## 7. Reference and vectors

`tools/presence_ref.py` is the rules as a program. It gives the same lights as
the simulator on every one of the 615,771 steps of the recording. It writes
`tests/fixtures/presence_vectors.jsonl`: scenes with a known story (two people
in a closet, a person and a cat, a pile carried in, a sensor out of reach), one
scene for each number of the tracker and the size test, and scenes nobody
planned. `src/aqara_matter/aqara/engine.lua` must give the same signals and
counts on every step of every scene. A mistake put into any of the 32 numbers
on purpose changes at least one scene; a test makes sure of it. The vectors
hold made-up rooms, never a recording.

The Lua engine also gives the same result as the reference on every step of the
recording, in whatever order the dots of a reading are handed to it (the driver
sorts them by distance). `aqara/shadow.lua`, which runs the engine on the
controller's clock with a timer for each step, shows the same changes at the
same steps in every scene (`tests/spec/shadow_spec.lua`); 39 mistakes put into
the wiring on purpose each make a test fail.

## 8. Open

- How the sensor shows two people side by side (E13), and how often a walk out
  of a door is missed (E10): the shadow run.
- The room door ending in time (§6).
- Which attribute tells where the sensor sits on its grid. Attribute 2 of
  cluster 0x115FFC0A changed from 2 to 3 when the sensor was moved to another
  corner, and attribute 4 followed the height it was mounted at (1670, 2400).
  Seen on one sensor; a sensor on a wall has not been looked at.
- Names and form of the signals in Control4, once the shadow run is good.
