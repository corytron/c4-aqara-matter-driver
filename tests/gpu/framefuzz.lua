-- Feeds the input that gpu_toolkit.framefuzz made (docs/simulation.md G2) to
-- the real aqara/frames.lua, client.lua, model.lua and presence.lua:
--   luajit tests/gpu/framefuzz.lua DIR PART
-- Run by tools/gpu/framefuzz.sh. Exit 1 when anything raises an error, reads
-- a stream differently when it is cut differently, differs from the GPU's own
-- reading, gives a value of a wrong type, or stays wrong afterwards.

package.path = "src/?.lua;src/aqara_matter/?.lua;tests/?.lua;" .. package.path
package.path = package.path .. ";" .. (os.getenv("LUA_EXTRA") or "")
local client = require("aqara.client")
local frames = require("aqara.frames")
local lab = require("helpers.link_lab")
local model = require("aqara.model")
local presence = require("aqara.presence")

local dir, part = arg[1], arg[2]
local MAX = 1000
local KIND = { [1] = "text", [2] = "binary", [8] = "close", [9] = "ping", [10] = "pong" }
local faults, counts = 0, { streams = 0, errors = 0, messages = 0, values = 0 }

local function fault(what, n, more)
	faults = faults + 1
	if faults <= 10 then
		print(string.format("part %s, %s %d: %s", part, what, n, tostring(more)))
	end
end

local function read(name)
	local f = assert(io.open(dir .. "/" .. name .. "." .. part, "rb"))
	local s = f:read("*a")
	f:close()
	return s
end

-- 1. Streams ---------------------------------------------------------------

local function parse(pieces)
	local r = frames.reader(MAX)
	r:feed(lab.UPGRADE)
	local got, failed = {}, nil
	for _, p in ipairs(pieces) do
		local list, err = r:feed(p)
		if not failed then
			for _, f in ipairs(list) do
				got[#got + 1] = f.kind .. ":" .. f.data
			end
		elseif #list > 0 then
			got[#got + 1] = "after an error"
		end
		failed = failed or err
	end
	return table.concat(got, "\0|"), failed, #got
end

local s, at = read("frames"), 1
local function u8()
	at = at + 1
	return s:byte(at - 1)
end
local function u16()
	at = at + 2
	return s:byte(at - 2) + s:byte(at - 1) * 256
end

while at <= #s do
	counts.streams = counts.streams + 1
	local n = u16()
	local bytes = s:sub(at, at + n - 1)
	at = at + n
	local sure, err, want = u8() == 1, u8() == 1, {}
	for m = 1, u8() do
		local kind, parts = KIND[u8()], {}
		for p = 1, u8() do
			local from, len = u16(), u16()
			parts[p] = bytes:sub(from + 1, from + len)
		end
		want[m] = kind .. ":" .. table.concat(parts)
	end
	local pieces, last = {}, 0
	for _ = 1, u8() do
		local cut = u16()
		pieces[#pieces + 1] = bytes:sub(last + 1, cut)
		last = cut
	end
	pieces[#pieces + 1] = bytes:sub(last + 1)

	local ok, got, failed, many = pcall(parse, { bytes })
	if not ok then
		fault("stream", counts.streams, got)
	else
		counts.messages = counts.messages + many
		counts.errors = counts.errors + (failed and 1 or 0)
		if sure and (got ~= table.concat(want, "\0|") or (failed ~= nil) ~= err) then
			fault("stream", counts.streams, "read differently from the reference: " .. tostring(failed))
		end
		local ways = { pieces }
		if counts.streams % 16 == 0 then
			ways[2] = {}
			for i = 1, n do
				ways[2][i] = bytes:sub(i, i)
			end
		end
		for _, way in ipairs(ways) do
			local ok2, got2, failed2 = pcall(parse, way)
			if not ok2 or got2 ~= got or failed2 ~= failed then
				fault("stream", counts.streams, "depends on how it is cut: " .. tostring(ok2 and failed2 or got2))
			end
		end
	end
end

-- 2. Values ----------------------------------------------------------------
-- Each row changes places in good messages. The messages go in by the front
-- door; afterwards a good snapshot must bring the truth back.

local HUGE = 1e308
local VALUES = {
	function() return {} end, function() return "" end, function() return "1" end, function() return "x\0\255" end,
	function() return true end, function() return false end, function() return 0 end, function() return 1 end,
	function() return -1 end, function() return 0.5 end, function() return 255 end, function() return 256 end,
	function() return 65535 end, function() return 2 ^ 31 end, function() return 2 ^ 64 end, function() return -HUGE end,
	function() return HUGE end, function() return { 1, 2, 3 } end, function() return { {}, { {} } } end,
	function() return { a = { b = {} } } end, function() return nil end, function() return "attribute_updated" end,
	function() return 1 / 0 end, function() return 0 / 0 end, function() return ("9"):rep(400) end,
}

local function messages()
	local node = lab.node({ occupied = true, room = 1 })
	local motion = { node_id = 1, endpoint_id = 3, cluster_id = model.ZONE_CLUSTER, event_id = 0, timestamp = 5,
		data = { state = 0 } }
	local position = { node_id = 1, endpoint_id = 1, cluster_id = model.LOCATION_CLUSTER, event_id = 0, timestamp = 5,
		data = { location = { { targetXCoordinate = 1, targetYCoordinate = 2, targetZoneId = 1 } } } }
	return {
		{ message_id = "1", result = { node } },
		{ event = "attribute_updated", data = { 1, "3/1030/0", 0 } },
		{ event = "attribute_updated", data = { 1, "0/29/3", { 1, 2, 3 } } },
		{ event = "node_updated", data = lab.node({ occupied = true }) },
		{ event = "node_event", data = motion },
		{ event = "node_event", data = position },
		{ event = "endpoint_removed", data = { node_id = 1, endpoint_id = 3 } },
		{ event = "endpoint_added", data = { node_id = 1, endpoint_id = 3 } },
		{ event = "node_added", data = lab.node({ id = 2, serial = "TEST-SERIAL-2" }) },
		{ event = "node_removed", data = { node_id = 2 } },
		{ event = "server_shutdown", data = {} },
	}
end

-- Every place in a message, in a fixed order.
local function places(t, out)
	local keys = {}
	for k in pairs(t) do
		keys[#keys + 1] = k
	end
	table.sort(keys, function(a, b)
		return tostring(a) < tostring(b)
	end)
	for _, k in ipairs(keys) do
		out[#out + 1] = { t, k }
		if type(t[k]) == "table" then
			places(t[k], out)
		end
	end
	return out
end

local current -- the message being "decoded": infinity and NaN have no JSON
local quiet = { info = function() end, warn = function() end }

local function check(what, v, ...)
	if v == nil then
		return
	end
	for _, t in ipairs({ ... }) do
		if type(v) == t and v == v then
			return
		end
	end
	error("a wrong value for " .. what .. ": " .. tostring(v))
end

local function whole(what, v)
	check(what, v, "number")
	if v and v % 1 ~= 0 then
		error("no whole number for " .. what)
	end
end

local function look(m)
	for _, serial in ipairs(m:sensors()) do
		check("serial", serial, "string")
		local sensor = m:sensor(serial)
		if type(sensor.available) ~= "boolean" then
			error("available is " .. type(sensor.available))
		end
		check("product", sensor.product, "string")
		check("firmware", sensor.firmware, "string")
		if sensor.room then
			check("activity", sensor.room.activity, "string")
			check("counting", sensor.room.counting, "boolean")
			whole("lux", sensor.room.lux)
			whole("mounting", sensor.room.mounting)
			whole("tilt", sensor.room.tilt)
		end
		for n, z in pairs(sensor.zones) do
			whole("zone", n)
			check("occupied", z.occupied, "boolean")
			whole("people", z.people)
			whole("type", z.type)
			check("waiting", z.waiting, "number")
		end
	end
end

local function values(row, base)
	local clock, m, zone, opens = lab.clock(), model.new(), nil, 0
	local stored, link = { occupied = true, online = true }
	local function see()
		look(m)
		local sensor = m:sensor("TEST-SERIAL-1")
		local z = sensor and sensor.zones[1]
		if sensor then
			zone:view({ available = sensor.available, present = z ~= nil, occupied = z and z.occupied })
		end
	end
	zone = presence.new({
		timer = clock.timer, stored = stored, empty_delay = function() return 0 end,
		contact = function(o) assert(type(o) == "boolean") end, online = function() end, ended = function() end,
	})
	link = client.new({
		host = "10.0.2.180", port = 5580, timer = clock.timer, log = quiet,
		net = { connect = function() opens = opens + 1 end, send = function() end, close = function() link:closed() end },
		json = { encode = function() return "{}" end, decode = function() return current end },
		on = {
			snapshot = function(nodes) m:reset(nodes) see() end,
			event = function(name, data)
				if name == "node_event" then
					local e, motion = model.motion(data)
					whole("endpoint", e)
					check("motion", motion, "string")
					for _, p in ipairs(model.positions(data) or {}) do
						whole("x", p.x)
						whole("y", p.y)
						whole("zone", p.zone)
					end
				end
				if m:event(name, data) then
					see()
				end
			end,
			lost = function() zone:link_lost() end, doubt = function() end, sure = function() end,
			refused = function() end,
		},
	})
	local function open()
		link:opened()
		current = lab.INFO
		link:received(lab.UPGRADE .. lab.frame(1, "x"))
	end
	zone:start()
	link:start()
	open()
	local list = messages()
	for c = 0, 3 do
		local a, b, v = row:byte(base + c * 3, base + c * 3 + 2)
		if c == 0 or a < 160 then
			local spots = places(list[a % #list + 1], {})
			if #spots > 0 then
				local spot = spots[b % #spots + 1]
				spot[1][spot[2]] = VALUES[v % #VALUES + 1]()
			end
		end
	end
	for _, message in ipairs(list) do
		current = message
		link:received(lab.frame(1, "x"))
		if link.state == "waiting" then
			return -- a refused answer: the connection is given up and tried again
		end
	end
	-- The truth again, on a new connection.
	link:closed()
	clock.to(clock.now + 100)
	assert(opens == 2, "no new connection")
	open()
	stored.ended = nil
	current = { message_id = tostring(link.last_id), result = { lab.node({ occupied = true, room = 1 }) } }
	link:received(lab.frame(1, "x"))
	assert(m:sensor("TEST-SERIAL-1").zones[1].occupied == true, "still wrong after a good answer")
	assert(stored.occupied == true and stored.online == true, "the device is still wrong after a good answer")
end

local v = read("values")
for i = 1, #v, 12 do
	counts.values = counts.values + 1
	local ok, err = pcall(values, v, i)
	if not ok then
		fault("row", counts.values, err)
	end
end

print(string.format("part %s: %d streams (%d messages, %d refused), %d rows of values, %d faults", part, counts.streams,
	counts.messages, counts.errors, counts.values, faults))
os.exit(faults == 0 and counts.streams > 0 and counts.values > 0 and 0 or 1)
