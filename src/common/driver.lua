-- What both drivers of this project do the same way: the kind of build, the
-- rows Driver Version and Debug Mode, Composer's Lua command window. The Hue
-- project's security review of 2026-11-13 is where the build kinds come from
-- (its I-4 to I-6): a dev build's Driver Version reads "<build>-dev", a
-- release build never loads the dev loop, even a copy an earlier dev build
-- left behind, and it locks the command window.
--
--   local base = require("common.driver").new("Aqara Matter")   the log prefix
--   base.devloop                 common/devloop.lua, dev builds only, else nil
--   base.dev_module(name)        a devcmds* module, dev builds only, else nil
--   base.prop(name, value)       a property row
--   base.version()
--   base.init()                  from OnDriverInit
--   base.late_init()             from OnDriverLateInit
--   base.destroyed()             from OnDriverDestroyed
--   base.guarded(name, fn, ...)  an error in fn is logged and goes no further
--
-- The dev loop's reload runs OnDriverDestroyed, driver.lua again, then
-- OnDriverInit and OnDriverLateInit("DIT_UPDATING"), so all of this may run
-- twice in one Lua state.
--
-- UpdateProperty, SetTimer and GetDriverConfigInfo are not safe before
-- OnDriverLateInit; AllowExecute is [verified: API
-- 22_miscellaneous/_25.2-SafeUsageTable.md, _2-AllowExecute.md].

local dispatch = require("common.dispatch")
local log = require("common.log")
local num = require("common.num")

local driver = {}

-- tools/build.sh writes common/build_kind.lua into every package, "dev" in a
-- --dev build and "release" otherwise; the specs have none, and then the kind
-- is nil, neither. It is read afresh from the package: an answer cached in
-- package.loaded could be an earlier install's, should Director keep a Lua
-- state across an install (the Hue project's I-6).
local function read_kind()
	package.loaded["common.build_kind"] = nil
	local ok, kind = pcall(require, "common.build_kind")
	return ok and (kind == "dev" or kind == "release") and kind or nil
end

-- Absent in release builds (expected); anything else is a real error that
-- must be visible, since the loop is how the controller gets tested. A
-- missing module reads "not found" under busted and "An unknown error
-- occurred" on the controller [hardware 2026-10-24, the Hue project].
local function optional(prefix, name)
	local ok, module = pcall(require, name)
	if ok then
		return module
	end
	local reason = tostring(module):lower()
	if not (reason:find("not found", 1, true) or reason:find("unknown error", 1, true)) then
		print("[ERROR] " .. prefix .. ": " .. name .. " failed to load: " .. tostring(module))
	end
	return nil
end

-- "14:02" today, "12-24 14:02" on another day; "" for no time.
function driver.clock(seconds)
	local t, now = num.timestamp(seconds), os.time()
	if not t then
		return ""
	end
	return num.date(num.date("%Y-%m-%d", t) == num.date("%Y-%m-%d", now) and "%H:%M" or "%m-%d %H:%M", t)
end

function driver.new(prefix)
	local base = {}
	log.set_prefix(prefix)
	local kind = read_kind()
	if kind ~= "release" then
		base.devloop = optional(prefix, "common.devloop")
	end

	-- A release build does not look for one, so a copy an earlier dev build
	-- left behind is not loaded either.
	function base.dev_module(name)
		return base.devloop and optional(prefix, name) or nil
	end

	function base.prop(name, value)
		C4:UpdateProperty(name, tostring(value == nil and "" or value))
	end

	-- Director answers the version lookup with nothing at the first init of a
	-- device created by AddDevice [hardware 2026-10-24, the Hue project], so
	-- the build's own stamp (common/build_version.lua, written by
	-- tools/build.sh) is the fallback.
	local stamped, stamp = pcall(require, "common.build_version")
	function base.version()
		local v = C4:GetDriverConfigInfo("version")
		if v == nil or tostring(v) == "" then
			v = stamped and tostring(stamp) or ""
		end
		v = tostring(v)
		if v ~= "" and kind == "dev" and not v:find("%-dev$") then
			v = v .. "-dev"
		end
		return v
	end

	-- Looked up again twice while it is empty.
	local version_timer
	local function show_version(attempt)
		base.destroyed()
		local v = base.version()
		base.prop("Driver Version", v)
		if v == "" and attempt < 3 then
			version_timer = C4:SetTimer(5000 * attempt, function()
				version_timer = nil
				show_version(attempt + 1)
			end)
		end
	end

	-- On logs everything, Off (the default) warnings and errors.
	dispatch.properties["Debug_Mode"] = function(value)
		log.set_debug(value == "On")
	end

	-- The SDK says the command window is locked by default; a release build
	-- locks it all the same. A dev build keeps the window dp3 --allowexecute
	-- opens for it.
	function base.init()
		if kind ~= "release" or type(C4.AllowExecute) ~= "function" then
			return
		end
		local ok, err = pcall(C4.AllowExecute, C4, false)
		if not ok then
			log.warn("C4:AllowExecute(false) failed: %s", tostring(err))
		end
	end

	function base.late_init()
		dispatch.replay_properties(Properties)
		show_version(1)
	end

	function base.destroyed()
		if version_timer then
			version_timer:Cancel()
			version_timer = nil
		end
	end

	function base.guarded(name, fn, ...)
		local ok, err = pcall(fn, ...)
		if not ok then
			log.error("%s: %s", name, tostring(err))
		end
	end

	return base
end

return driver
