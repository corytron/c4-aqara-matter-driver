-- Aqara Matter driver: the bridge between a Matter server and the presence
-- devices (docs/design.md section 4). This file holds what only a driver can
-- do: properties, the action, Director's entry points. The connection and the
-- texts are aqara/bridge.lua's.
--
-- Ported from corytron/c4-appletv-companion@9aaa899
-- src/appletv_companion/driver.lua, that project's skeleton. What both
-- drivers share is common/driver.lua's; the DriverWorks entry points go
-- through common/dispatch.lua. The dev loop, dev builds only, starts last in
-- late init, and hands the presence devices their code too.

local base = require("common.driver").new("Aqara Matter")
local since = require("common.driver").clock
local dispatch = require("common.dispatch")
local log = require("common.log")
local num = require("common.num")
local adding = require("aqara.adding")
local bridge = require("aqara.bridge")
local net = require("aqara.net")
local registry = require("aqara.registry")

local devloop, prop = base.devloop, base.prop
local late_init_done = false

-- The Matter server --------------------------------------------------------

-- C4:JsonDecode says of itself both that it raises and that it answers nil
-- for text that is no JSON; either is nil here.
local json = {
	encode = function(value) return C4:JsonEncode(value) end,
	decode = function(text)
		local ok, value = pcall(C4.JsonDecode, C4, text)
		return ok and value or nil
	end,
}

local function clock()
	return since(os.time())
end

local function now() return C4:GetTime() end

local function timer(ms, fn)
	return C4:SetTimer(ms, function() fn() end)
end

-- The presence devices ------------------------------------------------------

local BINDING, CLASS = 1, "AQARA_MATTER" -- the provider of driver.xml
local DEVICE = "aqara_presence.c4z"

-- Every parameter is text; what is nil is left out.
local function send(id, command, params)
	local out = {}
	for k, v in pairs(params) do
		out[k] = tostring(v)
	end
	C4:SendToDevice(id, command, out, false, log.enabled("debug"))
end

-- The devices bound here, { [device_id] = true }. Director answers nil for
-- none, and now and then for no reason [hardware 2026-10-25, the Hue
-- project]: then every presence device of the project counts, so that none is
-- taken for deleted.
local function bound()
	local raw = C4:GetBoundConsumerDevices(C4:GetDeviceID(), BINDING)
	if type(raw) ~= "table" then
		raw = C4:GetDevices({ C4iNames = DEVICE })
	end
	local out = {}
	for id in pairs(type(raw) == "table" and raw or {}) do
		out[tonumber(id) or id] = true
	end
	return out
end

local devices -- aqara/registry.lua: made at late init, from what is stored
local clicks -- aqara/adding.lua
local server -- aqara/bridge.lua

local function told(command, fn)
	dispatch.commands[command] = function(params)
		if late_init_done then
			fn(params)
		end
	end
end
told("AQARA_HELLO", function(params)
	local known, positions = devices:hello(params)
	if known and server.live then
		devices:look(server.model) -- one that was taken back, or whose Empty Delay is shorter now
		if positions then
			server:ask() -- Keep Still People or the presence engine was switched
		end
	end
end)
told("AQARA_GOODBYE", function(params) devices:goodbye(params.device_id) end)
told("AQARA_TOLD", function(params) devices:told(params) end)

-- The Matter server's connection --------------------------------------------

local wire = net.new(log, {
	opened = function() server:opened() end,
	received = function(bytes) server:received(bytes) end,
	closed = function(reason) server:closed(reason) end,
})

local function make_server()
	devices = registry.new({
		timer = timer, clock = os.time, now = now, log = log, send = send, bound = bound,
		load = function(name) return C4:PersistGetValue(name) end,
		save = function(name, value) C4:PersistSetValue(name, value) end,
	})
	devices:start() -- no engine runs yet: the devices hear that its signals are off (D27)
	server = bridge.new({
		net = {
			connect = function() wire:connect() end,
			send = function(bytes) wire:send(bytes) end,
			close = function() wire:close() end,
		},
		timer = timer, json = json, log = log, clock = clock, show = prop, now = now, registry = devices,
	})
	clicks = adding.new({
		model = server.model, registry = devices, log = log, timer = timer,
		live = function() return server.live end,
		look = function() devices:look(server.model) end,
		ask = function() server:ask() end,
		rooms = function()
			local out, raw = {}, C4:GetDevicesByC4iName("roomdevice.c4i")
			for id, name in pairs(type(raw) == "table" and raw or {}) do
				out[tonumber(id) or id] = tostring(name)
			end
			return out
		end,
		names = function()
			local out, raw = {}, C4:GetDevices({ C4iNames = DEVICE })
			for id, d in pairs(type(raw) == "table" and raw or {}) do
				out[tonumber(id) or id] = string.format("%s: %s", d.roomName or "?", d.deviceName or id)
			end
			return out
		end,
		create = function(room, name, cb) C4:AddDevice(DEVICE, room, name, cb) end,
		bind = function(id) C4:Bind(C4:GetDeviceID(), BINDING, id, BINDING, CLASS) end,
		result = function(text)
			log.always("%s", text)
			prop("Last Action", text .. " (" .. clock() .. ")")
		end,
	})
end

-- Composer's pick lists of the three actions (driver.xml, CUSTOM_SELECT).
function SensorList() return clicks:sensor_list() end
function ZoneList() return clicks:zone_list() end
function DeviceList() return clicks:device_list() end
function RoomList() return clicks:room_list() end

dispatch.commands["Add_Sensor"] = function(params) clicks:add_sensor(params) end
dispatch.commands["Add_One_Zone"] = function(params) clicks:add_zone(params) end
dispatch.actions["Re-link_Device"] = function(params) clicks:relink(params) end

local current -- "host port" of the connection that runs or is tried

local function connect()
	if not late_init_done then
		return
	end
	local host, typed = bridge.parse(Properties["Server Address"])
	local port = num.within(typed, 1, 65535) or num.within(Properties["Server Port"], 1, 65535, 5580)
	local wanted = host .. " " .. port
	if wanted ~= current then
		current = wanted
		-- The old connection is closed under its own port, before the new address.
		server:stop()
		wire:address(host, port)
		server:connect(host, port)
	end
end

dispatch.properties["Server_Address"] = connect
dispatch.properties["Server_Port"] = connect

dispatch.actions["Log_Diagnostics"] = function()
	log.always("diagnostics, build %s", base.version())
	for _, line in ipairs(server:diagnostics()) do
		log.always("%s", line)
	end
	prop("Last Action", "Diagnostics written to the Lua output at " .. clock())
end

-- An error in here must not end what Director called us for: it is logged,
-- and the connection's own timers bring the driver back.
function OnConnectionStatusChanged(binding, port, status)
	base.guarded("OnConnectionStatusChanged", wire.status, wire, binding, port, status)
end

function ReceivedFromNetwork(binding, port, data)
	base.guarded("ReceivedFromNetwork", wire.data, wire, binding, port, data)
end

-- Dev loop -------------------------------------------------------------------

local function trimmed(value)
	return tostring(value or ""):match("^%s*(.-)%s*$")
end

-- Dev Server (a development-only row of driver.xml): host:port of tools/devserver.py;
-- empty stops the loop. A value set before late init (the replay of the
-- properties) waits for late init, which starts the loop last. A release
-- build registers no handler: it has neither the row nor the module.
local devcmds
if devloop then
	devloop.TREES = { "aqara_presence" }
	dispatch.commands["DEV_LOG"] = function(params)
		print(tostring(params.source) .. " " .. tostring(params.line))
	end
	-- What only a signed command of the dev loop reaches (docs/dev-loop.md).
	devcmds = base.dev_module("aqara.devcmds")
	if devcmds then
		devcmds = devcmds.new({
			log = log, send = send, devices = function() return late_init_done and devices or nil end,
			load = function(name) return C4:PersistGetValue(name) end,
			save = function(name, value) C4:PersistSetValue(name, value) end,
		})
	end
	devloop.set_signed_commands(devcmds and devcmds.commands)
	dispatch.properties["Dev_Server"] = function(value)
		local host = trimmed(value)
		if host == "" then
			devloop.stop()
		elseif late_init_done then
			log.always("dev loop: starting against %s", host)
			devloop.start(host)
		end
	end
end

-- Lifecycle ----------------------------------------------------------------

dispatch.install(_G)

function OnDriverInit()
	base.init()
end

function OnDriverLateInit()
	base.late_init()
	make_server()
	late_init_done = true
	if devcmds then
		base.guarded("devcmds", devcmds.start) -- before the first engine starts
	end
	current = nil
	connect()
	-- Dev builds: the dev loop starts last, so a reload pushed through it
	-- sees a fully initialised driver.
	if devloop then
		local host = trimmed(Properties["Dev Server"])
		if host ~= "" then
			devloop.start(host)
		end
	end
end

-- The dev loop keeps running: its reload calls this before it loads the new
-- code, and its state outlives the reload; Director kills every timer of a
-- driver that is really destroyed [verified: API
-- 22_miscellaneous/_24-OnDriverDestroyed.md].
function OnDriverDestroyed()
	base.destroyed()
	late_init_done = false
	if server then
		clicks:stop()
		server:stop()
		devices:stop()
	end
end
