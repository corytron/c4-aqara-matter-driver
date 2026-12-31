-- aqara/shadow.lua: the presence engine on a clock (docs/design.md section
-- 5.10). With the scenes of the reference (tests/fixtures/presence_vectors.jsonl)
-- it must show what the reference says, change for change, although here a
-- timer takes the steps and only while something could change.
local engine = require("aqara.engine")
local lab = require("helpers.link_lab")
local shadow = require("aqara.shadow")

local scenes, named = {}, {}
for line in io.lines("tests/fixtures/presence_vectors.jsonl") do
	local h = lab.decode(line)
	scenes[#scenes + 1], named[h.name] = h, h
end

-- The scene's room as the owner would set it up: the rest zone is zone 1, the
-- doors are zones 2, 3 and so on. forget: forget times set since, by door; marks: the squares
-- marked as entry and exit since.
local function setup_of(h, forget, marks)
	local zones = { { role = "rest", squares = h.rest } }
	for i, d in ipairs(h.doors) do
		zones[i + 1] = { role = d[1], squares = d[2], forget = forget and forget[i] or d[3] }
	end
	return { at = h.sensor, zones = zones, marks = marks or h.marks }
end

-- A state of the scene, { up, lit, people, unknown, lit, ... }, as Engine State says it.
local function text_of(state)
	local out = { "Up: " .. (state[1] == 1 and "yes" or "no") }
	for i = 2, #state, 3 do
		local s = "Zone " .. (i + 4) / 3 .. ": " .. (state[i] == 1 and "in use" or "off")
		if state[i + 1] > 0 then
			s = s .. ", " .. state[i + 1] .. (state[i + 1] == 1 and " person" or " people")
		end
		if state[i + 2] > 0 then
			s = s .. ", " .. state[i + 2] .. " unknown"
		end
		out[#out + 1] = s
	end
	return table.concat(out, ". ")
end

local function wanted(h)
	local all_off = { 0 }
	for _ = 1, #h.doors do
		all_off[#all_off + 1], all_off[#all_off + 2], all_off[#all_off + 3] = 0, 0, 0
	end
	local out = { text_of(all_off) }
	for _, c in ipairs(h.changes) do
		out[#out + 1] = text_of(c[2])
	end
	return out
end

local function dots_of(reading)
	local dots = {}
	for i, p in ipairs(reading) do
		dots[i] = { id = p[1], x = p[2], y = p[3], dyn = p[4], mms = p[5] }
	end
	return dots
end

-- live: in On from the start. heard: the signals at each change the owner was told of.
local function start(h, live)
	local t = { clock = lab.clock(), shown = {}, steps = {}, logged = {}, failed = {}, heard = {}, set = 0, waits = {} }
	t.shadow = shadow.new({
		timer = t.clock.timer,
		now = function() return t.clock.now + t.set end, -- set: what somebody set the controller's clock by
		log = { always = function(...) t.logged[#t.logged + 1] = string.format(...) end },
		failed = function(err) t.failed[#t.failed + 1] = tostring(err) end,
		waits = t.waits,
		signals = function() t.heard[#t.heard + 1] = t.shadow:signals() or false end,
		show = function(text)
			t.shown[#t.shown + 1] = text
			t.steps[#t.steps + 1] = t.step or -1 -- the step the engine names for the change
		end,
	})
	if live then
		t.shadow:live(true)
	end
	if h then
		t.shadow:setup(setup_of(h))
		-- The step the engine names: the one that ran, or after a look the one that is due next.
		local told = t.shadow.engine.changed
		t.shadow.engine.changed = function(e, step)
			t.step = step
			told(e, step)
		end
	end
	-- The readings from one place of the scene to another, at their times (later by: ms).
	local forget, marks = {}, nil
	function t.play(from, to, later)
		for i = from or 1, to or #h.readings do
			local r = h.readings[i]
			t.clock.to(r[1] + (later or 0))
			if r[2] == "skip" then
				t.shadow:offline()
			elseif r[2] == "forget" then
				forget[r[3] + 1] = r[4]
				t.shadow:setup(setup_of(h, forget, marks))
			elseif r[2] == "marks" then
				marks = r[3]
				t.shadow:setup(setup_of(h, forget, marks))
			elseif r[2] == "wait" then
				t.waits[r[3]] = tonumber(r[4])
				t.shadow:wait(r[3])
			else
				t.shadow:reading(dots_of(r[2]), nil, r[3]) -- r[3]: the sensor's stamp, where the scene's sensor gives one
			end
		end
	end
	function t.finish()
		local last = h.readings[#h.readings][1]
		t.clock.to(last + 1)
		-- An idle engine runs no timer: it counts its steps when it is next asked.
		local e = t.shadow.engine
		if e and e:idle() then
			e:advance(last)
		end
	end
	function t.log(pattern)
		local n = 0
		for _, line in ipairs(t.logged) do
			n = n + (line:find(pattern) and 1 or 0)
		end
		return n
	end
	return t
end

describe("the presence engine in shadow mode", function()
	it("shows what the reference says, in every scene", function()
		assert.is_true(#scenes > 40)
		for _, h in ipairs(scenes) do
			local t = start(h)
			t.play()
			t.finish()
			assert.same(wanted(h), t.shown, h.name)
			assert.equal(h.steps, t.shadow.engine.steps, h.name)
			for i, c in ipairs(h.changes) do
				assert.equal(c[1], t.steps[i + 1], h.name .. ": the step of change " .. i)
			end
		end
	end)

	-- A step and a reading can fall on the same millisecond: the reference takes
	-- the reading first. Every way the two can meet, a millisecond apart each.
	it("takes a reading of the very millisecond before the step, as the engine alone does", function()
		local h = named["one person: closet and back"]
		for later = 0, 249 do
			local alone, told = engine.new({ rest = h.rest, sensor = h.sensor, t0 = 0, doors = {
				{ kind = h.doors[1][1], squares = h.doors[1][2] }, { kind = h.doors[2][1], squares = h.doors[2][2] } } }), {}
			alone.changed = function(_, step)
				local d = alone.doors[2]
				told[#told + 1] = table.concat({ step, alone.up and 1 or 0, d.lit and 1 or 0, d.people, d.unknown }, " ")
			end
			for _, r in ipairs(h.readings) do
				alone:reading(r[1] + later, dots_of(r[2]))
			end
			local last = h.readings[#h.readings][1] + later
			alone:advance(last)

			local t, got = start(h), {}
			t.shadow.engine.changed = function(e, step)
				local d = e.doors[2]
				got[#got + 1] = table.concat({ step, e.up and 1 or 0, d.lit and 1 or 0, d.people, d.unknown }, " ")
			end
			t.play(nil, nil, later)
			t.clock.to(last + 1)
			assert.same(told, got, "readings " .. later .. " ms later")
			assert.equal(#h.changes, #got)
		end
	end)

	it("runs no timer while nothing can change", function()
		local h = named["a cat walks the room while everybody sleeps"]
		local t = start(h)
		assert.equal(0, t.clock.count(), "nothing seen yet")
		t.play()
		t.clock.to(h.readings[#h.readings][1] + 1000)
		assert.equal(0, t.clock.count(), "a cat that has stopped moves no clock")
		-- The rules look at a reading when it comes (#68): one that changes
		-- nothing leaves nothing for a step to do.
		assert.equal(0, t.clock.made, "a reading that changes nothing starts no timer")
		assert.same({ "Up: no. Zone 2: off. Zone 3: off" }, t.shown)

		h = named["one person: closet and back"]
		t = start(h)
		local on = 1 -- the first reading a second after the first change: a signal is on
		while h.readings[on][1] < h.changes[1][1] * engine.STEP + 1000 do
			on = on + 1
		end
		t.play(1, on)
		assert.is_true(#t.shown > 1, "something is on")
		assert.equal(1, t.clock.count(), "one timer, for the step that is due next")
		t.play(on + 1)
		t.clock.to(h.readings[#h.readings][1] + 3600000)
		assert.equal(0, t.clock.count(), "all off, and seen to be")
		assert.equal("Up: no. Zone 2: off. Zone 3: off", t.shown[#t.shown])

		-- Half an hour with somebody counted behind a door: a timer for each step, no more.
		h = named["somebody counted in the closet is never seen coming out"]
		t = start(h)
		t.play()
		t.finish()
		assert.is_true(t.clock.made > 7000)
		assert.is_true(t.clock.made <= t.shadow.engine.steps + #h.readings)
	end)

	it("says in the log what changed and why", function()
		local t = start(named["one person: closet and back"])
		t.play()
		t.finish()
		assert.equal("presence engine: started in shadow mode, sensor at -400, 0; "
			.. "zone 1 rest (20 squares), zone 2 path (3 squares), zone 3 room (3 squares), no entrance squares", t.logged[1])
		assert.equal(1, t.log("^presence engine: Up: yes%. Zone 2: off%. Zone 3: off "
			.. "%[walking: dot 0 at %-?%d+, %-?%d+ %(floor%), person%-sized%]$"))
		assert.equal(1, t.log("^presence engine: Up: yes%. Zone 2: off%. Zone 3: in use, 1 person %[zone 3: 1 person in"))
		assert.equal(1, t.log("^presence engine: Up: yes%. Zone 2: off%. Zone 3: in use %[zone 3: 1 person out"))
		assert.equal(1 + #named["one person: closet and back"].changes, #t.logged)

		t = start(named["a pile is carried into the closet, and its carrier comes out empty-handed"])
		t.play()
		t.finish()
		assert.is_true(t.log("zone 3: 1 unknown in") >= 1)

	end)

	-- E29, D31: other marks are no other setup.
	it("says how many entrance squares it uses, why somebody there is up, and goes on when others are marked", function()
		local h = named["somebody stops at a marked entrance as they come in"]
		local t = start(h)
		assert.equal(1, t.log("^presence engine: started .*, 6 entrance squares$"))
		t.play(1, 2)
		assert.equal(1, t.log("^presence engine: Up: yes%. Zone 2: off%. Zone 3: off "
			.. "%[walking: dot 0 at 327, 172 %(floor%), first seen at a marked entrance%]$"))
		local running, logged = t.shadow.engine, #t.logged
		t.shadow:setup(setup_of(h, nil, { { 15, 2 } }))
		assert.equal(logged, #t.logged, "the same marks in another table")
		t.shadow:setup(setup_of(h, nil, { { 15, 19 }, { 0, 3 } }))
		assert.equal(1, t.log("^presence engine: 4 entrance squares from now on$"))
		t.shadow:setup(setup_of(h, nil, { { 0, 3 } }))
		assert.equal(1, t.log("^presence engine: no entrance squares from now on$"), "only at a door's zone")
		assert.equal(running, t.shadow.engine, "the same engine")
		assert.equal("Up: yes. Zone 2: off. Zone 3: off", t.shown[#t.shown])
		assert.equal(1, t.log("started "))

		h = named["one person: closet and back"]
		t = start(h)
		t.shadow:setup(setup_of(h, nil, {}))
		assert.equal(0, t.log("from now on"), "an empty map is no map")
	end)

	it("says when it takes a dot for a thing", function()
		local h = named["a machine runs by the bathroom door, and the sensor moves its dot once"]
		local t = start(h)
		t.play()
		t.finish()
		assert.equal(1, t.log("^presence engine: dot 0 at %-325, 200 %(in front of zone 2%) ran on one spot without a pause: "
			.. "a thing, ignored$"))
		assert.equal(2, #t.logged) -- started, and that line: nothing else happens, not when the sensor moves its dot

		h = named["a machine stands in the closet's doorway"]
		t = start(h)
		t.play()
		t.finish()
		assert.equal(1, t.log("^presence engine: dot 0 at %-275, 25 %(door of zone 3%) ran on one spot without a pause: "
			.. "a thing, ignored$"))
		assert.equal(0, t.log("person in"))
		assert.equal(2 + #h.changes, #t.logged)

		-- A person's dot that the sensor left on a machine in a doorway: the person has gone in.
		h = named["somebody goes into the bathroom past a machine in its doorway, and their dot stays on the machine"]
		t = start(h)
		t.play()
		t.finish()
		assert.equal(1, t.log("^presence engine: dot 1 at %-363, 200 %(door of zone 2%) ran on one spot without a pause: "
			.. "a thing, and the person who walked it there ends there$"))
		assert.equal(1, t.log("%[zone 2: 1 person in%]$"))
		assert.equal(1, t.log("%[zone 2: 1 person out; walking: dot 1 at "))
	end)

	it("says when it ends a dot itself", function()
		local h = named["a dot is left on the floor when its person has gone"]
		local t = start(h)
		t.play()
		t.finish()
		assert.equal(1, t.log("^presence engine: dot 0 at %-90, 150 %(near a door%) showed no life for 2 min: ended$"))
		assert.equal(2 + #h.changes, #t.logged)

		h = named["a dot stays at the bathroom door when its person has gone in"]
		t = start(h)
		t.play()
		t.finish()
		assert.equal(1, t.log("^presence engine: dot 0 at %-380, 225 %(door of zone 2%) showed no life for 2 min: ended$"))
		assert.equal(1, t.log("^presence engine: Up: yes%. Zone 2: in use, 1 person%. Zone 3: off %[zone 2: 1 person in"))

		h = named["somebody goes into the closet, and a cat walks off with their dot"]
		t = start(h)
		t.play()
		t.finish()
		assert.equal(1, t.log("^presence engine: dot 0 at %-275, 25 %(door of zone 3%) stood still for 10 s: ended$"))
		assert.equal(1, t.log("^presence engine: Up: yes%. Zone 2: off%. Zone 3: in use, 1 person %[zone 3: 1 person in"))
		assert.equal(2 + #h.changes, #t.logged)

		h = named["somebody never shown to be a person goes into the closet, and a cat walks off with their dot"]
		t = start(h)
		t.play()
		t.finish()
		assert.equal(1, t.log("^presence engine: Up: no%. Zone 2: off%. Zone 3: in use, 1 unknown %[zone 3: 1 unknown in"))
		assert.equal(0, t.log("unknown out"), "the dot that walks off is not what went in")
	end)

	it("goes on with nobody counted after another setup, and keeps everything through the same one", function()
		local h = named["one person: closet and back"]
		local t = start(h)
		local inside = "Up: yes. Zone 2: off. Zone 3: in use, 1 person"
		local at = 1
		repeat -- up to the reading after which somebody is counted in the closet
			t.play(at, at)
			at = at + 1
		until t.shown[#t.shown] == inside
		local shown = #t.shown
		t.shadow:setup(setup_of(h))
		assert.equal(shown, #t.shown, "the same setup: nothing is said")
		assert.equal(1, t.log("started in shadow mode"))
		t.shadow:again() -- the device has started anew
		t.shadow:setup(setup_of(h))
		assert.equal(inside, t.shown[shown + 1])
		assert.equal(shown + 1, #t.shown)

		local other = setup_of(h)
		other.zones[3].squares = { { 1, 0 }, { 2, 0 } } -- the closet's zone was drawn again
		t.shadow:setup(other)
		assert.equal("Up: no. Zone 2: off. Zone 3: off", t.shown[#t.shown])
		assert.equal(2, t.log("started in shadow mode"))
		assert.equal(0, t.shadow.engine.steps)
		other = setup_of(h)
		other.zones[3].squares = { { 1, 0 }, { 2, 0 } }
		other.at = { 400, 0 }
		t.shadow:setup(other)
		assert.equal(3, t.log("started in shadow mode"))
	end)

	-- D28: the forget time is the owner's to change while somebody is counted.
	it("goes on with what it has counted when only a door's forget time is another", function()
		local h = named["somebody counted in the closet is never seen coming out"]
		local t = start(h)
		assert.equal(1, t.log("zone 3 room %(3 squares%)"), "the default is not worth a word")
		local at = 1
		repeat
			t.play(at, at)
			at = at + 1
		until t.shown[#t.shown] == "Up: yes. Zone 2: off. Zone 3: in use, 1 person"
		local counted, running = t.clock.now, t.shadow.engine
		t.shadow:setup(setup_of(h, { [2] = 30 }))
		assert.equal(0, t.log("forgets after"), "30 is what it was")
		t.clock.to(counted + 5 * 60000)
		t.shadow:setup(setup_of(h, { [2] = 10 }))
		assert.equal(running, t.shadow.engine, "the same engine")
		assert.equal(1, t.log("^presence engine: zone 3 forgets after 10 min from now on$"))
		assert.equal(1, t.log("started in shadow mode"))
		assert.equal("Up: no. Zone 2: off. Zone 3: in use, 1 person", t.shown[#t.shown])
		t.clock.to(counted + 10 * 60000 - 1000)
		assert.equal("Up: no. Zone 2: off. Zone 3: in use, 1 person", t.shown[#t.shown], "not before")
		t.clock.to(counted + 10 * 60000 + 1000)
		assert.equal("Up: no. Zone 2: off. Zone 3: off", t.shown[#t.shown], "10 min after they went in")

		-- A setup that starts another engine brings the time along.
		local other = setup_of(h, { [2] = 10 })
		other.at = { 400, 0 }
		t.shadow:setup(other)
		assert.equal(1, t.log("zone 2 path %(3 squares%), zone 3 room %(3 squares, forgets after 10 min%)"))
		assert.equal(2400, t.shadow.engine.doors[2].forget)
		assert.equal(7200, t.shadow.engine.doors[1].forget)
	end)

	-- In On the owner hears of every change and asks for the signals; in shadow
	-- there is nothing to hear and nothing to ask for (D27).
	it("gives its signals in On, change for change, and none in shadow", function()
		local h = named["one person: closet and back"]
		local quiet = start(h)
		quiet.play()
		quiet.finish()
		assert.is_nil(quiet.shadow:signals())
		assert.same({}, quiet.heard)
		assert.truthy(quiet.shadow:lines()[1]:find("^presence engine %(shadow%): "))

		local t = start(h, true)
		assert.equal(1, t.log("^presence engine: started with its signals in programming, sensor at "))
		assert.equal(0, t.log("started in shadow mode"))
		assert.same({ up = false, doors = { [2] = { use = false, people = 0 }, [3] = { use = false, people = 0 } } },
			t.shadow:signals())
		t.play()
		t.finish()
		assert.same(quiet.shown, t.shown, "the same engine in both")
		local want = {}
		for i, c in ipairs(h.changes) do
			local s = c[2] -- { up, lit, people, unknown, lit, people, unknown }
			want[i] = { up = s[1] == 1, doors = {
				[2] = { use = s[2] == 1, people = s[3] }, [3] = { use = s[5] == 1, people = s[6] },
			} }
		end
		assert.is_true(#want > 4)
		assert.same(want, t.heard)
		assert.truthy(t.shadow:lines()[1]:find("^presence engine %(on%): "))
		t.shadow:stop()
		assert.is_nil(t.shadow:signals(), "a stopped engine has none")
	end)

	-- #68: the rules look at a reading when it arrives, so programming hears
	-- what it changes while the reading is handed over, not at the next step.
	it("tells programming what a reading starts with the reading, before the step it counts for", function()
		local h = named["to the bathroom and back, every reading stamped by the sensor"]
		local t = start(h, true)
		local with_reading, with_step = 0, 0
		local function starts(from)
			local n = 0
			for i = from + 1, #t.heard do
				local was = i > 1 and t.heard[i - 1] or { up = false, doors = { [2] = {}, [3] = {} } }
				local now = t.heard[i]
				if (now.up and not was.up) or (now.doors[2].use and not was.doors[2].use) then
					n = n + 1
				end
			end
			return n
		end
		for _, r in ipairs(h.readings) do
			local before = #t.heard
			t.clock.to(r[1]) -- the steps that are due before this reading
			with_step = with_step + starts(before)
			before = #t.heard
			local e = t.shadow.engine
			if e:idle() then
				e:advance(r[1] - 1) -- an idle engine runs no timer: it counts the steps that were due when it is next asked
			end
			with_step = with_step + starts(before) -- a start told by that would be a step's, not the reading's
			before = #t.heard
			local due = e.next
			t.shadow:reading(dots_of(r[2]), nil, r[3])
			if starts(before) > 0 then
				with_reading = with_reading + starts(before)
				assert.equal(due, e.next, "no step has run for it")
				assert.equal(r[1], t.clock.now, "and no time has passed")
			end
		end
		assert.equal(0, with_step, "no step starts a signal")
		assert.equal(2, with_reading, "somebody is up, and the bathroom door is in use")
	end)

	it("goes on as it is between shadow and On", function()
		local h = named["one person: closet and back"]
		local t = start(h)
		local inside = "Up: yes. Zone 2: off. Zone 3: in use, 1 person"
		local at = 1
		repeat -- up to the reading after which somebody is counted in the closet
			t.play(at, at)
			at = at + 1
		until t.shown[#t.shown] == inside
		local steps = t.shadow.engine.steps
		t.shadow:live(true)
		t.shadow:live(true)
		assert.equal(1, t.log("^presence engine: its signals go to programming from now on$"), "said once")
		assert.same({ up = true, doors = { [2] = { use = false, people = 0 }, [3] = { use = true, people = 1 } } },
			t.shadow:signals())
		assert.equal(steps, t.shadow.engine.steps, "nothing starts again")
		t.shadow:setup(setup_of(h))
		assert.equal(1, t.log("started "), "the same setup in another mode is the same engine")
		t.shadow:live(false)
		assert.is_nil(t.shadow:signals())
		assert.equal(1, t.log("^presence engine: back in shadow mode, its signals are off in programming$"))
		t.play(at)
		t.finish()
		assert.same(wanted(h), t.shown, "and the scene ends as the reference says")
		assert.same({}, t.heard, "nothing changed while it was On")
	end)

	it("stops, and says why it does not run", function()
		local t = start()
		t.shadow:setup(nil, "Off")
		t.shadow:setup(nil, "Off")
		assert.same({ "Off" }, t.shown)
		assert.same({}, t.logged)
		assert.same({ "presence engine: Off" }, t.shadow:lines())
		t.shadow:reading({ { id = 1, x = 0, y = 100 } }) -- nothing to do with it
		t.shadow:offline()

		local h = named["one person: closet and back"]
		t = start(h)
		t.play(1, 20)
		assert.equal(1, t.clock.count())
		t.shadow:setup(nil, "Sensor Position (cm) needs two numbers")
		assert.equal(0, t.clock.count())
		assert.equal("Sensor Position (cm) needs two numbers", t.shown[#t.shown])
		assert.equal("presence engine: stopped (Sensor Position (cm) needs two numbers)", t.logged[#t.logged])
		t.play(21, 30)
		assert.equal(0, t.clock.count())
		t.shadow:setup(setup_of(h))
		assert.equal("Up: no. Zone 2: off. Zone 3: off", t.shown[#t.shown])
		t.play(31, 40)
		assert.equal(1, t.clock.count())
		t.shadow:stop()
		assert.equal(0, t.clock.count())
		t.shadow:reading({ { id = 1, x = 0, y = 100 } })
		assert.equal(0, t.clock.count())
	end)

	it("runs without a zone that has a role, and names a zone whose squares it was not told", function()
		local t = start()
		t.shadow:setup({ at = { 0, 0 }, zones = {}, unknown = { 2, 5 } })
		assert.same({ "Up: no. Zone 2: its squares are not known. Zone 5: its squares are not known" }, t.shown)
		assert.equal("presence engine: started in shadow mode, sensor at 0, 0; no zone has a role, no entrance squares",
			t.logged[1])
		for i = 0, 20 do -- somebody walks across the room, two metres in front of the sensor
			t.clock.to(i * 250)
			t.shadow:reading({ { id = 7, x = -200 + 20 * i, y = 200, dyn = 110, mms = 40 } })
		end
		assert.truthy(t.shown[#t.shown]:find("^Up: yes%."))
		t.shadow:setup({ at = { 0, 0 }, zones = {}, unknown = { 2 } })
		assert.equal("Up: no. Zone 2: its squares are not known", t.shown[#t.shown])
	end)

	it("takes a number said twice as one dot, and leaves out a dot without a number", function()
		local t = start(named["one person: closet and back"])
		for i = 0, 8 do
			t.clock.to(i * 250)
			t.shadow:reading({
				{ id = 3, x = 100, y = 150 + i, dyn = 0, mms = 60 }, { id = 3, x = 100, y = 400, dyn = 0, mms = 60 },
				{ x = 0, y = 300, dyn = 0, mms = 60 },
			})
		end
		local e, n = t.shadow.engine, 0
		for id in pairs(e.live) do
			n = n + 1
			assert.equal(3, id)
		end
		assert.equal(1, n)
		assert.equal(158, e.live[3].y)
		assert.truthy(t.shadow:lines()[2]:find("readings 9 (0 without radar points), dots 1", 1, true))
		t.shadow:reading({ { id = 3, x = 100, y = 159 }, { id = 4, x = 0, y = 300 } }) -- firmware without the points
		assert.truthy(t.shadow:lines()[2]:find("readings 10 (1 without radar points), dots 2", 1, true))
		assert.equal("presence engine (shadow): Up: no. Zone 2: off. Zone 3: off", t.shadow:lines()[1])
	end)

	it("names each reading and its time in Debug Mode, and only then", function()
		local t = start(named["one person: closet and back"])
		local on, said = false, {}
		t.shadow.o.log.enabled = function(level) return on and level == "debug" end
		t.shadow.o.log.debug = function(...) said[#said + 1] = string.format(...) end
		t.clock.to(100)
		t.shadow:reading({ { id = 3, x = 100, y = 150, dyn = 0, mms = 60 } }, 41)
		assert.same({}, said)
		on = true
		t.clock.to(400)
		t.shadow:reading({ { id = 3, x = 100, y = 160, dyn = 0, mms = 60 } }, 42, 68000300)
		t.clock.to(700)
		t.shadow:reading({ { id = 3, x = 100, y = 170, dyn = 0, mms = 60 } })
		t.clock.to(900)
		t.shadow:offline()
		assert.same({ "presence engine: reading 42 at 400, stamped 68000300", "presence engine: reading ? at 700",
			"presence engine: offline at 900" }, said)
	end)

	-- E26: what a reading changes is written while the reading is taken. Its
	-- name goes first, so the lines after a reading's name are its own (#52).
	it("names a reading in Debug Mode before what it changes", function()
		local h = named["to the bathroom and back, every reading stamped by the sensor"]
		local t = start(h)
		local said, log = {}, t.shadow.o.log
		log.enabled = function(level) return level == "debug" end
		log.debug = function(...) said[#said + 1] = string.format(...) end
		log.always = log.debug
		local i = 0
		repeat -- up to the reading that starts "up"
			i = i + 1
			t.play(i, i)
		until t.shadow.engine.up
		local name = string.format("presence engine: reading ? at %d, stamped", h.readings[i][1])
		assert.truthy(said[#said - 1]:find(name, 1, true), said[#said - 1])
		assert.truthy(said[#said]:find("presence engine: Up: yes", 1, true), said[#said])
	end)

	-- D26: the readings of 0.9 s reach the controller in one moment. Each is timed
	-- by the sensor's stamp and looked at before the next counts, so the log tells
	-- what it tells of readings that come on time.
	it("times a reading by the sensor's stamp, and looks at every reading of a bunch", function()
		local h = named["one person: closet and back"]
		local function told(bunch)
			local t = start(h)
			local held
			for i, r in ipairs(h.readings) do
				-- every fourth reading on time, the three before it with it
				local at = bunch and h.readings[math.min(i + (4 - i % 4) % 4, #h.readings)][1] or r[1]
				held = math.max(at, held or 0)
				t.clock.to(held)
				t.shadow:reading(dots_of(r[2]), i, 5000000 + r[1])
			end
			t.finish()
			return t
		end
		local on_time, late = told(false), told(true)
		assert.same(wanted(h), on_time.shown)
		assert.same(on_time.shown, late.shown)
		assert.equal(on_time.shadow.engine.steps, late.shadow.engine.steps)
		-- and timed by arrival alone, the same bunches tell another story
		local t = start(h)
		local held
		for i, r in ipairs(h.readings) do
			held = math.max(h.readings[math.min(i + (4 - i % 4) % 4, #h.readings)][1], held or 0)
			t.clock.to(held)
			t.shadow:reading(dots_of(r[2]), i)
		end
		t.finish()
		assert.are_not.same(on_time.shown, t.shown)
	end)

	it("drops the dots of a sensor that is offline, and keeps what was counted", function()
		local h = named["the readings stop while somebody is in the bathroom"]
		local skipped
		for i, r in ipairs(h.readings) do
			skipped = r[2] == "skip" and i or skipped
		end
		local t = start(h)
		t.play(1, skipped - 1)
		local before = t.shown[#t.shown]
		assert.truthy(before:find("Zone 2: in use, 1 person", 1, true))
		t.play(skipped, skipped)
		t.clock.to(h.readings[skipped][1] + 5000)
		assert.equal(before, t.shown[#t.shown])
		assert.equal(0, t.log("the sensor is offline"), "no dot was there to drop")

		t = start(named["one person: closet and back"])
		t.play(1, 12) -- somebody is walking across the room
		assert.equal("Up: yes. Zone 2: off. Zone 3: off", t.shown[#t.shown])
		assert.is_not_nil(next(t.shadow.engine.live))
		t.shadow:offline()
		assert.is_nil(next(t.shadow.engine.live))
		assert.equal(1, t.log("the sensor is offline; its dots are dropped, what was counted stays"))
		t.shadow:offline()
		assert.equal(1, t.log("the sensor is offline"))
		t.clock.to(t.clock.now + 60000)
		assert.equal("Up: no. Zone 2: off. Zone 3: off", t.shown[#t.shown], "nobody is seen walking any more")
		assert.equal(0, t.clock.count())
	end)

	it("stops for good when a step raises an error, and says so to its owner", function()
		local t = start(named["one person: closet and back"])
		t.play(1, 12)
		assert.equal(1, t.clock.count())
		t.shadow.engine.advance = function() error("a rule broke") end
		t.clock.to(t.clock.now + 1000)
		assert.equal(1, #t.failed)
		assert.truthy(t.failed[1]:find("a rule broke", 1, true))
		assert.equal(0, t.clock.count())
		assert.is_nil(t.shadow.engine)
		t.play(13, 20) -- readings go nowhere now
		assert.equal(0, t.clock.count())
		assert.equal(1, #t.failed)
	end)

	it("takes a clock that was set as no time at all", function()
		local h = named["two people to the bathroom at night"]
		local plain = start(h)
		plain.play()
		plain.finish()
		local t = start(h)
		t.play(1, 40)
		t.set = -3600000 -- set back an hour, with people up
		t.play(41, 70)
		t.set = 7200000 -- and forward by three
		t.play(71)
		t.finish()
		assert.same(plain.shown, t.shown)
	end)

	it("takes a controller that stood still as one step, so nobody is forgotten for it", function()
		local h = named["somebody counted in the closet is never seen coming out"]
		local inside = "Zone 3: in use, 1 person"
		local t = start(h)
		local at = 1
		repeat
			t.play(at, at)
			at = at + 1
		until t.shown[#t.shown]:find(inside, 1, true)
		t.clock.to(t.clock.now + 5000)
		local steps = t.shadow.engine.steps
		assert.equal(1, t.clock.count())
		-- Two hours go by in one go: longer than anybody is remembered behind a door.
		t.set = 7200000
		t.clock.to(t.clock.now + 1000)
		assert.truthy(t.shown[#t.shown]:find(inside, 1, true))
		assert.is_true(t.shadow.engine.steps - steps <= 6, "a second of steps, and one for the two hours")
		-- The same two hours with the steps taken: the count runs out.
		t.clock.to(t.clock.now + 7200000)
		assert.is_nil(t.shown[#t.shown]:find(inside, 1, true))
	end)
end)
