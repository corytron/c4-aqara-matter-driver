-- The real client.lua, model.lua and presence.lua on a real Matter server,
-- outside Control4: a plain socket and the machine's clock instead of
-- Director. It only listens; it changes nothing on the server.
--   luajit tests/live/link_live.lua HOST PORT SECONDS [virtual]
-- Prints each thing the driver would tell Control4 with the time of day.
-- `virtual`: the sensor is the lab's virtual one, which has neither Aqara's
-- vendor number nor its zone numbers: both are put in as the messages arrive.
-- Needs luasocket and dkjson (LUA_EXTRA: more places to look for modules).

package.path = "src/?.lua;src/aqara_matter/?.lua;tests/?.lua;" .. (os.getenv("LUA_EXTRA") or "") .. ";" .. package.path
package.cpath = (os.getenv("LUA_CEXTRA") or "") .. ";" .. package.cpath
local socket = require("socket")
local client = require("aqara.client")
local lab = require("helpers.link_lab")
local model = require("aqara.model")
local presence = require("aqara.presence")

local host, port, seconds, virtual = arg[1], tonumber(arg[2]), tonumber(arg[3]), arg[4] == "virtual"

local function now()
	return socket.gettime() * 1000
end

local function say(...)
	local t = socket.gettime()
	io.write(os.date("!%H:%M:%S", math.floor(t)), string.format(".%03d ", (t % 1) * 1000), string.format(...), "\n")
	io.flush()
end

local timers = {}
local function timer(ms, fn)
	local t = { at = now() + ms, fn = fn }
	function t:Cancel()
		timers[t] = nil
	end
	timers[t] = true
	return t
end

local link
local tcp, connecting, busiest, received = nil, false, 0, 0
local net = {}
function net.connect()
	tcp = socket.tcp()
	tcp:settimeout(0)
	tcp:connect(host, port)
	connecting = true
end
function net.close()
	if tcp then
		tcp:close()
		tcp = nil
		link:closed()
	end
end
function net.send(bytes)
	if tcp then
		tcp:send(bytes)
	end
end

local function dress(node)
	local a = type(node) == "table" and node.attributes
	if type(a) ~= "table" then
		return
	end
	a["0/40/2"] = 4447
	for path in pairs(a) do
		local e = path:match("^(%d+)/1030/0$")
		if e and tonumber(e) > 2 then
			a[e .. "/291503115/1"] = tonumber(e) - 2
		end
	end
end

local function decode(s)
	local m = lab.decode(s)
	if virtual and type(m) == "table" then
		for _, node in ipairs(type(m.result) == "table" and m.result or {}) do
			dress(node)
		end
		dress(m.data)
	end
	return m
end

local m, devices = model.new(), {}

local function device(name)
	if not devices[name] then
		devices[name] = presence.new({
			timer = timer, stored = {}, empty_delay = function() return 0 end,
			contact = function(o, same) say("%s %s%s", name, o and "OCCUPIED" or "empty", same and " (no event)" or "") end,
			online = function(on) say("%s %s", name, on and "online" or "OFFLINE") end,
			ended = function(why) say("%s given up: %s", name, why) end,
		})
		devices[name]:start()
	end
	return devices[name]
end

local function look()
	for i, serial in ipairs(m:sensors()) do
		local s = m:sensor(serial)
		local room = "sensor " .. i .. " room"
		if s.room then
			device(room):view({ available = s.available, present = true, occupied = s.room.occupied })
		end
		for n in pairs(s.zones) do
			device("sensor " .. i .. " zone " .. n)
		end
		for name, d in pairs(devices) do
			local n = tonumber(name:match("^sensor " .. i .. " zone (%d+)$"))
			if n then
				local z = s.zones[n]
				d:view({ available = s.available, present = z ~= nil, occupied = z and z.occupied })
			end
		end
	end
end

local function every(name)
	return function()
		for _, d in pairs(devices) do
			d[name](d)
		end
	end
end

link = client.new({
	host = host, port = port, net = net, timer = timer, log = { info = function() end, warn = say },
	json = { encode = lab.encode, decode = decode },
	on = {
		snapshot = function(nodes, info)
			say("connected: schema %d, %d nodes", info.schema, #nodes)
			m:reset(nodes)
			look()
		end,
		event = function(name, data)
			if name == "node_event" then
				local _, motion = model.motion(data)
				local at = model.positions(data)
				if motion then
					say("motion: %s", motion)
				elseif at and at[1] then
					say("%d positions, nearest %d, %d", #at, at[1].x, at[1].y)
				end
			end
			if m:event(name, data) then
				look()
			end
		end,
		lost = function(reason) say("connection lost: %s", reason) every("link_lost")() end,
		doubt = function() say("silence: ping sent") every("doubt")() end,
		sure = function() say("answered") every("sure")() end,
		refused = function(reason) say("refused: %s", reason) end,
	},
})

link:start()
local stop = now() + seconds * 1000
while now() < stop do
	if tcp then
		local r, w = socket.select({ tcp }, connecting and { tcp } or nil, 0.005)
		if connecting and (#w > 0 or #r > 0) then
			connecting = false
			if tcp:getpeername() then
				link:opened()
			else
				tcp:close()
				tcp = nil
				link:closed("refused")
			end
		elseif #r > 0 then
			local all, err, some = tcp:receive(65536)
			local bytes = all or some
			if bytes and #bytes > 0 then
				local start = os.clock()
				link:received(bytes)
				received, busiest = received + #bytes, math.max(busiest, os.clock() - start)
			end
			if err == "closed" and tcp then
				tcp:close()
				tcp = nil
				link:closed()
			end
		end
	else
		socket.sleep(0.005)
	end
	for t in pairs(timers) do
		if t.at <= now() then
			timers[t] = nil
			t.fn()
			break
		end
	end
end
say("done: %d connects, %d messages, %d bytes, longest single piece of work %.1f ms",
	link.counts.connects, link.counts.messages, received, busiest * 1000)
