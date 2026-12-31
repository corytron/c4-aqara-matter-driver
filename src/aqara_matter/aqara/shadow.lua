-- One sensor's presence engine (docs/design.md section 5.10): makes
-- aqara/engine.lua from the zones the owner gave a role, hands it the
-- readings, runs its steps, and says what changed: in the log, and in one text
-- for the room's device. In shadow mode that is all (D19); in On its owner is
-- told as well, and asks for the signals (D27). No Control4 calls.
--
--   local s = shadow.new({
--     timer = f(ms, fn) -> { Cancel = }, now = f() -> ms, log =,
--     show = f(text),      Engine State of the room's device; only when the text changes
--     failed = f(error),   a step raised an error: the engine has stopped
--     waits = { up =, behind =, path = },   optional: seconds, each only where it is set (D30). An engine starts with
--                          them; its owner changes the table and then says wait(name)
--     signals = f(),       optional; in On: a signal or a count has changed, before it is logged
--   })
--   s:live(on)             On or shadow; the engine goes on as it is. Before setup(), so that the start says which
--   s:setup(nil, "Off")    not running, and why
--   s:setup({ at = { x, y },
--             zones = { [zone] = { role = "rest" or "path" or "room", squares = { { column, row }, ... } } },
--                          a door's zone may name its forget time as well: forget = minutes, 30 if it does not (D28)
--             marks = { { column, row }, ... } or nil,     the squares marked as entry and exit on the sensor (D31)
--             unknown = { zone, ... } })     zones with a role whose squares the sensor does not tell
--                          the same setup again changes nothing; another one starts with nobody counted. Where only
--                          a door's forget time or the marks are others, the engine goes on with them and keeps
--                          what it counted
--   s:wait(name)           one of the waits is another now: the engine goes on with it and keeps what it counted
--   shadow.says(name, seconds)   that wait in words
--   s:reading(list, n, stamp)   model.positions(): { { id =, x =, y =, dyn =, mms = }, ... }; n: the event's
--                          number; stamp: the sensor's own time for it (model.stamp), which times the reading (D26)
--   s:offline()            the sensor counts as offline (D8): its dots are dropped
--                          with log.enabled("debug") both are named in the log with the engine's time,
--                          a reading with its stamp as well
--   s:signals()            in On, while it runs: { up =, doors = { [zone] = { use =, people = } } }; nil otherwise
--   s:running()            an engine runs
--   s:again()              the room's device has started: it is told the text again
--   s:lines()              for the diagnostics
--   s:stop()

local engine = require("aqara.engine")

local shadow = {}
shadow.__index = shadow

-- A step that comes this late was not held up by work: the clock was set, or
-- the controller stood still. It counts as one step.
shadow.STALL = 60000

local KIND = { [engine.FLOOR] = "floor", [engine.REST] = "rest", [engine.RING] = "ring", [engine.NEAR] = "near a door" }

function shadow.new(o)
	return setmetatable({ o = o, shift = 0 }, shadow)
end

-- The engine's time is the clock's, with two exceptions: it never runs
-- backwards, and a step that is a minute late counts as one step, because the
-- engine saw nothing of the time between.
function shadow:_now()
	local t = self.o.now() + self.shift
	local last = self.last
	if last and t < last then
		self.shift = self.shift + last - t
		t = last
	elseif last and self.timer and t - last > shadow.STALL then
		self.shift = self.shift - (t - last - engine.STEP)
		t = last + engine.STEP
	end
	self.last = t
	return t
end

function shadow:_show(text)
	if self.shown ~= text then
		self.shown = text
		self.o.show(text)
	end
end

local function many(n, one, more)
	return n .. " " .. (n == 1 and one or more)
end

-- "Up: yes. Zone 4: in use, 1 person. Zone 5: off"
function shadow:_text()
	local e = self.engine
	local out = { "Up: " .. (e.up and "yes" or "no") }
	for i, d in ipairs(e.doors) do
		local s = "Zone " .. self.doors[i].zone .. ": " .. (d.lit and "in use" or "off")
		if d.people > 0 then
			s = s .. ", " .. many(d.people, "person", "people")
		end
		if d.unknown > 0 then
			s = s .. ", " .. d.unknown .. " unknown"
		end
		out[#out + 1] = s
	end
	for _, zone in ipairs(self.unknown) do
		out[#out + 1] = "Zone " .. zone .. ": its squares are not known"
	end
	return table.concat(out, ". ")
end

-- What a step counted at the doors, and who is up: the reasons for the log.
-- What a square is, in words.
function shadow:_where(z)
	return KIND[z] or ((z % 2 == 0 and "door of zone " or "in front of zone ") .. self.doors[(z - z % 2) / 2 - 1].zone)
end

function shadow:_why()
	local e = self.engine
	local out = {}
	for i, d in ipairs(e.doors) do
		local zone = "zone " .. self.doors[i].zone .. ": "
		if d.went_in > 0 then
			out[#out + 1] = zone .. many(d.went_in, "person", "people") .. " in"
		end
		if d.went_unknown > 0 then
			out[#out + 1] = zone .. d.went_unknown .. " unknown in"
		end
		if d.came_out > 0 then
			out[#out + 1] = zone .. many(d.came_out, "person", "people") .. " out"
		end
		if d.walked_out > 0 then
			out[#out + 1] = zone .. d.walked_out .. " unknown out"
		end
	end
	local w = e.walker
	if w then
		local where = self:_where(w.zone)
		local how = w.entered and "first seen at a marked entrance"
			or w.big and "person-sized" or w.side_big and "person-sized at the bedside"
			or w.far_trust and "came from far out" or w.quick_off and "off the far side" or "person-sized at a door"
		out[#out + 1] = string.format("walking: dot %s at %d, %d (%s), %s", tostring(w.id), w.x, w.y, where, how)
	end
	return table.concat(out, "; ")
end

-- Programming is told first (D14), then the log and the text.
function shadow:_changed()
	if self.on and self.o.signals then
		self.o.signals()
	end
	local text, why = self:_text(), self:_why()
	self.changes = self.changes + 1
	self.o.log.always("presence engine: %s%s", text, why ~= "" and " [" .. why .. "]" or "")
	self:_show(text)
end

function shadow:_quiet()
	if self.timer then
		self.timer:Cancel()
		self.timer = nil
	end
end

-- The next step, while there is anything it could change. A step runs a
-- millisecond after it is due: a reading of that very millisecond has come by
-- then, and the reference takes the reading first. So the engine does what the
-- reference does with the same readings at the same times, step for step.
function shadow:_arm()
	local e = self.engine
	if self.timer or not e or e:idle() then
		return
	end
	local mine
	mine = self.o.timer(math.max(e.next + 1 - self:_now(), 1), function()
		if self.timer ~= mine then
			return
		end
		local now = self:_now() -- while the timer still counts as running: a late one is a stall
		self.timer = nil
		if self.engine == e then
			-- Nobody stands behind a timer to catch an error: it ends here.
			local ok, err = pcall(function()
				e:advance(now - 1)
				self:_arm()
			end)
			if not ok then
				self:stop()
				self.o.failed(err)
			end
		end
	end)
	self.timer = mine
end

local function listed(squares)
	local out = {}
	for i, q in ipairs(squares) do
		out[i] = q[1] .. "." .. q[2]
	end
	return table.concat(out, " ")
end

local function describe(cfg)
	local zones, out = {}, { cfg.at[1] .. "," .. cfg.at[2] }
	for zone in pairs(cfg.zones) do
		zones[#zones + 1] = zone
	end
	table.sort(zones)
	for _, zone in ipairs(zones) do
		local z = cfg.zones[zone]
		out[#out + 1] = zone .. ":" .. z.role .. ":" .. listed(z.squares)
	end
	return table.concat(out, "|") .. "|" .. table.concat(cfg.unknown or {}, " "), zones
end

-- Another forget time for a door is no other setup: the engine goes on with
-- what it has counted (D28).
function shadow:_times(cfg)
	for i, d in ipairs(self.doors) do
		local forget = cfg.zones[d.zone].forget or engine.FORGET
		if forget ~= d.forget then
			d.forget = forget
			self.engine:forget_after(i, forget)
			self.o.log.always("presence engine: zone %d forgets after %d min from now on", d.zone, forget)
		end
	end
end

-- "7 entrance squares"
function shadow:_entrances()
	local n = self.engine.entrances
	return n == 0 and "no entrance squares" or many(n, "entrance square", "entrance squares")
end

-- Nor are other marks: they count for a dot first seen from now on (D31).
function shadow:_marks(cfg)
	local marks = listed(cfg.marks or {})
	if marks ~= self.marks then
		self.marks = marks
		self.engine:set_marks(cfg.marks)
		self.o.log.always("presence engine: %s from now on", self:_entrances())
	end
end

-- The waits before a signal ends, in the log's order and words (D30).
shadow.WAITS = { "up", "behind", "path" }
local SAYS = {
	up = "up ends after %d s", behind = "up ends after %d s while somebody is behind a door",
	path = "a path door ends after %d s",
}

function shadow.says(name, seconds)
	return string.format(SAYS[name], seconds)
end

function shadow:wait(name)
	if self.engine then
		self.engine:set_wait(name, (self.o.waits or {})[name])
	end
end

-- The quick answer for a setup that is the one before, table for table (the
-- model hands out the same squares for the same map).
local function same(a, b)
	if not a or a.at[1] ~= b.at[1] or a.at[2] ~= b.at[2] or a.marks ~= b.marks
		or #(a.unknown or {}) ~= #(b.unknown or {}) then
		return false
	end
	for i, zone in ipairs(b.unknown or {}) do
		if a.unknown[i] ~= zone then
			return false
		end
	end
	for zone, z in pairs(b.zones) do
		local w = a.zones[zone]
		if not w or w.role ~= z.role or w.squares ~= z.squares or w.forget ~= z.forget then
			return false
		end
	end
	for zone in pairs(a.zones) do
		if not b.zones[zone] then
			return false
		end
	end
	return true
end

function shadow:setup(cfg, why)
	if not cfg then
		why = why or "Off"
		if self.engine then
			self.o.log.always("presence engine: stopped (%s)", why)
		end
		self:_quiet()
		self.engine, self.doors, self.sig, self.cfg = nil, nil, nil, nil
		self:_show(why)
		return
	end
	if same(self.cfg, cfg) then
		return self:_show(self:_text())
	end
	local sig, zones = describe(cfg)
	self.cfg = cfg
	if sig == self.sig then
		self:_times(cfg)
		self:_marks(cfg)
		return self:_show(self:_text())
	end
	self:_quiet()
	local rest, doors, said = {}, {}, {}
	for _, zone in ipairs(zones) do
		local z = cfg.zones[zone]
		if z.role == "rest" then
			for _, q in ipairs(z.squares) do
				rest[#rest + 1] = q
			end
		else
			doors[#doors + 1] = { kind = z.role, squares = z.squares, zone = zone, forget = z.forget or engine.FORGET }
		end
		said[#said + 1] = string.format("zone %d %s (%d squares%s)", zone, z.role, #z.squares,
			(z.forget or engine.FORGET) ~= engine.FORGET and ", forgets after " .. z.forget .. " min" or "")
	end
	if #said == 0 then
		said[1] = "no zone has a role"
	end
	self.sig, self.doors, self.unknown, self.marks = sig, doors, cfg.unknown or {}, listed(cfg.marks or {})
	self.changes, self.readings, self.pointless = 0, 0, 0
	self.t0 = self:_now()
	self.engine = engine.new({ rest = rest, doors = doors, sensor = cfg.at, t0 = self.t0, marks = cfg.marks })
	for _, name in ipairs(shadow.WAITS) do
		self:wait(name)
		local seconds = (self.o.waits or {})[name]
		if seconds and seconds ~= engine.WAITS[name] then
			said[#said + 1] = shadow.says(name, seconds)
		end
	end
	said[#said + 1] = self:_entrances()
	self.engine.changed = function() self:_changed() end
	self.engine.quieted = function(_, d, still, thing)
		if thing then -- E21: a machine. Its spot is where its steady count began.
			return self.o.log.always("presence engine: dot %s at %d, %d (%s) ran on one spot without a pause: a thing, %s",
				tostring(d.id), d.bx, d.by, self:_where(d.zone),
				d.away and d.counted and "and the person who walked it there ends there" or "ignored")
		end
		self.o.log.always("presence engine: dot %s at %d, %d (%s) %s: ended", tostring(d.id), d.x, d.y,
			self:_where(d.zone), still and "stood still for 10 s" or "showed no life for 2 min")
	end
	self.o.log.always("presence engine: started %s, sensor at %d, %d; %s",
		self.on and "with its signals in programming" or "in shadow mode", cfg.at[1], cfg.at[2],
		table.concat(said, ", "))
	self:_show(self:_text())
end

-- On or shadow. The engine is the same in both and goes on as it is: only
-- whether programming hears of it changes (D27).
function shadow:live(on)
	on = on and true or false
	if on ~= (self.on or false) then
		self.on = on
		if self.engine then
			self.o.log.always("presence engine: %s",
				on and "its signals go to programming from now on" or "back in shadow mode, its signals are off in programming")
		end
	end
end

function shadow:running()
	return self.engine ~= nil
end

-- What programming hears in On: who is up, and for each door's zone whether it
-- is in use and how many people are behind it. Nil while the engine does not
-- run or runs in shadow: every signal is off then.
function shadow:signals()
	local e = self.engine
	if not e or not self.on then
		return nil
	end
	local doors = {}
	for i, d in ipairs(e.doors) do
		doors[self.doors[i].zone] = { use = d.lit, people = d.people }
	end
	return { up = e.up, doors = doors }
end

-- Debug Mode: what the engine was given and at what time of its own, counted
-- from its start, and the stamp a reading came with. With that the reference
-- can be run on the very readings this controller saw, at the moments it saw
-- them (#52).
function shadow:_trace(what, now, stamp)
	local log = self.o.log
	if log.enabled and log.enabled("debug") then
		-- %.0f: a stamp passes what %d holds after 25 days, and so does the engine's own time
		local stamped = stamp and string.format(", stamped %.0f", stamp) or ""
		log.debug("presence engine: %s at %.0f%s", what, now - self.t0, stamped)
	end
end

function shadow:reading(list, number, stamp)
	local e = self.engine
	if not e then
		return
	end
	local dots, points, ids = {}, false, {}
	for _, p in ipairs(list) do
		if p.id and not ids[p.id] then -- a number said twice is one dot: the nearer one
			ids[p.id] = true
			dots[#dots + 1] = p
			points = points or p.dyn ~= nil or p.mms ~= nil
		end
	end
	self.readings = self.readings + 1
	if #dots > 0 and not points then
		self.pointless = self.pointless + 1
	end
	local now = self:_now()
	-- Named before the rules look at it: what it changes is written after its
	-- name, and a reading the rules fail on is in the log (#52).
	self:_trace("reading " .. tostring(number or "?"), now, stamp)
	e:reading(now, dots, stamp)
	self:_arm()
end

function shadow:offline()
	local e = self.engine
	if not e then
		return
	end
	local dots = next(e.live) ~= nil
	local now = self:_now()
	e:skip(now)
	self:_trace("offline", now)
	if dots then
		self.o.log.always("presence engine: the sensor is offline; its dots are dropped, what was counted stays")
	end
	self:_arm()
end

function shadow:again()
	self.shown = nil
end

function shadow:lines()
	local e = self.engine
	if not e then
		return { "presence engine: " .. tostring(self.shown or "Off") }
	end
	local dots = 0
	for _ in pairs(e.live) do
		dots = dots + 1
	end
	return {
		"presence engine (" .. (self.on and "on" or "shadow") .. "): " .. self:_text(),
		string.format("  steps %d, changes %d, readings %d (%d without radar points), dots %d, %s", e.steps, self.changes,
			self.readings, self.pointless, dots, self.timer and "stepping" or "idle"),
	}
end

function shadow:stop()
	self:_quiet()
	self.engine, self.doors, self.sig, self.cfg = nil, nil, nil, nil
end

return shadow
