-- From the server's nodes to sensors, zones and their values. Pure.
-- docs/design.md D6, section 5; docs/edge-cases-fp400.md.
--
--   m = model.new()
--   m:reset(nodes)                the answer to start_listening
--   serial, all = m:event(name, data)
--       serial: the sensor whose values may have changed; all: or its zones, or its being there
--   m:serial(node_id)             whose event it is, or nil
--   m:sensors()                   the serial numbers, sorted
--   m:sensor(serial)              { serial, node, available, starts, product, firmware,
--                                   room = {}, zones = { [n] = {} },
--                                 drawn = {}, endpoints = {},
--                                   squares = { [n] = { { column, row }, ... } },   of the zone's map (P9)
--                                   marks = { { column, row }, ... } or nil }       marked as entry and exit (P14)
--   model.motion(data)            serial's event: endpoint, name, stamp; nil when it is another
--   model.uptime(data)            an attribute_updated: the seconds the sensor has been running, else nil
--   model.positions(data)         { { x =, y =, zone =, id =, person =, reason =, dyn =, mms = }, ... }, nearest
--                                 first; reason: the digit that says why it is about to go (F19); dyn and
--                                 mms: its radar points, moving and nearly still (P8)
--   model.stamp(data)             the sensor's own time for an event, ms since it started; nil when it gives none
--
-- What the server sends is checked before use: an empty value arrives as an
-- empty table (C24), a wrong type counts as no value, nothing raises.

local model = {}
model.__index = model

local AQARA = 4447 -- 0x115F
local OCCUPANCY, LIGHT = 1030, 1024
local SETTINGS, ZONE, LOCATION = 291503114, 291503115, 291503116 -- 0x115FFC0A to 0C

model.ZONE_CLUSTER, model.LOCATION_CLUSTER = ZONE, LOCATION

local MOTION = {
	[0] = "Entered", [1] = "Left", [2] = "Entered From Left", [3] = "Left To Right", [4] = "Entered From Right",
	[5] = "Left To Left", [6] = "Approached", [7] = "Moved Away",
}

local function number(v)
	return type(v) == "number" and v == v and v > -1e300 and v < 1e300 and v or nil
end

local function whole(v)
	v = number(v)
	return v and v % 1 == 0 and v or nil
end

local function text(v)
	return type(v) == "string" and v ~= "" and v or nil
end

local SIXTY_FOUR = {}
for i = 1, 64 do
	SIXTY_FOUR[("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"):byte(i)] = i - 1
end

-- The squares of a zone from its map (P9): base64 of 20 rows of 16 bits, the
-- high byte first; row r is Y from 50 r, bit b is X from -400 + 50 b. Anything
-- else is no map: nil.
local function decode(map)
	local bytes, bits, held = {}, 0, 0
	for i = 1, #map do
		local v = SIXTY_FOUR[map:byte(i)]
		if v then
			bits, held = bits * 64 + v, held + 6
			if held >= 8 then
				held = held - 8
				local byte = math.floor(bits / 2 ^ held)
				bytes[#bytes + 1], bits = byte, bits - byte * 2 ^ held
			end
		elseif map:sub(i, i) ~= "=" then
			return nil
		end
	end
	if #bytes ~= 40 then
		return nil
	end
	local out = {}
	for row = 0, 19 do
		local word = bytes[2 * row + 1] * 256 + bytes[2 * row + 2]
		for bit = 0, 15 do
			if word % 2 == 1 then
				out[#out + 1] = { bit, row }
			end
			word = math.floor(word / 2)
		end
	end
	return out
end

-- The same map gives the same table every time: a sensor is looked at with
-- every change, and whoever compares two looks can tell an unchanged zone at
-- once. Nobody writes to these tables.
local read, held = {}, 0
local function squares(map)
	if type(map) ~= "string" then
		return nil
	end
	local out = read[map]
	if out == nil then
		if held >= 64 then
			read, held = {}, 0
		end
		out = decode(map) or false
		read[map], held = out, held + 1
	end
	return out or nil
end

function model.new()
	return setmetatable({ nodes = {}, serials = {} }, model)
end

function model:reset(nodes)
	self.nodes, self.serials = {}, {}
	for _, n in pairs(type(nodes) == "table" and nodes or {}) do
		self:_node(n)
	end
end

-- Returns the serial number of an Aqara sensor with presence, else nil.
function model:_node(n)
	if type(n) ~= "table" then
		return nil
	end
	local id, a = whole(n.node_id), n.attributes
	if not id then
		return nil
	end
	-- News about a known sensor without its values: only whether it can be reached.
	if type(a) ~= "table" and self.nodes[id] then
		self.nodes[id].available = n.available == true
		self:_choose(self.nodes[id].serial)
		return self.nodes[id].serial
	end
	local before = self.nodes[id]
	self:_forget(id)
	if type(a) ~= "table" or a["0/40/2"] ~= AQARA then
		return nil
	end
	local serial, ends = text(a["0/40/15"]) or text(a["0/40/18"]), {}
	for path in pairs(a) do
		local e = type(path) == "string" and path:match("^(%d+)/" .. OCCUPANCY .. "/0$")
		if e then
			ends[#ends + 1] = tonumber(e)
		end
	end
	if not serial or #ends == 0 then
		return nil
	end
	-- The server's news holds its own copy of the zone list, which can be old:
	-- the one read from the sensor stays (Z9). So does the map of the marks.
	self.nodes[id] = {
		serial = serial, available = n.available == true, a = a,
		zones = before and before.serial == serial and before.zones or nil,
		marks = before and before.serial == serial and before.marks or nil,
	}
	self:_choose(serial)
	return serial
end

-- Two nodes with one serial number: a sensor paired again whose old entry is
-- still there. The one that can be reached counts, then the newer.
function model:_choose(serial)
	local best
	for id, n in pairs(self.nodes) do
		if n.serial == serial then
			local b = best and self.nodes[best]
			if not b or (n.available and not b.available) or (n.available == b.available and id > best) then
				best = id
			end
		end
	end
	self.serials[serial] = best
end

function model:_forget(id)
	local n = self.nodes[id]
	if n then
		self.nodes[id] = nil
		self:_choose(n.serial)
		return n.serial
	end
end

function model:serial(node_id)
	local n = whole(node_id) and self.nodes[node_id]
	return n and self.serials[n.serial] == node_id and n.serial or nil
end

function model:event(name, data)
	if type(data) ~= "table" then
		-- The number alone, as some servers send it.
		if name == "node_removed" and whole(data) then
			return self:_forget(data), true
		end
		return nil
	end
	if name == "attribute_updated" then
		local n, path = self.nodes[data[1]], data[2]
		if not n or type(path) ~= "string" then
			return nil
		end
		n.a[path] = data[3]
		if path:find("^%d+/" .. SETTINGS .. "/16$") then
			n.zones = nil -- newer than what a read gave (Z9)
		elseif path:find("^%d+/" .. SETTINGS .. "/18$") then
			n.marks = nil
		end
		return n.serial, path == "0/29/3" or path == "1/" .. SETTINGS .. "/16"
	elseif name == "node_updated" or name == "node_added" then
		local before = whole(data.node_id) and self.nodes[data.node_id]
		local serial = self:_node(data)
		return serial or (before and before.serial), true
	elseif name == "node_removed" then
		return whole(data.node_id) and self:_forget(data.node_id), true
	elseif name == "endpoint_removed" then
		local n, e = self.nodes[data.node_id], whole(data.endpoint_id)
		if not n or not e then
			return nil
		end
		local gone, prefix = {}, string.format("%d/", e)
		for path in pairs(n.a) do
			if type(path) == "string" and path:sub(1, #prefix) == prefix then
				gone[#gone + 1] = path
			end
		end
		for _, path in ipairs(gone) do
			n.a[path] = nil
		end
		return n.serial, true
	end
	return nil
end

function model:sensors()
	local out = {}
	for serial in pairs(self.serials) do
		out[#out + 1] = serial
	end
	table.sort(out)
	return out
end

local function occupied(v)
	v = whole(v)
	if not v or v < 0 then
		return nil
	end
	return v % 2 == 1
end

local function people(v)
	v = whole(v)
	return v and v >= 0 and v <= 255 and v or nil
end

-- Matter's light level is logarithmic; 0 is "too dark to measure".
local function lux(v)
	v = whole(v)
	if not v or v < 0 or v > 65534 then
		return nil
	end
	return v == 0 and 0 or math.floor(10 ^ ((v - 1) / 10000) + 0.5)
end

local ACTIVITY = { [0] = "Unknown", [1] = "Moving", [2] = "Still" }

-- Which endpoints are listed, when the list is there.
local function listed(a)
	local l = a["0/29/3"]
	if type(l) ~= "table" or next(l) == nil then
		return nil
	end
	local out = {}
	for _, e in pairs(l) do
		if whole(e) then
			out[e] = true
		end
	end
	return out
end

function model:sensor(serial)
	local id = self.serials[serial]
	if not id then
		return nil
	end
	local n = self.nodes[id]
	local a, there = n.a, listed(n.a)
	local out = {
		serial = serial, node = id, available = n.available, zones = {}, drawn = {}, endpoints = {}, squares = {},
		starts = whole(a["0/51/1"]), product = text(a["0/40/3"]) or "?", firmware = text(a["0/40/10"]) or "?",
	}
	local room
	for path, value in pairs(a) do
		local e = type(path) == "string" and path:match("^(%d+)/" .. OCCUPANCY .. "/0$")
		e = e and tonumber(e)
		if e and (not there or there[e]) then
			local at = string.format("%d/", e)
			local zone = whole(a[at .. ZONE .. "/1"])
			local v = {
				endpoint = e, occupied = occupied(value), people = people(a[at .. ZONE .. "/2"]),
				waiting = number(a[at .. OCCUPANCY .. "/3"]),
			}
			if zone then
				-- Two endpoints for one zone: the newer (higher) one counts.
				if not out.zones[zone] or out.zones[zone].endpoint < e then
					out.zones[zone] = v
				end
			elseif not room or e < room.endpoint then
				room = v
			end
		end
	end
	if room then
		local at = string.format("%d/", room.endpoint)
		room.activity = ACTIVITY[a[at .. LOCATION .. "/7"]]
		room.counting = a[at .. SETTINGS .. "/35"] ~= false
		room.mounting, room.tilt = whole(a[at .. SETTINGS .. "/7"]), whole(a[at .. SETTINGS .. "/8"])
		for path, value in pairs(a) do
			if type(path) == "string" and path:find("^%d+/" .. LIGHT .. "/0$") then
				room.lux = lux(value)
			end
		end
		-- The zones the sensor says were drawn, with their types, whether or
		-- not they are offered as endpoints (Z3).
		local list = n.zones or a[at .. SETTINGS .. "/16"]
		for _, z in pairs(type(list) == "table" and list or {}) do
			local number_of = type(z) == "table" and whole(z["0"])
			if number_of then
				out.drawn[number_of] = whole(z["1"]) or 0
				out.squares[number_of] = squares(z["2"])
			end
		end
		out.marks = squares(n.marks or a[at .. SETTINGS .. "/18"])
		out.room = room
	end
	for zone, v in pairs(out.zones) do
		v.type = out.drawn[zone]
		out.endpoints[v.endpoint] = zone
		if v.type == nil then
			out.unlisted = true -- offered, but not in the zone list (Z9)
		end
	end
	return out
end

-- Where a sensor's zone list is read from the sensor itself (Z9): the node and
-- the path of the list, or nil for a sensor without a room.
function model:zone_list(serial)
	local s = self:sensor(serial)
	if not s or not s.room then
		return nil
	end
	return s.node, string.format("%d/%d/16", s.room.endpoint, SETTINGS)
end

-- The zone list as the sensor gave it to a read. It counts until the server
-- reports a change of the list. Returns the sensor's serial number.
function model:zones_read(node_id, list)
	local n = whole(node_id) and self.nodes[node_id]
	if not n or type(list) ~= "table" then
		return nil
	end
	n.zones = list
	return self:serial(node_id)
end

-- The same for the squares marked as entry and exit (P14): where their map is
-- read, and what the sensor answered.
function model:marks_map(serial)
	local s = self:sensor(serial)
	if not s or not s.room then
		return nil
	end
	return s.node, string.format("%d/%d/18", s.room.endpoint, SETTINGS)
end

function model:marks_read(node_id, map)
	local n = whole(node_id) and self.nodes[node_id]
	if not n or not squares(map) then
		return nil
	end
	n.marks = map
	return self:serial(node_id)
end

local function event_data(d, cluster)
	if type(d) ~= "table" or d.cluster_id ~= cluster or d.event_id ~= 0 or type(d.data) ~= "table" then
		return nil
	end
	return d.data
end

function model.motion(d)
	local data = event_data(d, ZONE)
	local name = data and MOTION[data.state]
	if not name or not whole(d.endpoint_id) then
		return nil
	end
	-- Type 0 counts from the sensor's start; any other kind is no stamp to us.
	return d.endpoint_id, name, d.timestamp_type == 0 and number(d.timestamp) or nil
end

function model.uptime(d)
	return type(d) == "table" and d[2] == "0/51/2" and whole(d[3]) or nil
end

-- The sensor's own time for an event, in ms since it started (type 0); a
-- stamp of any other kind is none to us.
function model.stamp(d)
	return type(d) == "table" and d.timestamp_type == 0 and whole(d.timestamp) or nil
end

function model.positions(d)
	local data = event_data(d, LOCATION)
	if not data or type(data.location) ~= "table" then
		return nil
	end
	local out = {}
	for _, p in pairs(data.location) do
		local x = type(p) == "table" and whole(p.targetXCoordinate)
		local y = type(p) == "table" and whole(p.targetYCoordinate)
		if x and y then
			local state = whole(p.trackingState)
			out[#out + 1] = {
				x = x, y = y, zone = whole(p.targetZoneId), id = whole(p.targetID),
				person = p.targetType == 0 or nil, reason = state and math.floor(state / 100) % 10,
				dyn = whole(p.dynPnts), mms = whole(p.mmsPnts),
			}
		end
	end
	table.sort(out, function(p, q)
		local a, b = p.x * p.x + p.y * p.y, q.x * q.x + q.y * q.y
		if a ~= b then
			return a < b
		end
		return p.x < q.x
	end)
	return out
end

return model
