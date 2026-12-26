-- aqara/presence.lua: orders of events that the histories of link_spec.lua do
-- not hold. docs/design.md 5.5, 5.7.
local lab = require("helpers.link_lab")
local presence = require("aqara.presence")

local HERE = { available = true, present = true, occupied = true }
local EMPTY = { available = true, present = true, occupied = false }
local MISSING = { available = true, present = false }
local AWAY = { available = false, present = true, occupied = false }

local function device(stored, delay)
	local t = { clock = lab.clock(), did = {}, stored = stored }
	local function out(s)
		t.did[#t.did + 1] = t.clock.now / 1000 .. " " .. s
	end
	t.p = presence.new({
		timer = t.clock.timer, stored = stored, empty_delay = function() return delay or 0 end,
		contact = function(o, quiet) out((quiet and "state " or "contact ") .. (o and 1 or 0)) end,
		online = function(on) out(on and "online" or "offline") end,
		ended = function(why) out(why) end,
	})
	t.p:start()
	return t
end

describe("presence", function()
	it("starts a new device without an event", function()
		local t = device({})
		t.p:view(EMPTY)
		assert.same({ "0 online", "0 state 0" }, t.did)
		t.p:view(HERE)
		assert.equal("0 contact 1", t.did[3])
	end)

	it("tells the proxy its state after a start, also while Empty Delay runs", function()
		local t = device({ occupied = true, online = true }, 5000)
		t.p:view(EMPTY)
		assert.same({ "0 state 1" }, t.did)
		t.clock.to(3000)
		t.p:view(HERE)
		t.clock.to(9000)
		assert.same({ "0 state 1" }, t.did)
	end)

	it("keeps the last state while the sensor gives no value", function()
		local t = device({ occupied = true, online = true })
		t.p:view({ available = true, present = true })
		assert.same({}, t.did)
	end)

	it("counts 60 s of 'not available' anew after the connection was gone", function()
		local t = device({ occupied = true, online = true })
		t.p:view(HERE)
		t.p:view(AWAY)
		t.clock.to(50000)
		t.p:link_lost()
		t.clock.to(100000)
		t.p:view(AWAY)
		t.clock.to(159999)
		assert.same({ "0 state 1" }, t.did)
		t.clock.to(160000)
		assert.same({ "0 state 1", "160 offline" }, t.did)
		assert.is_true(t.stored.occupied)
	end)

	it("does not count a missing zone while the server or the sensor is away", function()
		for _, away in ipairs({ "link_lost", "view" }) do
			local t = device({ occupied = true, online = true })
			t.p:view(MISSING)
			t.clock.to(30000)
			t.p[away](t.p, AWAY)
			t.clock.to(80000)
			assert.same({}, t.did)
			t.p:view(MISSING)
			t.clock.to(139999)
			assert.same({}, t.did)
			t.clock.to(140000)
			assert.same({ "140 contact 0", "140 deleted" }, t.did)
		end
	end)

	it("does not give a zone up while a ping is unanswered", function()
		local t = device({ occupied = true, online = true })
		t.p:view(MISSING)
		t.p:doubt()
		t.clock.to(74999)
		assert.same({}, t.did)
		t.p:sure()
		t.clock.to(75000)
		assert.same({ "75 contact 0", "75 deleted" }, t.did)
	end)

	it("does not say 'empty' for a sensor that went away while Empty Delay ran", function()
		local t = device({ occupied = true, online = true }, 5000)
		t.p:view(EMPTY)
		t.p:view(AWAY)
		t.clock.to(10000)
		t.p:doubt()
		t.p:sure()
		assert.same({ "0 state 1" }, t.did)
		t.p:view(EMPTY) -- it is back and says the same: the delay is over
		assert.same({ "0 state 1", "10 contact 0" }, t.did)
	end)

	it("does not say 'empty' for a zone that went missing while Empty Delay ran", function()
		local t = device({ occupied = true, online = true }, 5000)
		t.p:view(EMPTY)
		t.p:view(MISSING)
		t.clock.to(59999)
		assert.same({ "0 state 1" }, t.did)
		t.clock.to(60000)
		assert.same({ "0 state 1", "60 contact 0", "60 deleted" }, t.did)
	end)

	it("says 'occupied' at once, whatever Empty Delay is", function()
		local t = device({ occupied = true, online = true }, 5000)
		t.p:view(EMPTY)
		t.clock.to(4999)
		t.p:view(HERE)
		t.clock.to(20000)
		t.p:view(EMPTY)
		t.clock.to(25000)
		assert.same({ "0 state 1", "25 contact 0" }, t.did)
	end)

	it("is over after an end, with no timer left", function()
		local t = device({ occupied = true, online = true })
		t.p:finish("removed")
		t.p:finish("removed")
		t.p:view(HERE)
		t.p:link_lost()
		assert.same({ "0 contact 0", "0 removed" }, t.did)
		assert.equal(0, t.clock.count())
	end)
end)
