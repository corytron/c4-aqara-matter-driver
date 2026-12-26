-- aqara/stamps.lua against the histories of the simulation (stampsim,
-- docs/simulation.md G4): sensor and driver restart, connections break with
-- and without a word, the controller's clock is set. New histories:
-- tools/gpu/event_stamps.sh.
local lab = require("helpers.link_lab")
local stamps = require("aqara.stamps")

local FILE = os.getenv("EVENT_STAMPS") or "tests/fixtures/event_stamps.jsonl"

describe("live and stored events, history", function()
	for line in io.lines(FILE) do
		local h = lab.decode(line)
		it(tostring(h.trial), function()
			local stored = { starts = 0 }
			local s = stamps.new(stored)
			for i, e in ipairs(h.log) do
				local now, kind, v = e[1], e[2], e[3]
				if kind == "start" then
					s = stamps.new(stored)
					s:listed(now, v % 2 == 1, math.floor(v / 2))
				elseif kind == "available" then
					s:available(now, v == 1)
				elseif kind == "uptime" then
					stored.starts = stored.starts + 1
					s:started(now, v)
				elseif kind == "event" then
					local n = h.log[i + 1]
					local want = n ~= nil and n[2] == "live"
					if s:live(now, v) ~= want then
						error(string.format("entry %d at %d: stamp %d should be %s", i, now, v, want and "live" or "late"), 0)
					end
				end
			end
		end)
	end
end)

describe("a real restart of the sensor", function()
	-- Recorded 2026-12-25: 22 stored events in one go, then live ones.
	it("passes on only what is live", function()
		local s = stamps.new({ base = 0, starts = 2 })
		local t = 1798244330000
		s:available(t + 257, true)
		s:started(t + 1110, 110)
		for _, stamp in ipairs({ 966, 968, 1110, 62640, 64274, 66945, 77754, 84044, 85398, 95906, 99958 }) do
			assert.is_false(s:live(t + 2888, stamp), tostring(stamp))
		end
		assert.is_true(s:live(t + 2888, 103400), "8.4 s old, which the contract lets pass")
		assert.is_true(s:live(t + 6021, 116029))
		assert.is_true(s:live(t + 9000, 119000))
	end)

	it("keeps doubting over a new connection to the server", function()
		local s = stamps.new({ base = 0, starts = 2 })
		s:listed(1000000, true, 3)
		s:listed(1020000, true, 3)
		assert.is_false(s:live(1021000, 2000))
	end)

	it("takes the running time and the count of starts in either order", function()
		for _, first in ipairs({ "count", "time" }) do
			local s = stamps.new({ base = 0, starts = 2 })
			if first == "count" then
				s:listed(1000000, true, 3)
			end
			s:started(1000000, 110)
			if first == "time" then
				s:listed(1000005, true, 3)
			end
			assert.is_false(s:live(1002000, 5000), first)
			assert.is_true(s:live(1003000, 113000), first)
		end
	end)
end)
