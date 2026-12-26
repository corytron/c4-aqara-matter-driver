-- The bridge's devices and the presence driver together, against the
-- histories of the simulation (zonesim, docs/simulation.md G3): devices, the
-- bridge and the controller restart in any order, zones are deleted and drawn
-- again, devices are added and deleted. What Control4 is told must be the
-- same, to the millisecond. A changed rule needs a changed simulation and new
-- histories: tools/gpu/zone_histories.sh.

local adding = require("aqara.adding")
local fake = require("helpers.fake_c4")
local lab = require("helpers.link_lab")
local registry = require("aqara.registry")

local FILE = os.getenv("ZONE_HISTORIES") or "tests/fixtures/zone_histories.jsonl"
local OUTPUT = { opened = true, closed = true, state = true, added = true }
local SERIAL = "TEST-SERIAL-1"
local quiet = { info = function() end, warn = function() end, always = function() end }
local SAYS = { OPENED = "opened", CLOSED = "closed", STATE_OPENED = "state", STATE_CLOSED = "state" }

local function run(h)
	local clock, did, wrong = lab.clock(), {}, {}
	local world = { zone = { true, true, true }, occ = { h.occ[1] == 1, h.occ[2] == 1, h.occ[3] == 1 } }
	local slots, stored, bridge = {}, {}, nil
	local at -- the place in h.log
	local live, look = true

	local model = {}
	local function place(z)
		return world.zone[z] and { occupied = world.occ[z], type = 0 } or nil
	end
	function model:sensor()
		return { serial = SERIAL, product = "Test", firmware = "1", available = true, room = place(1),
			zones = { place(2), place(3) } }
	end
	function model:sensors() return { SERIAL } end

	local function out(...) did[#did + 1] = { clock.now, ... } end

	local function command(env, name, params)
		local text = {}
		for k, v in pairs(params) do
			text[k] = tostring(v)
		end
		fake.as(env, env.ExecuteCommand, name, text)
	end

	-- One device's driver, on this clock and with what it stored before.
	local function up(slot, wait)
		local d, sees = slots[slot], clock.now + wait
		local env, c4 = fake.load_driver("aqara_presence", {}, { device_id = slot })
		c4.persist = d.persist
		function c4:SetTimer(ms, fn) return clock.timer(ms, function() fake.as(env, fn) end) end
		function c4:GetTime() return clock.now end
		function c4:GetBoundProviderDevice() return clock.now >= sees and 99 or 0 end
		function c4:SendToProxy(_, name)
			local v = name:find("OPENED") and 1 or 0
			out(SAYS[name], slot, SAYS[name] == "state" and v or nil)
		end
		function c4:FireEventByID(id)
			if d.event == id then
				wrong[#wrong + 1] = { clock.now, "event twice", slot, id }
			end
			d.event = id
		end
		function c4:SendToDevice(_, name, params)
			if bridge and name == "AQARA_HELLO" then
				if bridge:hello(params) then
					look()
				end
			elseif bridge and name == "AQARA_GOODBYE" then
				bridge:goodbye(params.device_id)
			elseif bridge and name == "AQARA_TOLD" then
				bridge:told(params)
			end
		end
		d.env = env
		env.OnDriverInit("DIT_STARTUP")
		env.OnDriverLateInit("DIT_STARTUP")
	end

	local function down(slot)
		local d = slots[slot]
		if d.env then
			fake.as(d.env, d.env.OnDriverDestroyed)
			d.env = nil
		end
	end

	local function start()
		bridge = registry.new({
			timer = clock.timer, clock = os.time, now = function() return clock.now end, log = quiet,
			load = function(name) return stored[name] and lab.decode(stored[name]) end,
			save = function(name, value) stored[name] = lab.encode(value) end,
			bound = function()
				local all = {}
				for slot in pairs(slots) do
					all[slot] = true
				end
				return all
			end,
			send = function(id, name, params)
				if slots[id] and slots[id].env then
					command(slots[id].env, name, params)
				end
			end,
		})
	end

	function look()
		if bridge and live then
			bridge:look(model)
		end
	end

	local function click()
		if not bridge then
			return
		end
		local z
		local a = adding.new({
			model = model, registry = bridge, log = quiet, timer = clock.timer, look = look,
			live = function() return live end,
			rooms = function() return { [7] = "Room A" } end,
			bind = function() end, result = function() end,
			create = function(_, name, cb)
				z = name == "Presence" and 0 or tonumber(name:match("%d"))
				for i = at, #h.log do
					local e = h.log[i]
					if e[1] ~= clock.now then
						break
					elseif e[2] == "added" and e[4] == z then
						slots[e[3]] = { persist = {} }
						out("added", e[3], z)
						return cb(e[3])
					end
				end
				cb(nil)
			end,
		})
		a:add_sensor({ Sensor = SERIAL, Room = "7" })
	end

	local feed = {
		occ = function(z, v) world.occ[z] = v == 1 look() end,
		zone = function(z, v) world.zone[z], world.occ[z] = v > 0, v == 2 look() end,
		link = function() live = false bridge:lost() end,
		snap = function() live = true look() end,
		bridge = function(v)
			if v == 1 then
				start()
			elseif bridge then -- the controller may restart while it is down already
				bridge:stop()
				bridge, live = nil, false
			end
		end,
		up = up, down = down, add = click,
		deleted = function(slot)
			local env = slots[slot].env
			if env then
				fake.as(env, env.OnDriverRemovedFromProject)
			elseif bridge then
				bridge:goodbye(slot) -- Director starts no driver to say it; the model lets it be said
			end
			down(slot)
			slots[slot] = nil
		end,
	}

	start()
	local want = {}
	at = 1
	while h.log[at] do
		local now = h.log[at][1]
		clock.to(now - 1)
		clock.now = now
		while h.log[at] and h.log[at][1] == now do
			local e = h.log[at]
			if OUTPUT[e[2]] then
				want[#want + 1] = e
			else
				feed[e[2]](e[3], e[4])
			end
			at = at + 1
		end
		clock.to(now)
	end
	for slot in pairs(slots) do
		down(slot)
	end

	-- Within one millisecond the order between devices does not matter.
	local function sorted(list)
		local text = {}
		for i, e in ipairs(list) do
			text[i] = string.format("%8d %s", e[1], table.concat(e, " ", 2))
		end
		table.sort(text)
		return text
	end
	return sorted(did), sorted(want), wrong
end

describe("the bridge and its devices, history", function()
	for line in io.lines(FILE) do
		local h = lab.decode(line)
		it(tostring(h.trial), function()
			local did, want, wrong = run(h)
			for i = 1, math.max(#did, #want) do
				if did[i] ~= want[i] then
					error(string.format("entry %d: the drivers did '%s', the simulation '%s' (before: '%s')", i,
						tostring(did[i]), tostring(want[i]), tostring(want[i - 1])), 0)
				end
			end
			assert.same({}, wrong)
		end)
	end
end)
