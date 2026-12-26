-- The connection to the Matter server: connecting, the opening messages,
-- pings, giving up and trying again, requests and their answers.
-- docs/design.md section 4.3; docs/edge-cases-matter-server.md M1 to M9.
-- The simulation linksim (docs/simulation.md G1) is the reference for every
-- time in here; tests/spec/link_spec.lua replays its histories.
--
-- Everything outside is handed in, so that the tests have their own clock
-- and network:
--
--   client.new({
--     host =, port =, path =,
--     net = { connect = f(), send = f(bytes), close = f() },
--     timer = f(ms, fn) -> { Cancel = },
--     json = { encode = f(t), decode = f(s) -> t or nil },
--     log = common.log,
--     on = {
--       snapshot = f(nodes, info),   the answer to start_listening
--       event = f(name, data),
--       lost = f(reason),            the connection is over
--       doubt = f(),                 silence: a ping is on its way
--       sure = f(),                  an answer after that
--       refused = f(reason),         a server the driver cannot use; it tries again
--     },
--   })
--
-- The owner calls :opened(), :received(bytes) and :closed(reason).

local frames = require("aqara.frames")

local client = {}
client.__index = client

client.CONNECT = 10000 -- from connecting to the server's first message
client.ANSWER = 30000 -- for start_listening
client.SILENCE = 40000 -- the server pings every 30 s
client.GIVE_UP = 15000 -- after our own ping
client.FIRST_RETRY = 100
client.LAST_RETRY = 15000
client.REQUEST = 30000

-- The schema this was written for, and the oldest it can read (M7).
client.SCHEMA = 15
client.OLDEST = 11

function client.new(o)
	return setmetatable({
		o = o, on = o.on, state = "stopped", retry = client.FIRST_RETRY, timers = {}, waiting = {}, last_id = 0,
		counts = { connects = 0, messages = 0, drops = 0 },
	}, client)
end

function client:_arm(name, ms, fn)
	self:_disarm(name)
	local mine
	mine = self.o.timer(ms, function()
		-- A timer that Director fires although it was cancelled does nothing.
		if self.timers[name] == mine then
			self.timers[name] = nil
			fn()
		end
	end)
	self.timers[name] = mine
end

function client:_disarm(name)
	local t = self.timers[name]
	self.timers[name] = nil
	if t then
		t:Cancel()
	end
end

function client:_quiet()
	for name in pairs(self.timers) do
		self:_disarm(name)
	end
	self.reader, self.in_doubt = nil, false
	local waiting = self.waiting
	self.waiting = {}
	for _, w in pairs(waiting) do
		if w.fn then
			w.fn(nil, "connection lost")
		end
	end
end

function client:start()
	if self.state == "stopped" then
		self.retry = client.FIRST_RETRY
		self:_connect()
	end
end

function client:stop()
	if self.state == "stopped" then
		return
	end
	local connected = self.state ~= "waiting"
	self.state = "stopped"
	self:_quiet()
	if connected then
		self.o.net.close()
	end
end

function client:_connect()
	self.state = "connecting"
	self.counts.connects = self.counts.connects + 1
	self.reader = frames.reader()
	self:_arm("connect", client.CONNECT, function()
		self:_drop("no answer")
	end)
	self.o.net.connect()
end

-- The end of a connection, whoever ended it.
function client:_over(reason)
	self.state = "waiting"
	self:_quiet()
	self.info = nil
	self.counts.drops = self.counts.drops + 1
	local ms = self.retry
	self.retry = math.min(ms * 2, client.LAST_RETRY)
	self:_arm("retry", ms, function()
		self:_connect()
	end)
	self.on.lost(reason)
end

function client:_drop(reason)
	self.o.log.info("connection given up: %s", reason)
	-- The state changes first: closing may report the end at once.
	local net = self.o.net
	self:_over(reason)
	net.close()
end

function client:opened()
	if self.state == "connecting" then
		self.o.net.send(frames.request(self.o.host, self.o.port, self.o.path or "/ws"))
	end
end

function client:closed(reason)
	if self.state ~= "stopped" and self.state ~= "waiting" then
		self:_over(reason or "closed by the server")
	end
end

function client:_heard()
	self:_disarm("give_up")
	self:_arm("silence", client.SILENCE, function()
		self.in_doubt = true
		self:_arm("give_up", client.GIVE_UP, function()
			self:_drop("silence")
		end)
		self.on.doubt()
		self.o.net.send(frames.encode("ping"))
	end)
end

function client:received(bytes)
	if not self.reader then
		return -- late bytes of a connection that is over
	end
	local reader = self.reader
	local list, err = reader:feed(bytes)
	for _, f in ipairs(list) do
		self:_frame(f)
		if self.reader ~= reader then
			return -- that message ended the connection
		end
	end
	if err then
		self:_refuse(err)
		return
	end
	if self.state == "asking" or self.state == "live" then
		self:_heard()
		if self.in_doubt then
			self.in_doubt = false
			self.on.sure()
		end
	end
end

function client:_refuse(reason)
	if self.state == "connecting" then
		self.on.refused(reason)
	end
	self:_drop(reason)
end

function client:_frame(f)
	if f.kind == "ping" then
		self.o.net.send(frames.encode("pong", f.data))
	elseif f.kind == "close" then
		self:_drop("the server said goodbye")
	elseif f.kind == "text" then
		self.counts.messages = self.counts.messages + 1
		local m = self.o.json.decode(f.data)
		if type(m) ~= "table" then
			self.o.log.warn("a message that is no JSON was ignored (%d bytes)", #f.data)
		elseif self.state == "connecting" then
			self:_server_info(m)
		else
			self:_message(m)
		end
	end
end

local function schema(v)
	return type(v) == "number" and v == v and v or nil
end

function client:_server_info(m)
	local has, least = schema(m.schema_version), schema(m.min_supported_schema_version)
	if not has or not least then
		return self:_refuse("not a Matter server")
	end
	if has < client.OLDEST then
		return self:_refuse(string.format("Matter server too old: schema %d, needs %d", has, client.OLDEST))
	end
	if least > client.SCHEMA then
		return self:_refuse(string.format("Matter server too new: it wants schema %d, the driver knows %d",
			least, client.SCHEMA))
	end
	self.info = { version = type(m.sdk_version) == "string" and m.sdk_version or "?", schema = has }
	self:_disarm("connect")
	self.state = "asking"
	self:request("start_listening", nil, function(result, err)
		if err == "connection lost" then
			return
		end
		if type(result) ~= "table" then
			return self:_drop("start_listening failed: " .. tostring(err))
		end
		self.state = "live"
		self.retry = client.FIRST_RETRY
		self.on.snapshot(result, self.info)
	end, client.ANSWER)
end

-- fn(result) or fn(nil, reason). Without an answer in time the connection
-- is given up when the driver depends on it, and fn is told otherwise.
function client:request(command, args, fn, ms)
	if self.state ~= "asking" and self.state ~= "live" then
		if fn then
			fn(nil, "not connected")
		end
		return
	end
	self.last_id = self.last_id + 1
	local id = tostring(self.last_id)
	self.waiting[id] = { fn = fn }
	self:_arm("request " .. id, ms or client.REQUEST, function()
		self.waiting[id] = nil
		if command == "start_listening" then
			self:_drop("no answer to start_listening")
		elseif fn then
			fn(nil, "no answer")
		end
	end)
	self.o.net.send(frames.encode("text", self.o.json.encode({ message_id = id, command = command, args = args })))
end

function client:_message(m)
	if type(m.event) == "string" then
		-- Before the answer to start_listening nothing is known to compare
		-- an event with, and the answer will hold what it says.
		if self.state == "live" then
			self.on.event(m.event, m.data)
		end
		return
	end
	local id = type(m.message_id) == "string" and m.message_id or nil
	local w = id and self.waiting[id]
	if not w then
		return
	end
	self.waiting[id] = nil
	self:_disarm("request " .. id)
	if w.fn then
		if m.error_code ~= nil then
			w.fn(nil, type(m.details) == "string" and m.details or "error " .. tostring(m.error_code))
		else
			w.fn(m.result)
		end
	end
end

return client
