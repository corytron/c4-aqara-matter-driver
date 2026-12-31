"""Unit tests for tools/presence_ref.py, the reference of the presence engine (docs/presence-engine.md).

The test vectors are what the Lua engine is held to (tests/spec/engine_spec.lua), so three things are checked here:
the file is what the reference writes today, the scenes with a known story tell that story, and a mistake put into
any number of the rules on purpose changes at least one scene (docs/simulation.md, rule 4).

Run: python3 -m unittest discover -s tools/tests -v
"""

import json
import os
import sys
import unittest
from unittest import mock

TOOLS = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REPO = os.path.dirname(TOOLS)
sys.path.insert(0, TOOLS)

import presence_ref as ref  # noqa: E402

VECTORS = os.path.join(REPO, "tests", "fixtures", "presence_vectors.jsonl")
UP, PATH_LIT, PATH_PEOPLE, PATH_UNKNOWN, ROOM_LIT, ROOM_PEOPLE, ROOM_UNKNOWN = range(7)  # a state of the bedroom
NOTHING = (False, False, 0, 0, False, 0, 0)

# A little off, each of them: the scenes must notice.
MISTAKES = dict(
    STEP=260,
    HOLD=81,
    UP_HOLD=181,
    UP_HOLD_BEHIND=721,
    STIR=41,
    STIR_MOST=241,
    MOST=3,
    EMPTY=13,
    FORGET=7201,
    FORGET_UNKNOWN=1201,
    RING_SQUARES=2,
    PICKUP_SQUARES=3,
    ENTRY_DOOR=0,
    ENTRY_SQUARES=2,
    ENTRY_LIVE=3,
    SLIP=59000,
    JUMP2=190 * 190,
    BACK=650,
    BACK_MIN=200,
    WALK2=45 * 45,
    ANY2=10 * 10,
    BAND0=60 * 60,
    BAND1=370 * 370,
    BAND_REST=440 * 440,
    FAR=440 * 440,
    BESIDE2=50 * 50,
    GATE2=40 * 40,
    CARRY_MS=1900,
    EDGE2=17 * 17,
    SPOT2=55 * 55,
    MOVED2=85 * 85,
    QUICK2=85 * 85,
    QUICK_MS=3500,
    SHORT2=50 * 50,
    SHORT_MS=1900,
    STRIDES=4,
    STILL_MS=9000,
    KEEP_MS=9000,
    QUIET_MS=121000,
    THING=310,
    THING_PTS=45,
    THING_DROP=35,
    LIFE=6,
    LIFE2=12 * 12,
    WAKE=35,
    WAKE2=35 * 35,
    MID=62.0,
    WIDTH=27.0,
    STRONG=140,
    LIMIT=3.5,
    BIG=2.5,
    SMALL=-2.5,
    BIG_QUICK=1.5,
    USUAL=((290.0, 100.0), (350.0, 43.0)),
)


def stored():
    with open(VECTORS) as f:
        return [json.loads(line) for line in f]


def replay(case):
    """What the reference makes of a stored scene today: (steps, changes) as the file writes them."""
    e = ref.Engine(
        [tuple(q) for q in case["rest"]],
        [(kind, [tuple(q) for q in squares], *minutes) for kind, squares, *minutes in case["doors"]],
        tuple(case["sensor"]),
        marks=case.get("marks", ()),
    )
    for r in case["readings"]:
        if r[1] == "skip":
            e.skip(r[0])
        elif r[1] == "forget":
            e.advance(r[0] - 1)
            e.forget_after(r[2], r[3])
        elif r[1] == "wait":
            e.advance(r[0] - 1)
            e.set_wait(r[2], r[3])
        elif r[1] == "marks":
            e.set_marks(r[2])
        else:
            e.reading(r[0], [tuple(v) for v in r[1]], r[2] if len(r) > 2 else None)
    e.advance(case["readings"][-1][0])
    return e.steps, [[k, [int(v) for v in state]] for k, state in e.changes]


def changed(name):
    """What a scene with a story changes: (step, state) in order."""
    for n, room, scene in ref.scripted() + ref.numbers():
        if n == name:
            return ref.run(room, scene.out, scene.times, scene.marks).changes
    raise KeyError(name)


def told(name):
    """The states a scene with a story goes through, in order."""
    for n, room, scene in ref.scripted() + ref.numbers():
        if n == name:
            return [state for _, state in ref.run(room, scene.out, scene.times, scene.marks).changes]
    raise KeyError(name)


def retold(name, engine=None, stamps=True):
    """What a scene with a story changes under another engine, or with the sensor's stamps taken away."""
    room, scene = next((room, s) for n, room, s in ref.scripted() + ref.numbers() if n == name)
    cfg = ref.ROOMS[room]
    e = (engine or ref.Engine)(cfg["rest"], cfg["doors"], cfg["sensor"], t0=0)
    for r in scene.out:
        if r[1] == "skip":
            e.skip(r[0])
        else:
            e.reading(r[0], [tuple(v) for v in r[1]], r[2] if stamps and len(r) > 2 else None)
    e.advance(scene.out[-1][0])
    return e.changes


# The time each reading counts from (D26), reading by reading: when it arrived, the sensor's stamp (None: it has none),
# and the time the engine gives it. The same table is in tests/spec/engine_spec.lua, for the Lua engine.
CLOCK = [
    (1000, 5000, 1000),  # the first reading counts from its arrival
    (1300, 5300, 1300),
    (1900, 5600, 1600),  # held up for 0.3 s: the stamps say 0.3 s, and they are believed
    (2000, None, 1700),  # no stamp: the engine's clock says the gap, from where the time stood
    (2300, 6500, 2000),  # the stamp before is not known: not the one of two readings back
    (2600, 6800, 2300),
    (2900, 6800, 2300),  # the same stamp again: no time has passed
    (7900, 3000, 7300),  # the stamp ran backwards (the sensor started again): the engine's clock
    (8900, 64000, 68300),  # the sensor's clock gained 60 s on the engine's, to the millisecond: believed
    (9900, 125001, 69300),  # one millisecond more: not believed
    (70900, 126001, 70300),  # the engine's clock gained 60 s on the sensor's: believed
    (131901, 127001, 131301),  # one millisecond more: not believed
]

ON_TIME = "to the bathroom and back, every reading stamped by the sensor"
HELD_UP = "the controller is held up as somebody gets up, goes into the bathroom and comes out"
AGAIN = "the sensor starts again before somebody walks to the bathroom"


class Vectors(unittest.TestCase):
    def test_the_file_is_what_the_reference_writes(self):
        with open(VECTORS) as f:
            self.assertEqual(f.read(), ref.vectors(), "run: python3 tools/presence_ref.py vectors " + VECTORS)

    def test_a_stored_scene_replays_to_what_is_stored(self):
        for case in stored():
            self.assertEqual(replay(case), (case["steps"], case["changes"]), case["name"])

    def test_they_stay_small_and_hold_no_recording(self):
        self.assertLess(os.path.getsize(VECTORS), 640000)
        self.assertEqual({tuple(c["sensor"]) for c in stored()}, {(-400, 0), (0, 0)})

    def test_a_mistake_in_any_number_changes_a_scene(self):
        cases = stored()
        for name, wrong in MISTAKES.items():
            with mock.patch.object(ref, name, wrong):
                self.assertTrue(
                    any(replay(c) != (c["steps"], c["changes"]) for c in cases),
                    "no scene notices %s = %r" % (name, wrong),
                )

    def test_every_number_of_the_rules_has_its_mistake(self):
        numbers = {k for k, v in vars(ref).items() if k.isupper() and not isinstance(v, (str, dict))}
        fixed = {"CELL", "X0", "COLS", "ROWS", "FLOOR", "REST", "RING", "NEAR", "LONG_AGO"}  # the sensor's grid, names
        self.assertEqual(numbers - fixed, set(MISTAKES))


class Stories(unittest.TestCase):
    def test_two_people_in_a_closet_keep_it_lit_until_the_second_is_out(self):
        states = told("two people in the closet, one leaves")
        people = [s[ROOM_PEOPLE] for s in states]
        self.assertIn(2, people)
        after = states[people.index(2) :]
        one_left = next(s for s in after if s[ROOM_PEOPLE] == 1)
        self.assertTrue(one_left[ROOM_LIT])
        self.assertTrue(all(s[ROOM_LIT] for s in after if s[ROOM_PEOPLE] > 0))
        self.assertEqual(states[-1], NOTHING)

    def test_a_cat_behind_the_door_keeps_it_lit_after_the_person_left(self):
        states = told("a person and a cat in the closet")
        self.assertIn((1, 1), [(s[ROOM_PEOPLE], s[ROOM_UNKNOWN]) for s in states])
        alone = [s for s in states if s[ROOM_PEOPLE] == 0 and s[ROOM_UNKNOWN] == 1]
        self.assertTrue(alone and all(s[ROOM_LIT] for s in alone))
        self.assertEqual(states[-1], NOTHING)

    def test_a_carrier_who_comes_out_person_sized_takes_the_unknown_body_off(self):
        states = told("a pile is carried into the closet, and its carrier comes out empty-handed")
        self.assertEqual(max(s[ROOM_UNKNOWN] for s in states), 1)
        self.assertEqual(max(s[ROOM_PEOPLE] for s in states), 0)
        self.assertEqual(states[-1], NOTHING)

    def test_looking_out_of_the_closet_counts_nobody(self):
        states = told("somebody in the closet looks out and goes back in")
        self.assertEqual(max(s[ROOM_PEOPLE] for s in states), 1)
        self.assertEqual(max(s[ROOM_UNKNOWN] for s in states), 0)
        self.assertEqual(states[-1], NOTHING)

    def test_a_dot_that_never_walked_to_a_closet_door_is_no_person_behind_it(self):
        # E25: it shows in the doorway and is gone 36 cm on. The door lights and counts an unknown body, and the cat
        # that walks out next takes that off. A person would have stayed counted for half an hour.
        states = told("a dot shows in the closet's doorway and is gone, and nobody had walked there")
        self.assertEqual(
            [(s[ROOM_LIT], s[ROOM_PEOPLE], s[ROOM_UNKNOWN]) for s in states],
            [(True, 0, 0), (True, 0, 1), (True, 0, 0), (False, 0, 0)],
        )
        self.assertFalse(any(s[UP] for s in states))

    def test_a_dot_that_came_52_cm_along_a_closet_doorway_had_walked_there(self):
        states = told("a dot comes 52 cm along the closet's doorway before it is gone: it had walked there")
        self.assertEqual(states[-1][ROOM_LIT:], (True, 1, 0), "a person is counted, and a cat counts nobody out")

    def test_a_cat_wakes_nobody(self):
        self.assertEqual(told("a cat walks the room while everybody sleeps"), [])

    def test_two_people_in_the_bathroom_are_two(self):
        states = told("two people to the bathroom at night")
        self.assertIn(2, [s[PATH_PEOPLE] for s in states])
        self.assertTrue(any(s[PATH_LIT] and not s[UP] for s in states), "the door outlasts the room signal")
        self.assertEqual(states[-1], NOTHING)

    def test_a_dot_left_on_the_floor_lets_go_of_the_light(self):
        changes = changed("a dot is left on the floor when its person has gone")
        self.assertEqual([state[UP] for _, state in changes], [True, False, True, False])
        quiet = ref.QUIET_MS // ref.STEP
        self.assertTrue(quiet + ref.UP_HOLD <= changes[1][0] < quiet + ref.UP_HOLD + 40, "2 min and the hold, no more")
        self.assertTrue(changes[2][0] > changes[1][0] + 800, "and it counts again when it walks")

    def test_up_waits_for_somebody_who_comes_back_into_view_far_out(self):
        # E28: without it "up" ends on them at 45 s and is back 3.5 s later, once they have come 75 cm.
        changes = changed("somebody comes back into view far out just as the wait runs out")
        self.assertEqual([state[UP] for _, state in changes], [True, False])
        # The end: 45 s after the walker went out of view, or 10 s after somebody has turned up there, 41 s on.
        readings = next(
            s.out
            for n, _, s in ref.scripted()
            if n == "somebody comes back into view far out just as the wait runs out"
        )
        turned_up = readings[-3][0]
        self.assertTrue(0 <= changes[-1][0] - turned_up // ref.STEP - ref.STIR <= 1)

    def test_what_stirs_and_never_walks_puts_the_end_off_by_a_minute_at_most(self):
        stirs = changed("something far out stirs again and again and never walks")
        with mock.patch.object(ref, "STIR_MOST", 0):
            plain = changed("something far out stirs again and again and never walks")
        self.assertEqual([state[UP] for _, state in stirs], [True, False])
        self.assertEqual(stirs[-1][0] - plain[-1][0], ref.STIR_MOST)

    def test_who_is_no_walker_coming_back_puts_nothing_off(self):
        for name in (
            "a cat on the floor, a sleeper and their foot beside the bed stir as the wait runs out",
            "a dot the engine had ended returns a little as the wait runs out",
        ):
            changes = changed(name)
            self.assertEqual([state[UP] for _, state in changes], [True, False], name)
            with mock.patch.object(ref, "STIR_MOST", 0):
                self.assertEqual(changed(name), changes, name)

    def test_a_dot_stuck_at_a_door_is_counted_in_once_it_shows_no_life(self):
        changes = changed("a dot stays at the bathroom door when its person has gone in")
        counted = next(k for k, state in changes if state[PATH_PEOPLE] == 1)
        self.assertTrue(ref.QUIET_MS // ref.STEP <= counted < ref.QUIET_MS // ref.STEP + 40)
        lit = [state[PATH_LIT] for k, state in changes if state[PATH_PEOPLE] == 1]
        self.assertTrue(lit and all(lit), "the light stays up while they are in there")
        self.assertEqual(changes[-1][1], NOTHING)

    def test_a_dot_that_stands_still_in_a_closet_doorway_is_counted_in(self):
        for name, count in (
            ("somebody goes into the closet, and a cat walks off with their dot", ROOM_PEOPLE),
            (
                "somebody never shown to be a person goes into the closet, and a cat walks off with their dot",
                ROOM_UNKNOWN,
            ),
        ):
            changes = changed(name)
            lit = next(k for k, state in changes if state[ROOM_LIT])
            counted = next(k for k, state in changes if state[count] == 1)
            self.assertTrue(ref.STILL_MS // ref.STEP <= counted - lit < ref.STILL_MS // ref.STEP + 12, name)
            states = [state for _, state in changes]
            self.assertEqual(max(s[ROOM_PEOPLE] + s[ROOM_UNKNOWN] for s in states), 1, name)
            dark = next(k for k, state in changes if k > lit and not state[ROOM_LIT])
            out = next(k for k, state in changes if k > counted and state[count] == 0)
            self.assertTrue(out <= dark <= out + 40, "lit until they are out, whatever the dot did meanwhile: " + name)
            self.assertEqual(states[-1], NOTHING, name)

    def test_a_dot_that_only_stops_at_a_closet_door_counts_nobody(self):
        for name in (
            "somebody stops at the closet door, walks on and is shown small",
            "number: 9.5 s still in the closet's doorway is not gone in",
        ):
            states = told(name)
            self.assertEqual(max(s[ROOM_PEOPLE] + s[ROOM_UNKNOWN] for s in states), 0, name)
            self.assertEqual(states[-1], NOTHING, name)

    def test_a_cat_that_sat_in_a_closet_doorway_is_forgotten_like_one_that_went_in(self):
        changes = changed("a cat sits in the closet's doorway and walks off")
        self.assertEqual([state[ROOM_UNKNOWN] for _, state in changes], [0, 1, 0])
        self.assertEqual(changes[-1][1], NOTHING)
        self.assertTrue(ref.FORGET_UNKNOWN <= changes[-1][0] - changes[1][0] < ref.FORGET_UNKNOWN + 12)

    def test_a_dot_left_beside_the_bed_lets_go_of_the_light(self):
        changes = changed("a dot is left beside the bed when its person has gone")
        self.assertEqual(changes[-1][1], NOTHING)
        quiet = ref.QUIET_MS // ref.STEP
        self.assertTrue(quiet + ref.UP_HOLD <= changes[-1][0] < quiet + ref.UP_HOLD + 60, "2 min and the hold, no more")

    def test_what_a_dot_showed_before_it_lay_down_is_forgotten_whatever_the_readings_miss(self):
        states = told("a cat leaves the bed with the dot of somebody who lay down")
        self.assertEqual([s[UP] for s in states], [True, False])

    def test_silence_counts_nobody_in(self):
        changes = changed("the readings stop while somebody stands at the bathroom door")
        self.assertEqual(max(state[PATH_PEOPLE] for _, state in changes), 0)
        self.assertEqual(changes[-1][1], NOTHING)
        self.assertTrue(changes[-1][0] > 300000 // ref.STEP, "the signals stay while the sensor is silent")

    def test_a_cat_out_of_the_bathroom_is_not_taken_for_the_person_in_there(self):
        changes = changed("a cat comes out of the bathroom while somebody is in there")
        self.assertEqual([s[UP] for _, s in changes], [True, True, True, False, True, True, False])
        self.assertEqual([s[PATH_PEOPLE] for _, s in changes], [0, 0, 1, 1, 0, 0, 0], "counted out when they do come")
        cat = [k for k, _ in changes if 200000 <= k * ref.STEP < 228000]  # it is at the door from 206.8 s to 210.5 s
        self.assertEqual(cat, [], "nothing changes for the cat")

    def test_who_comes_out_of_a_path_door_looking_small_is_counted_out_once_they_look_like_a_person(self):
        name = "somebody comes out of the bathroom and looks small at first"
        room, scene = next((room, s) for n, room, s in ref.scripted() if n == name)
        cfg = ref.ROOMS[room]
        e = ref.Engine(cfg["rest"], cfg["doors"], cfg["sensor"], t0=0)
        small = []  # the readings after which the dot stands judged small, and is still waiting to be counted out
        for r in scene.out:
            e.reading(r[0], [tuple(v) for v in r[1]])
            e.advance(r[0])
            small += [r[0] for d in e.live.values() if d.verdict == 2 and d.pending is not None]
        self.assertEqual(small, [207631, 207913], "small by its third walking sample of 25 points, and it waits on")
        later = [(k * ref.STEP, (s[UP], s[PATH_LIT], s[PATH_PEOPLE])) for k, s in e.changes if k * ref.STEP > 200000]
        self.assertEqual(later[0], (208250, (True, True, 0)), "counted out at the first sample of 150 points")
        self.assertEqual(later[1:], [(230250, (True, False, 0)), (255250, (False, False, 0))], "and the door is free")

    def test_who_comes_out_weakly_is_counted_out_by_the_bed_side_score(self):
        # E30: 60 points a sample say nothing; 100 beside the rest zone say a person, to the bed-side score alone.
        for kind, people in (("path", PATH_PEOPLE), ("room", ROOM_PEOPLE)):
            name = "somebody comes out of a %s door weakly and passes a rest zone's side" % kind
            room, scene = next((room, s) for n, room, s in ref.scripted() if n == name)
            cfg = ref.ROOMS[room]
            e = ref.Engine(cfg["rest"], cfg["doors"], cfg["sensor"], t0=0)
            waited, credited = False, []
            for r in scene.out:
                e.reading(r[0], [tuple(v) for v in r[1]])
                for d in e.live.values():
                    waited = waited or d.pending is not None
                    if waited and d.pending is None and not credited:
                        credited = [d.side_big, d.was_big, d.small]
            e.advance(scene.out[-1][0])
            self.assertEqual(credited, [True, False, False], name)
            self.assertEqual(max(s[people] for _, s in e.changes), 1, name)
            self.assertEqual(e.changes[-1][1], NOTHING, name + ": nobody is left behind the door")

    def test_who_is_not_counted_out_by_the_bed_side_score(self):
        for name, lit, people in (
            ("a dot shown small comes out of a path door and passes a rest zone's side", PATH_LIT, PATH_PEOPLE),
            (
                "a dot shown small comes out of a room door with two behind it and passes a rest zone's side",
                ROOM_LIT,
                ROOM_PEOPLE,
            ),
            ("somebody comes out of a path door weakly and passes no rest zone", PATH_LIT, PATH_PEOPLE),
            ("somebody comes out of a room door weakly and passes no rest zone", ROOM_LIT, ROOM_PEOPLE),
        ):
            last = told(name)[-1]
            self.assertEqual((last[lit], last[people]), (True, 1), name)

    def test_who_steps_off_a_bed_and_keeps_going_is_up_at_their_second_sample(self):
        # Out of the rest zone at 31.5 s; samples of 150 points at 0, 16 and 33 cm, 0.25 s apart.
        name = "somebody steps off the bed"
        self.assertEqual(changed(name)[0], (31750 // ref.STEP, (True, False, 0, 0, False, 0, 0)), "at 16 cm (E27)")
        with mock.patch.object(ref, "EDGE2", ref.LONG_AGO):  # without E27: the first past the gate, with what was held
            self.assertEqual(changed(name)[0][0], 32000 // ref.STEP)
            with mock.patch.object(ref, "CARRY_MS", -1):  # without E24 either: it takes a second one past the gate
                self.assertEqual(changed(name)[0][0], 32500 // ref.STEP)

    def test_two_strong_samples_further_out_count_for_2_s(self):
        # Out of the rest zone at 31.5 s; 150 points at 11 and 22 cm, the second 2 s after that, or 2.25 s.
        name = "number: %s s after leaving the bed, two samples further out are %s"
        self.assertEqual(changed(name % ("2", "still enough"))[0][0], 33500 // ref.STEP)
        self.assertEqual(told(name % ("2.25", "not enough")), [])

    def test_strong_and_weak_samples_by_turns_at_the_bedside_raise_nothing(self):
        self.assertEqual(told("a sleeper's dot beside the bed returns much and little by turns"), [])

    def test_who_leaves_the_far_side_and_keeps_going_is_up_45_cm_out(self):
        # Out of the rest zone at 31.25 s, 16 cm further every 0.25 s, in range of no size test.
        name = "somebody gets up on the far side of the bed and keeps going"
        self.assertEqual(changed(name)[0], (32000 // ref.STEP, (True, False, 0, 0, False, 0, 0)), "at 48 cm (E27)")
        with mock.patch.object(ref, "STRIDES", 99):  # without E27: far trust, 84 cm from where it lay (section 4.4)
            self.assertEqual(changed(name)[0][0], 32250 // ref.STEP)
        # The last three samples count, each against the one before: turning back once costs no more than that.
        self.assertEqual(changed("somebody on the far side of the bed turns back once and then keeps going")[0][0], 130)

    def test_a_stir_on_the_far_side_raises_nothing(self):
        # 48 cm out and back in two samples; then in three, but 2.25 s after it left.
        name = "a sleeper's dot strays 48 cm out on the far side of the bed and back"
        self.assertEqual(told(name), [])
        for number, off in (("STRIDES", 2), ("SHORT_MS", 2250)):
            with mock.patch.object(ref, number, off):
                self.assertNotEqual(told(name), [], number)

    def test_a_dot_first_seen_far_out_has_left_no_bed(self):
        # 16 cm further every 0.25 s from 1 s on: 48 cm at 1.75 s, 80 cm at 2.25 s.
        self.assertEqual(changed("a dot first seen far out on the floor has left no bed")[0][0], 2250 // ref.STEP)

    def test_a_sleeper_whose_dot_strays_along_the_edge_of_the_rest_zone_raises_nothing(self):
        name = "a sleeper turns over and their dot strays 25 cm along the edge of the bed"
        self.assertEqual(told(name), [], "five walking samples of 150 points, none 30 cm on or further out by 15")
        with mock.patch.object(ref, "GATE2", 20 * 20):
            self.assertNotEqual(told(name), [], "the gate is what keeps it so")

    def test_a_pet_that_leaves_a_bed_with_the_sleepers_returns_raises_nothing(self):
        # 150 points at 0 and 11 cm out, 25 points from there on: what was held back is dropped, not added.
        name = "a cat jumps off the bed, and its first samples are the sleeper's"
        self.assertEqual(told(name), [])
        room, scene = next((room, s) for n, room, s in ref.scripted() if n == name)
        cfg = ref.ROOMS[room]
        e = ref.Engine(cfg["rest"], cfg["doors"], cfg["sensor"], t0=0)
        held = []
        for r in scene.out:
            e.reading(r[0], [tuple(v) for v in r[1]])
            e.advance(r[0])
            held += [(r[0], d.held, d.e_side) for d in e.live.values() if 31500 <= r[0] <= 32300]
        self.assertEqual(held, [(31500, 1.0, 0.0), (31750, 2.0, 0.0), (32010, 0.0, -1.0)])

    def test_weak_first_returns_off_a_bed_count_for_nothing_and_what_was_held_ends_with_the_rest(self):
        # The turn before it leaves 4 points held; back in the rest zone they are gone. Out again at 62.75 s
        # with 38 points at 0 and 16 cm, then 150 points at 33 and 49 cm (63.25 and 63.5 s).
        changes = changed("a sleeper turns over, and later steps off the bed returning little at first")
        self.assertEqual(changes[0], (63500 // ref.STEP, (True, False, 0, 0, False, 0, 0)), "the second of a person")

    def test_what_was_held_back_is_the_sum_of_strong_and_weak(self):
        # 150 points at 0 cm, 38 at 16 cm, then 150 at 33 cm (32 s) and 83 at 49 cm (32.25 s): 1.12 points, then 2.04.
        name = "on the way to the gate a strong and a weak sample weigh against each other"
        self.assertEqual(changed(name)[0][0], 32250 // ref.STEP, "0.92 for the 83 points: a person with the 0.12")
        with mock.patch.object(ref, "CARRY_MS", -1):  # the sum dropped: 1.92, and it takes a sample more
            self.assertGreater(changed(name)[0][0], 32250 // ref.STEP)

    def test_what_is_held_back_has_no_limit(self):
        # Out of the rest zone at 31.5 s and pacing within 30 cm: 150 points four times, then 38 three times.
        name = "somebody paces at the bedside, returning much at first and then little"
        room, scene = next((room, s) for n, room, s in ref.scripted() if n == name)
        cfg = ref.ROOMS[room]
        e = ref.Engine(cfg["rest"], cfg["doors"], cfg["sensor"], t0=0)
        held = []
        for r in scene.out:
            e.reading(r[0], [tuple(v) for v in r[1]])
            e.advance(r[0])
            held += [round(d.held, 2) for d in e.live.values() if 31500 <= r[0] <= 33250]
        self.assertEqual(held, [1.0, 2.0, 3.0, 4.0, 3.12, 2.24, 1.36, 0.0])
        self.assertEqual(changed(name)[0][0], 33250 // ref.STEP, "35 cm out: its own point and the 1.36")

    def test_what_a_dot_returned_at_the_bedside_counts_for_2_s(self):
        # Out of the rest zone at 31.5 s, 33 cm out at 33.5 s: exactly 2 s is in time.
        in_time = "number: 2 s after leaving the bed, the first steps still count"
        self.assertEqual(changed(in_time)[0][0], 33500 // ref.STEP)
        with mock.patch.object(ref, "CARRY_MS", 1999):
            self.assertEqual(changed(in_time)[0][0], 33750 // ref.STEP)
        # 33 cm out at 33.75 s, 2.25 s after it left: that sample counts alone, and the next one settles it.
        too_late = "a dot hangs about at the bedside for 2 s before it walks on"
        self.assertEqual(changed(too_late)[0][0], 34000 // ref.STEP)
        with mock.patch.object(ref, "CARRY_MS", 2250):
            self.assertEqual(changed(too_late)[0][0], 33750 // ref.STEP)

    def test_at_the_door_it_came_out_of_one_good_return_is_enough_once_it_has_come_away(self):
        changes = changed("somebody stands in the bathroom's doorway before walking on")
        later = [(k * ref.STEP, s) for k, s in changes if k * ref.STEP > 200000]  # first seen there at 206.84 s
        self.assertEqual(later[0][0], 209500, "up in the doorway, 50 cm from where they were first seen (2.5 s)")
        self.assertEqual((later[0][1][UP], later[0][1][PATH_PEOPLE]), (True, 1), "and still counted behind the door")
        self.assertEqual((later[1][0], later[1][1][PATH_PEOPLE]), (214250, 0), "counted out once seen walking")

    def test_a_machine_by_a_door_is_nobody(self):
        self.assertEqual(told("a machine runs by the bathroom door, and the sensor moves its dot once"), [])

    def test_a_machine_is_not_taken_for_the_person_behind_the_door(self):
        changes = changed(
            "a machine starts by the closet door while somebody is in there, who then walks off with its dot"
        )
        self.assertEqual([s[ROOM_PEOPLE] for _, s in changes], [0, 0, 1, 0, 0, 0])
        self.assertEqual([s[UP] for _, s in changes], [True, True, True, True, True, False], "nothing dips")
        times = [k * ref.STEP for k, _ in changes]
        self.assertTrue(times[2] < 12000, "the machine starts at 12 s, with one person counted in the closet")
        self.assertTrue(94500 < times[3] <= 95500, "counted out when they walk off with the dot, at 94.5 s")
        self.assertEqual(times[4] - times[3], ref.EMPTY * ref.STEP, "the machine's new dot keeps no door lit")

    def test_a_machine_in_a_closet_doorway_lights_it_until_it_is_a_thing(self):
        changes = changed("a machine stands in the closet's doorway")
        self.assertEqual([s for _, s in changes], [(False, False, 0, 0, True, 0, 0), NOTHING], "nobody up or in")
        lit, off = (k * ref.STEP for k, _ in changes)
        self.assertTrue(lit < 2000, "lit for the first good return in the strip")
        samples = 1000 + (ref.THING - 1) * 250  # its first sample comes at 1 s
        self.assertEqual(off, samples + (ref.EMPTY - 1) * ref.STEP, "a thing at its 300th sample, the strip empty 3 s")

    def test_who_comes_out_in_a_things_dot_is_counted_out_of_the_door_the_thing_stands_by(self):
        changes = changed("somebody comes out of the bathroom in the dot of a machine that stands by the door")
        self.assertEqual([s[PATH_PEOPLE] for _, s in changes], [0, 0, 1, 0, 0, 0])
        self.assertEqual(changes[-1][1], NOTHING, "no count is left standing")
        times = [k * ref.STEP for k, _ in changes]
        self.assertTrue(94000 < times[3] <= 96000, "counted out as they walk away from the machine, at 94 s")
        self.assertTrue(times[4] - times[3] < 30000, "and the light goes out once they are back in bed")

    def test_a_person_whose_dot_stays_on_a_machine_in_a_doorway_has_gone_in(self):
        changes = changed(
            "somebody goes into the bathroom past a machine in its doorway, and their dot stays on the machine"
        )
        lit = [(s[PATH_LIT], s[PATH_PEOPLE]) for _, s in changes]
        self.assertEqual(lit, [(False, 0), (True, 0), (True, 1), (True, 0), (False, 0), (False, 0)], "never dark")
        times = [k * ref.STEP for k, _ in changes]
        self.assertTrue(
            74000 < times[2] - times[1] < 77000, "gone in when their dot is taken for a thing, 300 samples on"
        )
        self.assertTrue(times[3] - times[2] > 60000, "and counted out when they walk off with it a minute later")

    def test_whoever_moves_on_one_spot_without_a_pause_is_taken_for_a_thing(self):
        changes = changed("number: 300 samples of 42 points on one spot make a thing, and a weaker one takes 30 off")
        self.assertEqual([s[UP] for _, s in changes], [True, False])
        thing = 87250  # the 300th steady sample
        self.assertEqual(changes[1][0] * ref.STEP, thing + ref.UP_HOLD * ref.STEP, "up ends 45 s later")

    def test_readings_that_come_late_tell_the_same_story(self):
        on_time, late = changed(ON_TIME), changed(HELD_UP)
        self.assertEqual([s for _, s in late], [s for _, s in on_time], "the same states in the same order")
        self.assertEqual([s[PATH_PEOPLE] for _, s in late], [0, 0, 1, 0, 0, 0], "counted in, and counted out")
        waits = [(b - a) * ref.STEP for (a, _), (b, _) in zip(on_time, late, strict=True)]
        self.assertTrue(all(0 <= w <= 2600 + ref.STEP for w in waits), "no sooner, and no later than it was held up")
        self.assertEqual(waits[-2:], [0, 0], "the lights go down when they would have")
        room, scene = next((room, s) for n, room, s in ref.scripted() if n == HELD_UP)
        bunch = sum(1 for a, b in zip(scene.out, scene.out[1:], strict=False) if a[0] == b[0])
        self.assertTrue(bunch >= 20, "the scene is what it says: %d readings arrive with the one before" % bunch)

    def test_each_reading_counts_from_the_sensors_time(self):
        cfg = ref.ROOMS["bedroom"]
        e = ref.Engine(cfg["rest"], cfg["doors"], cfg["sensor"], t0=0)
        for i, (t, stamp, at) in enumerate(CLOCK):
            e.reading(t, [], stamp)
            self.assertEqual(e.read[2], at, "reading %d" % (i + 1))
        self.assertEqual(ref.SLIP, 60000, "the table is written for a minute")

    def test_the_late_story_needs_the_look_and_the_stamps(self):
        class NoLook(ref.Engine):
            def _look(self):
                self.settled = False  # left to the next step: of readings in a bunch, only the last is seen

        states = [s for _, s in retold(HELD_UP, NoLook)]
        self.assertEqual(max(s[PATH_PEOPLE] for s in states), 0, "passed over in a bunch, they were never counted in")
        self.assertFalse(any(s[PATH_LIT] for s in states), "and the door never lit")
        # Timed by arrival, the main score never shows them a person as they come out: only the bed-side score counts
        # them out, half a second later (E30).
        out = [
            next(k for k, s in story if k * ref.STEP > 70000 and s[PATH_PEOPLE] == 0)
            for story in (changed(HELD_UP), retold(HELD_UP, stamps=False))
        ]
        self.assertEqual(out[1] - out[0], 2)

    def test_what_a_reading_changes_is_told_when_it_arrives(self):
        # #68: the rules look at a reading as it arrives. Every start of a signal in the story is there once its
        # reading has been taken, before the step it counts for has run, and none is left for a step to find.
        room, scene = next((room, s) for n, room, s in ref.scripted() if n == ON_TIME)
        cfg = ref.ROOMS[room]
        e = ref.Engine(cfg["rest"], cfg["doors"], cfg["sensor"], t0=0)
        by_step, by_reading = [], []
        for r in scene.out:
            before = e.state()
            e.advance(r[0] - 1)  # every step that is due before this reading
            now = e.state()
            by_step += [i for i in (UP, PATH_LIT, ROOM_LIT) if now[i] and not before[i]]
            e.reading(r[0], [tuple(v) for v in r[1]], r[2] if len(r) > 2 else None)
            started = [i for i in (UP, PATH_LIT, ROOM_LIT) if e.state()[i] and not now[i]]
            if started:
                self.assertEqual(e.changes[-1], (e.steps, e.state()), "it counts for the step that is due next")
                self.assertGreater(e.next, r[0] - 1, "and that step has not run yet")
            by_reading += started
        self.assertEqual(by_step, [], "no step starts a signal")
        self.assertEqual(sorted(set(by_reading)), [UP, PATH_LIT], "somebody is up, and the bathroom door is in use")

    def test_a_sensor_that_starts_again_tells_the_same_story(self):
        self.assertEqual(changed(AGAIN), changed(ON_TIME))

        class AsItIs(ref.Engine):  # the stamps' difference, whatever it is
            def _at(self, t, stamp):
                at = t if self.read is None else self.read[2] + stamp - self.read[1]
                self.read = (t, stamp, at)
                return at

        self.assertNotEqual(retold(AGAIN, AsItIs), changed(ON_TIME), "the scene notices a stamp that ran backwards")

    def test_the_sensors_clock_is_believed_up_to_a_minute(self):
        name = "number: the sensor's clock is believed while the two differ by no more than a minute"
        changes = changed(name)
        self.assertEqual([s[UP] for _, s in changes], [True, False])
        by_arrival = retold(name, stamps=False)
        self.assertEqual(by_arrival[0], changes[0])
        sooner = (by_arrival[1][0] - changes[1][0]) * ref.STEP
        self.assertEqual(sooner, 50000, "quiet 59.5 s longer by the sensor's clock: ended five readings sooner")

    def test_stamps_that_agree_with_the_arrival_change_nothing(self):
        for name, room, scene in ref.cases():
            if any(len(r) > 2 for r in scene.out):
                continue
            readings = [r if isinstance(r[1], str) else [r[0], r[1], r[0] + 987654321] for r in scene.out]
            again = ref.run(room, readings, scene.times, scene.marks)
            self.assertEqual(again.changes, ref.run(room, scene.out, scene.times, scene.marks).changes, name)

    def test_a_reading_sent_twice_is_one_measurement(self):
        self.assertEqual(told("the sensor sends a reading twice"), [])

    def test_counts_are_forgotten_in_the_end(self):
        for name, least in (
            ("a cat alone in the closet is forgotten", ref.FORGET_UNKNOWN),
            ("somebody counted in the closet is never seen coming out", ref.FORGET),
            ("somebody counted in the bathroom is never seen coming out", ref.FORGET),
        ):
            for n, room, scene in ref.scripted():
                if n == name:
                    changes = ref.run(room, scene.out, scene.times, scene.marks).changes
                    self.assertEqual(changes[-1][1], NOTHING, name)
                    self.assertTrue(least <= changes[-1][0] < least + 200, name)

    def test_each_door_forgets_after_its_own_time(self):
        changes = changed("the closet forgets after 10 min, the bathroom after 30")
        closet = next(k for k, s in changes if s[ROOM_PEOPLE] == 1)
        bath = next(k for k, s in changes if s[PATH_PEOPLE] == 1)
        closet_forgets = next(k for k, s in changes if k > closet and s[ROOM_PEOPLE] == 0)
        bath_forgets = next(k for k, s in changes if k > bath and s[PATH_PEOPLE] == 0)
        self.assertLessEqual(abs(closet_forgets - closet - 10 * 240), 4)
        self.assertLessEqual(abs(bath_forgets - bath - 30 * 240), 4)
        self.assertEqual(changes[-1][1], NOTHING)

    def test_another_forget_time_applies_to_what_is_counted(self):
        name = "the closet's forget time is set to 10 min and then to 7 while somebody is counted there"
        scene = next(s for n, _, s in ref.scripted() if n == name)
        second = [r[0] for r in scene.out if r[1] == "forget"][-1]
        changes = changed(name)
        first = next(k for k, s in changes if s[ROOM_PEOPLE] == 1)
        out = next(k for k, s in changes if k > first and s[ROOM_PEOPLE] == 0)
        self.assertEqual(out, -(-second // ref.STEP), "at the first step that goes by the new time")
        self.assertTrue(7 * 240 < out - first < 10 * 240)
        self.assertEqual(changes[-1][1][PATH_PEOPLE], 1, "the bathroom keeps its count")

    def test_another_wait_applies_to_a_signal_that_is_waiting(self):
        def sets(name):
            return [r[0] for r in next(s for n, _, s in ref.scripted() if n == name).out if r[1] == "wait"]

        name = '"up" is set to 90 s after the last walker, and back to its own wait after 80'
        up = [(k, s[UP]) for k, s in changed(name)]
        self.assertEqual([is_up for _, is_up in up], [True, False, True, False])
        self.assertEqual(up[1][0], -(-sets(name)[1] // ref.STEP), "at the first step that goes by its own again")
        self.assertTrue(up[1][0] > sets(name)[0] // ref.STEP + 200, "50 s after it was set to 90, over its own 45")
        self.assertLessEqual(abs(up[3][0] - (sets(name)[2] - 1000) // ref.STEP - 60), 1, "15 s")

        name = "the wait behind a door is set to 60 s while somebody is counted there"
        states = changed(name)
        self.assertEqual([k for k, s in states if not s[UP]][-1], states[-1][0])
        self.assertTrue(sets(name)[1] // ref.STEP < states[-1][0] < sets(name)[1] // ref.STEP + 60)
        self.assertEqual(states[-1][1][PATH_PEOPLE], 1, "the count stays, and so does the door")
        self.assertTrue(states[-1][1][PATH_LIT])

        name = "a path door's wait is set to 40 s and then to 5 while nobody is behind it"
        dark = next(k for k, s in changed(name) if s[UP] and not s[PATH_LIT] and k > sets(name)[0] // ref.STEP)
        self.assertEqual(dark, -(-sets(name)[1] // ref.STEP))

    def test_a_newcomer_at_a_marked_entrance_is_up_at_the_second_live_reading(self):
        def ups(name):
            return [(k * ref.STEP, s[UP]) for k, s in changed(name)]

        def arrivals(name):
            return [r[0] for r in next(s for n, _, s in ref.scripted() if n == name).out]

        def lasts(told):  # how long the first "up" lasts, ms
            return told[1][0] - told[0][0]

        name = "somebody stops at a marked entrance as they come in"
        up = ups(name)
        self.assertEqual([is_up for _, is_up in up], [True, False, True, False])
        self.assertTrue(0 <= up[0][0] - arrivals(name)[1] < ref.STEP, "told with the second reading")
        self.assertLessEqual(abs(lasts(up) - 45000), ref.STEP, "standing there does not hold it")

        name = "a weak dot stays at a marked entrance for 10 min"
        up = ups(name)
        self.assertEqual([is_up for _, is_up in up], [True, False], "one raise in 10 min")
        self.assertLessEqual(abs(lasts(up) - 45000), ref.STEP)
        self.assertGreater(arrivals(name)[-1], 600000)

        name = "faint and repeated readings at a marked entrance are no signs of life"
        self.assertTrue(0 <= ups(name)[0][0] - arrivals(name)[4] < ref.STEP)

    def test_who_gets_nothing_at_a_marked_entrance(self):
        for name in (
            "dots first seen two squares from a mark, or at a mark by a door zone, get nothing",
            "a cat comes in by a marked entrance within range",
            "a dot shown small that no longer leans small, at a marked entrance",
            "a dot from a marked entrance that has lain in a rest zone has lost its chance",
        ):
            self.assertEqual(changed(name), [], name)
        for name in (
            "a mark two squares from a door zone counts, but not on the floor at the door",
            "a dot the engine had ended at a marked entrance wakes there",
            "somebody leaves a thing's spot at a marked entrance",
            "the floor beside a rest zone is no entrance, whatever is marked there",
            "the owner marks an entrance while the engine runs, and takes the mark away",
        ):
            self.assertEqual([s[UP] for _, s in changed(name)], [True, False], name + ": up once")

    def test_a_raise_at_a_marked_entrance_counts_nobody(self):
        e = ref.Engine([], [], marks=[(15, 2)])
        for k in range(2):
            e.reading(300 + 300 * k, [(0, 330, 170 + k, 30, 0)])
        self.assertTrue(e.up)
        self.assertFalse(e.live[0].counted)
        e.reading(900, [(0, 330, 170, 30, 0)])
        self.assertGreater(e.calm, 0, "no walker from then on")

    def test_an_empty_map_or_one_with_marks_at_doors_only_changes_nothing(self):
        for case in stored():
            if case["name"].startswith("wandering") and "marks" not in case:
                at_doors = [tuple(q) for _, squares, *_ in case["doors"] for q in squares]
                for marks in ([], at_doors):
                    self.assertEqual(replay({**case, "marks": marks}), (case["steps"], case["changes"]), case["name"])

    def test_the_entrance_squares_follow_from_the_marks(self):
        rest, doors = [(8, 8)], [(ref.PATH, [(0, 2)])]
        squares = lambda *marks: ref.Engine(rest, doors, marks=marks).entrance  # noqa: E731
        self.assertEqual(squares(), set())
        self.assertEqual(squares((0, 2), (0, 3), (1, 1)), set(), "on a door's strip, beside it, at its corner")
        self.assertEqual(squares((15, 19)), {(14, 18), (15, 18), (14, 19), (15, 19)}, "the grid's corner")
        self.assertEqual(squares((2, 2)), {(c, r) for c in (1, 2, 3) for r in (1, 2, 3)} - {(1, 2)}, "less the apron")
        self.assertEqual(squares((10, 8)), {(c, r) for c in (10, 11) for r in (7, 8, 9)}, "less the ring")
        self.assertEqual(squares((8, 8)), set(), "a rest zone and its ring")

    def test_an_unknown_body_is_forgotten_after_the_doors_time_if_that_is_under_5_min(self):
        changes = changed("a closet that forgets after 3 min forgets what nobody saw walk in after 3 as well")
        self.assertEqual([s[ROOM_UNKNOWN] for _, s in changes], [0, 1, 0])
        self.assertTrue(0 <= changes[-1][0] - changes[1][0] - 3 * 240 < 4)

    def test_a_sensor_out_of_reach_loses_its_dots_and_keeps_its_counts(self):
        name = "the readings stop while somebody is in the bathroom"
        room, scene = next((room, s) for n, room, s in ref.scripted() if n == name)
        cfg = ref.ROOMS[room]
        e = ref.Engine(cfg["rest"], cfg["doors"], cfg["sensor"])
        gap = next(k for k, (_, targets) in enumerate(scene.out) if targets == "skip")
        for t, targets in scene.out[:gap]:
            e.reading(t, [tuple(v) for v in targets])
        e.reading(scene.out[gap][0] - 20000, [(7, 0, 100, 0, 0)])  # a dot the sensor never takes back
        self.assertEqual((e.doors[0].people, len(e.live)), (1, 1))
        e.skip(scene.out[gap][0])
        self.assertEqual((e.doors[0].people, e.doors[0].lit, len(e.live), e.gone), (1, True, 0, []))


class Map(unittest.TestCase):
    def test_the_margins_follow_from_the_zones(self):
        g = ref.derive([(8, 8)], [(ref.PATH, [(0, 2)]), (ref.ROOM, [(0, 0)])])
        at = lambda c, r: g[r][c]  # noqa: E731
        self.assertEqual((at(8, 8), at(0, 2), at(0, 0)), (ref.REST, 4, 6))
        self.assertEqual({at(c, r) for c in (7, 8, 9) for r in (7, 8, 9)} - {ref.REST}, {ref.RING})
        self.assertEqual((at(10, 8), at(8, 10)), (ref.FLOOR, ref.FLOOR))
        self.assertEqual((at(1, 2), at(0, 3)), (5, 5), "the apron shares an edge with its door")
        self.assertEqual((at(1, 0), at(0, 1)), (7, 7), "a square that touches two doors goes to the later one")
        self.assertEqual((at(1, 1), at(4, 6), at(4, 4)), (ref.NEAR, ref.NEAR, ref.NEAR))
        self.assertEqual((at(5, 2), at(0, 7)), (ref.FLOOR, ref.FLOOR), "the near floor ends four squares out")

    def test_a_dot_on_the_near_floor_belongs_to_the_nearest_room_door(self):
        cfg = ref.ROOMS["studio"]
        e = ref.Engine(cfg["rest"], cfg["doors"], cfg["sensor"])
        self.assertEqual({e.pick[(13, 4)], e.pick[(2, 2)]}, {0, 2})
        self.assertNotIn(1, set(e.pick.values()), "nobody is picked up for a path door")


class Idle(unittest.TestCase):
    def test_time_taken_at_a_stroke_is_time_taken_step_by_step(self):
        cases = [c for c in stored() if not c["name"].startswith("wandering")]
        with mock.patch.object(ref.Engine, "idle", lambda self: False):
            for case in cases:
                self.assertEqual(replay(case), (case["steps"], case["changes"]), case["name"])

    def test_an_engine_is_idle_once_everything_is_off_and_seen(self):
        cfg = ref.ROOMS["bedroom"]
        e = ref.Engine(cfg["rest"], cfg["doors"], cfg["sensor"])
        self.assertFalse(e.idle())
        e.reading(1000, [(0, 0, 400, 2, 0)])  # somebody asleep
        self.assertTrue(e.idle(), "the rules looked at the reading when it came (#68)")
        e.advance(1000)
        self.assertTrue(e.idle())
        e.advance(3600000)
        self.assertEqual((e.steps, e.changes), (3600000 // ref.STEP + 1, []))


if __name__ == "__main__":
    unittest.main()
