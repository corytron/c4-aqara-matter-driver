-- Aqara Matter driver: the bridge between a Matter server and the presence
-- devices (docs/design.md section 4). This file holds what only a driver can
-- do: properties, the action, Director's entry points. The connection and the
-- texts are aqara/bridge.lua's.
--
-- Ported from corytron/c4-appletv-companion@9aaa899
-- src/appletv_companion/driver.lua, that project's skeleton, with this
-- driver's names. The DriverWorks entry points go
-- through common/dispatch.lua, the log through common/log.lua, and the dev
-- loop hooks in through a guarded require of common/devloop.lua, which only a
-- dev build ships, a Dev Server property handler, and the loop started last
-- in late init. From the Hue project's security review of 2026-11-13 (I-4 to
-- I-6) come the build kind: a dev build's Driver Version reads "<build>-dev",
-- a release build never loads the dev loop, even a copy an earlier dev build
-- left behind, and a release build locks Composer's Lua command window.
--
-- The loop's reload runs OnDriverDestroyed, this file again, then
-- OnDriverInit and OnDriverLateInit("DIT_UPDATING"), so all of this may run
-- twice in one Lua state: handlers are registered at load into the fresh
-- dispatch module, and every timer armed here is cancelled in
-- OnDriverDestroyed.
--
-- UpdateProperty, SetTimer and GetDriverConfigInfo are not safe before
-- OnDriverLateInit; AllowExecute is [verified: API
-- 22_miscellaneous/_25.2-SafeUsageTable.md, _2-AllowExecute.md].

local log = require("common.log")
local dispatch = require("common.dispatch")
local num = require("common.num")
local bridge = require("aqara.bridge")
local net = require("aqara.net")

-- Prefix of every line this driver logs.
local LOG_PREFIX = "Aqara Matter"
log.set_prefix(LOG_PREFIX)

-- What kind of build this is: tools/build.sh writes common/build_kind.lua
-- into every package, "dev" in a --dev build and "release" otherwise; the
-- specs have none, and then the kind is nil, neither. It is read afresh from
-- the package: an answer cached in package.loaded could be an earlier
-- install's, should Director keep a Lua state across an install (the Hue
-- project's I-6).
local build_kind = (function()
	package.loaded["common.build_kind"] = nil
	local ok, kind = pcall(require, "common.build_kind")
	return ok and (kind == "dev" or kind == "release") and kind or nil
end)()

-- Dev builds only (tools/build.sh --dev ships common/devloop.lua): the
-- driver fetches its code from a server on the LAN and reloads itself.
-- See docs/dev-loop.md. Release builds have no such module, so this is nil;
-- a release build does not even look for it.
local function optional(name)
	local ok, module = pcall(require, name)
	if ok then
		return module
	end
	-- Absent in release builds (expected); anything else is a real error that
	-- must be visible, since the loop is how the controller gets tested. A
	-- missing module reads "not found" under busted and "An unknown error
	-- occurred" on the controller [hardware 2026-10-24, the Hue project].
	local reason = tostring(module):lower()
	if not (reason:find("not found", 1, true) or reason:find("unknown error", 1, true)) then
		print("[ERROR] " .. LOG_PREFIX .. ": " .. name .. " failed to load: " .. tostring(module))
	end
	return nil
end
local devloop = nil
if build_kind ~= "release" then
	devloop = optional("common.devloop")
end

local late_init_done = false

-- Properties ---------------------------------------------------------------

local function prop(name, value)
	C4:UpdateProperty(name, tostring(value == nil and "" or value))
end

-- Director answers the version lookup with nothing at the first init of a
-- device created by AddDevice [hardware 2026-10-24, the Hue project], so the
-- build's own stamp (common/build_version.lua, written by tools/build.sh) is
-- the fallback. A dev build reads "<build>-dev", so it is never taken for
-- the release with the same build number; the number itself is what
-- Composer compares.
local build_version_ok, build_version = pcall(require, "common.build_version")
local function driver_version()
	local v = C4:GetDriverConfigInfo("version")
	if v == nil or tostring(v) == "" then
		v = build_version_ok and tostring(build_version) or ""
	end
	v = tostring(v)
	if v ~= "" and build_kind == "dev" and not v:find("%-dev$") then
		v = v .. "-dev"
	end
	return v
end

-- Director fills a new device's property table late: at the first init of
-- a device created by AddDevice the replay of the properties reaches no
-- handler [hardware 2026-10-24, the Hue project], so late init writes the
-- read-only row itself (it has no property handler) and looks again twice
-- while it is empty. A late init run again starts over instead of adding a
-- second chain.
local version_timer = nil

local function cancel_version_timer()
	if version_timer then
		version_timer:Cancel()
		version_timer = nil
	end
end

local function show_driver_version(attempt)
	cancel_version_timer()
	local v = driver_version()
	prop("Driver Version", v)
	if v == "" and attempt < 3 then
		version_timer = C4:SetTimer(5000 * attempt, function()
			version_timer = nil
			show_driver_version(attempt + 1)
		end)
	end
end

-- Debug Mode: On logs everything, Off (the default) warnings and errors.
dispatch.properties["Debug_Mode"] = function(value)
	log.set_debug(value == "On")
end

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
	return os.date("%H:%M")
end

local server -- aqara/bridge.lua
local wire = net.new(log, {
	opened = function() server:opened() end,
	received = function(bytes) server:received(bytes) end,
	closed = function(reason) server:closed(reason) end,
})
server = bridge.new({
	net = {
		connect = function() wire:connect() end,
		send = function(bytes) wire:send(bytes) end,
		close = function() wire:close() end,
	},
	timer = function(ms, fn)
		return C4:SetTimer(ms, function() fn() end)
	end,
	json = json, log = log, clock = clock, show = prop,
	now = function() return C4:GetTime() end,
})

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
	log.always("diagnostics, build %s", driver_version())
	for _, line in ipairs(server:diagnostics()) do
		log.always("%s", line)
	end
	prop("Last Action", "Diagnostics written to the Lua output at " .. clock())
end

-- An error in here must not end what Director called us for: it is logged,
-- and the connection's own timers bring the driver back.
local function guarded(name, fn, ...)
	local ok, err = pcall(fn, ...)
	if not ok then
		log.error("%s: %s", name, tostring(err))
	end
end

function OnConnectionStatusChanged(binding, port, status)
	guarded("OnConnectionStatusChanged", wire.status, wire, binding, port, status)
end

function ReceivedFromNetwork(binding, port, data)
	guarded("ReceivedFromNetwork", wire.data, wire, binding, port, data)
end

-- Dev loop -------------------------------------------------------------------

local function trimmed(value)
	return tostring(value or ""):match("^%s*(.-)%s*$")
end

-- Dev Server (a development-only row of driver.xml): host:port of tools/devserver.py;
-- empty stops the loop. A value set before late init (the replay of the
-- properties) waits for late init, which starts the loop last. A release
-- build registers no handler: it has neither the row nor the module.
if devloop then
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

-- A release build locks Composer's Lua command window, belt and braces, since
-- the SDK says it is locked by default [verified: API
-- 22_miscellaneous/_2-AllowExecute.md, callable in OnDriverInit]; a dev build
-- keeps the window dp3 --allowexecute opens for it, and a driver that does
-- not say which it is (the specs) is left as it is.
function OnDriverInit()
	if build_kind ~= "release" or type(C4.AllowExecute) ~= "function" then
		return
	end
	local ok, err = pcall(C4.AllowExecute, C4, false)
	if not ok then
		log.warn("C4:AllowExecute(false) failed: %s", tostring(err))
	end
end

function OnDriverLateInit()
	dispatch.replay_properties(Properties)
	show_driver_version(1)
	late_init_done = true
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
	cancel_version_timer()
	late_init_done = false
	server:stop()
end
