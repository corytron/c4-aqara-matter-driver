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
-- Its events; the numbers stay for ever. Those of the sensor come by number
-- from the bridge.
local PEOPLE, LIGHT, MOVING, STILL, OFFLINE, ONLINE = 3, 4, 5, 6, 13, 14
local UP, NOBODY_UP, IN_USE, FREE = 16, 17, 18, 19 -- the presence engine's (design 5.10, D27)
local FROM_SENSOR = { true, true, [7] = true, [8] = true, [9] = true, [10] = true, [11] = true, [12] = true }

-- Rows only the room's device has, and rows only a zone's has.
local ROOM_ROWS = {
	"Activity", "Light Level", "Dark", "Dark Below (lux)", "Mounting", "Presence Engine", "Sensor Position (cm)",
	"Engine State",
}
local ZONE_ROWS = { "Zone Role", "Forget After (minutes)" }

-- Zone Role and Presence Engine, as the bridge is told them (design 5.10).
local ROLES = { ["Rest"] = "rest", ["Path Door"] = "path", ["Room Door"] = "room" }
local ENGINE = { ["Shadow"] = "shadow", ["On"] = "on" }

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

-- { key, zone, type, model, firmware, open, since, online, why, away, ended, bridge,
--   people, still, counting, lux, lux_told, dark, activity, moved, waiting, mounting, tilt,
--   up, use, behind }   the presence engine's signals as Control4 was told them last
local st = {}
local late, fresh = false, true -- fresh: nothing was said since the start
local nagged = 0 -- hellos in a row that the bridge's AQARA_CONFIGURE asked for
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
	base.prop("People Count", st.counting == false and "Off in the Aqara app"
		or (st.people or -1) >= 0 and st.people .. (st.still and " (" .. st.still .. " lying still)" or "") or "")
	base.prop("Activity", st.activity)
	base.prop("Light Level", st.lux and st.lux .. " lux")
	base.prop("Dark", st.dark and "Yes since " .. clock(st.dark) or st.lux and "No" or "")
	base.prop("Absence Confirmation", st.waiting and st.waiting .. " s")
	base.prop("Mounting", st.mounting and string.format("Status %s, tilt %s°", st.mounting, st.tilt or "?"))
	base.prop("Model", st.model)
	base.prop("Firmware", st.firmware)
end

-- SetPropertyAttribs(name, 1) hides a row, 0 shows it.
local function hide()
	for _, name in ipairs(ROOM_ROWS) do
		C4:SetPropertyAttribs(name, st.zone and st.zone > 0 and 1 or 0)
	end
	for _, name in ipairs(ZONE_ROWS) do
		C4:SetPropertyAttribs(name, st.zone == 0 and 1 or 0)
	end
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

-- Whether the room this device is in watches a video source: its selected
-- device is its video device [hardware 2026-12-25; 0 and 0 when it is off, the
-- AWOL project]. Asked only when the answer matters.
local SELECTED, VIDEO = 1000, 1002 -- a room's variables [verified: API 36_variable/_12]

local function watching()
	local room = C4:RoomGetId()
	local selected = num.within(C4:GetDeviceVariable(room, SELECTED), 1)
	return selected ~= nil and selected == num.finite(C4:GetDeviceVariable(room, VIDEO))
end

-- `st.dark`: since when the light level is below Dark Below; nil when it is not,
-- or not known. A moment that is still to come is one from before the clock was set.
local function darkness()
	local below = num.within(Properties["Dark Below (lux)"], 1, 1000, 3)
	if not st.lux or st.lux >= below then
		st.dark = nil
	elseif not st.dark or st.dark > os.time() then
		st.dark = os.time()
	end
end

-- People, light and activity: the variable first, so that programming on the
-- event finds the new value. The first value of a new device is no news.
local function values(p)
	local people, before = num.int(p.people, -1, 255), st.people
	if people and people ~= before then
		st.people = people
		C4:SetVariable("People Count", tostring(people))
		if before and before >= 0 and people >= 0 then
			C4:FireEventByID(PEOPLE)
		end
	end
	st.counting, st.still = p.counting ~= "0", num.within(p.still, 1)
	local lux = num.int(p.lux, 0)
	if lux ~= st.lux then
		st.lux = lux
		C4:SetVariable("Light Level", tostring(lux or -1))
	end
	darkness()
	if lux then
		local told = st.lux_told
		local moved = told and math.abs(lux - told)
		if not told or (moved >= 2 and ((moved >= 10 and moved >= told / 10) or not watching())) then
			st.lux_told = lux
			if told then
				C4:FireEventByID(LIGHT)
			end
		end
	end
	if p.activity ~= st.activity then
		st.activity = p.activity
		C4:SetVariable("Moving", p.activity == "Moving" and "1" or "0")
	end
	-- "Unknown" in between is no news: compared with the last one that was known.
	if p.activity == "Moving" or p.activity == "Still" then
		local was = st.moved
		st.moved = p.activity
		if was and was ~= st.moved then
			C4:FireEventByID(st.moved == "Moving" and MOVING or STILL)
		end
	end
	st.waiting, st.mounting, st.tilt = p.waiting, p.mounting, p.tilt
end

-- The presence engine's signals (design 5.10, D27): the variable first, then
-- the event. The first word a device hears of one is no news.
local function signal(field, name, is, on, off)
	local before = st[field]
	if is ~= before then
		st[field] = is
		C4:SetVariable(name, is and "1" or "0")
		if before ~= nil then
			C4:FireEventByID(is and on or off)
		end
	end
end

local function behind(people)
	if people ~= st.behind then
		st.behind = people
		C4:SetVariable("People Behind Door", tostring(people))
	end
end

-- No engine speaks for a device that has ended: what was on ends, once.
local function quiet()
	if st.up then
		signal("up", "Somebody Up", false, UP, NOBODY_UP)
	end
	if st.behind then
		behind(0)
	end
	if st.use then
		signal("use", "Door In Use", false, IN_USE, FREE)
	end
end

-- A deliberate end: closed once, no Offline event, since nothing is broken.
local function finish(why)
	if st.open then
		contact(false)
	end
	quiet()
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

-- Off unless it says On: also while the row is not there yet.
local function keep()
	return Properties["Keep Still People"] == "On" and "1" or "0"
end

-- 30 also while the row is not there yet (D28).
local function forget()
	return num.int(Properties["Forget After (minutes)"], 1, 120, 30)
end

-- Every setting the bridge takes from this device, as one text of plain
-- letters. The bridge keeps it and says it back with AQARA_CONFIGURE: a
-- setting changed while the bridge was not running shows there.
local function settings()
	local at = tostring(Properties["Sensor Position (cm)"] or ""):sub(1, 32):gsub("[^%w%.,%-]", function(c)
		return string.format("%%%02X", c:byte())
	end)
	return table.concat({ delay(), keep(), ENGINE[Properties["Presence Engine"]] or "", at,
		ROLES[Properties["Zone Role"]] or "", forget() }, "|")
end

-- The presence engine's settings (design 5.10): the bridge takes the first two
-- from the room's device, the role and a door's forget time from a zone's.
local function hello()
	send("AQARA_HELLO", {
		key = st.key, delay = tostring(delay()), keep = keep(),
		engine = ENGINE[Properties["Presence Engine"]],
		at = Properties["Sensor Position (cm)"], role = ROLES[Properties["Zone Role"]],
		forget = tostring(forget()),
		settings = settings(),
	})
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
		local mine = params.key == nil or st.key == nil or params.key == st.key or params.was == st.key
		if late and mine and st.ended ~= "unbound" then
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
	hide()
	-- A setting changed while the bridge was not running: it hears it now. One
	-- that still says other settings after two hellos is not asked for ever. A
	-- bridge from before D27 names the delay alone.
	if p.settings == nil then
		if num.within(p.delay, 0) ~= delay() then
			hello()
		end
	elseif p.settings == settings() then
		nagged = 0
	elseif nagged < 2 then
		nagged = nagged + 1
		hello()
	end
end)

-- How long it took since the server's message arrived.
local function timed(at)
	at = num.finite(at)
	if at then
		send("AQARA_TOLD", { ms = tostring(C4:GetTime() - at) })
	end
end

told("AQARA_EVENT", function(p)
	local id = num.finite(p.event)
	if FROM_SENSOR[id] and not st.ended and p.key == st.key then
		C4:FireEventByID(id)
		timed(p.at)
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
	if change then
		timed(p.at)
	end
	if p.people then
		values(p)
	end
	st.why, st.away = p.why, num.timestamp(p.since)
	if p.online then
		online(p.online == "1")
	end
	save()
	show()
end)

-- The presence engine: what it shows, and its signals, which are off unless it
-- runs in On (D19, D27). A door's count is set before its event fires.
told("AQARA_ENGINE", function(p)
	if p.text then
		base.prop("Engine State", p.text)
	end
	if p.up then
		signal("up", "Somebody Up", p.up == "1", UP, NOBODY_UP)
	end
	if p.use then
		behind(num.int(p.people, 0, 255) or 0)
		signal("use", "Door In Use", p.use == "1", IN_USE, FREE)
	end
	if p.up or p.use then
		save()
	end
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

local function changed()
	if late then
		hello()
	end
end
dispatch.properties["Empty_Delay_(s)"] = changed
dispatch.properties["Keep_Still_People"] = changed
dispatch.properties["Presence_Engine"] = changed
dispatch.properties["Sensor_Position_(cm)"] = changed
dispatch.properties["Zone_Role"] = changed
dispatch.properties["Forget_After_(minutes)"] = changed
dispatch.properties["Dark_Below_(lux)"] = function()
	if late then
		darkness()
		save()
		show()
	end
end

local COMPARE = {
	EQUAL = function(a, b) return a == b end,
	NOT_EQUAL = function(a, b) return a ~= b end,
	LESS_THAN = function(a, b) return a < b end,
	LESS_THAN_OR_EQUAL = function(a, b) return a <= b end,
	GREATER_THAN = function(a, b) return a > b end,
	GREATER_THAN_OR_EQUAL = function(a, b) return a >= b end,
}

function TestCondition(name, params)
	local is, number
	if name == "BOOL_ONLINE" then
		is = st.online == true
	elseif name == "BOOL_MOVING" then
		if not st.activity then
			return false -- not known, or a zone: no comparison is true
		end
		is = st.activity == "Moving"
	elseif name == "NUMBER_PEOPLE_COUNT" then
		number = st.people or -1
	elseif name == "NUMBER_LIGHT_LEVEL" then
		number = st.lux or -1
	elseif name == "NUMBER_DARK_FOR" then
		number = st.dark and math.max(0, os.time() - st.dark) or st.lux and 0 or -1
	else
		return false
	end
	if number then
		local compare, value = COMPARE[params.LOGIC or "EQUAL"], num.finite(params.VALUE)
		-- Not known, or not counted: no comparison is true.
		return compare ~= nil and value ~= nil and number >= 0 and compare(number, value)
	end
	local same = is == (tostring(params.VALUE):lower() == "true")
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
	local devcmds = base.dev_module("devcmds")
	if devcmds then
		devcmds.install({
			told = told, log = log, changed = dispatch.property_changed, rows = function() return Properties end,
		})
	end
end

-- Variables are made in the same order for ever: their numbers follow it.
function OnDriverInit()
	base.init()
	local kept = C4:PersistGetValue("state")
	st = type(kept) == "table" and kept or {}
	C4:AddVariable("Online", st.online and "1" or "0", "BOOL", true, false)
	C4:AddVariable("People Count", tostring(st.people or -1), "INT", true, false)
	C4:AddVariable("Light Level", tostring(st.lux or -1), "INT", true, false)
	C4:AddVariable("Moving", st.activity == "Moving" and "1" or "0", "BOOL", true, false)
	C4:AddVariable("Somebody Up", st.up and "1" or "0", "BOOL", true, false)
	C4:AddVariable("Door In Use", st.use and "1" or "0", "BOOL", true, false)
	C4:AddVariable("People Behind Door", tostring(st.behind or 0), "INT", true, false)
end

function OnDriverLateInit()
	base.late_init()
	late, fresh = true, true
	show()
	hide()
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
