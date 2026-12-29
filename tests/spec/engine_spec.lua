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
		doors[i] = { kind = d[1], squares = d[2] }
	end
	return engine.new({ rest = h.rest, doors = doors, sensor = h.sensor, t0 = 0 })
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
