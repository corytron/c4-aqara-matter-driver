"""The presence engine, reference implementation (docs/design.md, section 5.10).

The driver's Lua engine (src/aqara_matter/aqara/engine.lua) is held to this file step for step by the test vectors that
`python3 tools/presence_ref.py vectors` writes. Change a rule here first, then there, then write the vectors again.

What goes in: every positions reading of one sensor, as (time in ms, [(id, x, y, dynPnts, mmsPnts), ...], the sensor's
own stamp for it), and the squares of the zones with a role: the rest zones (bed, sofa) and the door zones (the strip
of floor in front of a door to a room the sensor cannot see), and the squares the owner marked as entry and exit, if
there are any. What comes out, four times a second: "somebody is up"
for the room, and for every door "lit" (somebody is at or behind it) with how many people and how many unknown bodies
are counted behind it.

Nothing here knows a room: the squares come from the zones drawn on the sensor, the margins around them are worked
out by rule (derive), and every number is in the tables below.

All comparisons of places, distances, speeds and times are made on whole numbers (cm, ms), so the Lua port agrees to
the last bit; only the size scores are floating point, added up in the same order there.
"""

import itertools
import math
import random
import sys

STEP = 250  # ms between two steps
CELL, X0, COLS, ROWS = 50, -400, 16, 20  # the sensor's grid: squares of 50 cm, 16 wide from x = -400, 20 deep
FLOOR, REST, RING, NEAR = 0, 1, 2, 3  # what a square is to the engine; door i: strip 4 + 2 i, apron 5 + 2 i
PATH, ROOM = "path", "room"  # the two kinds of door
LONG_AGO = 1 << 30

# The rules' numbers, in steps where they are times. The first three are what a running engine starts with: set_wait().
HOLD = 80  # no walker for this long and nobody counted behind it: a path door's signal ends (20 s)
UP_HOLD = 180  # no walker for this long: the room signal ends (45 s)
UP_HOLD_BEHIND = 720  # the same while somebody is counted behind a door (3 min)
STIR = 40  # and not within this of a stir of a dot out on the floor (10 s) ...
STIR_MOST = 240  # ... which puts the end off by no more than this (60 s)
MOST = 2  # the most a door counts of one kind
EMPTY = 12  # a room door's strip is empty this long and nobody is counted behind it: its signal ends (3 s)
FORGET = 7200  # after the last activity at a door, people counted behind it are forgotten (30 min, or the door's own)
FORGET_UNKNOWN = 1200  # unknown bodies behind a room door (5 min, or the door's own time if that is shorter)
RING_SQUARES = 1  # the ring around a rest zone
PICKUP_SQUARES = 4  # around a door: a dot first seen here can be somebody who came out of a room door
ENTRY_DOOR = 1  # a mark this close to a door's strip, or on it, is left out
ENTRY_SQUARES = 1  # around every other mark: a dot first seen here is a newcomer at an entrance
ENTRY_LIVE = 2  # and raises "somebody is up" at this many live readings

# The tracker's and the size test's numbers (cm, ms, radar points).
SLIP = 60000  # the sensor's clock is believed while it differs by no more than this from the engine's about one gap
JUMP2 = 200 * 200  # a dot that jumps further than 2 m between two readings is a new dot
BACK, BACK_MIN = 600, 150  # speed is measured against the oldest sample of the last 0.6 s, at least 0.15 s old
WALK2, ANY2 = 40 * 40, 8 * 8  # cm/s, squared: walking; moving at all
BAND0, BAND1, BAND_REST, FAR = 50 * 50, 380 * 380, 450 * 450, 450 * 450  # cm from the sensor, squared
BESIDE2 = 60 * 60  # closer than this to a rest zone, the returns may be the sleeper's
GATE2 = 30 * 30  # beside a rest zone a sample counts once the dot has come this far from where it left
CARRY_MS = 2000  # what it returned on the way there counts too, if it got there within this of leaving its rest
EDGE2 = 15 * 15  # before that, two samples of a person running are enough, the second further out and this far on
SPOT2 = 50 * 50  # one spot: closer than this to where a dot was first seen, or to where its steady count began
MOVED2 = 75 * 75  # "has moved": this far from where it was first seen
QUICK2, QUICK_MS = 75 * 75, 4000  # left the rest zone far out and came this far within this time
SHORT2, SHORT_MS, STRIDES = 45 * 45, 2000, 3  # or this far within this, its last so many samples each further on
STILL_MS = 10000  # still for this long: right beside a rest zone it rests, in a room door's strip it is ended
KEEP_MS = 10000  # what a dot showed of its size is kept for this long inside a rest zone
QUIET_MS = 120000  # outside a rest zone, no sign of life for this long: the dot is ended
THING, THING_PTS, THING_DROP = 300, 40, 30  # samples on one spot that make a thing; their points; a weaker one's cost
LIFE, LIFE2 = 5, 10 * 10  # a sign of life: a sample above 5 points, or 10 cm from where the quiet began
WAKE, WAKE2 = 30, 30 * 30  # an ended dot starts anew on a sample of 30 points, or 30 cm from where it stood
MID, WIDTH, STRONG, LIMIT = 60.0, 25.0, 130, 3.0  # the score: (points - 60) / 25 a sample, within -1..1, kept in -3..3
BIG, SMALL, BIG_QUICK = 2.0, -3.0, 1.0  # verdicts at these scores
USUAL = ((290.0, 105.0), (350.0, 43.0))  # a walking person's usual points up to 2.9 m and from 3.5 m


def clamp(v, lo, hi):
    return lo if v < lo else hi if v > hi else v


def derive(rest, doors, ring=None, pickup=None):
    """The engine's map of the sensor's grid, from the drawn zones alone: grid[row][column].

    rest: the squares (column, row) of all rest zones; doors: [(kind, squares), ...] in the order of their zone numbers.
    Ring: the free squares within `ring` of a rest square, corners included. Apron of a door: the free squares that
    share an edge with its strip (a square that touches two doors goes to the later one). Near floor: the free squares
    within `pickup` of any strip. Everything else is floor.
    """
    ring = RING_SQUARES if ring is None else ring
    pickup = PICKUP_SQUARES if pickup is None else pickup
    g = [[FLOOR] * COLS for _ in range(ROWS)]
    for c, r in rest:
        g[r][c] = REST
    for i, (_, squares) in enumerate(doors):
        for c, r in squares:
            g[r][c] = 4 + 2 * i
    drawn = [row[:] for row in g]
    for r in range(ROWS):
        for c in range(COLS):
            if drawn[r][c] == FLOOR and any(abs(c - a) <= ring and abs(r - b) <= ring for a, b in rest):
                g[r][c] = RING
    for r in range(ROWS):
        for c in range(COLS):
            if g[r][c] != FLOOR:
                continue
            for i, (_, squares) in enumerate(doors):
                if any(abs(c - a) + abs(r - b) == 1 for a, b in squares):
                    g[r][c] = 5 + 2 * i
    for r in range(ROWS):
        for c in range(COLS):
            if g[r][c] == FLOOR and any(
                max(abs(c - a), abs(r - b)) <= pickup for _, squares in doors for a, b in squares
            ):
                g[r][c] = NEAR
    return g


class Door:
    def __init__(self, kind, minutes=None):
        self.kind = kind
        self.forget_after(minutes)
        self.lit = False
        self.people = 0  # counted behind the door
        self.unknown = 0  # bodies that walked in and were never shown person-sized (room doors only)
        self.quiet = LONG_AGO  # steps since the last activity at the door
        self.people0 = self.unknown0 = 0
        self.went_in = self.went_unknown = self.came_out = self.walked_out = 0
        self.activity = False

    def forget_after(self, minutes):
        self.forget = FORGET if minutes is None else minutes * 60000 // STEP  # steps


class Dot:
    """One dot of the sensor from the reading it first appears in to the reading it is missing from."""

    def __init__(self, x, y, woken=False, away=True):
        self.x, self.y = x, y
        self.first = (x, y)
        self.woken = woken  # the engine had ended this dot itself: it is not new to the sensor, and gets no credit
        self.away = away  # it has come away: 50 cm from where it was first seen, or first seen inside a rest zone
        self.bx, self.by, self.steady = x, y, 0  # where its steady count began, and the count
        self.spot = None  # the spot of the thing whose dot this was, until it has come away
        self.origin = None  # that spot, kept: the door it may have come out of is looked for there too
        self.last = None  # the sample of its previous reading: x, y, points
        self.t = None  # when it was last sampled
        self.life, self.ax, self.ay = None, x, y  # the last sign of life, and where the quiet since began
        self.entry, self.alive = False, 0  # a newcomer at a marked entrance who has raised nothing yet; live readings
        self.back = []  # (t, x, y) of the last 0.6 s
        self.moved = False  # has walked 75 cm from where it was first seen
        self.far = False  # beyond 4.5 m from the sensor
        self.e_walk, self.verdict, self.was_big = 0.0, 0, False  # the main score: walking samples clear of a rest zone
        self.e_side, self.side_big = 0.0, False  # the same, counting beside the rest zone too
        self.held = 0.0  # what it returned beside the rest zone before it had come 30 cm
        self.edge2 = None  # its last walking sample there, if a person's by itself: how far from the zone, squared
        self.e_quick, self.quick = 0.0, 0  # every moving sample: one good one is enough (used at a room door)
        self.e_lean, self.lean = 0.0, False  # every moving sample, scaled by range: the returns so far lean small
        self.last_move = None  # when it last moved at all
        self.stir = not woken  # it has moved, or appeared, since the rules last looked
        self.inside_since = None  # since when it has been inside a rest zone
        self.out = False  # it has left its last rest; from where and when, how far it has come since
        self.ox = self.oy = self.ot = 0
        self.come2 = 0
        self.way2, self.strides = 0, 0  # how far off at its last sample; walking samples running, each further off
        self.rested = False  # it has rested at least once: only then is there a rest it left
        self.out_far = self.quick_off = False
        # what the rules keep about it
        self.seen = False  # a step has seen it
        self.zone = FLOOR
        self.counted = False  # it counted as a person at the last step
        self.had_moved = False  # "moved" at the last step
        self.far_open = self.far_trust = False  # seen far out in the open; and has walked since
        self.pending = None  # the door it came out of, while that is not yet credited
        self.looked_out = None  # the room door it came out of without being credited


class Engine:
    def __init__(self, rest, doors, sensor=(X0, 0), t0=0, marks=()):
        """rest: squares (column, row); doors: [(PATH or ROOM, squares) or (PATH or ROOM, squares, minutes), ...], with
        the time after which that door forgets, 30 min if it names none; sensor: its place on its own grid, cm;
        marks: the squares marked as entry and exit on the sensor, none by default."""
        times = [d[2] if len(d) > 2 else None for d in doors]
        doors = [d[:2] for d in doors]
        self.rest = [(X0 + CELL * c, CELL * r) for c, r in rest]
        self.sensor = sensor
        self.grid = derive(rest, doors)
        self.doors = [Door(kind, minutes) for (kind, _), minutes in zip(doors, times, strict=True)]
        # A dot first seen on the near floor is picked up for the nearest room door, the later one on a tie.
        self.pick = {}
        rooms = [(i, squares) for i, (kind, squares) in enumerate(doors) if kind == ROOM]
        for r in range(ROWS):
            for c in range(COLS):
                if self.grid[r][c] == NEAR and rooms:
                    best = min((min(max(abs(c - a), abs(r - b)) for a, b in squares), -i) for i, squares in rooms)
                    self.pick[(c, r)] = -best[1]
        self.strips = [q for _, squares in doors for q in squares]
        self.set_marks(marks)
        self.waits = {}  # "up", "behind", "path" -> steps, see set_wait()
        for name in ("up", "behind", "path"):
            self.set_wait(name, None)
        self.up = False
        self.calm = LONG_AGO  # steps since the last walker
        self.stir = LONG_AGO  # steps since a dot out on the floor, not called small, moved or appeared
        self.live = {}  # the sensor's id -> Dot
        self.gone = []  # dots that ended since the last step
        self.asleep = {}  # the sensor's id -> where a dot stood when the engine ended it itself: x, y, as a thing
        self.settled = False  # the rules have seen the dots as they are: a look or a step since the last change
        self.read = None  # the reading before: when it arrived, the sensor's stamp, the time it counts from
        self.next = t0  # when the next step is due
        self.steps = 0
        self.changes = []  # (step, state) whenever the state changed

    # ---- readings and time

    def reading(self, t, targets, stamp=None):
        """One positions reading: every dot the sensor has right now. t: when it arrived, on the engine's clock. That
        decides which step counts its time. stamp: the sensor's own time for it, in ms on its own clock, if it gives
        one. The rules look at it at once."""
        self._run(t, False)
        t = self._at(t, stamp)
        ids = set()
        for i, x, y, dyn, mms in targets:
            ids.add(i)
            woken, spot = i in self.asleep, None
            if woken:
                ax, ay, thing = self.asleep[i]
                near2 = (x - ax) ** 2 + (y - ay) ** 2
                if thing:
                    if near2 < SPOT2:
                        continue  # still the thing on its spot
                    woken, spot = False, (ax, ay)  # what leaves a thing's spot with its dot is new to the engine
                elif dyn + mms < WAKE and near2 < WAKE2:
                    continue  # still nothing there
                del self.asleep[i]
            d = self.live.get(i)
            if d is not None and d.spot is not None:
                if d.away:
                    d.spot = None
                elif (x - d.spot[0]) ** 2 + (y - d.spot[1]) ** 2 < SPOT2:
                    del self.live[i]  # back on the spot before it came away: the thing again, counted nowhere
                    self.asleep[i] = (d.spot[0], d.spot[1], True)
                    continue
            if d is not None and (x - d.x) ** 2 + (y - d.y) ** 2 > JUMP2:
                self._end(i)
                d = None
            if d is None:
                d = self.live[i] = Dot(x, y, woken, self._rest2(x, y) == 0)
                d.spot = d.origin = spot
                d.entry = not woken and spot is None and self._square(x, y) in self.entrance
            self._sample(d, t, x, y, dyn + mms)
        for i in [i for i in self.live if i not in ids]:
            self._end(i)
        for i in [i for i in self.asleep if i not in ids]:
            del self.asleep[i]
        self._look()

    def _at(self, t, stamp):
        """The time a reading counts from: the sensor's. Everything a dot is timed by (its speed, how long it has been
        still, quiet or inside a rest zone) is the time between two readings, and that is the difference of the
        sensor's stamps: a reading that reaches the engine late has still measured what it measured. The engine's own
        clock says the time between two readings where one of them has no stamp, where the stamp ran backwards, and
        where the two clocks differ about it by more than a minute: the sensor started again, or a clock was set."""
        if self.read is None:
            at = t
        else:
            t1, stamp1, at1 = self.read
            gap = max(t - t1, 0)
            if stamp is not None and stamp1 is not None and stamp >= stamp1 and abs(stamp - stamp1 - gap) <= SLIP:
                gap = stamp - stamp1
            at = at1 + gap
        self.read = (t, stamp, at)
        return at

    def forget_after(self, i, minutes):
        """The owner has set another forget time for door i. What is counted stays, and so does the time that has
        passed since the last activity there: the next step goes by the new time."""
        self.doors[i].forget_after(minutes)

    def set_marks(self, marks):
        """The entrance squares (E29): the squares marked as entry and exit and those touching them, corners included,
        that are neither a rest zone or its ring nor a door's strip or apron. A mark on a door's strip or touching one
        is left out before that: who is behind a door is counted there. The owner can mark others while the engine
        runs: a dot first seen from then on goes by them, and nothing else changes."""

        def near(c, r, squares, n):
            return any(max(abs(c - a), abs(r - b)) <= n for a, b in squares)

        use = [(c, r) for c, r in marks if not near(c, r, self.strips, ENTRY_DOOR)]
        self.entrance = {
            (c, r)
            for r in range(ROWS)
            for c in range(COLS)
            if self.grid[r][c] in (FLOOR, NEAR) and near(c, r, use, ENTRY_SQUARES)
        }

    def set_wait(self, name, seconds):
        """Another wait before a signal ends (D30): "up", "behind" (the same while somebody is counted behind a door)
        or "path" (a path door's signal). None: what the rules say. Counts and clocks stay: the next step goes by it."""
        steps = {"up": UP_HOLD, "behind": UP_HOLD_BEHIND, "path": HOLD}[name]
        self.waits[name] = steps if seconds is None else seconds * 1000 // STEP

    def advance(self, t):
        """Run the steps that are due at time t."""
        self._run(t, True)

    def skip(self, t):
        """The sensor was out of reach: once the steps before t have run, every dot is dropped without being counted
        anywhere. The signals and the counts stay, and time goes on at t."""
        self._run(t, False)
        self.live = {}
        self.gone = []
        self.asleep = {}
        self.settled = False
        self.next = t

    def state(self):
        return (self.up,) + tuple(v for d in self.doors for v in (d.lit, d.people, d.unknown))

    def idle(self):
        """Nothing can change before the next reading: every signal is off, nobody is counted, and the rules have seen
        the dots as they are. The steps until then only count time, so they are taken at a stroke."""
        return self.settled and not self.gone and not any(self.state())

    def _run(self, t, included):
        due = (t - self.next) // STEP + (1 if included or (t - self.next) % STEP else 0) if t >= self.next else 0
        while due > 0:
            if self.idle():
                self.calm = min(self.calm + due, LONG_AGO)
                for dr in self.doors:
                    dr.quiet = min(dr.quiet + due, LONG_AGO)
                self.steps += due
                self.next += due * STEP
                return
            before = self.state()
            self._step()
            self.settled = True
            self.steps += 1
            self.next += STEP
            due -= 1
            if self.state() != before:
                self.changes.append((self.steps - 1, self.state()))

    def _look(self):
        """A reading has arrived. The rules look at it now, as a step would, but no time passes: what it changes is
        told at once and does not wait for the quarter second to end (#68), and of readings that come in a bunch none
        is passed over (D26). What changes counts for the step that is due next."""
        before = self.state()
        self._step(0)
        self.settled = True
        if self.state() != before:
            self.changes.append((self.steps, self.state()))

    def _end(self, i):
        d = self.live.pop(i)
        if d.seen:
            self.gone.append(d)

    # ---- the size test, on every sample

    def _rest2(self, x, y):
        best = LONG_AGO
        for x0, y0 in self.rest:
            dx = max(x0 - x, 0, x - (x0 + CELL))
            dy = max(y0 - y, 0, y - (y0 + CELL))
            best = min(best, dx * dx + dy * dy)
        return best

    def _sample(self, d, t, x, y, pts):
        back = d.back
        while back and back[0][0] < t - BACK:
            back.pop(0)
        walking = moving = False
        if back and t - back[0][0] > BACK_MIN:
            dt = t - back[0][0]
            d2 = ((x - back[0][1]) ** 2 + (y - back[0][2]) ** 2) * 1000000
            walking, moving = d2 > WALK2 * dt * dt, d2 > ANY2 * dt * dt
        back.append((t, x, y))
        d.x, d.y = x, y
        fresh = d.last != (x, y, pts)  # a reading that repeats the dot's last sample is no new measurement
        d.last, d.t = (x, y, pts), t
        if d.life is None or (fresh and pts > LIFE) or (x - d.ax) ** 2 + (y - d.ay) ** 2 > LIFE2:
            d.life, d.ax, d.ay = t, x, y
        if fresh and pts > LIFE:
            d.alive += 1
        r2 = (x - self.sensor[0]) ** 2 + (y - self.sensor[1]) ** 2
        rest2 = self._rest2(x, y)
        inside, beside = rest2 == 0, rest2 < BESIDE2
        band = BAND0 <= r2 < BAND1
        d.far = r2 >= FAR
        first2 = (x - d.first[0]) ** 2 + (y - d.first[1]) ** 2
        if first2 >= SPOT2:
            d.away = True
        if first2 >= MOVED2:
            d.moved = True
        # The steady count, outside a rest zone: samples of 40 points or more within 50 cm of where the count began.
        if inside:
            d.steady = 0
        else:
            if d.steady == 0 or (x - d.bx) ** 2 + (y - d.by) ** 2 >= SPOT2:
                d.bx, d.by, d.steady = x, y, 0
            if fresh:
                d.steady = d.steady + 1 if pts >= THING_PTS else max(d.steady - THING_DROP, 0)
        add = clamp((pts - MID) / WIDTH, -1.0, 1.0)
        strong = pts >= STRONG and not beside
        # The main score and the quick one: clear of the rest zone only. What they showed is forgotten once the dot
        # went into a rest zone 10 s ago and no reading has shown it outside since: on its way through one it keeps
        # that.
        if d.inside_since is not None and t - d.inside_since >= KEEP_MS:
            d.e_walk, d.verdict, d.was_big = 0.0, 0, False
            d.e_quick, d.quick = 0.0, 0
            d.e_lean, d.lean = 0.0, False
        if inside:
            if d.inside_since is None:
                d.inside_since = t
        else:
            d.inside_since = None
            if fresh and band and walking and not beside:
                d.e_walk = clamp(d.e_walk + (BIG + LIMIT if strong else add), -LIMIT, LIMIT)
                if d.e_walk >= BIG:
                    d.verdict, d.was_big = 1, True
                elif d.e_walk <= SMALL:
                    d.verdict = 2
            if fresh and band and moving and not beside:
                d.e_quick = clamp(d.e_quick + (BIG_QUICK + LIMIT if strong else add), -LIMIT, LIMIT)
                if d.e_quick >= BIG_QUICK:
                    d.quick = 1
                elif d.e_quick <= SMALL:
                    d.quick = 2
                r = math.sqrt(r2)
                (r0, p0), (r1, p1) = USUAL
                usual = p0 if r <= r0 else p1 if r >= r1 else (p1 - p0) / (r1 - r0) * (r - r0) + p0
                d.e_lean = clamp(d.e_lean + clamp((pts * p0 / usual - MID) / WIDTH, -1.0, 1.0), -LIMIT, LIMIT)
            d.lean = d.e_lean < 0
        if moving:
            d.stir = True
        # Resting: inside a rest zone, or still for 10 s right beside one.
        if d.last_move is None or moving:
            d.last_move = t
        if inside or (beside and t - d.last_move >= STILL_MS):
            d.out = False
            d.e_side, d.side_big, d.held, d.edge2 = 0.0, False, 0.0, None
            d.quick_off = False
            d.rested = True
            return
        if not d.out:
            d.out, d.ox, d.oy, d.ot, d.come2 = True, x, y, t, 0
            d.out_far, d.quick_off = r2 >= FAR, False
        come2 = (x - d.ox) ** 2 + (y - d.oy) ** 2
        d.come2 = max(d.come2, come2)
        # Off the far side of a rest zone (E6): 75 cm within 4 s, or 45 cm within 2 s for a dot that has rested, if its
        # last three samples were walking and each went further off (E27).
        d.strides = d.strides + 1 if walking and come2 > d.way2 else 0
        d.way2 = come2
        if d.out_far:
            gone = t - d.ot
            if gone <= QUICK_MS and come2 >= QUICK2:
                d.quick_off = True
            elif d.rested and gone <= SHORT_MS and come2 >= SHORT2 and d.strides >= STRIDES:
                d.quick_off = True
        # The bed-side score: also beside the rest zone (out to 4.5 m there), once the dot has come 30 cm. What it
        # returned on the way is held back, and counts with its first sample from there on if that one is a person's
        # by itself and the dot left its rest no more than 2 s ago: somebody stepping off a bed (E24).
        # Two walking samples running on the way, each a person's by itself, the second further from the zone and 15 cm
        # from where the dot left, settle it at once: somebody who keeps going (E27).
        if fresh and (band or (beside and BAND0 <= r2 < BAND_REST)) and walking:
            if beside and d.come2 < GATE2:
                d.held += add
                further = d.edge2 is not None and rest2 > d.edge2
                d.edge2 = rest2 if add >= 1.0 else None
                if add >= 1.0 and further and come2 >= EDGE2 and t - d.ot <= CARRY_MS:
                    d.side_big, d.e_side, d.held = True, LIMIT, 0.0
            else:
                if add >= 1.0 and d.held > 0 and t - d.ot <= CARRY_MS:
                    add += d.held
                d.held = 0.0
                d.e_side = clamp(d.e_side + (BIG + LIMIT if strong else add), -LIMIT, LIMIT)
                if d.e_side >= BIG:
                    d.side_big = True

    # ---- the rules, on every step

    def _square(self, x, y):
        c = clamp((x - X0) // CELL, 0, COLS - 1)
        r = clamp(y // CELL, 0, ROWS - 1)
        return c, r

    def _step(self, tick=1):
        doors = self.doors
        for dr in doors:
            dr.people0, dr.unknown0 = dr.people, dr.unknown
            dr.went_in = dr.went_unknown = dr.came_out = dr.walked_out = 0
            dr.activity = False
        # 0. Dots the engine ends itself, as if the sensor had dropped them. Only a reading tells: while the sensor
        #    is silent, nothing is ended (E14). Such a dot starts anew on a sample of 30 points, or 30 cm away.
        #    - Outside a rest zone, shown by a reading 2 min after its last sign of life: the tracker leaves dots
        #      behind, on the floor and at a door somebody walked through.
        #    - In a room door's strip, shown by a reading 10 s after it last moved: its body has gone through the
        #      door or stands still in it, and what moves the dot next may be something else.
        #    - A thing (E21): outside a rest zone, 300 steady samples on one spot. A machine runs without a pause, a
        #      person or a pet does not. It is counted nowhere, not even at a door, and starts anew only 50 cm from
        #      its spot: what leaves with its dot is somebody who stood beside it. A dot that walked to the spot as
        #      a person has ended there like any dot the sensor drops: the sensor left their dot on the machine.
        for i, d in list(self.live.items()):
            if d.steady >= THING:
                if d.away and d.counted:
                    self._end(i)
                else:
                    del self.live[i]
                self.asleep[i] = (d.bx, d.by, True)
                continue
            z = d.zone
            still = z >= 4 and z % 2 == 0 and doors[(z - 4) // 2].kind == ROOM and d.t - d.last_move >= STILL_MS
            if still or (d.inside_since is None and d.t - d.life >= QUIET_MS):
                self._end(i)
                self.asleep[i] = (d.x, d.y, False)
        # 1. Dots that ended at a door: somebody went in. A person is somebody the engine saw walk there: a dot that
        # counts in a room door's strip and is lost there without having come away is an unknown body (E25).
        for g in self.gone:
            if g.zone < 4:
                continue
            i = (g.zone - 4) // 2
            strip = g.zone % 2 == 0
            dr = doors[i]
            counts = g.counted and g.pending is None
            person = counts and g.away
            if person:
                dr.went_in += 1
            if dr.kind == ROOM and strip and (g.had_moved or counts):
                dr.activity = True
                if not person and not (g.looked_out == i and dr.people0 + dr.unknown0 > 0):
                    dr.went_unknown += 1
        self.gone = []
        dots = list(self.live.values())
        # 2. Dots first seen at a door somebody is counted behind: somebody came out, once the dot shows what it is.
        for d in dots:
            born = not d.seen
            c, r = self._square(d.x, d.y)
            d.zone = self.grid[r][c]
            d.big = d.was_big
            d.small = d.verdict == 2 and not d.was_big
            d.pick = None
            if born:
                # The door it may have come out of is the one whose ground it is first seen on. What leaves a thing's
                # spot was hidden in the thing's dot: for that, the ground of the spot is looked at as well (E21).
                grounds = [(c, r)]
                if d.origin is not None:
                    grounds.append(self._square(*d.origin))
                for at in grounds:
                    z = self.grid[at[1]][at[0]]
                    if z >= 4:
                        i = (z - 4) // 2
                        dr = doors[i]
                        if (dr.people0 > 0) if dr.kind == PATH else (dr.people0 + dr.unknown0 > 0):
                            d.pending = i
                    elif z == NEAR and at in self.pick:
                        i = self.pick[at]
                        if doors[i].people0 + doors[i].unknown0 > 0:
                            d.pending = d.pick = i
                    if d.pending is not None:
                        break
                if d.pending is not None and doors[d.pending].kind == ROOM:
                    d.looked_out = d.pending
            if d.pending is None:
                continue
            dr = doors[d.pending]
            # Shown person-sized: by the main score, or by the bed-side score while the dot is not shown small (E30).
            if dr.kind == PATH:
                # The wait lasts as long as the dot: a person half hidden by the door frame looks small at first (E23).
                if (d.big or (d.side_big and not d.small)) and d.away:
                    dr.came_out += 1
                    d.pending = None
            elif (d.big or (d.side_big and not d.small)) and d.away:
                dr.came_out += 1
                d.pending = d.looked_out = None
            elif d.moved and not d.woken and dr.people0 == 0 and dr.unknown0 > 0:
                dr.walked_out += 1
                d.pending = d.looked_out = None
            elif d.small and dr.unknown0 == 0:
                d.pending = None
        # 3. The counts.
        for dr in doors:
            if dr.kind == PATH:
                dr.people = min(max(dr.people - dr.came_out, 0) + dr.went_in, MOST)
                continue
            k = min(dr.came_out, dr.people)
            dr.people -= k
            dr.unknown = max(dr.unknown - (dr.came_out - k), 0)
            if dr.people0 == 0:
                dr.unknown = max(dr.unknown - dr.walked_out, 0)
            dr.people = min(dr.people + dr.went_in, MOST)
            dr.unknown = min(dr.unknown + dr.went_unknown, MOST)
        # 4. Which dots count as a person, and which of them are up and about.
        walker = False
        for d in dots:
            z = d.zone
            resting = z == REST
            open_floor = z != REST and z != RING
            d.far_open = (d.far_open or (d.far and not d.lean and open_floor)) and not resting
            d.far_trust = ((d.far_trust and not d.small) or (d.far_open and d.moved and open_floor)) and not resting
            side = d.side_big and not d.small
            big = d.big or side
            unknown = not big and not d.small
            quick_off = d.quick_off and not d.lean
            # Nobody before it has come away from where it was first seen: a machine is a dot too (E21). The quick
            # score is enough at the door a dot came out of while somebody was counted behind it, and in a room
            # door's strip, where it counts for that door at once: the strip is the owner's own drawing. Nothing is
            # taken for a person at first sight: a pet turns up at a door too.
            quick = d.quick == 1 and not (d.small or d.woken)
            own_strip = z >= 4 and z % 2 == 0 and doors[(z - 4) // 2].kind == ROOM
            out_of = z >= 4 and d.pending == (z - 4) // 2
            d.counted = (quick and own_strip) or (
                d.away and (big or (unknown and (d.far_trust or quick_off)) or (quick and out_of))
            )
            if d.away and ((d.counted and open_floor) or (z == RING and (side or (quick_off and unknown)))):
                walker = True
            # A newcomer at a marked entrance (E29) raises "up" once, as a walker does, come away or not. They are not
            # counted for it, and are no walker from then on: that takes what it takes everybody.
            if resting:
                d.entry = False
            if d.entry and d.alive >= ENTRY_LIVE and not (d.small or d.lean) and open_floor:
                d.entry = False
                walker = True
        # 5. The signals.
        self.calm = 0 if walker else min(self.calm + tick, LONG_AGO)
        stirs = any(d.stir and d.zone not in (REST, RING) and not d.small for d in dots)
        self.stir = 0 if stirs else min(self.stir + tick, LONG_AGO)
        for i, dr in enumerate(doors):
            strip = 4 + 2 * i
            if dr.kind == PATH:
                at = any(d.zone == strip or d.zone == strip + 1 for d in dots)
                dr.quiet = 0 if at else min(dr.quiet + tick, LONG_AGO)
                if any(d.counted and d.zone == strip for d in dots):
                    dr.lit = True
                    self.up = True
            else:
                at = any(d.zone == strip for d in dots)
                entered = dr.went_in > 0 or dr.activity
                # Somebody a look finds going in has gone in at the step that is due next: the quiet counts from there.
                if at:
                    dr.quiet = 0
                elif entered:
                    dr.quiet = tick - 1
                else:
                    dr.quiet = min(dr.quiet + tick, LONG_AGO)
                if entered or any((d.counted or d.moved) and d.zone == strip for d in dots):
                    dr.lit = True
                if dr.quiet >= min(FORGET_UNKNOWN, dr.forget):
                    dr.unknown = 0
                if dr.quiet >= dr.forget:
                    dr.people = 0
                if dr.lit and ((not at and dr.quiet >= EMPTY and dr.people + dr.unknown == 0) or dr.quiet >= dr.forget):
                    dr.lit = False
        if walker:
            self.up = True
        for dr in doors:
            if dr.kind != PATH:
                continue
            forgotten = dr.lit and dr.quiet >= dr.forget
            if forgotten:
                dr.people = 0
            if dr.lit and ((dr.people == 0 and not walker and self.calm >= self.waits["path"]) or forgotten):
                dr.lit = False
        behind = any(dr.people > 0 for dr in doors)
        # Not while somebody out on the floor stirs who may be a person coming back into view (E28).
        hold = self.waits["behind" if behind else "up"]
        if self.up and not walker and self.calm >= hold and (self.stir >= STIR or self.calm >= hold + STIR_MOST):
            self.up = False
        for d in dots:
            d.seen = True
            d.had_moved = d.moved
            d.stir = False


# ---- test vectors: scenes for the Lua engine to be held to (tests/fixtures/presence_vectors.jsonl)

ROOMS = {
    "bedroom": dict(
        rest=[(c, r) for r in range(6, 10) for c in range(6, 11)],
        doors=[(PATH, [(0, 3), (0, 4), (0, 5)]), (ROOM, [(1, 0), (2, 0), (3, 0)])],
        sensor=(-400, 0),
    ),
    "studio": dict(
        rest=[(c, r) for r in range(8, 11) for c in range(9, 13)],
        doors=[(ROOM, [(15, 4), (15, 5)]), (PATH, [(3, 12), (4, 12)]), (ROOM, [(0, 2), (0, 3)])],
        sensor=(0, 0),
    ),
}
POINTS = dict(
    person=(115, 30),
    solid=(150, 0),
    small=(30, 12),
    cat=(25, 0),
    carrying=(60, 25),
    middling=(60, 0),
    leaping=(85, 0),
    dim=(38, 0),
    fair=(83, 0),
    machine=(90, 0),
)


def centre(square):
    return X0 + CELL * square[0] + CELL // 2, CELL * square[1] + CELL // 2


class Scene:
    """Readings as a sensor would send them: actors walk between places, stand, vanish and appear.

    Once `clock` is set, the sensor stamps its readings: with its own time, which is the scene's plus `clock`. And
    `stall` makes a controller of the scene: what the sensor takes during a stall reaches the engine when the stall
    is over, in a bunch and in order. `times`: the forget time of each door in minutes, where the scene names one.
    `marks`: the squares marked as entry and exit."""

    def __init__(self, room, seed, times=(), marks=()):
        self.room, self.rnd, self.times, self.marks = room, random.Random(seed), times, marks
        self.t = 1000
        self.actors = {}  # name -> [id, x, y, kind]
        self.out = []  # [when it reaches the engine, the dots] or [..., ..., the sensor's stamp]
        self.clock = None
        self.held = 0  # nothing reaches the engine before this

    def send(self, what):
        self.held = max(self.t, self.held)
        self.out.append(
            [self.held, what] if self.clock is None or what == "skip" else [self.held, what, self.t + self.clock]
        )

    def stall(self, ms):
        """The controller is held up for `ms` from now."""
        self.held = max(self.held, self.t + ms)

    def emit(self, moving=(), exact=None):
        targets = []
        for name, (i, x, y, kind) in sorted(self.actors.items()):
            if exact and name in exact:
                targets.append([i, x, y, exact[name], 0])
                continue
            mean, spread = POINTS[kind] if name in moving else (2, 0)
            pts = int(clamp(self.rnd.gauss(mean, spread) if spread else mean, 0, 255))
            dyn = pts * self.rnd.randrange(0, 5) // 4
            targets.append([i, x, y, dyn, pts - dyn])
        self.send(targets)

    def appear(self, name, at, kind):
        used = {a[0] for a in self.actors.values()}
        self.actors[name] = [min(i for i in range(len(used) + 1) if i not in used), at[0], at[1], kind]
        self.emit([name])

    def vanish(self, name):
        del self.actors[name]
        self.t += self.rnd.randrange(200, 301)
        self.emit()

    def walk(self, moves, jitter=True):
        """moves: {name: (x, y, cm/s)}; everybody else stands still meanwhile."""
        moves = dict(moves)
        while moves:
            dt = self.rnd.randrange(200, 301) if jitter else 250
            self.t += dt
            for name, (x, y, speed) in list(moves.items()):
                a = self.actors[name]
                left = math.hypot(x - a[1], y - a[2])
                step = speed * dt / 1000.0
                if left <= step:
                    a[1], a[2] = x, y
                    del moves[name]
                else:
                    a[1] = int(round(a[1] + (x - a[1]) * step / left))
                    a[2] = int(round(a[2] + (y - a[2]) * step / left))
            self.emit(set(moves) | {n for n in self.actors if n in moves})
        return self

    def move(self, ms, **places):
        """One reading `ms` later, with these actors at new places: name=(x, y)."""
        self.t += ms
        for name, (x, y) in places.items():
            self.actors[name][1], self.actors[name][2] = x, y
        self.emit(places)

    def shift(self, ms, **places):
        """One reading `ms` later in which the tracker has put these actors elsewhere, with next to no points."""
        self.t += ms
        for name, (x, y) in places.items():
            self.actors[name][1], self.actors[name][2] = x, y
        self.emit()

    def flash(self, ms, **points):
        """One reading `ms` later in which these actors return exactly so many points where they stand."""
        self.t += ms
        self.emit(exact=points)

    def show(self, name, x, y, points, ms=250):
        """One reading `ms` later in which this actor, new or not, is at x, y and returns exactly so many points."""
        used = {a[0] for a in self.actors.values()}
        i = self.actors[name][0] if name in self.actors else min(i for i in range(len(used) + 1) if i not in used)
        self.actors[name] = [i, x, y, "dim"]
        self.flash(ms, **{name: points})

    def hum(self, name, readings, points=None):
        """`readings` readings 0.25 s apart in which this actor stays on its spot, 12 cm to and fro as a machine's
        dot does: at 48 cm/s that passes for walking. With `points` it returns exactly so many each time."""
        a = self.actors[name]
        x, y = a[1], a[2]
        for k in range(readings):
            self.t += 250
            a[1], a[2] = x + (12 if k % 4 < 2 else -12), y + k % 2
            self.emit([name], None if points is None else {name: points})
        a[1], a[2] = x, y

    def repeat(self, ms):
        """The sensor sends its last reading again, unchanged."""
        self.t += ms
        self.send([list(v) for v in self.out[-1][1]])

    def wait(self, ms, every=10000):
        end = self.t + ms
        while self.t + every < end:
            self.t += every
            self.emit()
        self.t = end
        self.emit()

    def forget(self, ms, door, minutes):
        """`ms` from now the owner sets another forget time for a door."""
        self.t += ms
        self.out.append([self.t, "forget", door, minutes])

    def set_wait(self, ms, name, seconds):
        """`ms` from now a wait is set to `seconds`, or with None back to what the rules say."""
        self.t += ms
        self.out.append([self.t, "wait", name, seconds])

    def mark(self, ms, marks):
        """`ms` from now the owner has marked these squares as entry and exit, and no others."""
        self.t += ms
        self.out.append([self.t, "marks", marks])

    def skip(self, ms):
        self.t += ms
        self.send("skip")
        self.actors = {}


def scripted():
    """Scenes with a known story, for a person to read: (name, room, scene)."""
    bed, ring, far = (-50, 400), (-150, 330), (250, 150)
    closet, closet_out = (-275, 25), (-250, 120)
    bath, bath_out = (-380, 225), (-300, 240)
    out = []

    def scene(name, seed=1, times=(), marks=()):
        s = Scene("bedroom", seed, times, marks)
        out.append((name, "bedroom", s))
        return s

    def into(s, who, door, speed=110):
        s.walk({who: door + (speed,)})
        s.vanish(who)

    s = scene("one person: closet and back")
    s.appear("a", far, "solid")
    s.walk({"a": closet_out + (120,)})
    into(s, "a", closet)
    s.wait(20000)
    s.appear("a", closet, "solid")
    s.walk({"a": (330, 120, 120)})
    s.vanish("a")
    s.wait(90000)

    s = scene("two people in the closet, one leaves")
    s.appear("a", far, "solid")
    s.appear("b", (200, 300), "solid")
    s.walk({"a": closet_out + (120,), "b": (-100, 150, 100)})
    into(s, "a", closet)
    s.walk({"b": closet_out + (110,)})
    into(s, "b", closet)
    s.wait(15000)
    s.appear("a", closet, "solid")
    s.walk({"a": far + (120,)})
    s.wait(30000)
    s.appear("b", closet, "solid")
    s.walk({"a": (330, 120, 120), "b": (330, 100, 120)})
    s.vanish("a")
    s.vanish("b")
    s.wait(90000)

    s = scene("a person and a cat in the closet")
    s.appear("a", far, "solid")
    s.appear("cat", (-60, 150), "cat")
    s.walk({"a": closet_out + (120,), "cat": (-150, 100, 90)})
    into(s, "a", closet)
    s.walk({"cat": closet_out + (90,)})
    into(s, "cat", closet, 80)
    s.wait(10000)
    s.appear("a", closet, "solid")
    s.walk({"a": far + (120,)})
    s.wait(20000)
    s.appear("cat", closet, "cat")
    s.walk({"cat": (-60, 200, 90)})
    s.vanish("cat")
    s.walk({"a": (330, 120, 120)})
    s.vanish("a")
    s.wait(90000)

    s = scene("a pile is carried into the closet, and its carrier comes out empty-handed")
    s.appear("a", (-60, 150), "cat")
    s.walk({"a": closet_out + (100,)})
    into(s, "a", closet, 90)
    s.wait(12000)
    s.appear("a", closet, "solid")
    s.walk({"a": (330, 120, 120)})
    s.vanish("a")
    s.wait(90000)

    s = scene("somebody in the closet looks out and goes back in")
    s.appear("a", far, "solid")
    s.walk({"a": closet_out + (120,)})
    into(s, "a", closet)
    s.wait(8000)
    s.appear("a", (-380, 30), "cat")
    s.walk({"a": (-270, 40, 70)})
    s.walk({"a": (-330, 20, 70)})
    s.vanish("a")
    s.wait(8000)
    s.appear("a", closet, "solid")
    s.walk({"a": (330, 120, 120)})
    s.vanish("a")
    s.wait(90000)

    s = scene("a dot shows in the closet's doorway and is gone, and nobody had walked there")
    s.appear("x", (-300, 40), "solid")
    s.move(300, x=(-302, 22))
    s.move(300, x=(-304, 4))  # 36 cm on: it has not come away, so the door counts an unknown body, not a person
    s.vanish("x")
    s.wait(20000)
    s.appear("cat", closet, "cat")  # and whatever walks out next takes that off, person-sized or not
    s.walk({"cat": (-60, 200, 90)})
    s.vanish("cat")
    s.wait(60000)

    s = scene("a dot comes 52 cm along the closet's doorway before it is gone: it had walked there")
    s.appear("x", (-330, 25), "solid")
    s.move(300, x=(-304, 25))
    s.move(300, x=(-278, 25))
    s.vanish("x")
    s.wait(20000)
    s.appear("cat", closet, "cat")  # a person is counted, and a cat that walks out counts nobody out
    s.walk({"cat": (-60, 200, 90)})
    s.vanish("cat")
    s.wait(60000)

    s = scene("a cat alone in the closet is forgotten")
    s.appear("cat", (-60, 150), "cat")
    s.walk({"cat": closet_out + (90,)})
    into(s, "cat", closet, 80)
    s.wait(400000)

    s = scene("somebody counted in the closet is never seen coming out")
    s.appear("a", far, "solid")
    s.walk({"a": closet_out + (120,)})
    into(s, "a", closet)
    s.wait(1900000, 150000)

    s = scene("somebody counted in the bathroom is never seen coming out")
    s.appear("a", far, "solid")
    s.walk({"a": bath_out + (120,)})
    into(s, "a", bath)
    s.wait(1900000, 150000)

    def lost_in_both(s, wait):  # one goes into the closet and one into the bathroom, and nobody is seen coming out
        s.appear("a", far, "solid")
        s.walk({"a": closet_out + (120,)})
        into(s, "a", closet)
        s.appear("b", far, "solid")
        s.walk({"b": bath_out + (120,)})
        into(s, "b", bath)
        s.wait(wait, 150000)

    # The forget time of a door (D28): the bathroom's names none, which means 30 min.
    lost_in_both(scene("the closet forgets after 10 min, the bathroom after 30", times=(None, 10)), 1830000)

    s = scene("the closet's forget time is set to 10 min and then to 7 while somebody is counted there")
    lost_in_both(s, 300000)
    s.forget(1000, 1, 10)
    s.wait(200000, 150000)
    s.forget(1000, 1, 7)  # over 8 min since anybody was at that door: forgotten at the next step
    s.wait(20000)

    s = scene("a closet that forgets after 3 min forgets what nobody saw walk in after 3 as well", times=(None, 3))
    s.appear("cat", (-60, 150), "cat")
    s.walk({"cat": closet_out + (90,)})
    into(s, "cat", closet, 80)
    s.wait(200000, 60000)

    s = scene("a bathroom that forgets after 1 min", times=(1, None))
    s.appear("a", far, "solid")
    s.walk({"a": bath_out + (120,)})
    into(s, "a", bath)
    s.wait(80000)

    # The waits of a running engine (D30).
    def leaves(s, x, y):  # somebody walks the floor and out of view
        s.appear("a", (220, 200) if x > 0 else (-240, 200), "solid")
        s.walk({"a": (x, y, 120)})
        s.vanish("a")

    s = scene('"up" is set to 90 s after the last walker, and back to its own wait after 80')
    leaves(s, 330, 120)
    s.set_wait(20000, "up", 90)
    s.wait(60000)  # up all the while
    s.set_wait(100, "up", None)  # its own 45 s are long over: it ends at the next step
    s.wait(10000)
    leaves(s, 330, 120)
    s.set_wait(1000, "up", 15)
    s.wait(20000)

    s = scene("the wait behind a door is set to 60 s while somebody is counted there")
    leaves(s, *bath)
    s.set_wait(30000, "up", 5)  # not theirs
    s.wait(20000)
    s.set_wait(100, "behind", 60)
    s.wait(30000)

    s = scene("a path door's wait is set to 40 s and then to 5 while nobody is behind it")
    s.appear("a", (-240, 200), "solid")
    s.walk({"a": (-375, 225, 80)})
    s.walk({"a": (-200, 200, 120)})
    s.vanish("a")
    s.set_wait(1000, "path", 40)
    s.wait(29000)  # lit: its own 20 s would be over
    s.set_wait(100, "path", 5)
    s.wait(30000)

    s = scene("two people to the bathroom at night")
    s.appear("a", bed, "solid")
    s.appear("b", (0, 420), "solid")
    s.wait(30000)
    s.walk({"a": ring + (80,)})
    s.walk({"a": bath_out + (110,)})
    into(s, "a", bath)
    s.wait(8000)
    s.walk({"b": (-150, 420, 80)})
    s.walk({"b": bath_out + (110,)})
    into(s, "b", bath)
    s.wait(20000)
    s.appear("a", bath, "solid")
    s.walk({"a": ring + (110,)})
    s.walk({"a": bed + (60,)})
    s.wait(200000)
    s.appear("b", bath, "solid")
    s.walk({"b": (-150, 420, 110)})
    s.walk({"b": (0, 420, 60)})
    s.wait(90000)

    s = scene("a cat walks the room while everybody sleeps")
    s.appear("a", bed, "solid")
    s.appear("cat", (0, 380), "cat")
    s.wait(20000)
    s.walk({"cat": (-150, 300, 80)})
    s.walk({"cat": bath_out + (90,)})
    s.walk({"cat": bath + (70,)})
    s.walk({"cat": (-100, 120, 100)})
    s.vanish("cat")
    s.wait(60000)

    s = scene("somebody comes in by the far door and lies down")
    s.appear("a", (330, 120), "carrying")
    s.walk({"a": (120, 200, 110)})
    s.walk({"a": (120, 330, 90)})
    s.walk({"a": (50, 380, 50)})
    s.wait(90000)

    s = scene("a dot is left on the floor when its person has gone")
    s.appear("a", bath, "solid")
    s.walk({"a": (-90, 150, 120)})
    s.wait(400000)  # the dot stays where the tracker lost them: it holds the light for 2 min and the hold, no longer
    s.walk({"a": far + (120,)})  # it was somebody after all: a new dot from the first step
    s.vanish("a")
    s.wait(90000)

    s = scene("a dot stays at the bathroom door when its person has gone in")
    s.appear("a", far, "solid")
    s.walk({"a": bath_out + (120,)})
    s.walk({"a": bath + (110,)})
    s.wait(400000)  # never dropped by the sensor: after 2 min the engine counts them in
    s.walk({"a": ring + (110,)})  # the same dot when they come out
    s.walk({"a": bed + (60,)})
    s.wait(100000)

    def stolen(s):  # they go in and the dot stays in the doorway; then a cat takes the dot, and they come out
        s.walk({"a": closet_out + (110,)})
        s.walk({"a": closet + (100,)})
        s.wait(25000)  # 10 s without moving, and the engine ends the dot there as if the sensor had dropped it
        s.actors["a"][3] = "cat"
        s.walk({"a": (-150, 150, 90)})
        s.walk({"a": (0, 200, 90)})
        s.vanish("a")
        s.wait(30000)
        s.appear("a", closet, "solid")
        s.walk({"a": (330, 120, 120)})
        s.vanish("a")
        s.wait(90000)

    s = scene("somebody goes into the closet, and a cat walks off with their dot")
    s.appear("a", far, "solid")
    stolen(s)

    s = scene("somebody never shown to be a person goes into the closet, and a cat walks off with their dot")
    s.appear("a", (-60, 150), "middling")
    stolen(s)

    s = scene("somebody stops at the closet door, walks on and is shown small")
    s.appear("a", (330, 120), "middling")  # in by the far door, trusted from there
    s.walk({"a": closet_out + (110,)})
    s.walk({"a": closet + (100,)})
    s.wait(5000)
    s.actors["a"][3] = "cat"  # their returns turn weak
    s.walk({"a": (-150, 150, 90)})
    s.walk({"a": (0, 200, 90)})
    s.vanish("a")
    s.wait(90000)

    s = scene("a cat sits in the closet's doorway and walks off")
    s.appear("cat", (-60, 150), "cat")
    s.walk({"cat": closet_out + (90,)})
    s.walk({"cat": closet + (80,)})
    s.wait(40000)  # ended after 10 s as something that went in
    s.walk({"cat": (-60, 200, 90)})  # the same dot again: it is not taken for something that walked out
    s.vanish("cat")
    s.wait(400000)

    s = scene("a dot is left beside the bed when its person has gone")
    s.appear("a", bath, "solid")
    s.walk({"a": (-155, 400, 120)})  # 55 cm from the bed: after 10 s it rests there, on open floor
    s.wait(400000)

    s = scene("a cat leaves the bed with the dot of somebody who lay down")
    s.appear("a", far, "solid")
    s.walk({"a": (-130, 240, 120)})
    s.walk({"a": (-60, 330, 60)})  # into bed at its near corner
    s.wait(5000)
    s.actors["a"][3] = "cat"
    s.move(60000, a=(-130, 240))  # nothing for a minute, then the dot is out of bed: what it showed is forgotten
    s.walk({"a": (-300, 150, 90)})
    s.vanish("a")
    s.wait(90000)

    def out_of_bed(s, places, kind="solid"):  # asleep at the bed's near corner, then one reading every 0.25 s
        s.appear("a", (-80, 320), kind)
        s.wait(30000)
        s.move(250, a=(-92, 309))
        for at in places:
            s.move(250, a=at)

    s = scene("somebody steps off the bed")
    out_of_bed(s, ((-104, 298), (-116, 287), (-128, 276)))  # 0, 16 and 33 cm out: a person at the second
    s.walk({"a": far + (120,)})
    s.walk({"a": (330, 120, 120)})
    s.vanish("a")
    s.wait(90000)

    # 150 points four times, up to 27 cm from where it left the bed, and never further out than the time before.
    along_the_edge = ((-112, 291), (-112, 314), (-111, 317), (-104, 292))

    s = scene("a sleeper turns over and their dot strays 25 cm along the edge of the bed")
    out_of_bed(s, along_the_edge + ((-112, 291), (-95, 306)))  # and back at the first of these
    s.wait(90000)

    s = scene("a sleeper's dot beside the bed returns much and little by turns")
    s.appear("a", (-80, 320), "solid")
    s.wait(30000)
    s.move(250, a=(-92, 309))
    for kind, at in (
        ("solid", (-104, 298)),
        ("dim", (-111, 292)),  # 38 points between two of 150, each further out: not two running
        ("solid", (-120, 283)),
        ("solid", (-103, 312)),
        ("solid", (-98, 304)),  # back in bed: what comes next begins anew
    ):
        s.actors["a"][3] = kind
        s.move(250, a=at)
    s.wait(5000)
    s.move(250, a=(-104, 298))  # too slow for a walking sample
    s.move(250, a=(-116, 287))  # and this one is alone
    s.move(250, a=(-95, 306))
    s.wait(90000)

    s = scene("a sleeper turns over, and later steps off the bed returning little at first")
    out_of_bed(s, along_the_edge + ((-95, 306),))
    s.wait(30000)
    s.actors["a"][3] = "dim"  # 38 points at 0 and 16 cm out: they count for nothing, not against
    s.move(250, a=(-104, 298))
    s.move(250, a=(-116, 287))
    s.actors["a"][3] = "solid"
    s.move(250, a=(-128, 276))
    s.move(250, a=(-140, 265))  # the second sample of a person past the gate
    s.walk({"a": far + (120,)})
    s.walk({"a": (330, 120, 120)})
    s.vanish("a")
    s.wait(90000)

    s = scene("on the way to the gate a strong and a weak sample weigh against each other")
    out_of_bed(s, ((-104, 298),))  # 150 points at 0 cm
    s.actors["a"][3] = "dim"
    s.move(250, a=(-116, 287))  # 38 points at 16 cm
    s.actors["a"][3] = "solid"
    s.move(250, a=(-128, 276))  # 33 cm out: its own point and the 0.12 left of the two
    s.actors["a"][3] = "fair"
    s.move(250, a=(-140, 265))  # 83 points count 0.92: a person with the 0.12, not without
    s.actors["a"][3] = "solid"
    s.walk({"a": far + (120,)})
    s.walk({"a": (330, 120, 120)})
    s.vanish("a")
    s.wait(90000)

    s = scene("somebody paces at the bedside, returning much at first and then little")
    out_of_bed(s, along_the_edge)
    s.actors["a"][3] = "dim"
    for at in ((-112, 291), (-112, 314), (-111, 317)):  # 38 points three times: of 4 held, 1.36 is left
        s.move(250, a=at)
    s.actors["a"][3] = "solid"
    s.move(250, a=(-135, 265))  # 35 cm out, 1.75 s after leaving the bed
    s.walk({"a": far + (120,)})
    s.walk({"a": (330, 120, 120)})
    s.vanish("a")
    s.wait(90000)

    s = scene("a cat jumps off the bed, and its first samples are the sleeper's")
    out_of_bed(s, ((-104, 298), (-112, 291)))  # 0 and 11 cm out, 150 points each
    s.actors["a"][3] = "cat"
    s.walk({"a": (-300, 150, 90)})  # 25 points from 30 cm on: what the dot returned before is dropped there
    s.vanish("a")
    s.wait(90000)

    s = scene("a dot hangs about at the bedside for 2 s before it walks on")
    out_of_bed(s, ((-104, 298),))
    s.actors["a"][3] = "fair"  # 83 points at 16 cm: held back, but no person's by themselves
    s.move(250, a=(-116, 287))
    s.actors["a"][3] = "solid"
    s.wait(1750)
    for at in ((-128, 276), (-140, 265), (-152, 254)):  # 33 cm out 2.25 s after it left: a person a sample later
        s.move(250, a=at)
    s.walk({"a": far + (120,)})
    s.walk({"a": (330, 120, 120)})
    s.vanish("a")
    s.wait(90000)

    s = scene("somebody gets up on the far side of the bed and keeps going")
    s.appear("a", (140, 480), "dim")  # nothing they return tells their size there
    s.wait(30000)
    for x in (160, 176, 192, 208, 224, 240, 256):  # 48 cm from where they left at the fourth, 0.75 s after it
        s.move(250, a=(x, 480))
    s.vanish("a")
    s.wait(90000)

    s = scene("a sleeper's dot strays 48 cm out on the far side of the bed and back")
    s.appear("a", (140, 480), "dim")
    s.wait(30000)
    for x in (160, 184, 208, 190, 170, 140):  # two samples further out, and no third
        s.move(250, a=(x, 480))
    s.wait(5000)
    s.move(250, a=(160, 480))
    s.wait(1500)
    for x in (176, 192, 208, 180, 140):  # three, but 2.25 s after it left
        s.move(250, a=(x, 480))
    s.wait(90000)

    s = scene("somebody on the far side of the bed turns back once and then keeps going")
    s.appear("a", (140, 480), "dim")
    s.wait(30000)
    for x in (160, 200, 165, 178, 192, 208):  # each of the last three further than the one before it
        s.move(250, a=(x, 480))
    s.vanish("a")
    s.wait(90000)

    s = scene("a dot first seen far out on the floor has left no bed")
    s.appear("a", (240, 480), "dim")
    for x in (256, 272, 288, 304, 320):  # 64 cm at the fourth: it takes 75
        s.move(250, a=(x, 480))
    s.vanish("a")
    s.wait(90000)

    def last_walker(s):  # somebody walks out of view: "up" ends 45 s after this
        s.appear("a", (120, 200), "solid")
        s.walk({"a": (330, 120, 120)})
        s.vanish("a")

    s = scene("somebody comes back into view far out just as the wait runs out")
    last_walker(s)
    s.wait(43000)
    s.appear("a", (330, 120), "dim")  # 7 m from the sensor nothing tells who it is before they have come 75 cm
    s.walk({"a": (300, 120, 40)})
    s.wait(4000)
    s.walk({"a": far + (100,)})
    s.walk({"a": (330, 120, 100)})
    s.vanish("a")
    s.wait(41000)
    s.appear("b", (330, 120), "dim")  # one who only turns up there puts the end off by 10 s
    s.wait(20000)

    def stirring(s, pairs):  # every 9 s everything there goes 5 cm to or fro
        for k in range(pairs):
            s.shift(8700)
            s.move(300, **{n: (a[1] + (5 if k % 2 else -5), a[2]) for n, a in s.actors.items()})

    s = scene("something far out stirs again and again and never walks")
    last_walker(s)
    s.appear("m", (250, 150), "dim")
    stirring(s, 15)  # it puts the end off by 60 s, not for as long as it runs

    s = scene("a cat on the floor, a sleeper and their foot beside the bed stir as the wait runs out")
    s.appear("cat", (0, 150), "cat")
    s.walk({"cat": (-150, 150, 90)})  # shown small
    s.appear("b", (-60, 330), "solid")
    s.move(250, b=(-125, 330))  # in the ring
    s.appear("c", bed, "solid")
    last_walker(s)
    stirring(s, 8)  # none of the three is somebody coming back

    s = scene("a dot the engine had ended returns a little as the wait runs out")
    s.appear("a", bath, "solid")
    s.walk({"a": (-90, 150, 120)})
    s.wait(163000)  # ended after 2 min
    s.flash(250, a=32)  # a new dot, but nothing that has just come into view
    s.wait(12000)

    s = scene("a cat comes out of the bathroom while somebody is in there")
    s.appear("a", far, "solid")
    s.walk({"a": bath_out + (120,)})
    into(s, "a", bath)
    s.wait(200000)  # the room signal has ended by now
    s.appear("cat", bath, "cat")
    s.walk({"cat": (-100, 200, 90)})
    s.vanish("cat")
    s.wait(20000)
    s.appear("a", bath, "solid")
    s.walk({"a": ring + (110,)})
    s.walk({"a": bed + (60,)})
    s.wait(100000)

    s = scene("somebody comes out of the bathroom and looks small at first")
    s.appear("a", far, "solid")
    s.walk({"a": bath_out + (120,)})
    into(s, "a", bath)
    s.wait(200000)
    s.appear("a", bath, "cat")  # 25 points for the first metre, as a cat returns: small after three walking samples
    s.walk({"a": (-290, 250, 90)})
    s.actors["a"][3] = "solid"
    s.walk({"a": ring + (110,)})
    s.walk({"a": bed + (60,)})
    s.wait(100000)

    s = scene("somebody stands in the bathroom's doorway before walking on")
    s.appear("a", far, "solid")
    s.walk({"a": bath_out + (120,)})
    into(s, "a", bath)
    s.wait(200000)
    s.appear("a", bath, "leaping")  # 85 points: a good return, not a person at once
    s.walk({"a": (-380, 165, 20)}, jitter=False)  # 20 cm/s is no walk: the quick score counts it, 50 cm on
    s.wait(4000)
    s.actors["a"][3] = "solid"
    s.walk({"a": ring + (110,)})
    s.walk({"a": bed + (60,)})
    s.wait(100000)

    s = scene("the sensor sends a reading twice")
    s.appear("cat", (-100, 150), "leaping")
    s.move(250, cat=(-70, 150))  # one good return as it leaps
    s.repeat(250)  # the same reading again is no second measurement: two of them would make a person
    s.actors["cat"][3] = "cat"
    s.walk({"cat": (-300, 100, 90)}, jitter=False)
    s.vanish("cat")
    s.wait(30000)

    s = scene("the readings stop while somebody stands at the bathroom door")
    s.appear("a", far, "solid")
    s.walk({"a": bath_out + (120,)})
    s.walk({"a": bath + (110,)})
    s.skip(300000)  # nothing for 5 min, then the sensor counts as offline: nobody was counted in meanwhile
    s.wait(100000)

    s = scene("the readings stop while somebody is in the bathroom")
    s.appear("a", far, "solid")
    s.walk({"a": bath_out + (120,)})
    into(s, "a", bath)
    s.wait(5000)
    s.skip(45000)
    s.appear("a", bath, "solid")
    s.walk({"a": ring + (120,)})
    s.walk({"a": bed + (60,)})
    s.wait(100000)

    s = scene("a machine runs by the bathroom door, and the sensor moves its dot once")
    s.appear("m", (-325, 200), "machine")  # on the door's apron, at 90 points: a humidifier, a fan
    s.hum("m", 330)  # its to and fro passes for walking; it never comes away, and after 300 samples it is a thing
    s.move(250, m=(-255, 200))  # the sensor shows the dot 70 cm off for two readings
    s.move(250, m=(-250, 200))
    s.hum("m", 40)  # back on its spot before it came away from there: the thing again
    s.vanish("m")
    s.wait(30000)

    s = scene("a machine starts by the closet door while somebody is in there, who then walks off with its dot")
    s.appear("a", far, "solid")
    s.walk({"a": closet_out + (120,)})
    into(s, "a", closet)
    s.wait(5000)
    s.appear("m", (-275, 75), "machine")  # first seen on the door's apron, where somebody coming out would be
    s.hum("m", 330)
    s.actors["m"][3] = "solid"  # they come out beside it, and the sensor shows them in the machine's dot
    s.move(250, m=(-275, 20))
    s.walk({"m": far + (120,)})
    s.appear("n", (-275, 75), "machine")  # the machine gets a new dot
    s.hum("n", 40)
    s.vanish("m")
    s.vanish("n")
    s.wait(90000)

    s = scene("a machine stands in the closet's doorway")
    s.appear("m", closet, "machine")
    s.hum("m", 340)  # the strip is lit for anything good enough in it, until that is taken for a thing
    s.vanish("m")
    s.wait(30000)

    s = scene("somebody comes out of the bathroom in the dot of a machine that stands by the door")
    s.appear("m", (-325, 200), "machine")  # on the door's apron
    s.hum("m", 330)
    s.appear("a", far, "solid")
    s.walk({"a": bath_out + (120,)})
    into(s, "a", bath)
    s.wait(5000)
    s.actors["m"][3] = "solid"  # they come out beside the machine, and the sensor shows them in its dot
    s.walk({"m": ring + (120,)})  # a dot of their own 50 cm from the spot, which is past the door's apron
    s.walk({"m": bed + (60,)})
    s.appear("n", (-325, 200), "machine")  # the machine gets a new dot
    s.hum("n", 40)
    s.wait(100000)

    s = scene("somebody goes into the bathroom past a machine in its doorway, and their dot stays on the machine")
    s.appear("m", (-375, 200), "machine")
    s.hum("m", 330)
    s.appear("a", far, "solid")
    s.walk({"a": (-365, 210, 120)})
    s.vanish("m")  # the sensor keeps one dot for the two: theirs, where the machine stands
    s.actors["a"][1:] = [-375, 200, "machine"]
    s.hum("a", 330)  # they are in the bathroom, and the machine moves their dot: a thing, and the person has gone in
    s.wait(60000)
    s.actors["a"][3] = "solid"  # they come out in it
    s.walk({"a": ring + (120,)})
    s.walk({"a": bed + (60,)})
    s.appear("n", (-375, 200), "machine")
    s.hum("n", 40)
    s.wait(100000)

    # D26: one walk to the bathroom and back from a sensor that stamps its readings, told three times. It must be
    # one story: a controller that is held up changes when a reading arrives, and a sensor that starts again
    # changes its stamps, but neither changes what was measured. They come out with 85 points, which takes two
    # walking samples to be a person, and are beside the bed 2.6 s later.
    def night(name, busy=0, restart=False):
        s = scene(name)
        s.clock = 68000000
        s.appear("a", bed, "solid")
        s.wait(20000)
        if restart:
            s.clock = 3000 - s.t  # the sensor started again 3 s ago: its stamps begin anew
        s.wait(10000)
        s.stall(busy)  # held up as they step off the bed ...
        s.walk({"a": ring + (80,)})
        s.walk({"a": bath_out + (110,)})
        s.stall(busy)  # ... as they go through the door: the dot's last readings and the one without it in a bunch ...
        into(s, "a", bath)
        s.wait(40000)
        s.stall(busy)  # ... and as they come out: every reading that shows them walking clear of the bed
        s.appear("a", bath, "leaping")
        s.walk({"a": ring + (110,)}, jitter=False)
        s.walk({"a": bed + (60,)})
        s.wait(100000)

    night("to the bathroom and back, every reading stamped by the sensor")
    night("the controller is held up as somebody gets up, goes into the bathroom and comes out", busy=2600)
    night("the sensor starts again before somebody walks to the bathroom", restart=True)

    # E29: marked entrances. `far_door`: 7 m from the sensor, where nothing tells who a dot is before 75 cm.
    far_door, by_room_door = [(15, 2)], [(5, 1)]  # by_room_door: two squares from its strip, and within range

    s = scene("somebody stops at a marked entrance as they come in", marks=far_door)
    s.show("a", 330, 170, 30)
    s.show("a", 327, 172, 32, 300)  # up, 4 cm from where they were first seen
    s.wait(90000)  # they stand there, and "up" ends 45 s later
    s.show("a", 320, 170, 30)  # one raise and no more
    s.wait(30000)
    s.walk({"a": (200, 150, 110)})  # 75 cm on they are trusted as anybody is
    s.vanish("a")
    s.wait(60000)

    s = scene("a weak dot stays at a marked entrance for 10 min", marks=far_door)
    for k in range(61):
        s.show("a", 330, 170, 20 + k % 2, 10000 if k else 250)

    s = scene("faint and repeated readings at a marked entrance are no signs of life", marks=far_door)
    s.show("a", 330, 170, 5)
    s.show("a", 330, 171, 5)
    s.show("a", 330, 172, 6)
    s.repeat(250)
    s.show("a", 330, 172, 7)  # the second one
    s.wait(60000)

    s = scene(
        "dots first seen two squares from a mark, or at a mark by a door zone, get nothing", marks=[(15, 2), (1, 6)]
    )
    for x, y in ((275, 125), (-325, 325), (-275, 325), (-325, 375)):  # the mark at 1, 6 touches a path door's corner
        s.show("a", x, y, 90)
        s.show("a", x + 2, y, 91)
        s.show("a", x, y, 90)
        s.vanish("a")
    s.wait(5000)

    s = scene("a mark two squares from a door zone counts, but not on the floor at the door", marks=by_room_door)
    s.show("a", -175, 25, 90)  # touches the mark, and is the door's apron
    s.show("a", -173, 25, 91)
    s.vanish("a")
    s.wait(5000)
    s.show("a", -125, 75, 90)
    s.show("a", -123, 75, 91)
    s.wait(60000)

    s = scene("a dot the engine had ended at a marked entrance wakes there", marks=far_door)
    s.show("a", 330, 170, 30)
    s.show("a", 328, 170, 32)
    s.wait(150000)  # ended after 2 min
    s.show("a", 330, 170, 33)  # a new dot, and not new to the engine
    s.show("a", 328, 170, 34)
    s.wait(10000)

    s = scene("somebody leaves a thing's spot at a marked entrance", marks=far_door)
    s.appear("m", (375, 75), "machine")
    s.hum("m", 310)  # it raises "up" once as it starts, and is a thing after 300 samples
    s.wait(40000)
    s.show("m", 330, 125, 40)  # 67 cm from its spot: a new dot, on an entrance square
    s.show("m", 328, 125, 41)
    s.vanish("m")
    s.wait(5000)

    s = scene("a cat comes in by a marked entrance within range", marks=by_room_door)
    s.appear("cat", (-125, 60), "cat")
    s.walk({"cat": (-100, 200, 90)})  # leans small from its second reading on, and is small a little later
    s.vanish("cat")
    s.wait(5000)

    s = scene("a dot shown small that no longer leans small, at a marked entrance", marks=[(7, 1)])
    for k, points in enumerate((2, 2, 2, 2, 36, 37, 36, 37)):  # 3.5 m out 36 points are what a person returns
        s.show("a", -50, 50 + 12 * k, points)
    s.vanish("a")
    s.wait(5000)

    s = scene("a dot from a marked entrance that has lain in a rest zone has lost its chance", marks=[(3, 7)])
    s.show("a", -175, 375, 2)
    s.show("a", -95, 375, 2)
    s.show("a", -175, 375, 2)
    s.show("a", -175, 375, 30)
    s.show("a", -175, 375, 31)
    s.vanish("a")
    s.wait(5000)

    s = scene("the floor beside a rest zone is no entrance, whatever is marked there", marks=[(4, 6)])
    s.show("a", -125, 325, 30)
    s.show("a", -160, 325, 31)  # first seen in the ring, and then on an entrance square
    s.show("a", -160, 325, 30)
    s.vanish("a")
    s.show("a", -160, 325, 30)  # first seen on the entrance square, and waiting in the ring
    s.show("a", -140, 325, 31)
    s.show("a", -160, 325, 30)  # up
    s.vanish("a")
    s.wait(60000)

    s = scene("the owner marks an entrance while the engine runs, and takes the mark away")
    s.show("a", 330, 170, 30)
    s.show("a", 328, 170, 31)
    s.mark(100, far_door)
    s.show("a", 330, 170, 30)  # they were there before the mark: nothing
    s.show("b", 380, 170, 30)
    s.show("b", 378, 170, 31)  # up
    s.vanish("b")
    s.wait(60000)
    s.mark(100, [])
    s.show("b", 380, 170, 30)
    s.show("b", 378, 170, 31)
    s.wait(5000)

    # E30: somebody comes out weakly, and only the bed-side score shows a person. 60 points a sample tell nothing, and
    # past the rest zone's side only the bed-side score counts.
    at_path_door = (-330, 235)  # in its apron

    def passes_the_side(s, start, points, beside):  # to the zone, along its side at 64 cm/s, and into it
        x, y = start
        for k in range(8):
            s.show("a", x + (-170 - x) * k // 7, y + (275 - y) * k // 7, points)
        for k in range(7):
            s.show("a", -150 + 16 * k, 275 + k % 2, beside)
        s.walk({"a": bed + (100,)})
        s.wait(90000)

    def one_behind(s, out_at, door):
        s.appear("a", out_at, "solid")
        s.walk({"a": (out_at[0] + 60, out_at[1] + 30, 110)})
        s.walk({"a": out_at + (110,)})
        into(s, "a", door)
        s.wait(20000)

    s = scene("somebody comes out of a path door weakly and passes a rest zone's side")
    one_behind(s, at_path_door, bath)
    passes_the_side(s, at_path_door, 60, 100)

    s = scene("somebody comes out of a room door weakly and passes a rest zone's side")
    one_behind(s, closet_out, closet)
    passes_the_side(s, closet_out, 60, 100)

    s = scene("a dot shown small comes out of a path door and passes a rest zone's side")
    one_behind(s, at_path_door, bath)
    passes_the_side(s, at_path_door, 20, 125)

    s = scene("a dot shown small comes out of a room door with two behind it and passes a rest zone's side")
    one_behind(s, closet_out, closet)
    s.appear("cat", (60, 150), "cat")
    s.walk({"cat": closet_out + (90,)})
    into(s, "cat", closet, 80)  # an unknown body is behind as well, so a small verdict does not end the wait
    s.wait(5000)
    passes_the_side(s, closet_out, 20, 125)

    for kind, out_at, door in (("path", at_path_door, bath), ("room", closet_out, closet)):
        s = scene("somebody comes out of a %s door weakly and passes no rest zone" % kind)
        one_behind(s, out_at, door)
        for k in range(12):
            s.show("a", out_at[0] + 30 * k, out_at[1] - k, 60)
        s.vanish("a")
        s.wait(90000)
    return out


def numbers():
    """One scene for each number of the tracker, the size test and the quiet dots, made to end differently if the
    number is a little off: (name, room, scene). The bedroom's sensor is at -400, 0; its bed lies from -100, 300 to
    150, 500."""
    out = []

    def scene(name):
        s = Scene("bedroom", 7)
        out.append(("number: " + name, "bedroom", s))
        return s

    def leave(s, who="a", wait=80000):
        s.vanish(who)
        s.wait(wait)

    def come_out(s):
        s.appear("a", (-275, 25), "solid")
        s.walk({"a": (330, 120, 120)})
        leave(s)

    s = scene("44 cm/s is walking")  # WALK: 11 cm every 0.25 s
    s.appear("a", (-150, 120), "solid")
    for k in range(1, 9):
        s.move(250, a=(-150 + 11 * k, 120))
    leave(s)

    s = scene("10 cm/s is moving")  # ANY: 5 cm every 0.5 s, in the closet's doorway
    s.appear("a", (-300, 25), "solid")
    for k in range(1, 13):
        s.move(250, a=(-300 + 5 * (k // 2) + 2 * (k % 2), 25))
    leave(s, wait=8000)
    come_out(s)

    def come_away(s, at):  # first seen 60 cm or more from `at`, and shown there a second later: it has come away
        s.appear("a", (at[0] + 60, at[1] + 46), "solid")
        s.shift(1000, a=at)

    s = scene("a sample 0.18 s old gives a speed")  # BACK_MIN
    come_away(s, (-150, 120))
    s.move(180, a=(-135, 120))
    leave(s)

    s = scene("a sample 0.62 s old gives none")  # BACK: fast against the sample 0.31 s old, slow against the older one
    come_away(s, (-150, 120))
    s.move(310, a=(-140, 120))
    s.move(310, a=(-154, 120))
    leave(s)

    s = scene("a jump of 1.98 m is the same dot")  # JUMP: it is lost in the closet's doorway, known as a person
    s.appear("a", (-150, 120), "solid")
    s.walk({"a": (-80, 100, 110)})
    s.move(250, a=(-270, 45))
    leave(s, wait=8000)
    come_out(s)

    s = scene("55 cm from the sensor is in range")  # BAND0
    come_away(s, (-390, 54))
    s.move(250, a=(-370, 46))
    leave(s, wait=8000)
    come_out(s)

    def far_side(s):  # out of bed on the far side, 76 cm along it in 3.75 s
        s.appear("a", (140, 480), "solid")
        s.wait(5000)
        s.move(250, a=(160, 480))
        for k in range(1, 15):
            s.move(250, a=(160, 480 - 5 * k))
        s.move(250, a=(160, 404))

    s = scene("75 cm off the far side within 4 s")  # QUICK_MS
    far_side(s)
    s.move(250, a=(140, 404))
    s.wait(40000)

    s = scene("2 s after leaving the bed, the first steps still count")  # CARRY_MS
    s.appear("a", (-80, 320), "solid")
    s.wait(30000)
    s.move(250, a=(-92, 309))
    s.move(250, a=(-104, 298))  # out of bed at its near corner: 150 points at 0 cm, 83 at 16 cm
    s.actors["a"][3] = "fair"
    s.move(250, a=(-116, 287))
    s.actors["a"][3] = "solid"
    s.wait(1500)
    s.move(250, a=(-128, 276))  # 33 cm out
    s.walk({"a": (250, 150, 120)}, jitter=False)
    s.walk({"a": (330, 120, 120)}, jitter=False)
    leave(s)

    def edge(name, ms):  # 38 points at 0 cm, a pause, and 150 at 11 and 22 cm `ms` after leaving the bed
        s = scene(name)
        s.appear("a", (-80, 320), "dim")
        s.wait(30000)
        s.move(250, a=(-92, 309))
        s.move(250, a=(-104, 298))
        s.wait(ms - 500)
        s.actors["a"][3] = "solid"
        s.move(250, a=(-112, 291))
        s.move(250, a=(-120, 283))
        leave(s)

    edge("2 s after leaving the bed, two samples further out are still enough", 2000)  # CARRY_MS
    edge("2.25 s after leaving the bed, two samples further out are not enough", 2250)

    s = scene("45 cm off the far side within 2 s, further at each of three samples")  # SHORT, SHORT_MS, STRIDES
    s.appear("a", (140, 480), "dim")
    s.wait(5000)
    s.move(250, a=(160, 480))
    s.wait(1250)
    for x in (176, 192, 208, 224, 240, 256):  # 48 cm at the third, after 2 s
        s.move(250, a=(x, 480))
    leave(s)

    s = scene("9.5 s still beside the bed is not resting")  # STILL_MS
    far_side(s)
    s.wait(9500)
    leave(s)

    s = scene("9.5 s still in the closet's doorway is not gone in")  # STILL_MS, at a room door
    s.appear("a", (250, 150), "solid")
    s.walk({"a": (-250, 120, 120)}, jitter=False)
    s.walk({"a": (-275, 25, 100)}, jitter=False)
    s.wait(9500)
    s.walk({"a": (-100, 150, 120)}, jitter=False)
    s.vanish("a")
    s.wait(70000)

    s = scene("three samples of 38 points are not small yet")  # SMALL: in by the far door, trusted until shown small
    s.appear("a", (250, 150), "dim")
    for x in (200, 150, 60, -100, -125, -150):  # the last three are in range
        s.move(250, a=(x, 150))
    s.wait(30000)
    leave(s)

    s = scene("9.5 s in a rest zone and the size is still known")  # KEEP_MS: counted into the closet as a person
    s.appear("a", (250, 150), "solid")
    s.walk({"a": (-200, 200, 120)}, jitter=False)  # shown big on the way
    s.walk({"a": (-120, 280, 120)}, jitter=False)
    s.move(250, a=(-90, 310))
    s.wait(9500)
    s.actors["a"][3] = "middling"
    s.walk({"a": (-250, 120, 100)}, jitter=False)
    s.walk({"a": (-275, 25, 100)}, jitter=False)
    s.vanish("a")
    s.wait(20000)
    come_out(s)

    s = scene("25 points at 3.6 m do not lean small")  # USUAL: seen far out afterwards, it is trusted
    s.appear("a", (-80, 170), "cat")
    for x, y in ((-83, 175), (-86, 180), (-90, 185)):
        s.move(250, a=(x, y))
    s.walk({"a": (40, 200, 90)})
    s.walk({"a": (330, 120, 90)})
    leave(s)

    def left_behind(s):  # somebody walks out of the bathroom, and the tracker leaves their dot on the floor
        s.appear("a", (-380, 225), "solid")
        s.walk({"a": (-90, 150, 120)}, jitter=False)

    s = scene("6 points are a sign of life")  # LIFE
    left_behind(s)
    for _ in range(8):
        s.wait(29750)
        s.flash(250, a=6)
    leave(s)

    s = scene("11 cm are a sign of life")  # LIFE2
    left_behind(s)
    for _ in range(4):
        s.shift(30000, a=(-79, 150))
        s.shift(30000, a=(-90, 150))
    leave(s)

    s = scene("32 points wake a dot that was ended")  # WAKE: a new dot from then on, big at its first stride
    left_behind(s)
    s.wait(200000)
    s.flash(250, a=32)
    s.move(250, a=(-60, 150))
    s.move(250, a=(-30, 150))  # 60 cm from where it woke: it has come away
    s.wait(5000)
    leave(s)

    s = scene("32 cm wake a dot that was ended")  # WAKE2
    left_behind(s)
    s.wait(200000)
    s.shift(250, a=(-122, 150))
    s.move(250, a=(-152, 150))
    s.move(250, a=(-182, 150))  # 60 cm from where it woke
    s.wait(5000)
    leave(s)

    s = scene("52 cm from where it was first seen, a dot has come away")  # SPOT2
    s.appear("a", (-150, 120), "solid")
    s.move(250, a=(-98, 120))
    leave(s)

    # THING, THING_PTS, THING_DROP: somebody walks in and then moves on one spot, as on an exercise machine
    s = scene("300 samples of 42 points on one spot make a thing, and a weaker one takes 30 off")
    s.appear("a", (250, 150), "solid")
    s.walk({"a": (-150, 120, 120)}, jitter=False)  # shown big on the way: they count wherever they stand
    s.flash(250, a=2)  # the count starts from nothing
    s.hum("a", 280, 42)
    s.flash(250, a=30)  # 280 less 30
    s.hum("a", 50, 42)  # 300 at the last of these: a thing from here on, and nobody is up
    s.wait(100000)
    leave(s)

    # SLIP: a dot is left behind, and the readings go on every 10 s. Twice the sensor's clock gains on the engine's
    # between two of them: by 59.5 s, and the dot has been quiet that much longer; by 60.5 s, and it has not.
    s = scene("the sensor's clock is believed while the two differ by no more than a minute")
    s.clock = 5000000
    left_behind(s)
    s.wait(20000)
    s.clock += 59500
    s.wait(20000)
    s.clock += 60500
    s.wait(200000)
    leave(s)

    return out


def fuzz(room, seed, arrivals=14, late=False, marked=False):
    """A scene nobody planned: a few actors of every kind wander between the places that matter to the rules."""
    cfg = ROOMS[room]
    s = Scene(room, seed)
    rnd = s.rnd
    if late:  # a sensor that stamps its readings, and a controller that is held up before one move in three
        s.clock = 1000000 * seed
        busy = random.Random(seed + 5)
    if marked:  # five squares anywhere, and five others half way through
        owner = random.Random(seed + 9)
        s.marks = [(owner.randrange(COLS), owner.randrange(ROWS)) for _ in range(5)]
    grid = derive(cfg["rest"], cfg["doors"])
    kinds = {}
    for r in range(ROWS):
        for c in range(COLS):
            kinds.setdefault(grid[r][c], []).append((c, r))

    def place():
        k = rnd.choice([FLOOR, REST, RING, NEAR] + [z for z in kinds if z >= 4] * 3)
        x, y = centre(rnd.choice(kinds[k]))
        return x + rnd.randrange(-20, 21), max(y + rnd.randrange(-20, 21), 0)

    names = ["a", "b", "c"][: rnd.randrange(1, 4)]
    kind = {n: rnd.choice(["person", "person", "small", "carrying", "solid"]) for n in names}
    hidden = {}  # name -> where it went in
    for k in range(arrivals):
        if marked and k == arrivals // 2:
            s.mark(100, [(owner.randrange(COLS), owner.randrange(ROWS)) for _ in range(5)])
        n = rnd.choice(names)
        if n in hidden or n not in s.actors:
            at = hidden.pop(n, None)
            near = at is not None and rnd.random() < 0.8
            x, y = (at[0] + rnd.randrange(-60, 61), max(at[1] + rnd.randrange(-20, 121), 0)) if near else place()
            s.appear(n, (x, y), kind[n])
            continue
        x, y = place()
        if rnd.random() < 0.04:
            s.actors[n][1], s.actors[n][2] = x, y  # the sensor moves the dot at a stroke
        others = {m: place() + (rnd.choice([30, 90, 130]),) for m in s.actors if m != n and rnd.random() < 0.15}
        if late and busy.random() < 0.34:
            s.stall(busy.choice([160, 340, 500, 640, 1300]))
        s.walk({n: (x, y, rnd.choice([30, 60, 90, 130, 170])), **others})
        c, r = clamp((x - X0) // CELL, 0, COLS - 1), clamp(y // CELL, 0, ROWS - 1)
        roll = rnd.random()
        if grid[r][c] >= 4 and roll < 0.6 or roll < 0.08:
            hidden[n] = (x, y)
            s.vanish(n)
        ms = rnd.choice([0, 0, 1000, 4000, 12000, 26000, 70000, 330000, 1900000][: rnd.randrange(4, 10)])
        s.wait(ms, 10000 if ms < 60000 else 150000)
        if rnd.random() < 0.02:
            s.skip(40000)
            hidden.clear()
    s.wait(100000)
    return s


def cases():
    out = scripted() + numbers()
    out += [("wandering %d" % i, "bedroom", fuzz("bedroom", 100 + i)) for i in range(22) if i != 20]
    out += [("wandering in the studio %d" % i, "studio", fuzz("studio", 200 + i)) for i in range(12)]
    out += [("wandering, the readings late %d" % i, "bedroom", fuzz("bedroom", 300 + i, late=True)) for i in range(8)]
    out += [
        ("wandering in the studio, the readings late %d" % i, "studio", fuzz("studio", 400 + i, late=True))
        for i in range(4)
    ]
    out += [
        ("wandering, entrances marked %d" % i, "bedroom", fuzz("bedroom", 500 + i, 8, marked=True)) for i in range(4)
    ]
    return out


def timed(room, times):
    """The room's doors, each with its forget time if the scene names one."""
    return [d + (m,) if m else d for d, m in itertools.zip_longest(ROOMS[room]["doors"], times)]


def run(room, readings, times=(), marks=()):
    cfg = ROOMS[room]
    e = Engine(cfg["rest"], timed(room, times), cfg["sensor"], t0=0, marks=marks)
    for r in readings:
        if r[1] == "skip":
            e.skip(r[0])
        elif r[1] == "forget":
            e.advance(r[0] - 1)  # the steps before it went by the old time
            e.forget_after(r[2], r[3])
        elif r[1] == "wait":
            e.advance(r[0] - 1)
            e.set_wait(r[2], r[3])
        elif r[1] == "marks":
            e.set_marks(r[2])
        else:
            e.reading(r[0], [tuple(v) for v in r[1]], r[2] if len(r) > 2 else None)
    e.advance(readings[-1][0])
    return e


def vectors():
    import json

    lines = []
    for name, room, s in cases():
        e = run(room, s.out, s.times, s.marks)
        cfg = ROOMS[room]
        lines.append(
            json.dumps(
                dict(
                    name=name,
                    rest=cfg["rest"],
                    doors=timed(room, s.times),
                    sensor=cfg["sensor"],
                    **(dict(marks=s.marks) if s.marks else {}),
                    readings=s.out,
                    steps=e.steps,
                    changes=[[k, [int(v) for v in st]] for k, st in e.changes],
                ),
                separators=(",", ":"),
            )
        )
    return "\n".join(lines) + "\n"


if __name__ == "__main__":
    if len(sys.argv) == 3 and sys.argv[1] == "vectors":
        with open(sys.argv[2], "w") as f:
            f.write(vectors())
    elif len(sys.argv) == 3 and sys.argv[1] == "check":
        with open(sys.argv[2]) as f:
            sys.exit(0 if f.read() == vectors() else "the vectors are not what this file writes: run `vectors` again")
    else:
        sys.exit("usage: presence_ref.py vectors|check FILE")
