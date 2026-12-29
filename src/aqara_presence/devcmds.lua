-- What a presence device does for the bridge's development commands
-- (docs/dev-loop.md, "Development commands"). A release package leaves this
-- file out: there the message finds no handler and changes nothing.
--
--   devcmds.install({
--     told = f(command, fn),       the driver's own: a message for another key goes no further
--     rows = f() -> Properties,
--     log =, changed = f(property, value),   what runs when Composer changes a property
--   })

local num = require("common.num")

local devcmds = {}

local ROW = "Forget After (minutes)"

function devcmds.install(o)
	-- The property itself changes, so Composer shows it. UpdateProperty does not
	-- say OnPropertyChanged; what that runs then tells the bridge as always.
	o.told("DEV_FORGET", function(p)
		local minutes = num.int(p.minutes, 1, 120)
		if not p.key or not minutes then
			return o.log.warn("%s: a development command that is not understood changed nothing", ROW)
		end
		local rows, value = o.rows(), tostring(minutes)
		local before = tostring(rows[ROW])
		C4:UpdateProperty(ROW, value)
		rows[ROW] = value -- as Director does, and as the dev loop's set_property does
		o.log.always("%s: %s, it was %s (development command)", ROW, value, before)
		o.changed(ROW, value)
	end)
end

return devcmds
