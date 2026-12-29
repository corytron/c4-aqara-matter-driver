-- The actions Add Sensor, Add One Zone and Re-link Device: what can be picked,
-- and making the devices one after the other. docs/design.md D5, section 4.2.
--
--   local a = adding.new({
--     model =, registry =, log =, timer =,
--     live = f() -> bool,
--     rooms = f() -> { [room_id] = name },
--     names = f() -> { [device_id] = name },             the presence devices of the project
--     create = f(room_id, name, cb(device_id or nil)),   C4:AddDevice
--     bind = f(device_id),
--     look = f(),                                        the new device is told its state
--     ask = f(),                                         optional: positions are asked for at once
--     result = f(text),                                  Last Action
--   })
--   a:sensor_list()  a:zone_list()  a:room_list()        lists for Composer: { text =, value = }
--   a:device_list()
--   a:add_sensor(params)  a:add_zone(params)             { Sensor or Zone =, Room = } as picked
--   a:relink(params)                                     { Device =, Zone = }

local registry = require("aqara.registry")

local adding = {}
adding.__index = adding

-- For each device. Composer may never call back; then the next click may try again.
adding.PATIENCE = 60000

function adding.new(o)
	return setmetatable({ o = o }, adding)
end

-- Composer reads a list's text up to a comma.
local function row(text, value)
	return { text = (text:gsub(",", " ")), value = value }
end

local function plural(n, word)
	return string.format("%d %s%s", n, word, n == 1 and "" or "s")
end

local function zones_of(s)
	local out = {}
	for zone in pairs(s.zones) do
		out[#out + 1] = zone
	end
	table.sort(out)
	return out
end

local function zone_name(zone, type)
	return registry.TYPES[type] or "Zone " .. zone
end

-- The device's name in Composer. The owner renames it as they like.
local function device_name(zone, type)
	return zone == registry.ROOM and "Presence" or zone_name(zone, type) .. " Presence"
end

local function sensor_name(s)
	return string.format("%s (%s)", s.product, s.serial:sub(-4))
end

function adding:_sensors()
	local out = {}
	for _, serial in ipairs(self.o.live() and self.o.model:sensors() or {}) do
		out[#out + 1] = self.o.model:sensor(serial)
	end
	return out
end

function adding:sensor_list()
	local out = {}
	for _, s in ipairs(self:_sensors()) do
		out[#out + 1] = row(string.format("%s: room and %s", sensor_name(s), plural(#zones_of(s), "zone")), s.serial)
	end
	return #out > 0 and out or { row("No sensor: see Status", "") }
end

function adding:zone_list()
	local out = {}
	for _, s in ipairs(self:_sensors()) do
		out[#out + 1] = row(sensor_name(s) .. ": whole room", s.serial .. "/0")
		for _, zone in ipairs(zones_of(s)) do
			local name = zone_name(zone, s.zones[zone].type)
			out[#out + 1] = row(string.format("%s: %s", sensor_name(s), name == "Zone " .. zone and name
				or string.format("Zone %d - %s", zone, name)), s.serial .. "/" .. zone)
		end
	end
	return #out > 0 and out or { row("No sensor: see Status", "") }
end

function adding:room_list()
	local out = {}
	for id, name in pairs(self.o.rooms()) do
		out[#out + 1] = row(name, tostring(id))
	end
	table.sort(out, function(a, b)
		if a.text ~= b.text then
			return a.text < b.text
		end
		return a.value < b.value
	end)
	return #out > 0 and out or { row("No room found", "") }
end

function adding:device_list()
	local out, names = {}, self.o.names()
	for id, d in pairs(self.o.registry.devices) do
		if names[id] then
			out[#out + 1] = row(names[id] .. (d.stored.ended == "deleted" and " (its zone was deleted)" or ""), tostring(id))
		end
	end
	table.sort(out, function(a, b) return a.text < b.text or a.text == b.text and a.value < b.value end)
	return #out > 0 and out or { row("No device yet: use Add Sensor", "") }
end

function adding:_room(params)
	local id = tonumber(params.Room)
	local name = id and self.o.rooms()[id]
	if not name then
		self.o.result("Nothing added: pick a room")
	end
	return name and id, name
end

function adding:add_sensor(params)
	local s = self.o.live() and self.o.model:sensor(tostring(params.Sensor))
	if not s then
		return self.o.result("Nothing added: pick a sensor that is connected")
	end
	local places = {}
	if s.room then
		places[1] = registry.ROOM
	end
	for _, zone in ipairs(zones_of(s)) do
		places[#places + 1] = zone
	end
	self:_add(s, places, params)
end

-- The sensor and the number of the place that was picked, when it is there.
function adding:_place(params)
	local serial, zone = tostring(params.Zone):match("^(.+)/(%d+)$")
	zone = tonumber(zone)
	local s = self.o.live() and serial and self.o.model:sensor(serial)
	if s and (zone == registry.ROOM and s.room or s.zones[zone]) then
		return s, zone
	end
end

function adding:relink(params)
	local id, names = tonumber(params.Device), self.o.names()
	local d = id and self.o.registry.devices[id]
	if not d or not names[id] then
		return self.o.result("Nothing linked: pick a device")
	end
	local s, zone = self:_place(params)
	if not s then
		return self.o.result("Nothing linked: pick a zone that is connected")
	end
	if (d.zone == registry.ROOM) ~= (zone == registry.ROOM) then
		return self.o.result("Nothing linked: a room's device follows a room, a zone's device a zone")
	end
	self.o.registry:tidy()
	local other = self.o.registry:follower(s.serial, zone)
	if other == id then
		return self.o.result("Nothing to do: " .. names[id] .. " follows it already")
	elseif other then
		return self.o.result("Nothing linked: " .. (names[other] or "another device") .. " follows it already")
	elseif not self.o.registry.devices[id] then
		return self.o.result("Nothing linked: " .. names[id] .. " is not connected to this driver")
	end
	self.o.registry:relink(id, s.serial, zone)
	self.o.look()
	if self.o.ask then
		self.o.ask() -- its settings may need the positions of a sensor that was not asked so far
	end
	self.o.result(string.format("%s follows %s now", names[id],
		zone == registry.ROOM and "the whole room" or zone_name(zone, s.zones[zone].type)))
end

function adding:add_zone(params)
	local s, zone = self:_place(params)
	if not s then
		return self.o.result("Nothing added: pick a zone that is connected")
	end
	self:_add(s, { zone }, params)
end

function adding:_add(s, places, params)
	local room, room_name = self:_room(params)
	if not room then
		return
	end
	if self.busy then
		return self.o.result("Still adding devices: try again in a minute")
	end
	self.o.registry:tidy()
	local todo, there = {}, 0
	for _, zone in ipairs(places) do
		if self.o.registry:follower(s.serial, zone) then
			there = there + 1
		else
			todo[#todo + 1] = { zone = zone, type = zone ~= registry.ROOM and s.zones[zone].type or nil }
		end
	end
	if #todo == 0 then
		return self.o.result(#places == 1 and "Nothing added: it has a device already"
			or "Nothing added: the room and every zone have a device already")
	end
	local run = { serial = s.serial, todo = todo, room = room, room_name = room_name, there = there, names = {} }
	self.busy = run
	self:_next(run)
end

function adding:_wait(run)
	if run.timer then
		run.timer:Cancel()
	end
	run.timer = self.o.timer(adding.PATIENCE, function()
		if self.busy == run then
			self.busy = nil
			self.o.result("Composer did not answer; " .. plural(#run.names, "device") .. " added")
		end
	end)
end

function adding:_next(run)
	local place = table.remove(run.todo, 1)
	if not place then
		return self:_done(run, string.format("Added to %s: %s%s", run.room_name, table.concat(run.names, ", "),
			run.there > 0 and "; " .. run.there .. " had a device already" or ""))
	end
	local name = device_name(place.zone, place.type)
	self:_wait(run)
	self.o.create(run.room, name, function(id)
		id = tonumber(id)
		if not id or id <= 0 then
			return self:_done(run, "Not added: " .. name .. ". Is aqara_presence.c4z installed in Composer?")
		end
		-- Listed first: the device may ask as soon as it is bound.
		self.o.registry:add(id, run.serial, place.zone)
		self.o.bind(id)
		self.o.look()
		run.names[#run.names + 1] = name
		self.o.log.info("device %d made for place %d", id, place.zone)
		if self.busy == run then
			self:_next(run)
		end
	end)
end

function adding:_done(run, text)
	run.timer:Cancel()
	self.busy = nil
	self.o.result(text)
end

function adding:stop()
	if self.busy then
		self.busy.timer:Cancel()
		self.busy = nil
	end
end

return adding
