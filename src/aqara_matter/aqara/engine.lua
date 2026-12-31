-- The presence engine: from the positions of one sensor, who is up in the room
-- and who is behind a door (docs/design.md section 5.10; the rules and their
-- numbers: docs/presence-engine.md). Pure: no Control4 calls and no clock.
--
-- Held to tools/presence_ref.py on every step of
-- tests/fixtures/presence_vectors.jsonl (tests/spec/engine_spec.lua, D22). A
-- rule changes in that file first, then here, in the same order of lines.
--
--   e = engine.new({ rest = { { column, row }, ... },
--                    doors = { { kind = engine.PATH or engine.ROOM, squares = { { column, row }, ... },
--                                forget = minutes or nil }, ... },     nil: 30
--                    sensor = { x, y }, t0 = ms,
--                    marks = { { column, row }, ... } or nil })     the squares marked as entry and exit (E29)
--   e:reading(t, { { id =, x =, y =, dyn =, mms = }, ... }, stamp)   every dot the sensor has right now;
--                       t: when it arrived; stamp: the sensor's own time for it (ms), or nil.
--                       The rules look at it at once: what it changes is told before this returns
--   e:advance(t)        run the steps that are due at t
--   e:skip(t)           the sensor was out of reach: its dots are dropped, counted nowhere
--   e:forget_after(i, minutes)   door i forgets after another time; its counts stay
--   e:set_wait(name, seconds)    another wait before a signal ends: "up", "behind" or "path" (engine.WAITS);
--                                nil: its own; the counts stay (D30)
--   e:set_marks(squares)         other squares are marked: a dot first seen from now on goes by them
--   e:idle()            nothing can change before the next reading
--   e.entrances         how many entrance squares the marks come to
--   e.up, e.doors[i].lit, .people, .unknown        the signals
--   e.changed = function(e, step) end              after a look or a step that changed one of them
--   e.quieted = function(e, dot, still, thing) end when the engine ends a dot itself; still: at a room door;
--                                                  thing: as a thing that runs on one spot
--
-- Places are whole centimetres and times whole milliseconds, compared as whole
-- numbers; only the size scores are fractions, added up in the reference's order.
local engine = {}

local floor, sqrt = math.floor, math.sqrt

local STEP = 250 -- ms between two steps
local CELL, X0, COLS, ROWS = 50, -400, 16, 20 -- the sensor's grid
local FLOOR, REST, RING, NEAR = 0, 1, 2, 3 -- what a square is; door i: strip 2 + 2 i, apron 3 + 2 i
local PATH, ROOM = "path", "room"
local LONG_AGO = 1073741824

-- The rules' numbers, in steps where they are times. The first three are what a running engine starts with: set_wait().
local HOLD = 80 -- a path door's signal ends
local UP_HOLD = 180 -- "somebody is up" ends
local UP_HOLD_BEHIND = 720 -- the same while somebody is counted behind a door
local STIR = 40 -- and not within this of a stir of a dot out on the floor ...
local STIR_MOST = 240 -- ... which puts the end off by no more than this
local MOST = 2
local EMPTY = 12
local FORGET = 7200 -- a door that names no time of its own
local FORGET_UNKNOWN = 1200 -- or the door's own time if that is shorter
local RING_SQUARES = 1
local PICKUP_SQUARES = 4
local ENTRY_DOOR = 1 -- a mark this close to a door's strip, or on it, is left out
local ENTRY_SQUARES = 1 -- around every other mark: a dot first seen here is a newcomer at an entrance
local ENTRY_LIVE = 2 -- and raises "somebody is up" at this many live readings

-- The tracker's and the size test's numbers (cm, ms, radar points).
local SLIP = 60000 -- about one gap, the sensor's clock is believed while the two clocks differ by no more than this
local JUMP2 = 200 * 200
local BACK, BACK_MIN = 600, 150
local WALK2, ANY2 = 40 * 40, 8 * 8
local BAND0, BAND1, BAND_REST, FAR = 50 * 50, 380 * 380, 450 * 450, 450 * 450
local BESIDE2 = 60 * 60
local GATE2 = 30 * 30
local CARRY_MS = 2000 -- what a dot returned on its way there counts if it got there within this of leaving its rest
local EDGE2 = 15 * 15 -- before that, two samples of a person running, the second further out and this far on
local SPOT2 = 50 * 50 -- one spot: closer than this to where a dot was first seen, or to where its steady count began
local MOVED2 = 75 * 75
local QUICK2, QUICK_MS = 75 * 75, 4000
local SHORT2, SHORT_MS, STRIDES = 45 * 45, 2000, 3 -- the same for a dot whose last so many samples each went further
local STILL_MS = 10000 -- still for this long: beside a rest zone it rests, in a room door's strip it is ended
local KEEP_MS = 10000 -- what a dot showed of its size is kept for this long inside a rest zone
local QUIET_MS = 120000 -- outside a rest zone, no sign of life for this long: the dot is ended
local THING, THING_PTS, THING_DROP = 300, 40, 30 -- samples on one spot that make a thing; their points; a weaker one
local LIFE, LIFE2 = 5, 10 * 10 -- a sign of life: more points than this, or further from where the quiet began
local WAKE, WAKE2 = 30, 30 * 30 -- what brings an ended dot back: so many points, or so far from where it was ended
local MID, WIDTH, STRONG, LIMIT = 60, 25, 130, 3
local BIG, SMALL, BIG_QUICK = 2, -3, 1
local USUAL_R0, USUAL_P0, USUAL_R1, USUAL_P1 = 290, 105, 350, 43

engine.STEP, engine.PATH, engine.ROOM = STEP, PATH, ROOM
engine.FLOOR, engine.REST, engine.RING, engine.NEAR = FLOOR, REST, RING, NEAR
engine.FORGET = FORGET * STEP / 60000 -- minutes
-- In seconds: what set_wait() can change.
engine.WAITS = { up = UP_HOLD * STEP / 1000, behind = UP_HOLD_BEHIND * STEP / 1000, path = HOLD * STEP / 1000 }
engine.COLS, engine.ROWS, engine.CELL, engine.X0 = COLS, ROWS, CELL, X0

local function clamp(v, lo, hi)
	if v < lo then
		return lo
	elseif v > hi then
		return hi
	end
	return v
end

local function abs(v)
	return v < 0 and -v or v
end

-- The door a strip or an apron belongs to.
local function door_of(zone)
	return (zone - zone % 2) / 2 - 1
end

-- The engine's map of the sensor's grid, from the drawn zones alone: a list of
-- ROWS * COLS values, row after row. Ring: the free squares next to a rest
-- square, corners included. Apron of a door: the free squares that share an
-- edge with its strip; one that touches two doors goes to the later one. Near
-- floor: the free squares within four of any strip.
function engine.derive(rest, doors)
	local g, drawn = {}, {}
	for i = 1, ROWS * COLS do
		g[i] = FLOOR
	end
	for _, q in ipairs(rest) do
		g[q[2] * COLS + q[1] + 1] = REST
	end
	for i, d in ipairs(doors) do
		for _, q in ipairs(d.squares) do
			g[q[2] * COLS + q[1] + 1] = 2 + 2 * i
		end
	end
	for i = 1, ROWS * COLS do
		drawn[i] = g[i]
	end
	for r = 0, ROWS - 1 do
		for c = 0, COLS - 1 do
			local at = r * COLS + c + 1
			if drawn[at] == FLOOR then
				for _, q in ipairs(rest) do
					if abs(c - q[1]) <= RING_SQUARES and abs(r - q[2]) <= RING_SQUARES then
						g[at] = RING
						break
					end
				end
			end
		end
	end
	for r = 0, ROWS - 1 do
		for c = 0, COLS - 1 do
			local at = r * COLS + c + 1
			if g[at] == FLOOR then
				for i, d in ipairs(doors) do
					for _, q in ipairs(d.squares) do
						if abs(c - q[1]) + abs(r - q[2]) == 1 then
							g[at] = 3 + 2 * i
							break
						end
					end
				end
			end
		end
	end
	for r = 0, ROWS - 1 do
		for c = 0, COLS - 1 do
			local at = r * COLS + c + 1
			if g[at] == FLOOR then
				for _, d in ipairs(doors) do
					for _, q in ipairs(d.squares) do
						if abs(c - q[1]) <= PICKUP_SQUARES and abs(r - q[2]) <= PICKUP_SQUARES then
							g[at] = NEAR
						end
					end
				end
			end
		end
	end
	return g
end

local E = {}
E.__index = E

local function forget_steps(minutes)
	return minutes and floor(minutes * 60000 / STEP) or FORGET
end

-- o: { rest, doors, sensor, t0 } as in the head of the file.
function engine.new(o)
	local self = setmetatable({}, E)
	self.rest = {}
	for i, q in ipairs(o.rest) do
		self.rest[i] = { X0 + CELL * q[1], CELL * q[2] }
	end
	self.sx, self.sy = o.sensor[1], o.sensor[2]
	self.grid = engine.derive(o.rest, o.doors)
	self.doors = {}
	for i, d in ipairs(o.doors) do
		self.doors[i] = {
			kind = d.kind, lit = false,
			forget = forget_steps(d.forget), -- people are forgotten this many steps after the last activity
			people = 0, -- counted behind the door
			unknown = 0, -- bodies that walked in and were never shown person-sized (room doors only)
			quiet = LONG_AGO, -- steps since the last activity at the door
			people0 = 0, unknown0 = 0,
			went_in = 0, went_unknown = 0, came_out = 0, walked_out = 0, activity = false,
		}
	end
	-- A dot first seen on the near floor is picked up for the nearest room
	-- door, the later one on a tie.
	self.pick = {}
	for r = 0, ROWS - 1 do
		for c = 0, COLS - 1 do
			local at = r * COLS + c + 1
			if self.grid[at] == NEAR then
				local best, who
				for i, d in ipairs(o.doors) do
					if d.kind == ROOM then
						local near = LONG_AGO
						for _, q in ipairs(d.squares) do
							local far = math.max(abs(c - q[1]), abs(r - q[2]))
							if far < near then
								near = far
							end
						end
						if best == nil or near <= best then
							best, who = near, i
						end
					end
				end
				self.pick[at] = who
			end
		end
	end
	self.strips = {}
	for _, d in ipairs(o.doors) do
		for _, q in ipairs(d.squares) do
			self.strips[#self.strips + 1] = q
		end
	end
	self:set_marks(o.marks)
	self.waits = { up = UP_HOLD, behind = UP_HOLD_BEHIND, path = HOLD } -- set_wait()
	self.up = false
	self.calm = LONG_AGO -- steps since the last walker
	self.stir = LONG_AGO -- steps since a dot out on the floor, not called small, moved or appeared
	self.live = {} -- the sensor's id -> dot
	self.gone = {} -- dots that ended since the last step
	self.asleep = {} -- the sensor's id -> where a dot stood when the engine ended it itself: { x, y, as a thing }
	self.settled = false -- the rules have seen the dots as they are: a look or a step since the last change
	self.read_t, self.read_stamp, self.read_at = nil, nil, nil -- the reading before: arrival, stamp, its time
	self.next = o.t0 or 0 -- when the next step is due
	self.steps = 0
	return self
end

-- One dot of the sensor, from the reading it first appears in to the reading
-- it is missing from.
local function dot(id, x, y, woken, away)
	return {
		id = id, x = x, y = y, fx = x, fy = y,
		woken = woken, -- the engine had ended this dot itself: it is not new to the sensor, and gets no credit
		away = away, -- it has come away: 50 cm from where it was first seen, or first seen inside a rest zone
		bx = x, by = y, steady = 0, -- where its steady count began, and the count
		spot = nil, -- the spot of the thing whose dot this was, until it has come away
		origin = nil, -- that spot, kept: the door it may have come out of is looked for there too
		px = nil, py = nil, pp = nil, -- the sample of its previous reading: x, y, points
		t = nil, -- when it was last sampled
		life = nil, ax = x, ay = y, -- the last sign of life, and where the quiet since began
		entry = false, alive = 0, -- a newcomer at a marked entrance who has raised nothing yet; its live readings
		entered = false, -- it raises "up" as that newcomer, at this very look: for the log
		back = {}, -- { t, x, y } of the last 0.6 s
		moved = false, -- has walked 75 cm from where it was first seen
		far = false, -- beyond 4.5 m from the sensor
		e_walk = 0, verdict = 0, was_big = false, -- the main score: walking samples clear of a rest zone
		e_side = 0, side_big = false, -- the same, counting beside the rest zone too
		held = 0, -- what it returned beside the rest zone before it had come 30 cm
		edge2 = nil, -- its last walking sample there: how far from the zone, squared, if a person's by itself
		e_quick = 0, quick = 0, -- every moving sample: one good one is enough (used at a room door)
		e_lean = 0, lean = false, -- every moving sample, scaled by range: the returns so far lean small
		last_move = nil, -- when it last moved at all
		stir = not woken, -- it has moved, or appeared, since the rules last looked
		inside_since = nil, -- since when it has been inside a rest zone
		out = false, ox = 0, oy = 0, ot = 0, come2 = 0, -- it has left its last rest: from where and when, how far since
		way2 = 0, strides = 0, -- how far off it was at its last sample; walking samples running, each further off
		rested = false, -- it has rested at least once: only then is there a rest it left
		out_far = false, quick_off = false,
		-- what the rules keep about it
		seen = false, -- a step has seen it
		zone = FLOOR,
		big = false, small = false,
		counted = false, -- it counted as a person at the last step
		had_moved = false, -- "moved" at the last step
		far_open = false, far_trust = false, -- seen far out in the open; and has walked since
		pending = nil, -- the door it came out of, while that is not yet credited
		looked_out = nil, -- the room door it came out of without being credited
		pick = nil,
	}
end

-- Every signal and count as one number: 0 when all is off and nobody counted.
function E:signature()
	local s = self.up and 1 or 0
	for _, d in ipairs(self.doors) do
		s = s * 18 + (d.lit and 9 or 0) + d.people * 3 + d.unknown
	end
	return s
end

-- Nothing can change before the next reading: every signal is off, nobody is
-- counted, and the rules have seen the dots as they are. The steps until then
-- only count time, so they are taken at a stroke.
function E:idle()
	return self.settled and #self.gone == 0 and self:signature() == 0
end

-- ---- the size test, on every sample

local function rest2(self, x, y)
	local best = LONG_AGO
	for _, q in ipairs(self.rest) do
		local dx = math.max(q[1] - x, 0, x - (q[1] + CELL))
		local dy = math.max(q[2] - y, 0, y - (q[2] + CELL))
		local d2 = dx * dx + dy * dy
		if d2 < best then
			best = d2
		end
	end
	return best
end

local function sample(self, d, t, x, y, pts)
	local back = d.back
	while back[1] and back[1][1] < t - BACK do
		table.remove(back, 1)
	end
	local walking, moving = false, false
	if back[1] and t - back[1][1] > BACK_MIN then
		local dt = t - back[1][1]
		local dx, dy = x - back[1][2], y - back[1][3]
		local d2 = (dx * dx + dy * dy) * 1000000
		walking, moving = d2 > WALK2 * dt * dt, d2 > ANY2 * dt * dt
	end
	back[#back + 1] = { t, x, y }
	d.x, d.y = x, y
	-- A reading that repeats the dot's last sample is no new measurement.
	local fresh = not (d.px == x and d.py == y and d.pp == pts)
	d.px, d.py, d.pp, d.t = x, y, pts, t
	if d.life == nil or (fresh and pts > LIFE) or (x - d.ax) * (x - d.ax) + (y - d.ay) * (y - d.ay) > LIFE2 then
		d.life, d.ax, d.ay = t, x, y
	end
	if fresh and pts > LIFE then
		d.alive = d.alive + 1
	end
	local r2 = (x - self.sx) * (x - self.sx) + (y - self.sy) * (y - self.sy)
	local near = rest2(self, x, y)
	local inside, beside = near == 0, near < BESIDE2
	local band = BAND0 <= r2 and r2 < BAND1
	d.far = r2 >= FAR
	local first2 = (x - d.fx) * (x - d.fx) + (y - d.fy) * (y - d.fy)
	if first2 >= SPOT2 then
		d.away = true
	end
	if first2 >= MOVED2 then
		d.moved = true
	end
	-- The steady count, outside a rest zone: samples of 40 points or more
	-- within 50 cm of where the count began.
	if inside then
		d.steady = 0
	else
		if d.steady == 0 or (x - d.bx) * (x - d.bx) + (y - d.by) * (y - d.by) >= SPOT2 then
			d.bx, d.by, d.steady = x, y, 0
		end
		if fresh then
			d.steady = pts >= THING_PTS and d.steady + 1 or math.max(d.steady - THING_DROP, 0)
		end
	end
	local add = clamp((pts - MID) / WIDTH, -1, 1)
	local strong = pts >= STRONG and not beside
	-- The main score and the quick one: clear of the rest zone only. What they
	-- showed is forgotten once the dot went into a rest zone 10 s ago and no
	-- reading has shown it outside since: on its way through one it keeps that.
	if d.inside_since ~= nil and t - d.inside_since >= KEEP_MS then
		d.e_walk, d.verdict, d.was_big = 0, 0, false
		d.e_quick, d.quick = 0, 0
		d.e_lean, d.lean = 0, false
	end
	if inside then
		if d.inside_since == nil then
			d.inside_since = t
		end
	else
		d.inside_since = nil
		if fresh and band and walking and not beside then
			d.e_walk = clamp(d.e_walk + (strong and BIG + LIMIT or add), -LIMIT, LIMIT)
			if d.e_walk >= BIG then
				d.verdict, d.was_big = 1, true
			elseif d.e_walk <= SMALL then
				d.verdict = 2
			end
		end
		if fresh and band and moving and not beside then
			d.e_quick = clamp(d.e_quick + (strong and BIG_QUICK + LIMIT or add), -LIMIT, LIMIT)
			if d.e_quick >= BIG_QUICK then
				d.quick = 1
			elseif d.e_quick <= SMALL then
				d.quick = 2
			end
			local r = sqrt(r2)
			local usual
			if r <= USUAL_R0 then
				usual = USUAL_P0
			elseif r >= USUAL_R1 then
				usual = USUAL_P1
			else
				usual = (USUAL_P1 - USUAL_P0) / (USUAL_R1 - USUAL_R0) * (r - USUAL_R0) + USUAL_P0
			end
			d.e_lean = clamp(d.e_lean + clamp((pts * USUAL_P0 / usual - MID) / WIDTH, -1, 1), -LIMIT, LIMIT)
		end
		d.lean = d.e_lean < 0
	end
	if moving then
		d.stir = true
	end
	-- Resting: inside a rest zone, or still for 10 s right beside one.
	if d.last_move == nil or moving then
		d.last_move = t
	end
	if inside or (beside and t - d.last_move >= STILL_MS) then
		d.out = false
		d.e_side, d.side_big, d.held, d.edge2 = 0, false, 0, nil
		d.quick_off = false
		d.rested = true
		return
	end
	if not d.out then
		d.out, d.ox, d.oy, d.ot, d.come2 = true, x, y, t, 0
		d.out_far, d.quick_off = r2 >= FAR, false
	end
	local come2 = (x - d.ox) * (x - d.ox) + (y - d.oy) * (y - d.oy)
	if come2 > d.come2 then
		d.come2 = come2
	end
	-- Off the far side of a rest zone (E6): 75 cm within 4 s, or 45 cm within
	-- 2 s for a dot that has rested, if its last three samples were walking and
	-- each went further off (E27).
	d.strides = (walking and come2 > d.way2) and d.strides + 1 or 0
	d.way2 = come2
	if d.out_far then
		local gone = t - d.ot
		if gone <= QUICK_MS and come2 >= QUICK2 then
			d.quick_off = true
		elseif d.rested and gone <= SHORT_MS and come2 >= SHORT2 and d.strides >= STRIDES then
			d.quick_off = true
		end
	end
	-- The bed-side score: also beside the rest zone (out to 4.5 m there), once
	-- the dot has come 30 cm. What it returned on the way is held back, and
	-- counts with its first sample from there on if that one is a person's by
	-- itself and the dot left its rest no more than 2 s ago: somebody stepping
	-- off a bed (E24). Two walking samples running on the way, each a person's
	-- by itself, the second further from the zone and 15 cm from where the dot
	-- left, settle it at once: somebody who keeps going (E27).
	if fresh and (band or (beside and BAND0 <= r2 and r2 < BAND_REST)) and walking then
		if beside and d.come2 < GATE2 then
			d.held = d.held + add
			local further = d.edge2 and near > d.edge2
			d.edge2 = add >= 1.0 and near or nil
			if add >= 1.0 and further and come2 >= EDGE2 and t - d.ot <= CARRY_MS then
				d.side_big, d.e_side, d.held = true, LIMIT, 0
			end
		else
			if add >= 1.0 and d.held > 0 and t - d.ot <= CARRY_MS then
				add = add + d.held
			end
			d.held = 0
			d.e_side = clamp(d.e_side + (strong and BIG + LIMIT or add), -LIMIT, LIMIT)
			if d.e_side >= BIG then
				d.side_big = true
			end
		end
	end
end

-- ---- the rules, on every step

local function square(x, y)
	return clamp(floor((x - X0) / CELL), 0, COLS - 1), clamp(floor(y / CELL), 0, ROWS - 1)
end

local function ended(self, id)
	local d = self.live[id]
	self.live[id] = nil
	if d.seen then
		self.gone[#self.gone + 1] = d
	end
end

-- 0. Dots the engine ends itself, as if the sensor had dropped them. Only a
-- reading tells: while the sensor is silent, nothing is ended (E14). Such a dot
-- starts anew on a sample of 30 points, or 30 cm away.
-- - Outside a rest zone, shown by a reading 2 min after its last sign of life:
--   the tracker leaves dots behind, on the floor and at a door somebody walked
--   through.
-- - In a room door's strip, shown by a reading 10 s after it last moved: its
--   body has gone through the door or stands still in it, and what moves the
--   dot next may be something else.
-- - A thing (E21): outside a rest zone, 300 steady samples on one spot. A
--   machine runs without a pause, a person or a pet does not. It is counted
--   nowhere, not even at a door, and starts anew only 50 cm from its spot: what
--   leaves with its dot is somebody who stood beside it. A dot that walked to
--   the spot as a person has ended there like any dot the sensor drops: the
--   sensor left their dot on the machine.
local function end_own(self)
	local doors = self.doors
	for id, d in pairs(self.live) do
		if d.steady >= THING then
			if d.away and d.counted then
				ended(self, id)
			else
				self.live[id] = nil
			end
			self.asleep[id] = { d.bx, d.by, true }
			if self.quieted then
				self.quieted(self, d, false, true)
			end
		else
			local z = d.zone
			local still = z >= 4 and z % 2 == 0 and doors[door_of(z)].kind == ROOM and d.t - d.last_move >= STILL_MS
			if still or (d.inside_since == nil and d.t - d.life >= QUIET_MS) then
				ended(self, id)
				self.asleep[id] = { d.x, d.y, false }
				if self.quieted then
					self.quieted(self, d, still, false)
				end
			end
		end
	end
end

-- 1. Dots that ended at a door: somebody went in. A person is somebody the engine saw walk there: a dot that
-- counts in a room door's strip and is lost there without having come away is an unknown body (E25).
local function went_in(self)
	local doors = self.doors
	for _, g in ipairs(self.gone) do
		local i = g.zone >= 4 and door_of(g.zone) or nil
		if i ~= nil then
			local strip = g.zone % 2 == 0
			local dr = doors[i]
			local counts = g.counted and g.pending == nil
			local person = counts and g.away
			if person then
				dr.went_in = dr.went_in + 1
			end
			if dr.kind == ROOM and strip and (g.had_moved or counts) then
				dr.activity = true
				if not person and not (g.looked_out == i and dr.people0 + dr.unknown0 > 0) then
					dr.went_unknown = dr.went_unknown + 1
				end
			end
		end
	end
	self.gone = {}
end

-- 2. Dots first seen at a door somebody is counted behind: somebody came out,
-- once the dot shows what it is.
local function came_out(self)
	local doors = self.doors
	for _, d in pairs(self.live) do
		local born = not d.seen
		local c, r = square(d.x, d.y)
		local own = r * COLS + c + 1
		d.zone = self.grid[own]
		d.big = d.was_big
		d.small = d.verdict == 2 and not d.was_big
		d.pick = nil
		if born then
			-- The door it may have come out of is the one whose ground it is
			-- first seen on. What leaves a thing's spot was hidden in the thing's
			-- dot: for that, the ground of the spot is looked at as well (E21).
			local grounds = { own }
			if d.origin ~= nil then
				local oc, orow = square(d.origin[1], d.origin[2])
				grounds[2] = orow * COLS + oc + 1
			end
			for _, at in ipairs(grounds) do
				local z = self.grid[at]
				if z >= 4 then
					local i = door_of(z)
					local dr = doors[i]
					local behind = dr.people0
					if dr.kind ~= PATH then
						behind = behind + dr.unknown0
					end
					if behind > 0 then
						d.pending = i
					end
				elseif z == NEAR and self.pick[at] then
					local i = self.pick[at]
					if doors[i].people0 + doors[i].unknown0 > 0 then
						d.pending, d.pick = i, i
					end
				end
				if d.pending ~= nil then
					break
				end
			end
			if d.pending ~= nil and doors[d.pending].kind == ROOM then
				d.looked_out = d.pending
			end
		end
		if d.pending ~= nil then
			local dr = doors[d.pending]
			-- Shown person-sized: by the main score, or by the bed-side score while
			-- the dot is not shown small (E30).
			if dr.kind == PATH then
				-- The wait lasts as long as the dot: a person half hidden by the door frame looks small at first (E23).
				if (d.big or (d.side_big and not d.small)) and d.away then
					dr.came_out = dr.came_out + 1
					d.pending = nil
				end
			elseif (d.big or (d.side_big and not d.small)) and d.away then
				dr.came_out = dr.came_out + 1
				d.pending, d.looked_out = nil, nil
			elseif d.moved and not d.woken and dr.people0 == 0 and dr.unknown0 > 0 then
				dr.walked_out = dr.walked_out + 1
				d.pending, d.looked_out = nil, nil
			elseif d.small and dr.unknown0 == 0 then
				d.pending = nil
			end
		end
	end
end

-- 3. The counts.
local function count(self)
	for _, dr in ipairs(self.doors) do
		if dr.kind == PATH then
			dr.people = math.min(math.max(dr.people - dr.came_out, 0) + dr.went_in, MOST)
		else
			local k = math.min(dr.came_out, dr.people)
			dr.people = dr.people - k
			dr.unknown = math.max(dr.unknown - (dr.came_out - k), 0)
			if dr.people0 == 0 then
				dr.unknown = math.max(dr.unknown - dr.walked_out, 0)
			end
			dr.people = math.min(dr.people + dr.went_in, MOST)
			dr.unknown = math.min(dr.unknown + dr.went_unknown, MOST)
		end
	end
end

-- 4. Which dots count as a person, and which of them are up and about. Gives
-- one of the walkers, or nil.
local function walkers(self)
	local doors = self.doors
	local walker
	for _, d in pairs(self.live) do
		local z = d.zone
		local resting = z == REST
		local open_floor = z ~= REST and z ~= RING
		d.far_open = (d.far_open or (d.far and not d.lean and open_floor)) and not resting
		d.far_trust = ((d.far_trust and not d.small) or (d.far_open and d.moved and open_floor)) and not resting
		local side = d.side_big and not d.small
		local big = d.big or side
		local unknown = not big and not d.small
		local quick_off = d.quick_off and not d.lean
		-- Nobody before it has come away from where it was first seen: a
		-- machine is a dot too (E21). The quick score is enough at the door a
		-- dot came out of while somebody was counted behind it, and in a room
		-- door's strip, where it counts for that door at once: the strip is
		-- the owner's own drawing. Nothing is taken for a person at first
		-- sight: a pet turns up at a door too.
		local quick = d.quick == 1 and not (d.small or d.woken)
		local own_strip = z >= 4 and z % 2 == 0 and doors[door_of(z)].kind == ROOM
		local out_of = z >= 4 and d.pending == door_of(z)
		d.counted = (quick and own_strip)
			or (d.away and (big or (unknown and (d.far_trust or quick_off)) or (quick and out_of)))
		local walks = d.away and ((d.counted and open_floor) or (z == RING and (side or (quick_off and unknown))))
		-- A newcomer at a marked entrance (E29) raises "up" once, as a walker
		-- does, come away or not. They are not counted for it, and are no walker
		-- from then on: that takes what it takes everybody.
		if resting then
			d.entry = false
		end
		d.entered = false
		if d.entry and d.alive >= ENTRY_LIVE and not (d.small or d.lean) and open_floor then
			d.entry = false
			d.entered = not walks
		end
		if walks or d.entered then
			if walker == nil or d.id < walker.id then
				walker = d
			end
		end
	end
	return walker
end

-- 5. The signals.
local function signals(self, walker, tick)
	local doors = self.doors
	self.calm = walker and 0 or math.min(self.calm + tick, LONG_AGO)
	local stirs = false
	for _, d in pairs(self.live) do
		if d.stir and d.zone ~= REST and d.zone ~= RING and not d.small then
			stirs = true
		end
	end
	self.stir = stirs and 0 or math.min(self.stir + tick, LONG_AGO)
	for i, dr in ipairs(doors) do
		local strip = 2 + 2 * i
		if dr.kind == PATH then
			local at, person = false, false
			for _, d in pairs(self.live) do
				if d.zone == strip or d.zone == strip + 1 then
					at = true
				end
				if d.counted and d.zone == strip then
					person = true
				end
			end
			dr.quiet = at and 0 or math.min(dr.quiet + tick, LONG_AGO)
			if person then
				dr.lit = true
				self.up = true
			end
		else
			local at, shown = false, false
			for _, d in pairs(self.live) do
				if d.zone == strip then
					at = true
					if d.counted or d.moved then
						shown = true
					end
				end
			end
			local entered = dr.went_in > 0 or dr.activity
			-- Somebody a look finds going in has gone in at the step that is
			-- due next: the quiet counts from there.
			if at then
				dr.quiet = 0
			elseif entered then
				dr.quiet = tick - 1
			else
				dr.quiet = math.min(dr.quiet + tick, LONG_AGO)
			end
			if entered or shown then
				dr.lit = true
			end
			if dr.quiet >= math.min(FORGET_UNKNOWN, dr.forget) then
				dr.unknown = 0
			end
			if dr.quiet >= dr.forget then
				dr.people = 0
			end
			local empty = not at and dr.quiet >= EMPTY and dr.people + dr.unknown == 0
			if dr.lit and (empty or dr.quiet >= dr.forget) then
				dr.lit = false
			end
		end
	end
	if walker then
		self.up = true
	end
	local behind = false
	for _, dr in ipairs(doors) do
		if dr.kind == PATH then
			local forgotten = dr.lit and dr.quiet >= dr.forget
			if forgotten then
				dr.people = 0
			end
			if dr.lit and ((dr.people == 0 and not walker and self.calm >= self.waits.path) or forgotten) then
				dr.lit = false
			end
		end
	end
	for _, dr in ipairs(doors) do
		if dr.people > 0 then
			behind = true
		end
	end
	-- Not while somebody out on the floor stirs who may be a person coming back
	-- into view (E28).
	local hold = behind and self.waits.behind or self.waits.up
	if self.up and not walker and self.calm >= hold and (self.stir >= STIR or self.calm >= hold + STIR_MOST) then
		self.up = false
	end
end

-- tick: 1, or 0 for a look, in which no time passes.
local function step(self, tick)
	for _, dr in ipairs(self.doors) do
		dr.people0, dr.unknown0 = dr.people, dr.unknown
		dr.went_in, dr.went_unknown, dr.came_out, dr.walked_out = 0, 0, 0, 0
		dr.activity = false
	end
	end_own(self)
	went_in(self)
	came_out(self)
	count(self)
	self.walker = walkers(self) -- for whoever writes the log: the rules do not read it
	signals(self, self.walker, tick)
	for _, d in pairs(self.live) do
		d.seen = true
		d.had_moved = d.moved
		d.stir = false
	end
end

-- ---- readings and time

local function run(self, t, included)
	local ahead = t - self.next
	if ahead < 0 then
		return
	end
	local due = floor(ahead / STEP)
	if included or ahead % STEP ~= 0 then
		due = due + 1
	end
	while due > 0 do
		if self:idle() then
			self.calm = math.min(self.calm + due, LONG_AGO)
			for _, dr in ipairs(self.doors) do
				dr.quiet = math.min(dr.quiet + due, LONG_AGO)
			end
			self.steps = self.steps + due
			self.next = self.next + due * STEP
			return
		end
		local before = self:signature()
		step(self, 1)
		self.settled = true
		self.steps = self.steps + 1
		self.next = self.next + STEP
		due = due - 1
		if self.changed and self:signature() ~= before then
			self.changed(self, self.steps - 1)
		end
	end
end

-- A reading has arrived. The rules look at it now, as a step would, but no
-- time passes: what it changes is told at once and does not wait for the
-- quarter second to end (#68), and of readings that come in a bunch none is
-- passed over (D26). What changes counts for the step that is due next.
local function look(self)
	local before = self:signature()
	step(self, 0)
	self.settled = true
	if self.changed and self:signature() ~= before then
		self.changed(self, self.steps)
	end
end

-- The time a reading counts from: the sensor's. Everything a dot is timed by
-- (its speed, how long it has been still, quiet or inside a rest zone) is the
-- time between two readings, and that is the difference of the sensor's
-- stamps: a reading that reaches the engine late has still measured what it
-- measured. The engine's own clock says the time between two readings where
-- one of them has no stamp, where the stamp ran backwards, and where the two
-- clocks differ about it by more than a minute: the sensor started again, or
-- a clock was set.
local function time_of(self, t, stamp)
	local at = t
	if self.read_t ~= nil then
		local gap = math.max(t - self.read_t, 0)
		local before = self.read_stamp
		if stamp ~= nil and before ~= nil and stamp >= before and abs(stamp - before - gap) <= SLIP then
			gap = stamp - before
		end
		at = self.read_at + gap
	end
	self.read_t, self.read_stamp, self.read_at = t, stamp, at
	return at
end

-- One dot of a reading.
local function target(self, t, id, x, y, pts)
	local at = self.asleep[id]
	local woken, spot = at ~= nil, nil
	if at ~= nil then
		local near2 = (x - at[1]) * (x - at[1]) + (y - at[2]) * (y - at[2])
		if at[3] then
			if near2 < SPOT2 then
				return -- still the thing on its spot
			end
			woken, spot = false, at -- what leaves a thing's spot with its dot is new to the engine
		elseif pts < WAKE and near2 < WAKE2 then
			return -- still nothing there
		end
		self.asleep[id] = nil
	end
	local d = self.live[id]
	if d ~= nil and d.spot ~= nil then
		if d.away then
			d.spot = nil
		elseif (x - d.spot[1]) * (x - d.spot[1]) + (y - d.spot[2]) * (y - d.spot[2]) < SPOT2 then
			self.live[id] = nil -- back on the spot before it came away: the thing again, counted nowhere
			self.asleep[id] = { d.spot[1], d.spot[2], true }
			return
		end
	end
	if d ~= nil and (x - d.x) * (x - d.x) + (y - d.y) * (y - d.y) > JUMP2 then
		ended(self, id)
		d = nil
	end
	if d == nil then
		d = dot(id, x, y, woken, rest2(self, x, y) == 0)
		d.spot, d.origin = spot, spot
		local c, r = square(x, y)
		d.entry = not woken and spot == nil and self.entrance[r * COLS + c + 1] ~= nil
		self.live[id] = d
	end
	sample(self, d, t, x, y, pts)
end

-- One positions reading: every dot the sensor has right now. t: when it
-- arrived, on the engine's clock: that decides which step counts its time.
-- stamp: the sensor's own time for it, in ms on the sensor's clock, where it
-- gives one. The rules look at it at once.
function E:reading(t, targets, stamp)
	run(self, t, false)
	t = time_of(self, t, stamp)
	local ids = {}
	for _, p in ipairs(targets) do
		ids[p.id] = true
		target(self, t, p.id, p.x, p.y, (p.dyn or 0) + (p.mms or 0))
	end
	for id in pairs(self.live) do
		if not ids[id] then
			ended(self, id)
		end
	end
	for id in pairs(self.asleep) do
		if not ids[id] then
			self.asleep[id] = nil
		end
	end
	look(self)
end

-- The owner has set another forget time for door i (nil: 30 min). What is
-- counted stays, and so does the time that has passed since the last activity
-- there: the next step goes by the new time.
function E:forget_after(i, minutes)
	self.doors[i].forget = forget_steps(minutes)
end

local function near(c, r, squares, n)
	for _, q in ipairs(squares) do
		if abs(c - q[1]) <= n and abs(r - q[2]) <= n then
			return true
		end
	end
	return false
end

-- The entrance squares (E29): the squares marked as entry and exit and those
-- touching them, corners included, that are neither a rest zone or its ring
-- nor a door's strip or apron. A mark on a door's strip or touching one is
-- left out before that: who is behind a door is counted there. The owner can
-- mark others while the engine runs: a dot first seen from then on goes by
-- them, and nothing else changes.
function E:set_marks(marks)
	local use = {}
	for _, q in ipairs(marks or {}) do
		if not near(q[1], q[2], self.strips, ENTRY_DOOR) then
			use[#use + 1] = q
		end
	end
	self.entrance, self.entrances = {}, 0
	for r = 0, ROWS - 1 do
		for c = 0, COLS - 1 do
			local at = r * COLS + c + 1
			local z = self.grid[at]
			if (z == FLOOR or z == NEAR) and near(c, r, use, ENTRY_SQUARES) then
				self.entrance[at], self.entrances = true, self.entrances + 1
			end
		end
	end
end

-- Another wait before a signal ends (D30): "up", "behind" (the same while
-- somebody is counted behind a door) or "path" (a path door's signal). nil:
-- what the rules say. Counts and clocks stay: the next step goes by it.
function E:set_wait(name, seconds)
	self.waits[name] = floor((seconds or engine.WAITS[name]) * 1000 / STEP)
end

-- Run the steps that are due at time t.
function E:advance(t)
	run(self, t, true)
end

-- The sensor was out of reach: once the steps before t have run, every dot is
-- dropped without being counted anywhere. The signals and the counts stay, and
-- time goes on at t.
function E:skip(t)
	run(self, t, false)
	self.live = {}
	self.gone = {}
	self.asleep = {}
	self.settled = false
	self.next = t
end

return engine
