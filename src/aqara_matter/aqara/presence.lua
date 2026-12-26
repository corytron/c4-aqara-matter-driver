-- One Control4 device's presence: what the server says about its room or
-- zone goes in, what Control4 is told comes out. docs/design.md sections 5.5
-- and 5.7, D8, D12, D14. The simulation linksim (docs/simulation.md G1) is
-- the reference; tests/spec/link_spec.lua replays its histories.
--
--   presence.new({
--     timer = f(ms, fn) -> { Cancel = },
--     stored = { occupied =, online =, ended = },   from the last run; empty for a new device
--     empty_delay = f() -> ms,
--     contact = f(occupied, quiet),   quiet: the same as before a restart, which must fire nothing
--     online = f(true or false),
--     ended = f(reason),              after it the device is given up until it is linked again
--   })
--
-- `stored` is kept up to date in place; the owner saves it. Rule of the
-- house: "empty" is said only by a server that is known to be there about a
-- sensor that is known to be there. Every doubt keeps the last state.

local presence = {}
presence.__index = presence

presence.LOST = 300000 -- out of reach in all, before Offline
presence.TOLD = 60000 -- the server saying "not available", before Offline
presence.GONE = 60000 -- a zone missing, before it is given up
presence.AGAIN = 15000 -- look again while a ping is unanswered

function presence.new(o)
	return setmetatable({ o = o, stored = o.stored, timers = {}, first = true }, presence)
end

function presence:_arm(name, ms, fn)
	if self.timers[name] then
		return
	end
	local mine
	mine = self.o.timer(ms, function()
		if self.timers[name] == mine then
			self.timers[name] = nil
			fn(self)
		end
	end)
	self.timers[name] = mine
end

function presence:_disarm(name)
	local t = self.timers[name]
	self.timers[name] = nil
	if t then
		t:Cancel()
	end
end

function presence:stop()
	for name in pairs(self.timers) do
		self:_disarm(name)
	end
end

-- The driver has started: until the server speaks, nobody can be reached.
function presence:start()
	if not self.stored.ended then
		self:_arm("lost", presence.LOST, self._offline)
	end
end

function presence:_offline()
	if self.stored.online ~= false then
		self.stored.online = false
		self.o.online(false)
	end
end

function presence:_say(occupied)
	if self.stored.occupied ~= occupied then
		-- A new device has no last state: its first one is no change either.
		local quiet = self.stored.occupied == nil
		self.stored.occupied = occupied
		self.o.contact(occupied, quiet)
	end
end

function presence:_sure()
	return self.live and not self.away and not self.in_doubt
end

-- The Control4 device has started and knows nothing for sure: it is told the
-- state again, at once when the server's word is known, else with that word.
function presence:again()
	if self.stored.ended then
		self.o.ended(self.stored.ended)
		return
	end
	self.first = true
	if self.live and not self.away and self.stored.occupied ~= nil then
		self.first = false
		self.o.contact(self.stored.occupied, true)
	end
end

-- The server's word: { available =, present =, occupied = }. `occupied` nil:
-- the sensor gives no value now, and the last state stays.
function presence:view(v)
	if self.stored.ended then
		return
	end
	self.live = true
	if not v.available then
		self.away = true
		self:_disarm("gone")
		self:_arm("lost", presence.LOST, self._offline)
		self:_arm("told", presence.TOLD, self._offline)
		return
	end
	-- A missing zone says nothing about people either.
	self.away = not v.present
	self:_disarm("lost")
	self:_disarm("told")
	if not v.present then
		self:_arm("gone", presence.GONE, self._gone)
		return
	end
	self:_disarm("gone")
	if self.stored.online ~= true then
		self.stored.online = true
		self.o.online(true)
	end
	if v.occupied == nil then
		return
	end
	local ms = self.stored.occupied and not v.occupied and not self.due and self.o.empty_delay() or 0
	-- The first word after a start is always passed on: as a state when it is
	-- the same as before, or while Empty Delay still holds "empty" back.
	if self.first and self.stored.occupied ~= nil and (self.stored.occupied == v.occupied or ms > 0) then
		self.o.contact(self.stored.occupied, true)
	end
	self.first = false
	if v.occupied then
		self:_disarm("empty")
		self.due = false
		self:_say(true)
	else
		if ms > 0 then
			self:_arm("empty", ms, self._empty)
		else
			self:_disarm("empty")
			self.due = false
			self:_say(false)
		end
	end
end

-- Empty Delay is over. In doubt the "empty" waits for the next sure word.
function presence:_empty()
	if self:_sure() then
		self:_say(false)
	else
		self.due = true
	end
end

function presence:_gone()
	if self.in_doubt then
		self:_arm("gone", presence.AGAIN, self._gone)
	else
		self:finish("deleted")
	end
end

-- A deliberate end: the zone was deleted, the sensor removed, the device
-- forgotten.
function presence:finish(reason)
	if self.stored.ended then
		return
	end
	self:stop()
	self.due = false
	if self.stored.occupied then
		self:_say(false)
	end
	self.stored.online = false
	self.stored.ended = reason
	self.o.ended(reason)
end

function presence:doubt()
	self.in_doubt = true
end

function presence:sure()
	self.in_doubt = false
	if self.due and self:_sure() and not self.stored.ended then
		self.due = false
		self:_say(false)
	end
end

function presence:link_lost()
	self.live, self.in_doubt = false, false
	self:_disarm("told")
	self:_disarm("gone")
	if not self.stored.ended then
		self:_arm("lost", presence.LOST, self._offline)
	end
end

return presence
