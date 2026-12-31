-- aqara/engine.lua against the scenes of its reference, tools/presence_ref.py
-- (docs/design.md D22, docs/presence-engine.md section 7): the same signals and
-- counts after every step of every scene. New scenes:
-- python3 tools/presence_ref.py vectors tests/fixtures/presence_vectors.jsonl
local lab = require("helpers.link_lab")
local engine = require("aqara.engine")

-- PRESENCE_VECTORS: another file of scenes, such as a recording kept outside the repository.
local OWN = "tests/fixtures/presence_vectors.jsonl"
local FILE = os.getenv("PRESENCE_VECTORS") or OWN

-- A scene of the file as the engine wants it.
local function setup(h)
	local doors = {}
	for i, d in ipairs(h.doors) do
		doors[i] = { kind = d[1], squares = d[2], forget = d[3] } -- d[3]: the door's forget time, where it names one
	end
	return engine.new({ rest = h.rest, doors = doors, sensor = h.sensor, t0 = 0, marks = h.marks })
end

local function state(e)
	local s = { e.up and 1 or 0 }
	for _, d in ipairs(e.doors) do
		s[#s + 1] = d.lit and 1 or 0
		s[#s + 1] = d.people
		s[#s + 1] = d.unknown
	end
	return table.concat(s, "")
end

local function dots_of(reading)
	local dots = {}
	for i, p in ipairs(reading) do
		dots[i] = { id = p[1], x = p[2], y = p[3], dyn = p[4], mms = p[5] }
	end
	return dots
end

-- Every change of the scene as "step:state", as the engine tells it.
local function play(h, e)
	local told = {}
	e.changed = function(_, step)
		told[#told + 1] = step .. ":" .. state(e)
	end
	local last = 0
	for _, r in ipairs(h.readings) do
		last = r[1]
		if r[2] == "skip" then
			e:skip(last)
		elseif r[2] == "forget" then
			e:advance(last - 1) -- the steps before it went by the old time
			e:forget_after(r[3] + 1, r[4])
		elseif r[2] == "wait" then
			e:advance(last - 1)
			e:set_wait(r[3], tonumber(r[4])) -- null: back to its own
		elseif r[2] == "marks" then
			e:set_marks(r[3])
		else
			e:reading(last, dots_of(r[2]), r[3]) -- r[3]: the sensor's stamp, where the scene's sensor gives one
		end
	end
	e:advance(last)
	return told
end

local function wanted(h)
	local told = {}
	for i, c in ipairs(h.changes) do
		told[i] = c[1] .. ":" .. table.concat(c[2], "")
	end
	return told
end

-- The time each reading counts from (D26), reading by reading: when it arrived,
-- the sensor's stamp (false: it has none), and the time the engine gives it.
-- The same table is in tools/tests/test_presence_ref.py, for the reference.
local CLOCK = {
	{ 1000, 5000, 1000 }, -- the first reading counts from its arrival
	{ 1300, 5300, 1300 },
	{ 1900, 5600, 1600 }, -- held up for 0.3 s: the stamps say 0.3 s, and they are believed
	{ 2000, false, 1700 }, -- no stamp: the engine's clock says the gap, from where the time stood
	{ 2300, 6500, 2000 }, -- the stamp before is not known: not the one of two readings back
	{ 2600, 6800, 2300 },
	{ 2900, 6800, 2300 }, -- the same stamp again: no time has passed
	{ 7900, 3000, 7300 }, -- the stamp ran backwards (the sensor started again): the engine's clock
	{ 8900, 64000, 68300 }, -- the sensor's clock gained 60 s on the engine's, to the millisecond: believed
	{ 9900, 125001, 69300 }, -- one millisecond more: not believed
	{ 70900, 126001, 70300 }, -- the engine's clock gained 60 s on the sensor's: believed
	{ 131901, 127001, 131301 }, -- one millisecond more: not believed
}

describe("the presence engine, scene by scene", function()
	local scenes, first, named = 0, nil, {}
	for line in io.lines(FILE) do
		local h = lab.decode(line)
		scenes = scenes + 1
		first = first or h
		named[h.name] = h
		it(h.name, function()
			local e = setup(h)
			assert.same(wanted(h), play(h, e))
			assert.equal(h.steps, e.steps)
		end)
	end
	it("has scenes to go by", function()
		assert.is_true(scenes > (FILE == OWN and 40 or 0))
	end)

	-- #68: the rules look at a reading as it arrives. Every start of a signal is
	-- told while its reading is taken, with the number of the step that is due
	-- next, and none is left for a step to find.
	it("tells what a reading starts when it arrives, before the step it counts for", function()
		local h = named["to the bathroom and back, every reading stamped by the sensor"]
		if not h then
			return -- another file of scenes
		end
		local e = setup(h)
		local reading, with_reading, with_step = false, 0, 0
		local up, use = false, false
		e.changed = function(_, step)
			local started = (e.up and not up) or (e.doors[1].lit and not use)
			up, use = e.up, e.doors[1].lit
			if started and reading then
				with_reading = with_reading + 1
				assert.equal(e.steps, step, "it counts for the step that is due next")
			elseif started then
				with_step = with_step + 1
			end
		end
		for _, r in ipairs(h.readings) do
			e:advance(r[1] - 1) -- every step that is due before this reading
			reading = true
			e:reading(r[1], dots_of(r[2]), r[3])
			reading = false
		end
		assert.equal(0, with_step, "no step starts a signal")
		assert.equal(2, with_reading, "somebody is up, and the bathroom door is in use")
	end)

	it("times each reading as the reference does", function()
		local e = setup(first)
		for i, row in ipairs(CLOCK) do
			e:reading(row[1], {}, row[2] or nil)
			assert.equal(row[3], e.read_at, "reading " .. i)
		end
	end)
end)

-- E27: a rest zone 2.5 m by 2 m whose near corner is within the judged range
-- and whose far side is not, one dot, and a reading every 0.3 s.
describe("the first light in two steps", function()
	local rest = {}
	for c = 6, 10 do
		for r = 6, 9 do
			rest[#rest + 1] = { c, r }
		end
	end

	-- When "somebody is up" was told, in ms after the dot left the rest zone;
	-- false: never. inside: where it lay; samples: { x, y, points }, the first
	-- one is where it leaves. lay: false for a dot that is first seen there.
	local function up_after(inside, samples, lay)
		local e = engine.new({ rest = rest, doors = {}, sensor = { -400, 0 }, t0 = 0 })
		local t, left, told = 1000, nil, false
		e.changed = function()
			told = told or (e.up and t - left)
		end
		if lay ~= false then
			e:reading(t, dots_of({ { 0, inside[1], inside[2], 2, 0 } }))
			t = t + 5000
			e:reading(t, dots_of({ { 0, inside[1], inside[2], 2, 0 } }))
		end
		for _, p in ipairs(samples) do
			t = t + 300
			left = left or t
			e:reading(t, dots_of({ { 0, p[1], p[2], p[3], 0 } }))
		end
		return told
	end

	it("lets two of a person's samples beside the rest zone do, the second further out", function()
		local bed = { -80, 320 }
		assert.equal(300, up_after(bed, { { -104, 298, 85 }, { -116, 287, 85 } }), "16 cm on")
		assert.is_false(up_after(bed, { { -104, 298, 85 }, { -114, 289, 85 } }), "13 cm on")
		assert.is_false(up_after(bed, { { -104, 298, 84 }, { -116, 287, 85 } }), "the first is no person's by itself")
		assert.is_false(up_after(bed, { { -104, 298, 85 }, { -116, 287, 84 } }), "nor the second")
		assert.is_false(up_after(bed, { { -116, 287, 85 }, { -104, 298, 85 } }), "nearer again")
	end)

	it("lets 45 cm off the far side do for a dot that has rested and keeps going", function()
		local bed = { 140, 480 }
		local out = { { 160, 480, 30 }, { 176, 480, 30 }, { 192, 480, 30 }, { 208, 480, 30 } }
		assert.equal(900, up_after(bed, out), "48 cm, further at each of three samples")
		assert.is_false(up_after(bed, { out[1], { 184, 480, 30 }, out[4] }), "48 cm in two samples")
		assert.is_false(up_after(bed, { out[1], out[2], out[3], { 203, 480, 30 } }), "43 cm in three")
		local floor = {}
		for i = 0, 4 do -- first seen on the floor: 50 cm on it has come away, and E6 asks for 75
			floor[i + 1] = { 240 + 17 * i, 480, 30 }
		end
		assert.is_false(up_after(nil, floor, false), "68 cm on, but it has left no rest zone")
	end)
end)

-- E28: the bedroom of above. Somebody walks out of view far from the sensor;
-- then a dot turns up on the floor, or not, and stands or stirs.
describe("the end of \"somebody is up\"", function()
	-- When it ends, in ms after the walker's last reading. later: { ms after that reading, x, points }, ...
	local function ends_after(later)
		local e = engine.new({ rest = { { 6, 6 } }, doors = {}, sensor = { -400, 0 }, t0 = 0 })
		local t, off = 1000, nil
		for i = 0, 5 do -- 1 m/s, clear of the bed and within the judged range
			t = 1000 + 250 * i
			e:reading(t, dots_of({ { 0, -200 + 25 * i, 100, 120, 0 } }))
		end
		assert.is_true(e.up)
		local last = t
		e.changed = function(_, step)
			off = off or (not e.up and step * engine.STEP - last)
		end
		e:reading(last + 250, {}) -- gone
		for _, p in ipairs(later) do
			e:advance(last + p[1] - 1)
			e:reading(last + p[1], dots_of({ { 1, p[2], 150, p[3], 0 } }))
		end
		e:advance(last + 300000)
		return off
	end

	it("waits for 10 s after a dot on the floor has stirred", function()
		local plain = ends_after({})
		assert.equal(45000, plain)
		-- 40 steps, the one that is due as the dot stirs among them: 9.75 s later.
		assert.equal(49750, ends_after({ { 40000, 300, 30 } }), "it has appeared")
		assert.equal(45000, ends_after({ { 30000, 300, 30 }, { 40000, 300, 30 } }), "it only stands there")
		assert.equal(53750, ends_after({ { 30000, 300, 30 }, { 43750, 300, 30 }, { 44000, 304, 30 } }), "it has moved")
	end)

	it("waits for a minute more at most", function()
		local stirs = {}
		for i = 1, 30 do
			stirs[2 * i - 1] = { 9000 * i - 250, i % 2 == 0 and 300 or 304, 30 }
			stirs[2 * i] = { 9000 * i, i % 2 == 0 and 304 or 300, 30 }
		end
		assert.equal(105000, ends_after(stirs))
	end)
end)

-- E29: what the marks come to, and what a newcomer there is and is not.
describe("a marked entrance", function()
	local function at(marks, rest, doors)
		return engine.new({ rest = rest or {}, doors = doors or {}, sensor = { -400, 0 }, t0 = 0, marks = marks })
	end

	it("is the marks and the squares that touch them, less rest zones, doors and their margins", function()
		local rest, doors = { { 8, 8 } }, { { kind = engine.PATH, squares = { { 0, 2 } } } }
		local function count(...) return at({ ... }, rest, doors).entrances end
		assert.equal(0, at(nil).entrances)
		assert.equal(0, count())
		assert.equal(0, count({ 0, 2 }, { 0, 3 }, { 1, 1 }), "on a door's strip, beside it, at its corner")
		assert.equal(4, count({ 15, 19 }), "the grid's corner")
		assert.equal(8, count({ 2, 2 }), "less the apron")
		assert.equal(6, count({ 10, 8 }), "less the ring")
		assert.equal(0, count({ 8, 8 }), "a rest zone and its ring")
		assert.equal(4, count({ 15, 19 }, { 0, 2 }), "a mark at a door takes nothing from another")
	end)

	it("raises \"up\" at the second live reading and counts nobody", function()
		local function up_at(marks, points)
			local e = at(marks)
			for i, p in ipairs(points) do
				e:reading(300 * i, dots_of({ { 0, 330, 170 + i, p, 0 } }))
				if e.up then
					assert.is_false(e.live[0].counted)
					e:reading(300 * i + 300, dots_of({ { 0, 330, 170 + i, p, 0 } }))
					assert.is_nil(e.walker, "no walker from then on")
					return i
				end
			end
			return false
		end
		assert.equal(2, up_at({ { 15, 2 } }, { 30, 30, 30 }))
		assert.equal(4, up_at({ { 15, 2 } }, { 5, 6, 5, 6 }), "5 points are no sign of life")
		assert.is_false(up_at({}, { 30, 30, 30 }))
		assert.is_false(up_at(nil, { 30, 30, 30 }))
	end)
end)
