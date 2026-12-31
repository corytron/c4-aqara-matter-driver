# The presence engine: who is up, who is behind a door

Status: **approved by the maintainer**, 2026-12-28 (#47; design contract
§5.10, D19 to D32). In **Shadow** the engine only writes to the log what it
would report; in **On** programming hears it too (#55).

## 1. What it answers

The sensor reports where every dot is, four times a second. Zones and the
people count turn that into "the bed zone is occupied" and "2 people". They
cannot say who got out of bed, and they lose a person as soon as a door hides
them. The engine answers three questions instead:

| Signal | True while |
| --- | --- |
| **Somebody is up** (room; Somebody Up in programming) | a person walks about the room: not a sleeper turning over, not a pet |
| **Lit** (each door zone; Door In Use in programming) | somebody is at that door or counted behind it |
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
| The squares marked as entry and exit | attribute 18 of the same cluster and endpoint: one bitmap laid out like a zone's [sensor]. The owner marks them in the Aqara app; the driver only reads them (E29) |
| Which zones are rest zones and doors | the Zone Role of each zone's device (design §5.10) |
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
| E4 | **A sleeper's legs make a dot of their own** at the foot of the bed, and a cat that jumps off can leave with a sleeper's dot | What a dot showed of its size is forgotten once it has been in a rest zone for 10 s (§4.2); within 60 cm of the zone the first 30 cm do not count, but for what E24 and E27 let through |
| E5 | **Next to the bed a walking person returns more** than out on the floor (median 162 points against 94) | A second score that also counts beside the rest zone, so the first steps out of bed are enough |
| E6 | **The far side of a bed is beyond the judged range** in many rooms | Whoever leaves a rest zone there and comes 75 cm within 4 s is taken for a walker; a dot that creeps out is not. Sooner for one that keeps going (E27) |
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
| E21 | **A machine is a dot like a person.** A humidifier on wheels beside two doors returned about 90 points, sample after sample, for the 40 minutes it ran alone in the room, and its dot went to and fro inside 16 × 31 cm. That passed for a person: the room was "up" for 35 of those minutes. The sensor shows whoever stands beside the machine in the machine's dot, and whoever walks away from there can take its number along | Nobody before it has come away from where it was first seen (§4.4). A dot that stays on one spot and never pauses is a thing: the engine ends it and counts it nowhere, and somebody can step into its dot and out of it (§4.7) |
| E22 | **Readings reach the engine late and in bunches** (§6.3), and none is lost. Timed by its arrival, a reading that waited makes a dot slow and the next one fast, and of readings that arrive together a step saw only the last: the door a dot was first seen at, or a dot's last reading at a door, was passed over | A reading is timed by the sensor's stamp, and every reading is looked at (§4.8, D26) |
| E23 | **Somebody who steps out of a door can look small at first.** Half hidden by the frame, or standing in the doorway, a person returns few points for their first steps. In 57 hours 9 of the 47 dots the size test called small returned like a person 2 to 49 s later, 3 of them first seen at the bathroom door with somebody counted behind it (archive) | At a path door a dot waits to be counted out for as long as it lasts, whatever the size test says meanwhile (§4.5) |
| E24 | **Somebody who steps off a bed returns their strongest samples in the first 30 cm,** where nothing counts (E4). A typical walk gave 190 and 150 points at 0 and 16 cm and then needed two samples more: "up" came 1.25 s after the dot last stood still (median of 30 recorded walks, a reading every 0.3 s) | Those samples are held back, and count with the dot's first sample past the 30 cm if that one is a person's by itself and the dot left its rest within 2 s (§4.2) |
| E25 | **A dot shows in a room door's strip and is gone again, and nobody had walked there:** a pet that slips in beside the sensor, somebody inside who looks out, the door itself. Seen once: seven samples in 1.6 s, within 40 cm, counted a person behind a closet door, and it stayed lit for 37 minutes, through four visits and five minutes more (§6.1) | Only a dot that has come away counts as a person going in. One that counts in the strip without that is an unknown body (§4.5) |
| E26 | **A change waits for the quarter second to end.** Every start of a signal on the recording is made by a reading, and the next step told it 0.13 s later on average (§6.5) | The rules look at each reading when it arrives and tell at once what it changes (§4.8) |
| E27 | **Somebody who gets up keeps going further out,** sample after sample: 5 to 8 walking samples in a row at the median, each further than the one before; somebody who only stirs gives 2. Waiting for the 30 cm beside a rest zone (E24) or the 75 cm on its far side (E6) costs a reading or two, and a reading is 0.3 s | Two such samples of a person's strength settle it beside the zone (§4.2), three such samples and 45 cm on the far side (§4.4) |
| E28 | **Somebody comes back into view far from the sensor just as "up" runs out,** where nothing tells who they are until they have come 75 cm (E3). The signal ended on them and was back a second or more later | "Up" does not end while a dot out on the floor stirs that nobody has called small, for a minute at most (§4.6) |
| E29 | **Somebody comes in by a door far from the sensor** and stops there. Nothing tells who they are until they have come 75 cm (E3), and the room stays dark | Where the owner has marked that door as entry and exit, a dot first seen there raises "up" at its second live reading (§4.4) |
| E30 | **Somebody comes out of a door and returns few points near it.** The main score never called them a person; a few seconds later the bed-side score did. Nobody was counted out, and the door stayed in use until its forget time | For coming out, the bed-side score counts too (§4.5) |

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

**On the way to the 30 cm** the bed-side score counts nothing, but the walking
samples are added up, each as the score counts one, the sum without a limit.
It is added with the dot's first walking sample past the 30 cm or 60 cm clear
of the rest zone, if that sample returns 85 points or more, the sum is above
nothing and the dot left its rest no more than 2 s before (E24); otherwise it
is dropped there. A pet leaving with a sleeper's returns shows its own beyond,
and a dot that hangs about comes too late. The sum ends where the score starts
again.

**Two steps settle it before the 30 cm** (E27): of two walking samples
running, slower ones between them not counted, each returns 85 points or more,
and the second is further from the rest zone than the first and at least 15 cm
from where the dot left, no more than 2 s after it left. Further by any amount
will do: 1 cm further out, 18 cm on along the edge, settles it. A dot that
never rested, first seen beside the zone, is measured from where and when it
was first seen. The dot is big by the bed-side score at once. *The price:* a
sleeper's dot that strays 15 to 30 cm out in two such samples, or a pet that
leaves with a sleeper's returns that far, is up, where E24 alone held it back.
It is person-sized at doors as well, until it is shown small or rests again:
with 60 points a sample from there on it lights a path door and is counted in,
where without E27 nothing happens. What stays held back is a stray of one
sample, one under 15 cm, and one whose second sample is no further from the
zone (§6.5).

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

**Nobody before it has come away** (§4.1), but for a newcomer at a marked
entrance, below. A machine's dot is first seen where the machine stands, and stays there (E21); a person's is first seen in a rest
zone, or walks. A dot that has come away **counts as a person** when it is
big; or when it has no verdict yet and one of these speaks for it:

- **far trust:** it was seen beyond 4.5 m out on the floor, did not lean small,
  and has walked since (somebody who came in by a far door). Kept until it is
  shown small or lies in a rest zone;
- **off the far side** (E6): beyond 4.5 m when it left its last rest, or first
  seen out there, it came 75 cm from that place within 4 s. For a dot that has
  rested, in a rest zone or still beside one, 45 cm within 2 s are enough if
  its last three samples were walking and each was further from that place
  than the one before (E27). It tells no pet from a person (§8).

The quick score is enough in two places. At a door, strip or apron, for a dot
first seen there while somebody was counted behind it: once it has come away,
until it is credited, and not while it is shown small. And in the strip of a
room door, come away or not: the strip is the owner's own drawing, and what is
good enough in it lights that door (being up, or going in as a person, takes a
dot that has come away: E21, E25). A dot the engine had ended itself gets
neither (§4.7). Whoever comes out of a door is not taken for a person at first
sight: a pet turns up there as well (E18).

**Somebody is up** when a dot that counts and has come away is anywhere but in
a rest zone or its ring; or a dot in the ring that has come away is big by the
bed-side score or came off the far side. Standing at the bedside is not being
up; the first step away is.

**A newcomer at a marked entrance** (E29, design D31) is the one exception to
coming away first. The *entrance squares* are the squares marked as entry and
exit and those touching them, corners included, less rest zones and their ring,
door strips and aprons. A mark on a door zone's square or touching one, corners
included, is left out before that: **those marks get nothing from this rule,**
because the engine already counts who is behind that door. An entrance's other
marks still count. With no marks nothing changes.

A dot first seen on an entrance square raises "up" once, as a walker does, at
its second live reading: a new sample of more than 5 points. It has to be out
on the floor, neither shown small nor leaning small; until it is, the raise
waits, and lying in a rest zone cancels it. A dot the engine had ended itself
and one that leaves a thing's spot (§4.7) get none. The dot does not count as
a person for it and is no walker from then on: "up" ends after its normal wait
(§4.6) unless the dot earns trust as above. *The price:* "up" also starts for
somebody who only stands at that door, for a pet there that does not lean
small (beyond 3.8 m none does), and for a machine there each time it starts.
And the raise holds a lit path door as any walker does: its 20 s start again.

### 4.5 Doors

Two kinds, chosen by the owner for each door zone:

| | Path door (bathroom) | Room door (closet) |
| --- | --- | --- |
| Meant for | a room people walk to at night | a small room whose light disturbs nobody |
| Lit by | a dot that counts, in the strip | a dot that counts or has walked, in the strip; or somebody counted in |
| Went in | a dot that counts and has come away is lost in strip or apron: people + 1 | the same; a dot that has walked and does not count, or counts and has not come away (E25), lost in the strip: unknown + 1 |
| Came out | a dot first seen in strip or apron while somebody is counted behind, once it is shown person-sized and has come away: people − 1 | the same, and first seen on the near floor; person-sized: people − 1, or unknown − 1 when no person is counted; has walked, and only unknown bodies are behind: unknown − 1 |
| Ends | nobody behind and nobody up for 20 s | strip empty for 3 s and nobody behind |
| Forgotten | people: the door's forget time after the last dot at the door | people: the door's forget time after the last activity; unknown: 5 min, or the door's time if that is shorter |

**Shown person-sized** is, for coming out of either kind of door, big by the
main score, or big by the bed-side score and not shown small (E30, design
D32). *The price:* a pet that comes out and passes a rest zone's side can
count a person out, as before E30 and hardly more often. *Not covered:*
somebody who comes out weakly and does not pass a rest zone (E10).

A dot waiting to be credited does not count as going in when it is lost at the
door. At a path door it waits for as long as it lasts, whatever the size test
says meanwhile: a small verdict can turn (E23), and a pet that stays small
counts nobody out. At a room door a small verdict ends the wait, unless an
unknown body is counted behind. A dot that came out of a room door without
being credited and is lost in its strip again adds nobody while somebody is
still counted behind: it is the one who looked out. A door counts at most two
of a kind.

**The forget time** is the owner's for each door, 1 to 120 min, 30 if nothing
is set (design D28): a walk-in closet is left within minutes, a bathroom is
not. It is how long a missed walk out (E10) keeps a door in use, and whoever
stays inside longer without coming back to the door is forgotten. The engine
takes a new time while it runs: the counts stay, the time since the last
activity goes on, and the next step goes by the new time. It ends a path door
that nobody is counted behind: such a door stays lit while somebody is up, but
no longer than its forget time after the last dot at it, so with a short time
it goes off while somebody still walks the room. How often a time
under 30 min forgets somebody has not been measured.

### 4.6 The room

"Somebody is up" ends when no walker has been seen for 45 s (design D29), or
for 3 min while a person is counted behind any door: somebody in the bathroom
will come back. In 48 recorded hours the signal ended and came back within 30 s
36 times with 20 s, 11 times with 45 s and 7 times with 60 s (§6.7).

**It does not end while somebody out on the floor stirs** (E28): while a dot
outside every rest zone and its ring, not shown small, has moved (over 8 cm/s)
or appeared within the last 10 s. That puts the end off by 60 s at most, or a
machine that is never taken for a thing (§8) would hold it for as long as it
runs. Such a dot never starts "up", nor does it start the 45 s again. A dot
the engine had ended itself (§4.7) has not appeared when it wakes.

**The waits are values of the engine** (design D30): the 45 s, the 3 min and a
path door's 20 s are its defaults. Another one counts from the next step on,
and nothing counted is lost. Only a development build sets one. An "up" under
10 s can last 10 s, because of the stir above.

### 4.7 Dots the engine ends itself

The engine ends three kinds of dot itself. Only a reading does it: while the
sensor is silent, nothing is ended (E14). The first two are ended as if the
sensor had dropped them; the third is counted nowhere.

- **No sign of life:** a dot outside a rest zone that a reading shows 2 min
  after its last sign of life. A sign of life is a new sample of more than 5
  points, or a place more than 10 cm from where the quiet began. At a door it
  has gone in (§4.5), anywhere else it counts nowhere. The
  longest quiet of a person on the floor was about 110 s (archive).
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
  in 48 hours the highest count of a person or a pet was 152 (archive). A thing has gone in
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
it counts for.

The engine's own clock says the time between two readings where one of them
has no stamp, where the stamp ran backwards (the sensor started again), and
where the two clocks differ about that time by more than 60 s.

**Every reading is looked at when it arrives** (E26). The rules look at it
as a step would, but no time passes: no hold and no wait moves on. What that
changes is told at once, with the number of the step that is due next, and
of readings that come in a bunch none is passed over (E22). Somebody a look
finds going in at a room door went in at that step: the door's quiet counts
from there. Steps go on counting the time, and tell what time alone changes.

## 5. Two or more people (D20)

- Every dot is judged on its own; nothing asks how many people there are.
- Doors count. Two people behind a room door keep it lit until the second one
  has come out. A person and a pet behind it: the pet is unknown and is
  forgotten 5 minutes after the last activity at the door, or sooner (§4.5).
- What counting costs: when a walk out is missed (E10), a count stays one too
  high until it is forgotten.
- What it cannot do: E13. Two people the sensor shows as one dot are one to the
  engine.

## 6. What was measured

**The recording:** 48 hours of one bedroom (two people, cats, a bathroom door
and a closet door near the sensor; §6.5 has 92 hours), played through the
reference reading by reading. The rest zone is the bed, 16 squares. Nobody
wrote down what happened: what a dot was is read from the dots themselves, and
from how many person-sized dots went through a door each way.

**The simulation:** 16,384 scenes put together from the tracks of that
recording (one person, two people on their own ways, two together, nights with
everybody asleep and pets about), run through the same file at the sensor's
own pace: a reading every 0.30 s, one in twenty left out for the whole room.
The figures for a machine and those of §6.3, §6.4 and §8 come from an earlier
simulation at 0.25 s (#62).

### 6.1 The recording

| | Rules as first built | Rules now |
| --- | --- | --- |
| "Somebody is up": spells, minutes, the longest | 159, 384, 155 min | 101, 339, 27 min |
| ended and came back within 30 s | 36 times | 7 times |
| Path door lit: spells, minutes, the longest | 53, 408, 84 min | 55, 326, 61 min |
| Room door lit: spells, minutes, the longest | 30, 61, 37 min | 33, 39, 11 min |

"Rules now" are those before E27, which moves starts by a sample or two and
adds none (§6.5), before E28 (§6.6) and with a wait of 60 s (§6.7). Each
difference was looked up in the raw readings:
[`archive/presence-engine-measured.md`](archive/presence-engine-measured.md).

### 6.2 The simulation

| | Wanted | One person | Two, apart | Two, together |
| --- | --- | --- | --- | --- |
| "Up" within 1 s of the start of a walk from the bed | 99 % | 70.0 % | 81.9 % | 84.8 % |
| within 2 s | | 95.2 % | 96.8 % | 97.3 % |
| "Up" ends on somebody who walks, per 1,000 walks | under 1 | 0 | 0.9 | 1.0 |
| "Up" ends on a person in view, walking or not, per 1,000 walks | | 18 | 28 | 32 |
| Path door lit before the person reaches it | 98 % | 99.6 % | 99.0 % | 99.5 % |
| Path door dark, share of the time somebody is inside | | 0.28 % | 0.72 % | 0.50 % |
| Path door ends within 60 s of back in bed | 95 % | 97.4 % | 94.7 % | 95.0 % |
| Room door lit within 1 s | 99 % | 96.4 % | 97.9 % | 96.8 % |
| Room door ends within 10 s of leaving | 95 % | 87.5 % | 82.7 % | 92.4 % |
| Room door never dark during a stay | 99.5 % | 99.6 % | 99.4 % | 99.4 % |
| Two behind a path door, one leaves: dark over the other | | | 2 of 249 | 0 of 648 |
| Two behind a room door, one leaves: dark over the other | | | 0 of 17 | 2 of 247 |

With everybody asleep (34 nights, a pet about 3.6 times a night): "up"
started 7.0 times per 30 nights, the path door 5.3 times, the room door 10.6
times.

Not met, and why:

- **"Up" within 1 s:** the radar needs the first steps to tell a person from a
  pet (E2), and a reading comes every 0.30 s.
- **"Up" ending on a person in view** (§6.6)**, a path door dark all through a stay:**
  walkers whose returns stay weak all the way (E3, E7), and somebody the
  sensor finds standing in a room door's strip (E21, §8).
- **The room door ending in time:** somebody who went in person-sized and
  walks out returning like a pet leaves the count standing until it is
  forgotten (E10): one simulated visit in five to eight. On the recording 22
  of 24 were counted out within 6 s.
- **A door dark over the second of two people:** at a room door they went in
  as one dot (E13); the two at a path door have not been looked up.
- **"Up" with everybody asleep:** 5 of the 8 starts are one recorded pet of
  15 that returns like a person; 3 are made-up pets leaving the bed. One of three recorded nights
  had a start that nothing proves (§8). A room door lights for a pet on
  purpose (§4.5).

**With a machine in the room** "up" never starts for it, and every walk and
door is as without it, except where it stands in a room door's strip (§8,
archive).

### 6.3 Late readings (D26)

With stalls as measured added to 55 recorded hours, a run timed by arrival
gained or lost 31 of 665 changes; with D26 none (archive).

### 6.4 Coming out small (E23)

On 57 recorded hours three counts that stood until they were forgotten end with
the visit or nearly so (archive).

### 6.5 First light off a bed (E24, E26, E27)

**On the recording,** the 30 walks from the bed that begin with "up" off and
leave the bedside, timed from when the dot last stood still to when "up" is
told: within 1 s for 77 % of them, 67 % without E27, and 0.79 s at the median
instead of 0.89 s (table: archive). No walk is later. On 92 hours "up" has the
same 199 spells, none new and none later. The numbers of E27 were chosen on these walks.

**In the simulation** "up" came within 1 s 4 to 7 points more often (archive).
Simulated sleepers never leave their zone: for what E27 lets through, the
recording is the evidence.

### 6.6 Back into view (E28)

At a wait of 60 s, in the simulation, "up" ended on somebody who walks 0 / 0 /
1.5 times per 1,000 walks instead of 3.2 / 9.0 / 3.4 (archive).

### 6.7 45 s instead of 60 s (D29)

On 92 recorded hours "up" lasts 44 min less, and ended and came back within
30 s 25 times instead of 20 (archive).

### 6.8 A marked entrance (E29)

In one house, at a door far from the sensor, beyond the range where the engine
judges size, the median wait fell from 1.8 s to 0.3 s, and about nine in ten of
some forty walk-ins in the dark came within a second. The cost was a few extra
starts a day by a dot at that door that did not come in; who it was is not
known. The path door went off 14 s later once on the recording, and later in 1
to 2 % of the simulated scenes, by about half a minute at the median and a few
minutes at worst. The rule was chosen on those same entries, and the
recording has too few nights to give a rate of extra starts at night.

## 7. Reference and vectors

`tools/presence_ref.py` is the rules as a program; the simulator of §6 runs
that very file. It writes `tests/fixtures/presence_vectors.jsonl`: scenes with
a known story for the edge cases of §3 (people, pets and piles at a closet
and a bathroom door, a dot in a doorway that nobody walked to, dots left
behind or walked off with, sleepers and first steps off a bed, a sensor out
of reach or starting again, a machine beside a door and in a doorway, a
controller that holds its readings for 2.6 s), one scene for each number
that scenes nobody planned do not already pin down, and scenes nobody
planned, twelve of them with readings that arrive late and four with marked
entrances: 148 in all. A door of a
scene that names no forget time has 30 min.
`src/aqara_matter/aqara/engine.lua` must give the same signals and counts on
every step of every scene. A mistake put into any of the 54 numbers on
purpose changes at least one scene; a test makes sure of it, and of the two
rules of §4.8: without the stamps, without the look, or with the stamps
believed across a restart, a scene tells another story, and a table holds
both engines to the time of each reading, to the millisecond. The vectors
hold made-up rooms, never a recording.

The Lua engine also gives the reference's result on every step of 137 recorded
hours (1,979,930 steps, every reading with its stamp), with marked entrances
and without, and on 1,500 made-up scenes whose marks change half way (earlier
runs: archive).

`aqara/shadow.lua`, which runs the engine on the controller's clock with a
timer for each step, shows the same changes at the same steps in every scene
(`tests/spec/shadow_spec.lua`); in On the devices' variables and events follow
them (`presence_device_spec.lua`).

## 8. Open

- How the sensor shows two people side by side (E13), and how often a walk out
  of a door is missed (E10): the shadow run.
- The room door ending in time (§6.2).
- **A pet that returns like a person,** as one recorded pet of 15 does beside
  a bed, is up: in the simulation about one night in four (§6.2). Nothing in
  its dot tells it from a person who returns little; how often it happens, On
  will show.
- **Far out,** beyond 4.5 m, a dot that has moved is trusted without a size,
  a pet that leaves the far side of a bed like a person. In three recorded
  nights that happened once; what the dot was is not known.
- **A body dead still in a room door's strip for 10 s** that then walks away
  without ever returning like a person stays counted behind that door until it
  is forgotten (§4.7): 5 min for a cat that sat in the doorway. A person in
  view keeps the dot moving, and one who returns like a person is seen coming
  away; one who carries a pile often is not (archive).
- **A dot handed over at a door** from a person to a pet within 10 s, or at a
  path door at any time, is not covered (E17). Neither is a dot handed from
  one walker to another.
- **A door beyond 3.8 m:** the quick score does not reach it, so whoever comes
  out counts by far trust or once they are nearer. Not measured: both doors of
  the recorded room are within 2.5 m of the sensor.
- Somebody who comes in by a far door where no square is marked, or only squares
  on or touching a door zone, still waits for 75 cm of travel (E29).
- **Beside a machine** the sensor shows a person in the machine's dot, and the
  engine cannot see them there. Whoever steps from its side straight through a
  path door within a metre is not seen going in. Whoever walks up to it and
  stays is up for a minute or two more and no longer. Whoever leaves its side is
  taken for the one counted behind the door it stands by, if anybody is. That
  happened once (archive).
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
  dot the sensor moves 50 cm** by itself has come away like a person, and is
  never a thing if that happens within every 300 samples. At the edge of a
  rest zone, or inside one, a machine has not been tried: inside, the count
  does not run, and a dot first seen there has come away from the start.
- **Late readings** (§6.3). Why a controller holds readings is not known. A hold
  that runs out meanwhile ends early or goes on (archive).
- **First light** (§6.5) within 1 s in 99 % of the walks is out of reach of
  these rules: on one or two samples a stir looks the same (#70). Of
  made-up pets that leave on the far side of a bed two in three are up.
- **A rest zone drawn smaller than the bed:** whoever moves 30 cm out of it,
  or 15 cm in two strong samples, and returns like a person is up, a sleeper
  too (archive).
- **At a room door a small verdict still ends the wait** (E23). Waiting on would
  end "up" in time in 0.2 to 0.8 % more of the simulated walks; what it does
  with a pet at that door is not known (archive).
- **A sensor that starts again,** and **a controller that stands still for over
  a minute,** can put a dot's times off by up to a minute, or the stall, once
  (§4.8, archive).
- Whether 2 min and 10 s are the right waits before the engine ends a dot
  itself (§4.7).
- Which attribute tells where the sensor sits: attribute 2 of cluster
  0x115FFC0A may (archive).
- The signals with lights on them (D27): not measured yet.
