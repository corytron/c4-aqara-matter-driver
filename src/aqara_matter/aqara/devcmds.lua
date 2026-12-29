-- The bridge's development commands (docs/dev-loop.md, "Development commands"),
-- run as `devctl.py run "<name>" KEY=value ...`. A release package leaves this
-- file out, and only a signed command of the dev loop reaches what is in it.
--
--   local d = devcmds.new({
--     log =, send = f(device_id, command, params),
--     devices = f() -> aqara/registry.lua's, nil while the driver is not up,
--     load = f(name) -> value or nil, save = f(name, value),
--   })
--   d.start()        the driver has started: the waits set earlier are in force again
--   d.commands       for devloop.set_signed_commands

local engine = require("aqara.engine")
local registry = require("aqara.registry")
local shadow = require("aqara.shadow")

local devcmds = {}

-- What Engine Wait has set: { [name] = seconds }. Nothing else reads it, so a
-- release build runs with the engine's own waits whatever is stored here.
devcmds.KEPT = "dev_waits"

-- A whole number as devctl.py sends it, in digits; "default" is `default`.
local function number(text, lo, hi, default)
	text = tostring(text or "")
	if text == "default" then
		return true, default
	end
	local n = text:match("^%d+$") and tonumber(text)
	return n and n >= lo and n <= hi or false, n
end

function devcmds.new(o)
	local d = { commands = {} }
	local log = o.log

	local function kept()
		local waits = o.load(devcmds.KEPT)
		return type(waits) == "table" and waits or {}
	end

	function d.start()
		local waits = kept()
		for _, name in ipairs(shadow.WAITS) do
			if waits[name] ~= nil and not (type(waits[name]) == "number" and o.devices():wait(name, waits[name])) then
				log.warn("Engine Wait: the kept wait '%s' is not understood and left out", name)
			end
		end
	end

	-- Engine Wait NAME=up|behind|path SECONDS=<5 to 1800>|default
	function d.commands.Engine_Wait(params)
		local devices, name = o.devices(), tostring(params.NAME)
		local ok, seconds = number(params.SECONDS, registry.SHORTEST_WAIT, registry.LONGEST_WAIT)
		if not (devices and ok and devices:wait(name, seconds)) then
			return log.warn("Engine Wait: nothing changed. It takes NAME=up, behind or path and SECONDS=%d to %d or default",
				registry.SHORTEST_WAIT, registry.LONGEST_WAIT)
		end
		local waits = kept()
		waits[name] = seconds
		o.save(devcmds.KEPT, waits)
		log.always("presence engine: %s from now on%s (development command)",
			shadow.says(name, seconds or engine.WAITS[name]), seconds and "" or ", its default")
	end

	-- Zone Forget ZONE=<number> MINUTES=<1 to 120>|default [DEVICE=<id>]: the
	-- zone's own device changes its property, so Composer shows what the engine
	-- uses; the engine hears it the way it hears every setting.
	function d.commands.Zone_Forget(params)
		local devices = o.devices()
		local ok, minutes = number(params.MINUTES, 1, registry.LONGEST_FORGET, engine.FORGET)
		if not (devices and ok) then
			return log.warn("Zone Forget: nothing changed. It takes ZONE=<number> and MINUTES=1 to %d or default",
				registry.LONGEST_FORGET)
		end
		local found, ids = {}, {}
		for id, device in pairs(devices.devices) do
			if (device.role == "path" or device.role == "room") and not device.stored.ended
				and tostring(device.zone) == params.ZONE and (params.DEVICE == nil or tostring(id) == params.DEVICE) then
				found[#found + 1] = device
				ids[#ids + 1] = id
			end
		end
		if #found == 0 then
			return log.warn("Zone Forget: nothing changed. No device follows a zone %s that is a door", tostring(params.ZONE))
		elseif #found > 1 then
			table.sort(ids)
			return log.warn("Zone Forget: nothing changed. More than one sensor has a door zone %s: add DEVICE=%s",
				params.ZONE, table.concat(ids, " or "))
		end
		local device = found[1]
		log.always("Zone Forget: device %d of zone %d is asked to forget after %d min, it has %d (development command)",
			device.id, device.zone, minutes, device.forget or engine.FORGET)
		o.send(device.id, "DEV_FORGET", { key = device.serial .. "/" .. device.zone, minutes = minutes })
	end

	return d
end

return devcmds
