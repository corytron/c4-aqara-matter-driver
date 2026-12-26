-- WebSocket (RFC 6455) as the driver needs it: the opening request and its
-- answer, and frames both ways. Pure: no Control4 calls, no timers, no log.
-- docs/design.md section 4.3; docs/edge-cases-matter-server.md M4, M6, M9.
--
--   request = frames.request(host, port, path)
--   reader = frames.reader(max)      max: the largest message in bytes
--   list, err = reader:feed(bytes)   list: {kind=, data=} in order; err ends the connection
--   bytes = frames.encode(kind, data)
--
-- Kinds: "open" (the server accepted), "text", "binary", "ping", "pong",
-- "close". A reader that has answered with an error answers with it for ever.

local frames = {}

local char, byte, floor = string.char, string.byte, math.floor

frames.MAX = 8 * 1024 * 1024
-- An HTTP answer longer than this is not a WebSocket server's.
local MAX_HEAD = 16 * 1024

local OPCODE = { text = 1, binary = 2, close = 8, ping = 9, pong = 10 }
local KIND = { [1] = "text", [2] = "binary", [8] = "close", [9] = "ping", [10] = "pong" }

-- XOR of two half bytes; whole bytes are put together from it. (LuaJIT has
-- the bit library, the Lua 5.1 of the tests has not, and what the driver
-- sends is short.)
local XOR = {}
for a = 0, 15 do
	XOR[a] = {}
	for b = 0, 15 do
		local x, y, r, bit = a, b, 0, 1
		for _ = 1, 4 do
			if x % 2 ~= y % 2 then
				r = r + bit
			end
			x, y, bit = floor(x / 2), floor(y / 2), bit * 2
		end
		XOR[a][b] = r
	end
end

local function xor(a, b)
	return XOR[floor(a / 16)][floor(b / 16)] * 16 + XOR[a % 16][b % 16]
end

local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

-- 16 random bytes in base64, as Sec-WebSocket-Key wants them: 21 free
-- characters, one of four for the last two bits, two for the padding.
local function random_key()
	local out = {}
	for i = 1, 21 do
		local n = math.random(1, 64)
		out[i] = B64:sub(n, n)
	end
	local last = math.random(0, 3) * 16 + 1
	return table.concat(out) .. B64:sub(last, last) .. "=="
end

function frames.request(host, port, path)
	host = tostring(host)
	if host:find(":", 1, true) and host:sub(1, 1) ~= "[" then
		host = "[" .. host .. "]" -- an IPv6 address
	end
	return table.concat({
		"GET " .. path .. " HTTP/1.1",
		"Host: " .. host .. ":" .. tostring(port),
		"Upgrade: websocket",
		"Connection: Upgrade",
		"Sec-WebSocket-Key: " .. random_key(),
		"Sec-WebSocket-Version: 13",
		"", "",
	}, "\r\n")
end

function frames.encode(kind, data)
	data = data or ""
	local n = #data
	local head
	if n < 126 then
		head = char(128 + OPCODE[kind], 128 + n)
	elseif n < 65536 then
		head = char(128 + OPCODE[kind], 128 + 126, floor(n / 256), n % 256)
	else
		error("message too long to send: " .. n)
	end
	local mask = { math.random(0, 255), math.random(0, 255), math.random(0, 255), math.random(0, 255) }
	local out = {}
	for i = 1, n do
		out[i] = char(xor(byte(data, i), mask[(i - 1) % 4 + 1]))
	end
	return head .. char(mask[1], mask[2], mask[3], mask[4]) .. table.concat(out)
end

local Reader = {}
Reader.__index = Reader

function frames.reader(max)
	return setmetatable({
		max = max or frames.MAX,
		parts = {}, -- what has arrived and is not used yet
		have = 0, -- its length
		need = 1, -- nothing can be done with less
		open = false,
	}, Reader)
end

-- One frame at the start of `s` from position `at`: kind, final, data, next
-- position; or nil and how many bytes are needed; or nil, nil and an error.
local function frame(s, at, max)
	local left = #s - at + 1
	if left < 2 then
		return nil, 2
	end
	local b1, b2 = byte(s, at, at + 1)
	local final, opcode = b1 >= 128, b1 % 16
	if b1 % 128 >= 16 then
		return nil, nil, "a frame with reserved bits"
	end
	if opcode ~= 0 and not KIND[opcode] then
		return nil, nil, "an unknown kind of frame"
	end
	if b2 >= 128 then
		return nil, nil, "a masked frame from the server"
	end
	local n, head = b2, 2
	if opcode >= 8 and (n > 125 or not final) then
		return nil, nil, "a control frame that is too long or in parts"
	end
	if n == 126 then
		if left < 4 then
			return nil, 4
		end
		local h, l = byte(s, at + 2, at + 3)
		n, head = h * 256 + l, 4
	elseif n == 127 then
		if left < 10 then
			return nil, 10
		end
		n, head = 0, 10
		for i = 2, 9 do
			n = n * 256 + byte(s, at + i) -- exact up to 2^53, far above any max
		end
	end
	if n > max then
		return nil, nil, "a message larger than " .. max .. " bytes"
	end
	if left < head + n then
		return nil, head + n
	end
	return opcode, final, s:sub(at + head, at + head + n - 1), at + head + n
end

-- The answer to the opening request: next position, or nil (more is
-- needed), or nil and an error.
local function answer(s)
	local _, stop = s:find("\r\n\r\n", 1, true)
	if (stop or #s) > MAX_HEAD then
		return nil, "no WebSocket answer"
	end
	-- Something that is not HTTP is known by its first bytes.
	if s:sub(1, 5) ~= ("HTTP/"):sub(1, #s) then
		return nil, "no HTTP answer"
	end
	if not stop then
		return nil
	end
	local head = s:sub(1, stop):lower()
	local status = head:match("^http/%d%.%d (%d%d%d)")
	if status ~= "101" then
		return nil, "HTTP status " .. (status or "?")
	end
	if not head:find("\r\nupgrade:%s*websocket%s*\r\n") then
		return nil, "an answer that is no WebSocket"
	end
	return stop + 1
end

function Reader:_fail(list, err)
	self.failed, self.parts, self.have = err, {}, 0
	return list, err
end

function Reader:feed(bytes)
	local list = {}
	if self.failed then
		return list, self.failed
	end
	self.parts[#self.parts + 1] = bytes
	self.have = self.have + #bytes
	-- A long message arrives in many pieces: they are joined once, when all
	-- of it is there.
	if self.have < self.need then
		return list
	end
	local s = #self.parts == 1 and self.parts[1] or table.concat(self.parts)
	local at = 1
	self.need = 1
	if not self.open then
		local next_at, err = answer(s)
		if err then
			return self:_fail(list, err)
		end
		if not next_at then
			self.parts, self.need = { s }, #s + 1
			return list
		end
		self.open, at = true, next_at
		list[1] = { kind = "open" }
	end
	while at <= #s do
		local opcode, final, data, next_at = frame(s, at, self.max)
		if not opcode then
			if data then
				return self:_fail(list, data)
			end
			self.need = final -- how many bytes this frame takes
			break
		end
		at = next_at
		if opcode >= 8 then
			list[#list + 1] = { kind = KIND[opcode], data = data }
		elseif (opcode == 0) ~= (self.message ~= nil) then
			return self:_fail(list, "a message out of order")
		else
			if opcode ~= 0 then
				self.message, self.size = { kind = KIND[opcode] }, 0
			end
			local m = self.message
			m[#m + 1], self.size = data, self.size + #data
			if self.size > self.max then
				return self:_fail(list, "a message larger than " .. self.max .. " bytes")
			end
			if final then
				list[#list + 1] = { kind = m.kind, data = table.concat(m) }
				self.message = nil
			end
		end
	end
	local rest = at == 1 and s or s:sub(at)
	self.parts, self.have = { rest }, #rest
	return list
end

return frames
