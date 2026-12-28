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
    HOLD_BEHIND=241,
    MOST=3,
    EMPTY=13,
    FORGET=7201,
    FORGET_UNKNOWN=1201,
    RING_SQUARES=2,
    PICKUP_SQUARES=3,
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
    MOVED2=85 * 85,
    QUICK2=85 * 85,
    QUICK_MS=3500,
    STILL_MS=9000,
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
        [(kind, [tuple(q) for q in squares]) for kind, squares in case["doors"]],
        tuple(case["sensor"]),
    )
    for t, targets in case["readings"]:
        if targets == "skip":
            e.skip(t)
        else:
            e.reading(t, [tuple(v) for v in targets])
    e.advance(case["readings"][-1][0])
    return e.steps, [[k, [int(v) for v in state]] for k, state in e.changes]


def told(name):
    """The states a scene with a story goes through, in order."""
    for n, room, scene in ref.scripted() + ref.numbers():
        if n == name:
            return [state for _, state in ref.run(room, scene.out).changes]
    raise KeyError(name)


class Vectors(unittest.TestCase):
    def test_the_file_is_what_the_reference_writes(self):
        with open(VECTORS) as f:
            self.assertEqual(f.read(), ref.vectors(), "run: python3 tools/presence_ref.py vectors " + VECTORS)

    def test_a_stored_scene_replays_to_what_is_stored(self):
        for case in stored():
            self.assertEqual(replay(case), (case["steps"], case["changes"]), case["name"])

    def test_they_stay_small_and_hold_no_recording(self):
        self.assertLess(os.path.getsize(VECTORS), 400000)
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

    def test_a_cat_wakes_nobody(self):
        self.assertEqual(told("a cat walks the room while everybody sleeps"), [])

    def test_two_people_in_the_bathroom_are_two(self):
        states = told("two people to the bathroom at night")
        self.assertIn(2, [s[PATH_PEOPLE] for s in states])
        self.assertTrue(any(s[PATH_LIT] and not s[UP] for s in states), "the door outlasts the room signal")
        self.assertEqual(states[-1], NOTHING)

    def test_counts_are_forgotten_in_the_end(self):
        for name, least in (
            ("a cat alone in the closet is forgotten", ref.FORGET_UNKNOWN),
            ("somebody counted in the closet is never seen coming out", ref.FORGET),
            ("somebody counted in the bathroom is never seen coming out", ref.FORGET),
        ):
            for n, room, scene in ref.scripted():
                if n == name:
                    changes = ref.run(room, scene.out).changes
                    self.assertEqual(changes[-1][1], NOTHING, name)
                    self.assertTrue(least <= changes[-1][0] < least + 200, name)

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
        self.assertFalse(e.idle(), "no step has looked at the reading yet")
        e.advance(1000)
        self.assertTrue(e.idle())
        e.advance(3600000)
        self.assertEqual((e.steps, e.changes), (3600000 // ref.STEP + 1, []))


if __name__ == "__main__":
    unittest.main()
