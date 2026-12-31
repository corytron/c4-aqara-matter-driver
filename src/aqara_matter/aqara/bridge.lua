-- The bridge driver's work: it keeps the connection to the Matter server and
-- the picture of its sensors, and puts both into words for Composer.
-- The devices are aqara/registry.lua's. docs/design.md section 4.
--
--   local b = bridge.new({
--     net =, timer =, json =, log =    as aqara/client.lua takes them
--     now = f() -> ms,
--     clock = f() -> "14:02",
--     registry =,                      aqara/registry.lua: told about the connection and the sensors
--     show = f(row, text),             a property of driver.xml; called only when the text changes
--   })
--   b:connect(host, port)              host "" or nil: no address, no connection
--   b:stop()
--   b:opened()  b:received(bytes)  b:closed(reason)
--   b:ask()                            a device wants positions, or wants them no more: asked for at once
--   b:diagnostics()                    lines without names, serial numbers or addresses
--   bridge.parse(text)                 what the owner typed -> host, port or nil

local client = require("aqara.client")
local model = require("aqara.model")

local bridge = {}
bridge.__index = bridge

-- How long something is wrong before Composer says so.
bridge.PATIENCE = 60000

-- Positions are asked for this long, and again before that ends (section 5.6).
bridge.POSITIONS, bridge.ASK = 120, 60000

function bridge.new(o)
	return setmetatable({ o = o, model = model.new(), shown = {}, issues = {}, back = {}, reading = {},
		marking = {} }, bridge)
end

-- "10.0.2.180", "server.example:5581" and a pasted "ws://10.0.2.180:5580/ws"
-- are all understood.
function bridge.parse(text)
	local s = tostring(text or ""):match("^%s*(.-)%s*$"):gsub("^%a+://", ""):gsub("/.*$", "")
	local inside, port = s:match("^%[([%x:.]+)%]:?(%d*)$")
	if inside then
		return inside, tonumber(port)
	end
	local host, digits = s:match("^([^:]+):(%d+)$")
	if host then
		return host, tonumber(digits)
	end
	return s, nil
end

local function count(n, word)
	return string.format("%d %s%s", n, word, n == 1 and "" or "s")
end

function bridge:connect(host, port)
	self:stop()
	if not host or host == "" then
		self:refresh()
		return
	end
	self.host = host
	self.down_since, self.down_clock = self.o.now(), self.o.clock()
	self.client = client.new({
		host = host, port = port, net = self.o.net, timer = self.o.timer, json = self.o.json, log = self.o.log,
		on = {
			snapshot = function(nodes, info) self:_snapshot(nodes, info) end,
			event = function(name, data) self:_event(name, data) end,
			lost = function(reason) self:_lost(reason) end,
			doubt = function()
				self.o.log.debug("silence: a ping was sent")
				self.o.registry:doubt()
			end,
			sure = function()
				self.o.log.debug("the server answered")
				self.o.registry:sure()
			end,
			refused = function(reason) self.refused = reason end,
		},
	})
	-- An end of the last connection that is not reported yet is waited for.
	self.client.closing = self.closing or false
	self.client:start()
	self:refresh()
end

function bridge:stop()
	if self.client then
		self.client:stop()
		self.closing = self.client.closing
	end
	if self.look then
		self.look:Cancel()
		self.look = nil
	end
	if self.live then
		self.o.registry:lost()
	end
	self:_quiet()
	self.client, self.host, self.refused, self.was_live, self.live = nil, nil, nil, false, false
	self.model:reset({})
	self.issues, self.back, self.version = {}, {}, nil
end

function bridge:opened()
	if self.client then
		self.client:opened()
	end
end

function bridge:closed(reason)
	self.closing = false
	if self.client then
		self.client:closed(reason)
	end
end

function bridge:received(bytes)
	if not self.client then
		return
	end
	local start = self.o.now()
	self.o.registry.at = start -- the devices measure from here (section 5.7)
	self.client:received(bytes)
	self.o.registry.at = nil
	self.longest = math.max(self.longest or 0, self.o.now() - start)
end

function bridge:_snapshot(nodes, info)
	self.live, self.was_live, self.refused = true, true, nil
	self.live_since = self.o.now()
	if self.down_since then
		self.outage = self.live_since - self.down_since
		self.o.log.info("connected after %.1f s", self.outage / 1000)
	end
	self.down_since = nil
	self.version = string.format("%s (schema %d)", info.version:match("(%d+%.%d+[%w.%-]*)") or info.version, info.schema)
	self.model:reset(nodes)
	self.o.registry:listed(self.model)
	self.back = {}
	self:_sensors()
	for _, serial in ipairs(self.model:sensors()) do
		self:_zones(serial)
		self:_marks(serial)
	end
	self:_ask()
end

-- The server's copy of a sensor's zone list can be days old: a zone drawn
-- later was missing from it (Z9, M24). So the list is read from the sensor
-- itself, one read at a time for each sensor. Reading only (D3).
function bridge:_zones(serial)
	local node, path = self.model:zone_list(serial)
	if not node or self.reading[serial] or not self.model:sensor(serial).available then
		return
	end
	self.reading[serial] = true
	self.client:request("read_attribute", { node_id = node, attribute_path = path }, function(result, reason)
		self.reading[serial] = nil
		local list = type(result) == "table" and result[path]
		if type(list) ~= "table" then
			self.o.log.info("no zone list from the sensor: %s", reason or "the answer has none")
			return
		end
		local now = self.model:zones_read(node, list)
		if now then
			self.o.registry:look(self.model, now)
		end
	end)
end

-- The squares marked as entry and exit (P14) are read from the sensor as well:
-- it reports a change of them, but whether each one is not known.
function bridge:_marks(serial)
	local node, path = self.model:marks_map(serial)
	if not node or self.marking[serial] or not self.model:sensor(serial).available then
		return
	end
	self.marking[serial] = true
	self.client:request("read_attribute", { node_id = node, attribute_path = path }, function(result, reason)
		self.marking[serial] = nil
		local now = self.model:marks_read(node, type(result) == "table" and result[path])
		if now then
			self.o.registry:look(self.model, now)
		else
			self.o.log.info("no map of the entrances from the sensor: %s", reason or "the answer has none")
		end
	end)
end

function bridge:_quiet()
	if self.asking then
		self.asking:Cancel()
		self.asking = nil
	end
end

function bridge:ask()
	if self.live then
		self:_ask()
	end
end

-- The sensors with a device that keeps still people, or whose presence engine
-- runs, send positions while they are asked to. A request that fails is made
-- again with the next round.
function bridge:_ask()
	self:_quiet()
	self.asking = self.o.timer(bridge.ASK, function()
		self.asking = nil
		self.o.registry:expire(self.model)
		self:_ask()
	end)
	for _, serial in ipairs(self.model:sensors()) do
		local s = self.model:sensor(serial)
		if s.unlisted then
			self:_zones(serial) -- a zone that is offered and not in the list: read it again
		end
		if s.available and s.room and self.o.registry:wants(serial) then
			self.asked = (self.asked or 0) + 1
			self.client:request("device_command", {
				node_id = s.node, endpoint_id = s.room.endpoint, cluster_id = model.LOCATION_CLUSTER,
				command_name = "subscribeLocationData", payload = { timeout = bridge.POSITIONS },
			}, function(_, reason)
				if reason then
					self.refusals = (self.refusals or 0) + 1
					self.o.log.info("no positions: %s", reason)
				end
			end)
		end
	end
end

function bridge:_event(name, data)
	if name == "node_event" then
		return self.o.registry:event(self.model, data)
	end
	local serial, all = self.model:event(name, data)
	if serial then
		self.o.registry:look(self.model, serial) -- first: this is what counts
		self.o.registry:uptime(serial, name == "attribute_updated" and self.model.uptime(data) or nil)
	end
	if serial and all then
		self:_sensors()
		self:_zones(serial) -- its endpoints or its zone list changed: the list is read again
		self:_marks(serial)
	end
end

-- How long a sensor takes to be there again after the server has answered:
-- the 60 s of D8 depend on it.
function bridge:_sensors()
	for _, serial in ipairs(self.model:sensors()) do
		if self.back[serial] == nil and self.model:sensor(serial).available then
			self.back[serial] = self.o.now() - self.live_since
			self.o.log.info("a sensor is available %.1f s after the server's answer", self.back[serial] / 1000)
		end
	end
	self:refresh()
end

function bridge:_lost(reason)
	self.o.log.info("not connected: %s", tostring(reason))
	if tostring(reason):find("^a message larger") then
		self.refused = reason
	elseif reason ~= self.refused then
		self.refused = nil -- what answered wrongly before does not answer now
	end
	self:_quiet()
	if self.live then
		self.live = false
		self.o.registry:lost()
		self.down_since, self.down_clock = self.o.now(), self.o.clock()
	end
	self:refresh()
end

function bridge:_show(row, text)
	if self.shown[row] ~= text then
		self.shown[row] = text
		self.o.show(row, text)
	end
end

-- What is wrong now: key -> text; %s is the time it was first seen.
function bridge:_wrong()
	local wrong, sensors = {}, self.model:sensors()
	local away = 0
	for _, serial in ipairs(sensors) do
		local s = self.model:sensor(serial)
		local name = #sensors == 1 and "Sensor" or "Sensor " .. serial:sub(-4)
		if not s.available then
			away = away + 1
			wrong["away " .. serial] = name .. " offline since %s"
		else
			for zone in pairs(s.drawn) do
				if not s.zones[zone] then
					wrong["hidden " .. serial .. " " .. zone] = name .. ": zone " .. zone
						.. " is drawn in the app, but the server does not offer it"
				end
			end
		end
	end
	if away > 1 and away == #sensors then
		wrong.all = "All sensors are offline since %s although the server answers:"
			.. " check the server's way into the Thread network"
	end
	return wrong
end

function bridge:_attention()
	if self.was_live and not self.live then
		return self.shown["Attention"] or "" -- nothing new is known; Status says why
	end
	local now, wrong, lines, soonest, all = self.o.now(), self:_wrong(), {}, nil, nil
	for key in pairs(self.issues) do
		if not wrong[key] then
			self.issues[key] = nil
		end
	end
	for key, text in pairs(wrong) do
		local i = self.issues[key]
		if not i then
			i = { since = now, clock = self.o.clock() }
			self.issues[key] = i
		end
		local left = i.since + bridge.PATIENCE - now
		if left <= 0 then
			lines[#lines + 1] = (text:gsub("%%s", i.clock))
			all = key == "all" and lines[#lines] or all
		elseif not soonest or left < soonest then
			soonest = left
		end
	end
	table.sort(lines)
	return all or table.concat(lines, "; "), soonest
end

function bridge:_status()
	if not self.host then
		return "Enter the Matter server's address"
	end
	if self.live then
		local n = #self.model:sensors()
		return "Connected; " .. (n == 0 and "no Aqara presence sensor" or count(n, "sensor"))
	end
	local left = self.down_since + bridge.PATIENCE - self.o.now()
	if self.refused and (not self.was_live or left <= 0) then
		if self.refused:find("^Matter server too") then
			return self.refused
		elseif self.refused:find("^a message larger") then
			return "The Matter server sent more than the driver can take"
		end
		return "Not a Matter server at that address"
	end
	if left <= 0 then
		return "Matter server not answering since " .. self.down_clock
	end
	-- A restart of the server is over in seconds and not worth a word.
	return self.was_live and self.shown["Status"] or "Connecting", left
end

function bridge:refresh()
	local status, wait = self:_status()
	self:_show("Status", status)
	self:_show("Server Version", self.version or "")
	if self.live or not self.was_live then
		local sensors, zones = self.model:sensors(), 0
		for _, serial in ipairs(sensors) do
			for _ in pairs(self.model:sensor(serial).zones) do
				zones = zones + 1
			end
		end
		self:_show("Sensors", self.live and count(#sensors, "sensor") .. ", " .. count(zones, "zone") or "")
	end
	local attention, soonest = self:_attention()
	self:_show("Attention", attention)
	if self.look then
		self.look:Cancel()
		self.look = nil
	end
	wait = math.min(wait or math.huge, soonest or math.huge)
	if wait < math.huge then
		self.look = self.o.timer(wait, function()
			self.look = nil
			self:refresh()
		end)
	end
end

local function word(v)
	if v == nil then
		return "?"
	elseif v == true then
		return "yes"
	elseif v == false then
		return "no"
	end
	return tostring(v)
end

function bridge:diagnostics()
	local out = { "Status: " .. (self.shown["Status"] or "?") }
	local function add(...)
		out[#out + 1] = string.format(...)
	end
	local c = self.client
	if not c then
		return out
	end
	add("Server: %s; connection: %s", self.version or "?", c.state)
	add("Connects %d, ended %d, messages %d, longest piece of work %d ms, last outage %.1f s", c.counts.connects,
		c.counts.drops, c.counts.messages, self.longest or 0, (self.outage or 0) / 1000)
	local took = self.o.registry.took
	add("From message to event: %d told, last %s ms, longest %d ms; old events left out: %d",
		took.count, word(took.last), took.longest, took.old)
	add("Positions: asked %d times, refused %d, readings %d", self.asked or 0, self.refusals or 0, took.readings)
	for i, serial in ipairs(self.model:sensors()) do
		local s = self.model:sensor(serial)
		add("Sensor %d: %s, firmware %s, available %s, back %s ms after the server's answer", i, s.product, s.firmware,
			word(s.available), word(self.back[serial]))
		local r = s.room
		if r then
			local w = self.o.registry.still[serial]
			add("  lying still and kept in the count: %d", w and w:kept(0) or 0)
			local engine = self.o.registry:engine(serial)
			for _, line in ipairs(engine and engine:lines() or {}) do
				add("  %s", line)
			end
			add("  room: occupied %s, people %s, activity %s, light %s lx, absence time %s s, mounting %s, tilt %s",
				word(r.occupied), word(r.people), word(r.activity), word(r.lux), word(r.waiting), word(r.mounting),
				word(r.tilt))
		end
		local zones = {}
		for n in pairs(s.zones) do
			zones[#zones + 1] = n
		end
		table.sort(zones)
		for _, n in ipairs(zones) do
			local z = s.zones[n]
			add("  zone %d: endpoint %d, type %s, occupied %s, people %s", n, z.endpoint, word(z.type), word(z.occupied),
				word(z.people))
		end
	end
	return out
end

return bridge
