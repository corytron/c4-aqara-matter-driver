-- One sensor's people who only lie still and stay counted. docs/design.md
-- section 5.9 and D17; docs/edge-cases-fp400.md F19. No Control4 calls.
--
--   local s = still.new()
--   s:reading(list, now)     positions as model.positions gives them; true when a count may have changed
--   s:count(place, n, now)   the sensor's count of a place (0 the room, else the zone) -> the count with them
--   s:kept(place)            how many of them are in it
--   s:empty(place)           the sensor says nobody is there
--   s:only(zones)            the zones there are, { [n] = ... }: people of others are given up
--   s:expire(now)            true when they were given up because no positions came
--
-- Times in milliseconds. What the sensor does, always in this order: the
-- position says "too still", the count falls 0.08 s later, the position goes
-- 0.2 s after that. Found again: a new position, then the higher count.

local still = {}
still.__index = still

still.TOO_STILL, still.WALKED_OUT = 3, 8 -- why a position goes
still.FALLS = 2000 -- the count falls within this
still.RISES = 5000 -- the count rises within this after somebody was found
still.NEAR = 150 -- cm
still.REMEMBERED = 600000 -- one that went without a reason
still.SILENCE = 180000 -- without positions nothing is known

local ROOM = 0

function still.new()
	return setmetatable({ people = {}, last = {} }, still)
end

local function counted(p)
	return next(p.places) ~= nil
end

function still:_drop(p)
	for i, other in ipairs(self.people) do
		if other == p then
			table.remove(self.people, i)
			return
		end
	end
end

-- Those who can count no more: one whose count never fell, one that was only
-- remembered, one who was never gone. True when one of them was counted.
function still:_tidy(now)
	local changed = false
	for i = #self.people, 1, -1 do
		local p = self.people[i]
		if p.found and now - p.found > still.RISES then
			p.found = nil -- the count did not rise: it was somebody else
			if not p.gone then
				changed = changed or counted(p)
				table.remove(self.people, i)
			end
		end
		local wait = p.reason and still.FALLS or still.REMEMBERED
		if self.people[i] == p and not counted(p) and now - p.since > wait then
			table.remove(self.people, i)
		end
	end
	return changed
end

function still:expire(now)
	if not self.at or now - self.at <= still.SILENCE then
		return false
	end
	local changed = false
	for _, p in ipairs(self.people) do
		changed = changed or counted(p)
	end
	self.people, self.seen, self.at = {}, nil, nil
	return changed
end

-- The nearest one a new position can be.
function still:_match(q)
	local best, least
	for _, p in ipairs(self.people) do
		local dx, dy = p.x - q.x, p.y - q.y
		local d = dx * dx + dy * dy
		if p.gone and not p.found and d <= still.NEAR * still.NEAR and (not least or d < least) then
			best, least = p, d
		end
	end
	return best
end

function still:reading(list, now)
	local changed = self:expire(now)
	local before, seen = self.seen, {}
	self.at = now
	changed = self:_tidy(now) or changed
	for _, q in ipairs(list) do
		if q.id and q.person then
			seen[q.id] = q
			local was = before and before[q.id]
			q.leaving = was and was.leaving
			if q.reason == still.TOO_STILL and not q.leaving then
				q.leaving = { x = q.x, y = q.y, zone = q.zone, since = now, reason = true, places = {} }
				self.people[#self.people + 1] = q.leaving
			elseif q.leaving and q.reason ~= still.TOO_STILL then
				if q.reason == still.WALKED_OUT then
					changed = changed or counted(q.leaving)
					self:_drop(q.leaving)
				end
				q.leaving.found, q.leaving = now, nil -- it stays after all
			end
		end
	end
	for id, q in pairs(before or {}) do
		if not seen[id] then
			if q.leaving then
				q.leaving.gone = true
			elseif q.reason ~= still.WALKED_OUT then
				self.people[#self.people + 1] = { x = q.x, y = q.y, zone = q.zone, since = now, gone = true, places = {} }
			end
		end
	end
	for id, q in pairs(before and seen or {}) do
		local p = not before[id] and self:_match(q)
		if p and not p.reason then
			self:_drop(p)
		elseif p then
			p.found = now
			-- Up and in another zone: the old zone's count will not rise.
			if p.zone and p.zone ~= ROOM and p.zone ~= q.zone and p.places[p.zone] then
				p.places[p.zone] = nil
				changed = true
			end
		end
	end
	self.seen = seen
	return changed
end

function still:kept(place)
	local n = 0
	for _, p in ipairs(self.people) do
		n = n + (p.places[place] and 1 or 0)
	end
	return n
end

function still:count(place, n, now)
	local last = self.last[place]
	self.last[place] = n
	if n and last and n ~= last then
		self:_tidy(now)
		local left = math.abs(n - last)
		for i = #self.people, 1, -1 do
			local p = self.people[i]
			if left == 0 then
				break
			elseif n < last and p.reason and not p.places[place] and now - p.since <= still.FALLS
				and (place == ROOM or place == p.zone) then
				p.places[place] = true
				left = left - 1
			elseif n > last and p.found and p.places[place] then
				p.places[place] = nil
				left = left - 1
				if not counted(p) then
					table.remove(self.people, i)
				end
			end
		end
	end
	return n and n + self:kept(place)
end

function still:empty(place)
	for i = #self.people, 1, -1 do
		local p = self.people[i]
		if place == ROOM or p.places[place] then
			table.remove(self.people, i)
		end
	end
end

function still:only(zones)
	for place in pairs(self.last) do
		if place ~= ROOM and not zones[place] then
			self:empty(place)
			self.last[place] = nil
		end
	end
end

return still
