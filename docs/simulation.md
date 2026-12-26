# Simulation: what runs on the GPU, and why

Status: **approved** with the [design contract](design.md) (D11), 2026-12-25. The tools here need the
maintainer's GPU machine. Nobody needs them to build or change the driver, and
nothing under `src/` ever depends on them.

## 1. Rules

The maintainer's rule is GPU first: whatever a GPU can test correctly is tested
there first. The rest comes from what worked, and what did not, in the author's
other drivers.

1. **Before the code.** The rules of the contract are simulated before the Lua
   is written. In the Daikin driver that found seven faults in the contract on
   the first day.
2. **One model, no twin.** The GPU model is the reference. It writes some of
   its histories to a file, and the real Lua must give the same outputs for
   them in the ordinary tests, which run everywhere.
3. **Measured before assumed.** Every number in a model is marked as one or the
   other. An assumption that decides a result is measured before the contract
   changes.
4. **Deliberate mistakes.** Each check is shown to catch at least one mistake
   put in on purpose. A check that never fails proves nothing.
5. **Trace before believing.** One example of every kind of failure is read
   step by step. It may be the model that is wrong.
6. **Two rounds per stage, then the driver goes on.** What is left becomes an
   issue. The Daikin simulation went through more than eleven rounds before
   there was a driver, and had to be parked.
7. **A quiet sensor is normal.** Two sensor problems of the Daikin driver
   showed only on a real controller, not in its simulation: a steady value was
   taken for a dead sensor, and setting things up in the usual order lost the
   first value.
   Quiet hours and the order of setup therefore belong in the models.

## 2. What is worth simulating

A simulation earns its place where the order and timing of things decide the
result, and where there are too many orders to write down as tests.

| | Simulation | Question | With stage | Verdict |
| --- | --- | --- | --- | --- |
| G1 | **linksim**: connection and presence | Can any order of restarts, cut cables, lost radio and zone edits clear an occupied room, hang, or fire Online and Offline without reason? Does any rule delay a live change (D14)? | before 1; recorded runs with 1 to 3 | **Built**, §3 |
| G2 | **framefuzz**: broken input | Does any split, cut, oversized or damaged WebSocket frame, or any value of the wrong type, raise an error, hang or give a wrong value? | 1 | **Built**, §3. The GPU makes the damaged input, the real Lua reads it on the processor |
| G3 | **zonesim**: devices and zones | Can any order of adding, redrawing, deleting, re-linking, forgetting, replacing the sensor and restarting leave a device on the wrong zone, or without a first value? | 3 and 6 | **Yes**, after the sensor has shown whether a resized zone keeps its number (Z4) |
| G4 | **stampsim**: late events | Which rule tells a late "entered" from a live one, when the sensor's clock starts at zero after each restart? | 4 | **Built**, §3, after what the real server handed over was recorded (M17) |
| G5 | **peoplesim**: people count | How much smoothing removes the flicker, and how much delay does it cost? | after the 1.0 beta | **Later** (D4). It needs days of recordings from a real room; invented people would only confirm the inventor |
| – | Mounting, field of view, zone shapes | | | No. One room, one wall: the positions answer it better (D13) |
| – | Radio and Thread | | | No. Nothing to calibrate it with, and the driver cannot change it |
| – | Large houses, speed on the controller | | | No. The controller is measured, not modelled |

## 3. What they showed

### linksim

One zone, its sensor, the server, the network and the rules of the draft
contract, for two hours of far more trouble than a real house sees. One million
such histories take about 24 seconds.

The first column is from the prototype, whose world was a little milder.

| Share of histories with at least one | Draft as first written | Contract as it is now |
| --- | --- | --- |
| Online fires after a controller restart, though nothing was offline | 37.3 % | 0 |
| Wrong for more than 150 s although everything works again | 2.5 % | 0 |
| Shown as online long after the sensor was out of reach | 0.98 % | 0.04 % |
| Two Offline events within 5 minutes | 0.21 % | 0.05 % |
| "Empty" sent for an occupied zone | 0.011 % | 0.001 % |
| Longest time wrong after everything works again: half / 99 % of histories | 17 s / 808 s | 0.2 s / 20 s |

The shares rank rules against each other. They do **not** say how often
something happens in a house.

An example of each kind that is left was traced. They are cases no driver can
see (the sensor has lost its radio and the server has not noticed yet), or two
real outages close together.

**What changed in the contract**

| Fault in the draft | Now |
| --- | --- |
| A server that accepts the connection and never answers `start_listening` hung the driver for good | An answer is due within 30 s (§4.3) |
| "Offline at once when the server says so" fired on every restart of the server | One clock per sensor (D8) |
| Every restart of the controller fired Online | Online is stored, like the last state (§5.5) |
| The 60 s until a deleted zone is given up went on while the server was away | It runs only while the server and the sensor are there (§5.5) |
| Up to a minute without light after an outage | The longest delay between tries is 5 s, not 60 s (§4.3). It was 15 s until a server that took a few seconds to start was missed by 13 s in the lab; less than 5 s gains nothing |
| Empty Delay could run out during an outage and say "empty" about a zone that had filled up meanwhile | In doubt, "empty" waits for the next good answer (§5.7) |
| A deleted zone was given up while the connection was already dead and not yet known to be | It waits until our ping is answered (§5.7) |

**What the real server corrected.** The first model assumed that a server that
is killed and restarted lists the sensor as available with the values from its
disk. Four runs with the real server (1.6.2) and a virtual sensor showed
otherwise. The values are indeed old: the room had been occupied for up to 8
seconds and was listed as empty. But the sensor is listed as **not available**
until it has answered, 20 to 50 ms later in the lab. So the rule that a value
counts only while the sensor is available (M12) is what keeps the lights on.
In a run without it, over 25 times as many histories sent "empty" for an
occupied zone from old values. A server that is stopped properly while the
sensor is on was not looked at in this detail; the model treats it the same.

**For D12.** If the driver reported "empty" when it lost contact, 12 % of these
histories would have cleared a zone with someone in it, against 0.001 %. (Measured with the prototype; the finished
tool sees the same mistake in 6 %.)

**Deliberate mistakes.** Eleven are built in, and `--check` fails unless each is
caught. Among them: trusting values of an unavailable sensor, no check for
silence, forgetting the last state at a restart, reporting empty when offline,
and taking a connection for an answer.

**The Lua does the same.** The tests replay 35 chosen histories through the
real `frames.lua`, `client.lua`, `model.lua` and `presence.lua`, as WebSocket
bytes, and compare every output to the millisecond. Another 4,000 new ones
matched as well. Before that, one in 3,000 did not: the model said "empty" for
a zone that had just been deleted, the Lua did not. The Lua was right, and both
now follow §5.7.

### zonesim, stage 3

One sensor with a room and two zones, the bridge and up to six devices, for an
hour in which the devices, the bridge and the whole controller restart in any
order, zones are deleted and drawn again, and devices are added and deleted.
30,000 such histories take 4 seconds. With the rules of design §6 none of them
leaves a device without a value or with a wrong one for more than a second, on
another zone, doubled or missing. Each rule is needed: without it the histories
that go wrong are

| Left out | Goes wrong | Of 30,000 |
| --- | --- | --- |
| The bridge listens to a device that starts | a device without a value | 29,999 |
| A deleted zone stays given up when its number comes back | a device on another zone | 11,300 |
| Add Sensor looks at what exists | two devices for a zone | 19,823 |
| Nothing is said before the server has answered | an old state at the start | 2,175 |
| Only bound devices count as existing | a zone that cannot be added again | 618 |
| The end is said again to a device that starts | a deleted zone stays occupied | 35 |
| A start of the device makes the bridge owe it the state | a device without a value | 36 |
| The bridge tells everybody after its own start | a device without a value | 23 |

60 histories are kept in `tests/fixtures/zone_histories.jsonl` and replayed
through both drivers by every test run (`tests/spec/zone_spec.lua`). They found
one mistake in the drivers: a new device ignored a change that came before its
first configuration. `tools/gpu/zone_histories.sh check` replays new ones.
Re-linking, forgetting and replacing the sensor follow in stage 6.

### stampsim

One sensor for twelve hours: its restarts, with and without a report of its
running time, gaps in the connection with and without a word from the server,
restarts of the driver, and a controller whose clock is set. After a gap up to
two minutes of stored events arrive in one go. 10,000 such histories take about
5 seconds.

| Rule left out | Goes wrong | Of 10,000 |
| --- | --- | --- |
| none | an event more than 10 s old fires | 19 |
| none | live events stay out for more than 75 s | 10 |
| none | live events left out, of all | 0.11 % |
| The age is looked at | an old event fires | 9,751 |
| Without a known start, nothing counts for 60 s | an old event fires | 1,229 |
| The start is stored over a restart of the driver | an old event fires | 555 |
| The running time sets the start | live events left out, of all | 0.90 % |
| Two late ones that agree are live | live events stay out | 1,487 |

These histories have far more trouble than a house; the numbers rank rules. A
correction for the drift of the sensor's clock was tried and made no difference,
so there is none. 30 histories are kept in `tests/fixtures/event_stamps.jsonl`
and replayed by `tests/spec/stamps_spec.lua`, which also replays the recorded
restart of the real sensor. In a day's recording with 384 events of the room and
its zones the rule left out 11, all 12 to 111 s old, from that restart. `tools/gpu/event_stamps.sh check` replays new ones.

### framefuzz

524,288 streams of frames, whole, cut anywhere, or with one broken frame, and
200,000 sets of messages with values of the wrong type take 11 seconds. The GPU
also works out how each stream must be read. The Lua read every one that way,
never raised an error, and was right again after the next good answer. Eleven
mistakes put into the parser and the model were caught.

### The real server

`tests/live/link_live.lua` runs the same code on a real server without
Control4. With matterjs-server 1.6.2 and a virtual sensor, a change arrived
about 0.07 s after it was made. After the server was killed while the zone
emptied, the zone kept its last state until the server was back, and then
went to empty. A server that was stopped for a minute without closing the
connection was noticed after 55 s, as §4.3 says.

## 4. What the GPU cannot show

- What Director, Composer and Navigator do with it. The controller does.
- What the sensor does. Only the sensor does:
  [`edge-cases-fp400.md`](edge-cases-fp400.md) §8.
- How long the FP400 takes to answer again after a restart of the server. The
  model draws 20 ms to 30 s. Measured: 91.5 s with a server that starts before
  its network is ready, and no time at all with one that waits (M23).

## 5. How it is built

- The models live in the maintainer's private GPU toolkit. This repository
  holds the recorded histories (`tests/fixtures/`, at most 1.5 MB), the tests
  that replay them, the Lua side of framefuzz (`tests/gpu/`) and a small script
  per tool (`tools/gpu/`).
- `tools/check.sh` runs them as optional checks: a short run with a fixed seed,
  under a minute, skipped with a message where the toolkit is missing. The CI
  does not run them.
- A pull request that changes a rule of §4.3 or §5.5 of the contract changes
  the model and the recorded histories with it.
