-- A Matter server and a clock for the tests of aqara/client.lua, model.lua
-- and presence.lua: real WebSocket bytes, time in milliseconds that moves
-- only when a test says so. No Control4 in it.

local json = require("dkjson")

local lab = {}

function lab.decode(s)
	local v = json.decode(s, 1, {}) -- null as an empty table, as Director does it (C24)
	return v
end

lab.encode = json.encode

-- An unmasked frame, as a server sends it.
function lab.frame(opcode, data, final)
	local n, head = #data
	if n < 126 then
		head = string.char(n)
	elseif n < 65536 then
		head = string.char(126, math.floor(n / 256), n % 256)
	else
		head = string.char(127, 0, 0, 0, 0, math.floor(n / 16777216) % 256, math.floor(n / 65536) % 256,
			math.floor(n / 256) % 256, n % 256)
	end
	return string.char((final == false and 0 or 128) + opcode) .. head .. data
end

function lab.text(t)
	return lab.frame(1, json.encode(t))
end

lab.UPGRADE = "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
	.. "Sec-WebSocket-Accept: TEST-KEY-NOT-REAL\r\n\r\n"

lab.INFO = {
	fabric_id = 1, schema_version = 15, min_supported_schema_version = 11, sdk_version = "matter-server/1.6.2",
}

function lab.clock()
	local c = { now = 0, timers = {}, made = 0 }
	function c.timer(ms, fn)
		c.made = c.made + 1
		local t = { at = c.now + ms, n = c.made, fn = fn }
		function t:Cancel()
			c.timers[t] = nil
		end
		c.timers[t] = true
		return t
	end
	function c.to(ms)
		while true do
			local first
			for t in pairs(c.timers) do
				if t.at <= ms and (not first or t.at < first.at or (t.at == first.at and t.n < first.n)) then
					first = t
				end
			end
			if not first then
				break
			end
			c.timers[first], c.now = nil, first.at
			first.fn()
		end
		c.now = ms
	end
	function c.count()
		local n = 0
		for _ in pairs(c.timers) do
			n = n + 1
		end
		return n
	end
	return c
end

-- What the client sent: opcode and data without its mask.
function lab.unmask(bytes)
	local b1, b2 = bytes:byte(1, 2)
	local n, at = b2 - 128, 3
	if n == 126 then
		n, at = bytes:byte(3) * 256 + bytes:byte(4), 5
	end
	local out = {}
	for i = 1, n do
		local a, b, r, bit = bytes:byte(at + 3 + i), bytes:byte(at + (i - 1) % 4), 0, 1
		for _ = 1, 8 do
			if a % 2 ~= b % 2 then
				r = r + bit
			end
			a, b, bit = math.floor(a / 2), math.floor(b / 2), bit * 2
		end
		out[i] = string.char(r)
	end
	assert(#bytes == at + 3 + n, "a frame with a wrong length")
	return b1 - 128, table.concat(out)
end

-- A zone's map as the sensor tells it (edge case P9): base64 of 20 rows of 16
-- bits, the high byte first; squares are { column, row }.
function lab.zone_map(squares)
	local rows = {}
	for _, q in ipairs(squares) do
		rows[q[2]] = (rows[q[2]] or 0) + 2 ^ q[1]
	end
	local bytes = {}
	for row = 0, 19 do
		local word = rows[row] or 0
		bytes[#bytes + 1], bytes[#bytes + 2] = math.floor(word / 256), word % 256
	end
	local abc, out = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/", {}
	for i = 1, #bytes, 3 do
		local a, b, c = bytes[i], bytes[i + 1], bytes[i + 2]
		local n = a * 65536 + (b or 0) * 256 + (c or 0)
		local four = {}
		for k = 3, 0, -1 do
			local v = math.floor(n / 64 ^ k) % 64
			four[#four + 1] = abc:sub(v + 1, v + 1)
		end
		out[#out + 1] = four[1] .. four[2] .. (b and four[3] or "=") .. (c and four[4] or "=")
	end
	return table.concat(out)
end

-- An FP400 as the server lists it: a room and one zone.
function lab.node(o)
	local a = {
		["0/40/2"] = 4447, ["0/40/3"] = "Spatial Multi-Sensor FP400", ["0/40/10"] = "1.2.0.6",
		["0/40/15"] = o.serial or "TEST-SERIAL-1", ["0/51/1"] = o.starts or 2, ["0/29/3"] = { 1, 2 },
		["1/1030/0"] = o.room or 0, ["1/1030/3"] = 10, ["1/291503115/2"] = o.people or 0,
		["1/291503114/2"] = 1, ["1/291503114/7"] = 1, ["1/291503114/8"] = 0, ["1/291503114/35"] = o.counting ~= false,
		["1/291503116/7"] = 1, ["2/1024/0"] = 20001,
		["1/291503114/16"] = {},
	}
	if o.zone ~= false then
		a["0/29/3"] = { 1, 2, 3 }
		a["3/1030/0"] = o.occupied and 1 or 0
		a["3/291503115/1"], a["3/291503115/2"] = 1, o.occupied and 1 or 0
		a["1/291503114/16"] = { { ["0"] = 1, ["1"] = 4, ["2"] = "", ["3"] = 0 } }
	end
	return { node_id = o.id or 1, available = o.available ~= false, attributes = a }
end

return lab
