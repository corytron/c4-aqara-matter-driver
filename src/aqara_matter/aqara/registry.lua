-- Which Control4 device follows which room or zone, and what each is told.
-- docs/design.md D5, D6 and sections 5.5 and 6; the simulation zonesim
-- (docs/simulation.md G3) is the reference, tests/spec/zone_spec.lua replays
-- its histories.
--
--   local r = registry.new({
--     timer =, log =,                   as aqara/bridge.lua takes them
--     clock = f() -> seconds, now = f() -> milliseconds,
--     send = f(device_id, command, params),
--     load = f(name) -> value or nil, save = f(name, value),
--     bound = f() -> { [device_id] = true },   the devices bound to the bridge
--   })
--   r:listed(model)            connected: the server's list of all sensors
--   r:look(model, serial)      its picture of one sensor, or of all
--   r:event(model, data)       a sensor's event
--   r:uptime(serial, seconds)  the sensor's running time, or nil: just told by the server
--   r:expire(model)            once a minute, for the people who lie still
--   r:lost()  r:doubt()  r:sure()   the connection, as aqara/client.lua tells it
--   r:hello(params)  r:goodbye(id)  r:told(params)   what devices say; hello answers whether the device is
--                              known and whether its sensor's need for positions has changed
--   r:add(id, serial, zone)    a device was made for a place
--   r:relink(id, serial, zone) a device follows another place from now on
--   r:follower(serial, zone)   the device that follows it, or nil
--   r:wants(serial)            whether positions are needed: a device keeps still people, or the engine runs
--   r:wait(name, seconds)      every sensor's engine, now and later, waits that long before a signal ends (D30);
--                              nil: its own time. False, and nothing changes, for another name or time
--   r:engine(serial)           aqara/shadow.lua of that sensor, or nil
--   r:stop()
--
-- A device may start before or after the bridge, and a message to a driver
-- that is not running is lost. So every message is complete, saying it twice
-- changes nothing, and a device that starts asks.

local num = require("common.num")
local rules = require("aqara.engine")
local presence = require("aqara.presence")
local stamps = require("aqara.stamps")
local shadow = require("aqara.shadow")
local still = require("aqara.still")

local registry = {}
registry.__index = registry

registry.ROOM = 0
registry.LONGEST_DELAY = 3600
registry.SETTINGS = 200 -- the longest text of a device's settings that is kept
-- The settings this bridge takes from a hello, by their names there. A new one is added here too: the text a device's
-- settings were kept as by a bridge that did not take it proves nothing, so each device is asked for them again (#71).
registry.TAKES = "delay keep engine at role forget"

-- What the zone types of the Aqara app are called, as far as seen.
registry.TYPES = { [54] = "Bed" }

-- What a zone can be to the presence engine (section 5.10).
registry.ROLES = { rest = true, path = true, room = true }
registry.LONGEST_FORGET = 120 -- minutes: the longest a door may keep somebody nobody saw come out (D28)
registry.SHORTEST_WAIT, registry.LONGEST_WAIT = 5, 1800 -- seconds: before a signal of the engine ends (D30)

-- The sensor's events by their numbers in Programming (section 5.4). With
-- left-right monitoring the room reports only the side: the plain event goes
-- out too, so programming goes on working when the setting changes (F15).
registry.EVENTS = {
	["Entered"] = { 1 }, ["Left"] = { 2 }, ["Approached"] = { 7 }, ["Moved Away"] = { 8 },
	["Entered From Left"] = { 1, 9 }, ["Entered From Right"] = { 1, 10 },
	["Left To Left"] = { 2, 11 }, ["Left To Right"] = { 2, 12 },
}

function registry.new(o)
	local r = setmetatable({ o = o, devices = {}, clocks = {}, still = {}, shadows = {}, failed = {} }, registry)
	r.waits = {} -- wait()
	r.took = { count = 0, longest = 0, old = 0, readings = 0 }
	local clocks = o.load("clocks")
	for serial, c in pairs(type(clocks) == "table" and clocks or {}) do
		r:_clock(serial, type(c) == "table" and { base = num.finite(c.base), starts = num.finite(c.starts) })
	end
	for _, d in ipairs(o.load("devices") or {}) do
		local id = type(d) == "table" and num.within(d.id, 1)
		if id and type(d.serial) == "string" and num.within(d.zone, 0) then
			if d.takes ~= registry.TAKES then
				d.settings = nil -- another build of the bridge kept them: it may have passed over one that this one takes
			end
			r:_follow(id, d)
		end
	end
	return r
end

-- One sensor's clock: which of its events are live (aqara/stamps.lua).
function registry:_clock(serial, stored)
	local c = self.clocks[serial]
	if not c then
		c = { stored = stored or {} }
		c.saved, c.stamps = c.stored.base, stamps.new(c.stored)
		self.clocks[serial] = c
	end
	return c
end

local function key(d)
	return d.serial .. "/" .. d.zone
end

-- d: { id, serial, zone, delay (s), keep, engine, at, role, forget, settings, type, model, firmware, stored = {} },
-- all of it kept. settings: the device's settings as one text, as its last hello gave them: it is told them back, and
-- says hello again when they are no longer its own.
-- keep: Keep Still People is on. For the presence engine: engine (what the room's device says: "on", or
-- "shadow"; true is the shadow of a build before D27), at (where the sensor sits on its grid, "x,y"), role (what
-- the zone is), forget (after how many minutes a door's zone forgets; nil: 30). Not kept: signal, what the device
-- was told of the engine's signals last.
function registry:_follow(id, d)
	d.id, d.stored = id, type(d.stored) == "table" and d.stored or {}
	self.devices[id] = d
	d.owed = true
	d.rules = presence.new({
		timer = function(ms, fn)
			return self.o.timer(ms, function()
				fn()
				self:_flush()
			end)
		end,
		stored = d.stored,
		empty_delay = function() return (d.delay or 0) * 1000 end,
		contact = function(occupied)
			self.dirty = true
			self:_tell(d, { occupied = occupied and "1" or "0" })
		end,
		online = function(is)
			self.dirty = true
			self:_tell(d, {})
			local engine = is == false and d.zone == registry.ROOM and self.shadows[d.serial]
			if engine then
				self:_guard(d.serial, engine.offline, engine) -- D8 has run out: what the sensor showed last is stale
			end
		end,
		ended = function()
			self.dirty = true
			self:_tell(d, {})
		end,
	})
	d.rules:start()
	return d
end

function registry:_save()
	local out = {}
	for _, d in pairs(self.devices) do
		out[#out + 1] = {
			id = d.id, serial = d.serial, zone = d.zone, delay = d.delay, keep = d.keep, type = d.type, model = d.model,
			firmware = d.firmware, since = d.since, why = d.why, stored = d.stored,
			engine = d.engine, at = d.at, role = d.role, forget = d.forget, settings = d.settings,
			takes = registry.TAKES,
		}
	end
	table.sort(out, function(a, b) return a.id < b.id end)
	self.o.save("devices", out)
end

-- The whole state. "occupied" is left out while the server's word is not
-- known: the device keeps what it has.
function registry:_tell(d, params)
	params.key = key(d)
	if d.stored.ended then
		params.ended, params.occupied = d.stored.ended, nil
	elseif d.stored.online == false then
		params.online, params.why, params.since = "0", d.why or "server", d.since
	elseif d.stored.online then
		params.online = "1"
	end
	for name, value in pairs(d.values or {}) do
		params[name] = value
	end
	d.said = d.values
	d.owed = nil
	params.at = self.at and tostring(self.at) or nil
	self.o.send(d.id, "AQARA_STATE", params)
end

-- What the server says besides occupied, as text. People -1: not counted.
-- `kept`: those of them who only lie still (aqara/still.lua).
local function values(s, place, zone, kept)
	local counting = s.room and s.room.counting
	local people = counting and place.people
	local v = {
		people = tostring(people and people + kept or -1), counting = counting and "1" or "0",
		still = people and kept > 0 and tostring(kept) or nil,
		waiting = place.waiting and tostring(place.waiting) or nil,
	}
	if zone == registry.ROOM then
		v.lux, v.activity = place.lux and tostring(place.lux) or nil, place.activity
		v.mounting, v.tilt = place.mounting and tostring(place.mounting), place.tilt and tostring(place.tilt)
	end
	return v
end

local function same(a, b)
	for k, v in pairs(a) do
		if b[k] ~= v then
			return false
		end
	end
	for k in pairs(b) do
		if a[k] == nil then
			return false
		end
	end
	return true
end

-- `was`: the key the device still goes by, when it follows another place now.
function registry:_configure(d, was)
	self.o.send(d.id, "AQARA_CONFIGURE", {
		key = key(d), was = was ~= key(d) and was or nil,
		zone = tostring(d.zone), type = registry.TYPES[d.type], model = d.model, firmware = d.firmware,
		delay = tostring(d.delay or 0), settings = d.settings or "?",
	})
end

-- Out of reach, since when and why: for the device's Status.
function registry:_away(d, why)
	d.since = d.since or self.o.clock()
	if d.why ~= why then
		d.why, d.owed = why, true
	end
end

function registry:listed(model)
	for _, serial in ipairs(model:sensors()) do
		local s = model:sensor(serial)
		local c = self:_clock(serial)
		c.stamps:listed(self.o.now(), s.available, s.starts)
		c.available = s.available
	end
	self:look(model)
end

function registry:_reachable(s)
	local c = self:_clock(s.serial)
	if c.stored.starts ~= s.starts then
		c.stamps:listed(self.o.now(), s.available, s.starts)
	end
	if s.available and c.available == false then
		c.stamps:available(self.o.now(), true)
	end
	c.available = s.available
end

function registry:uptime(serial, seconds)
	if seconds then
		self:_clock(serial).stamps:started(self.o.now(), seconds)
	end
end

function registry:event(model, data)
	local endpoint, name, stamp = model.motion(data)
	local serial = endpoint and model:serial(data.node_id)
	local s = serial and model:sensor(serial)
	if not s then
		return self:_positions(model, data)
	end
	local c = self:_clock(serial)
	if stamp and not c.stamps:live(self.o.now(), stamp) then
		self.took.old = self.took.old + 1
		self.o.log.info("%s: an old event, left out", name)
	else
		local zone = s.room and s.room.endpoint == endpoint and registry.ROOM or s.endpoints[endpoint]
		for _, d in pairs(self.devices) do
			if d.serial == serial and d.zone == zone and not d.stored.ended then
				for _, id in ipairs(registry.EVENTS[name]) do
					self.o.send(d.id, "AQARA_EVENT",
						{ key = key(d), event = tostring(id), at = self.at and tostring(self.at) or nil })
				end
			end
		end
	end
	-- The base moves by milliseconds with every event: not worth storing.
	if not c.saved or not c.stored.base or math.abs(c.stored.base - c.saved) > 2000 then
		c.saved, self.dirty = c.stored.base, true
		self:_flush()
	end
end

function registry:_still(serial)
	self.still[serial] = self.still[serial] or still.new()
	return self.still[serial]
end

function registry:_positions(model, data)
	local list = model.positions(data)
	local serial = list and model:serial(data.node_id)
	if serial then
		self.took.readings = self.took.readings + 1
		if self:_still(serial):reading(list, self.o.now()) then
			self:look(model, serial)
		end
		local engine = self.shadows[serial]
		if engine then
			self:_guard(serial, engine.reading, engine, list, data.event_number, model.stamp(data))
		end
	end
end

local function place_of(text)
	local x, y = tostring(text or ""):match("^(-?%d+),(-?%d+)$")
	x, y = tonumber(x), tonumber(y)
	if x and y and x >= -400 and x <= 400 and y >= 0 and y <= 1000 then
		return { x, y }
	end
end

local function keeps(self, serial)
	for _, d in pairs(self.devices) do
		if d.serial == serial and d.keep and not d.stored.ended then
			return true
		end
	end
	return false
end

function registry:wants(serial)
	if keeps(self, serial) then
		return true
	end
	for _, d in pairs(self.devices) do
		if d.serial == serial and d.zone == registry.ROOM and not d.stored.ended and d.engine and place_of(d.at) then
			return not self.failed[serial]
		end
	end
	return false
end

function registry:engine(serial)
	return self.shadows[serial]
end

-- No Control4 setting: only a development build asks for it (aqara/devcmds.lua),
-- and nothing here keeps it.
function registry:wait(name, seconds)
	local fits = seconds == nil or num.within(seconds, registry.SHORTEST_WAIT, registry.LONGEST_WAIT)
	if not (rules.WAITS[name] and fits) then
		return false
	end
	self.waits[name] = seconds
	for serial, sh in pairs(self.shadows) do
		self:_guard(serial, sh.wait, sh, name)
	end
	return true
end

-- The presence engine is an experiment beside the sensor's own signals: an
-- error in it stops that sensor's engine, is said once, and goes no further.
-- It starts again when one of its settings is changed.
function registry:_failed(serial, err)
	local engine = self.shadows[serial]
	self.shadows[serial], self.failed[serial] = nil, true
	self.o.log.always("presence engine: stopped by an error: %s", tostring(err))
	if engine then
		pcall(engine.stop, engine)
	end
	local id = self:follower(serial, registry.ROOM)
	if id then
		self.o.send(id, "AQARA_ENGINE",
			{ key = serial .. "/" .. registry.ROOM, text = "Stopped by an error: see the Lua output" })
	end
	pcall(self._signals, self, serial) -- off, for every device of the sensor
end

-- What programming hears of the engine (D27): its signals while it runs in On,
-- and off in every other case, so that whatever a signal started can end. Each
-- device is told when its own changes, the room's first, and again after its
-- hello. Hearing it twice changes nothing.
function registry:_signals(serial)
	local sh = self.shadows[serial]
	local now = sh and sh:signals()
	local mine = {}
	for _, d in pairs(self.devices) do
		if d.serial == serial then
			mine[#mine + 1] = d
		end
	end
	table.sort(mine, function(a, b) return a.zone < b.zone end)
	for _, d in ipairs(mine) do
		local p = { key = key(d) }
		if d.zone == registry.ROOM then
			p.up = now and now.up and "1" or "0"
		else
			local door = now and now.doors[d.zone]
			p.use, p.people = door and door.use and "1" or "0", tostring(door and door.people or 0)
		end
		local signal = (p.up or p.use) .. "/" .. (p.people or "")
		if d.signal ~= signal then
			d.signal = signal
			self.o.send(d.id, "AQARA_ENGINE", p)
		end
	end
end

-- The bridge has started (D27). No engine runs yet, so every signal is off,
-- and the devices hear it now: while the server is away no look would tell
-- them. A device that starts later hears it after its hello.
function registry:start()
	local serials = {}
	for _, d in pairs(self.devices) do
		serials[d.serial] = true
	end
	for serial in pairs(serials) do
		self:_guard(serial, self._engine, self, serial, nil)
	end
end

function registry:_guard(serial, fn, ...)
	local ok, err = pcall(fn, ...)
	if not ok then
		self:_failed(serial, err)
	end
end

-- The presence engine of a sensor (section 5.10): it runs while the room's
-- device says Shadow or On, with the roles of the zones' devices and the
-- squares the sensor reports for those zones and as entry and exit. A sensor that is out of reach
-- keeps what it had: its attributes are the last ones known. s: the sensor as
-- the model has it, or nil when the server has nothing to say: then an engine
-- can only stop, or change between Shadow and On. Whatever came of it, the
-- devices hear where the signals stand.
function registry:_engine(serial, s)
	self:_setup(serial, s)
	self:_signals(serial)
end

function registry:_setup(serial, s)
	if self.failed[serial] then
		return
	end
	local room, roles, forget = nil, {}, {}
	for _, d in pairs(self.devices) do
		if d.serial == serial and not d.stored.ended then
			if d.zone == registry.ROOM then
				room = d
			elseif registry.ROLES[d.role] then
				roles[d.zone] = d.role
				forget[d.zone] = d.role ~= "rest" and d.forget or nil
			end
		end
	end
	local sh = self.shadows[serial]
	if not room then
		if sh then
			sh:stop()
			self.shadows[serial] = nil
		end
		return
	end
	if not sh then
		sh = shadow.new({
			timer = self.o.timer, now = self.o.now, log = self.o.log,
			failed = function(err) self:_failed(serial, err) end,
			signals = function() self:_signals(serial) end,
			waits = self.waits,
			show = function(text)
				local id = self:follower(serial, registry.ROOM)
				if id then
					self.o.send(id, "AQARA_ENGINE", { key = serial .. "/" .. registry.ROOM, text = text })
				end
			end,
		})
		self.shadows[serial] = sh
	end
	if not room.engine then
		return sh:setup(nil, "Off")
	end
	sh:live(room.engine == "on")
	local at = place_of(room.at)
	if not at then
		return sh:setup(nil, "Sensor Position (cm) needs two numbers on the sensor's grid, such as -400, 0")
	end
	if not s then
		if not sh:running() then
			sh:setup(nil, "Waiting for the sensor")
		end
		return
	end
	local zones, unknown = {}, {}
	for zone, role in pairs(roles) do
		local squares = s.zones[zone] and s.squares and s.squares[zone]
		if squares and #squares > 0 then
			zones[zone] = { role = role, squares = squares, forget = forget[zone] }
		elseif s.zones[zone] then
			unknown[#unknown + 1] = zone -- drawn, but its map is missing or not understood
		end
	end
	table.sort(unknown)
	sh:setup({ at = at, zones = zones, unknown = unknown, marks = s.marks })
end


-- The sensor's counts, in the room and every zone, go through aqara/still.lua
-- once for each picture of it, whoever follows them.
function registry:_kept(s)
	-- What happened while it was away is not known: the sensor's count alone is true.
	if not s.available then
		self.still[s.serial] = nil
		return
	end
	local w = self:_still(s.serial)
	w:only(s.zones)
	local function one(place, v)
		w:count(place, v.people, self.o.now())
		if v.occupied == false then
			w:empty(place)
		end
	end
	for zone, v in pairs(s.zones) do
		one(zone, v)
	end
	if s.room then
		one(registry.ROOM, s.room)
	end
end

function registry:look(model, serial)
	local seen = {}
	for _, one in ipairs(serial and { serial } or model:sensors()) do
		seen[one] = model:sensor(one) or false
		if seen[one] then
			self:_reachable(seen[one]) -- also for a sensor without a device yet
			self:_kept(seen[one])
		end
	end
	for _, d in pairs(self.devices) do
		if (not serial or d.serial == serial) and not d.stored.ended then
			local s = seen[d.serial]
			if s == nil then
				s = false
			end
			local place = s and (d.zone == registry.ROOM and s.room or s.zones[d.zone]) or nil
			local here = s and s.available
			if here then
				d.since, d.why = nil, nil
			else
				self:_away(d, s and "sensor" or "missing")
			end
			if s and (d.model ~= s.product or d.firmware ~= s.firmware or (place and place.type and d.type ~= place.type)) then
				d.model, d.firmware, d.type = s.product, s.firmware, place and place.type or d.type
				d.configured, self.dirty = nil, true
			end
			-- Only a sensor that is there can say that one of its zones is not.
			-- One the server does not list may be paired again, or the address
			-- is wrong: it is out of reach, not gone.
			if not d.configured then
				d.configured = true
				self:_configure(d)
			end
			if here and place then
				local w = d.keep and self.still[d.serial]
				d.values = values(s, place, d.zone, w and w:kept(d.zone) or 0)
			end
			d.rules:view({ available = here or false, present = place ~= nil, occupied = place and place.occupied })
			local news = d.values and not same(d.values, d.said or {})
			if news or (d.owed and (here or d.stored.online == false)) then
				self:_tell(d, {})
			end
		elseif d.stored.ended and not d.configured then
			d.configured = true
			self:_tell(d, {})
		end
	end
	self:_flush()
	-- The engines last: what the sensor itself says has gone out by now (D14).
	for one, s in pairs(seen) do
		self:_guard(one, self._engine, self, one, s or nil)
	end
	if not serial then
		for one in pairs(self.shadows) do
			if seen[one] == nil then
				self:_guard(one, self._engine, self, one, nil) -- the server no longer lists its sensor
			end
		end
	end
end

-- Kept after the devices have been told: it takes time.
function registry:_flush()
	if self.dirty then
		self.dirty = false
		self:_save()
		local clocks = {}
		for serial, c in pairs(self.clocks) do
			clocks[serial] = { base = c.stored.base, starts = c.stored.starts }
		end
		self.o.save("clocks", clocks)
	end
end

-- Once a minute: without positions nobody is kept (section 5.9).
function registry:expire(model)
	for serial, w in pairs(self.still) do
		if w:expire(self.o.now()) then
			self:look(model, serial)
		end
	end
end

function registry:lost()
	self.still = {}
	for _, d in pairs(self.devices) do
		if not d.stored.ended then
			self:_away(d, "server")
			d.rules:link_lost()
		end
	end
end

function registry:doubt()
	for _, d in pairs(self.devices) do
		d.rules:doubt()
	end
end

function registry:sure()
	for _, d in pairs(self.devices) do
		d.rules:sure()
	end
	self:_flush()
end

function registry:follower(serial, zone)
	for _, d in pairs(self.devices) do
		if d.serial == serial and d.zone == zone and not d.stored.ended then
			return d.id
		end
	end
end

function registry:add(id, serial, zone)
	if self.devices[id] then
		self.devices[id].rules:stop()
	end
	self:_follow(id, { serial = serial, zone = zone })
	self:_save()
end

-- Its programming stays, and so do its settings. If it is not running now, its
-- next hello comes with the old key, and it is told again.
function registry:relink(id, serial, zone)
	local old = self.devices[id]
	old.rules:stop()
	local d = self:_follow(id, {
		serial = serial, zone = zone, delay = old.delay, keep = old.keep, engine = old.engine, at = old.at, role = old.role,
		forget = old.forget, settings = old.settings,
	})
	d.configured = true
	self:_configure(d, key(old))
	self:_save()
	self.failed[serial], self.failed[old.serial] = nil, nil
	self:_guard(old.serial, self._engine, self, old.serial, nil) -- the place it left
end

-- Devices that were deleted while the bridge was not running are still
-- listed: before adding, the ones that are bound no more are let go.
function registry:tidy()
	local bound = self.o.bound()
	for id, d in pairs(self.devices) do
		if not bound[id] then
			self.o.log.info("device %d is gone or unbound; its place is free", id)
			d.rules:stop()
			self.devices[id] = nil
			self.dirty = true
			self:_guard(d.serial, self._engine, self, d.serial, nil)
		end
	end
	self:_flush()
end

-- A device has started, was bound, or one of its settings was changed. One that
-- knows its place and is not listed (the bridge was deleted and added again)
-- is taken back when nobody else has the place.
function registry:hello(params)
	local id = num.within(params.device_id, 1)
	if not id then
		return
	end
	local d = self.devices[id]
	if not d then
		local serial, zone = tostring(params.key or ""):match("^(.+)/(%d+)$")
		zone = tonumber(zone)
		if not serial or self:follower(serial, zone) then
			self.o.send(id, "AQARA_FORGOTTEN", {})
			return
		end
		d = self:_follow(id, { serial = serial, zone = zone })
		self.dirty = true
	end
	local delay = num.within(params.delay, 0, registry.LONGEST_DELAY, 0)
	if delay ~= d.delay then
		d.delay, self.dirty = delay, true
	end
	local keep = params.keep == "1" or nil
	local engine = (params.engine == "shadow" or params.engine == "on") and params.engine or nil
	local at = tostring(params.at or ""):gsub("%s", "")
	at = at ~= "" and at or nil
	local role = registry.ROLES[params.role] and params.role or nil
	local forget = num.int(params.forget, 1, registry.LONGEST_FORGET)
	local wanted = self:wants(d.serial)
	if engine ~= d.engine or at ~= d.at or role ~= d.role or forget ~= d.forget then
		self.failed[d.serial] = nil -- a changed setting: an engine that an error stopped may try again
	end
	if keep ~= d.keep or engine ~= d.engine or at ~= d.at or role ~= d.role then
		d.keep, d.engine, d.at, d.role, self.dirty = keep, engine, at, role, true
	end
	if forget ~= d.forget then
		d.forget, self.dirty = forget, true
	end
	local settings = type(params.settings) == "string" and #params.settings <= registry.SETTINGS and params.settings or nil
	if settings ~= d.settings then
		d.settings, self.dirty = settings, true
	end
	if d.zone == registry.ROOM and self.shadows[d.serial] then
		self.shadows[d.serial]:again() -- it may have started anew: Engine State is said again
	end
	d.signal = nil -- and so are the engine's signals
	d.configured = true
	self:_configure(d, params.key)
	d.owed = true
	if d.stored.online == false and not d.stored.ended then
		self:_tell(d, {})
	end
	d.rules:again()
	self:_flush()
	self:_guard(d.serial, self._engine, self, d.serial, nil) -- Off is Off without a word from the server
	return true, wanted ~= self:wants(d.serial)
end

function registry:goodbye(id)
	local d = self.devices[num.within(id, 1, nil, 0)]
	if d then
		d.rules:stop()
		self.devices[d.id] = nil
		self:_save()
		self:_guard(d.serial, self._engine, self, d.serial, nil)
	end
end

-- How long it took from the server's message to Director's event.
function registry:told(params)
	local ms = num.within(params.ms, 0, 60000)
	if ms then
		local t = self.took
		t.count, t.last, t.longest = t.count + 1, ms, math.max(t.longest, ms)
	end
end

function registry:stop()
	for _, d in pairs(self.devices) do
		d.rules:stop()
	end
	for _, engine in pairs(self.shadows) do
		engine:stop()
	end
end

return registry
