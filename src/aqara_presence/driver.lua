-- Aqara Presence Sensor driver: one motion sensor of Control4 for one room or
-- zone of an Aqara presence sensor (docs/design.md section 5). It speaks only
-- to the Aqara Matter driver it is bound to: that one knows the server and
-- decides what is true (aqara/presence.lua there); this one decides what is
-- news to Control4. What it said last is stored, so a restart fires nothing
-- by itself, and hearing the same thing twice changes nothing.

local base = require("common.driver").new("Aqara Presence")
local clock = require("common.driver").clock
local dispatch = require("common.dispatch")
local log = require("common.log")
local num = require("common.num")

local PROXY, BRIDGE = 5001, 1 -- the bindings of driver.xml
local OFFLINE, ONLINE = 13, 14 -- its events; the numbers stay for ever

-- After a restart of Director the binding may not be visible at once
-- [hardware 2026-10-22, the Hue project]: looked for again after these.
local LOOK = { 5000, 10000, 15000, 30000 }

local WHY = {
	server = "Matter server not reachable",
	sensor = "Sensor not reachable",
	missing = "Sensor is not on the Matter server",
	deleted = "The zone was deleted in the Aqara app",
	forgotten = "No room or zone: use Add Sensor of the Aqara Matter driver",
	unbound = "Not connected to the Aqara Matter driver",
}

-- { key, zone, type, model, firmware, open, since, online, why, away, ended, bridge }
local st = {}
local late, fresh = false, true -- fresh: nothing was said since the start
local look_timer

local function save()
	C4:PersistSetValue("state", st)
end

local function show()
	local status
	if st.ended then
		status = WHY[st.ended]
	elseif st.online == false then
		status = (WHY[st.why] or WHY.server) .. (st.away and " since " .. clock(st.away) or "")
	elseif st.online then
		status = "Connected"
	else
		status = st.bridge and "Waiting for the Matter server" or WHY.unbound
	end
	base.prop("Status", status)
	base.prop("Online", st.online and "Yes" or "No")
	base.prop("Occupied", st.open ~= nil and (st.open and "Yes" or "No") .. " since " .. clock(st.since) or "")
	local kind = st.zone and (st.zone == 0 and "Room" or "Zone " .. st.zone)
	base.prop("Kind", kind and st.type and kind .. " (" .. st.type:lower() .. ")" or kind)
	base.prop("Model", st.model)
	base.prop("Firmware", st.firmware)
end

-- What Control4 is told ------------------------------------------------------

local function notify(command)
	C4:SendToProxy(PROXY, command, {}, "NOTIFY")
end

-- A change fires "senses motion" or "stops sensing motion"; the STATE_ forms
-- fire nothing. True when it was a change.
local function contact(open)
	local change = st.open ~= nil and st.open ~= open
	if change then
		notify(open and "OPENED" or "CLOSED")
	elseif fresh or st.open == nil then
		notify(open and "STATE_OPENED" or "STATE_CLOSED")
	end
	if st.open ~= open then
		st.open, st.since = open, os.time()
	end
	fresh = false
	return change
end

local function online(is, quiet)
	local news = st.online ~= nil and st.online ~= is and not quiet
	if st.online ~= is then
		st.online = is
		C4:SetVariable("Online", is and "1" or "0")
	end
	if news then
		C4:FireEventByID(is and ONLINE or OFFLINE)
	end
end

-- A deliberate end: closed once, no Offline event, since nothing is broken.
local function finish(why)
	if st.open then
		contact(false)
	end
	online(false, true)
	st.ended = why
	save()
	show()
end

-- The bridge -----------------------------------------------------------------

local function send(command, params)
	if st.bridge then
		params.device_id = tostring(C4:GetDeviceID())
		C4:SendToDevice(st.bridge, command, params, false, log.enabled("debug"))
	end
end

local flush_log = function() end -- dev builds: the lines logged before the bridge was known

local function delay()
	return num.within(Properties["Empty Delay (s)"], 0, 3600, 0)
end

local function hello()
	send("AQARA_HELLO", { key = st.key, delay = tostring(delay()) })
	flush_log()
end

-- GetBoundProviderDevice answers a number, a table, or 0 for none
-- [hardware, the Hue project].
local function bound()
	local found = C4:GetBoundProviderDevice(C4:GetDeviceID(), BRIDGE)
	if type(found) == "table" then
		found = next(found)
	end
	return num.within(found, 1)
end

local function stop_looking()
	if look_timer then
		look_timer:Cancel()
		look_timer = nil
	end
end

-- Bound after all, or again: only then does "unbound" end.
local function linked(id)
	st.bridge = id
	if st.ended == "unbound" then
		st.ended, st.online = nil, nil
	end
	show()
end

local function look(attempt)
	stop_looking()
	local found = bound()
	if found then
		linked(found)
		hello()
	elseif LOOK[attempt] then
		look_timer = C4:SetTimer(LOOK[attempt], function()
			look_timer = nil
			look(attempt + 1)
		end)
	elseif st.key and not st.ended then
		st.bridge = nil
		finish("unbound")
	end
end

-- Messages from before late init are dropped: the hello asks for the state.
local function told(command, fn)
	dispatch.commands[command] = function(params)
		if late and (params.key == nil or st.key == nil or params.key == st.key) and st.ended ~= "unbound" then
			fn(params)
		end
	end
end

told("AQARA_CONFIGURE", function(p)
	st.key, st.zone, st.type, st.model, st.firmware = p.key, num.within(p.zone, 0), p.type, p.model, p.firmware
	if st.ended == "forgotten" then
		st.ended = nil
	end
	save()
	show()
	if num.within(p.delay, 0) ~= delay() then
		hello() -- changed while the bridge was not running
	end
end)

told("AQARA_STATE", function(p)
	st.key = p.key -- a new device may hear of a change before it is configured
	if p.ended then
		if st.ended ~= p.ended then
			finish(p.ended)
		end
		return
	end
	if st.ended then
		st.ended, st.online = nil, nil -- taken up again: that is no "Online" event
	end
	local change
	if p.occupied then
		change = contact(p.occupied == "1")
	end
	local at = change and num.finite(p.at)
	if at then
		send("AQARA_TOLD", { ms = tostring(C4:GetTime() - at) })
	end
	st.why, st.away = p.why, num.timestamp(p.since)
	if p.online then
		online(p.online == "1")
	end
	save()
	show()
end)

told("AQARA_FORGOTTEN", function()
	if st.ended ~= "forgotten" then
		finish("forgotten")
		st.key = nil
		save()
	end
end)

-- Control4 asks --------------------------------------------------------------

dispatch.binding(PROXY)["GET_STATE"] = function()
	if st.open ~= nil and not fresh then
		notify(st.open and "STATE_OPENED" or "STATE_CLOSED")
	end
end

dispatch.properties["Empty_Delay_(s)"] = function()
	if late then
		hello()
	end
end

function TestCondition(name, params)
	if name ~= "BOOL_ONLINE" then
		return false
	end
	local same = (st.online == true) == (tostring(params.VALUE):lower() == "true")
	return same == (params.LOGIC ~= "NOT_EQUAL")
end

local early -- the last word on the binding from before late init

local function binding(is_bound, other)
	if is_bound then
		stop_looking()
		linked(num.within(other, 1) or bound())
		hello()
	elseif st.key or st.bridge then
		st.bridge = nil
		stop_looking()
		finish("unbound")
	end
end

function OnBindingChanged(id, _, is_bound, other)
	if tonumber(id) ~= BRIDGE then
		return
	end
	if late then
		base.guarded("OnBindingChanged", binding, is_bound, other)
	else
		early = { is_bound, other }
	end
end

-- Lifecycle ------------------------------------------------------------------

dispatch.install(_G)

-- Dev builds: the bridge hands this driver its new code, and shows its log.
if base.devloop then
	flush_log = base.devloop.forward_logs(log, "Aqara Presence", function() return st.bridge end, function()
		return "device " .. C4:GetDeviceID()
	end)
	dispatch.commands["DEV_RELOAD"] = base.devloop.reload_handler(log, "aqara_presence")
end

-- Variables are made in the same order for ever: their numbers follow it.
function OnDriverInit()
	base.init()
	local kept = C4:PersistGetValue("state")
	st = type(kept) == "table" and kept or {}
	C4:AddVariable("Online", st.online and "1" or "0", "BOOL", true, false)
end

function OnDriverLateInit()
	base.late_init()
	late, fresh = true, true
	show()
	if early and not early[1] then
		binding(false)
	else
		look(1)
	end
	early = nil
end

function OnDriverDestroyed()
	late = false
	stop_looking()
	base.destroyed()
end

function OnDriverRemovedFromProject()
	send("AQARA_GOODBYE", {})
end
