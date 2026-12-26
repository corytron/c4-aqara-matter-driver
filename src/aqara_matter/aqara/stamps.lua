-- Is a sensor's event live, or one it stored while it was out of reach?
-- After a gap the server hands over up to two minutes of old events in one
-- go (M17); an old "Entered" must not switch a light. docs/design.md 5.5. The
-- simulation stampsim (docs/simulation.md G4) is the reference,
-- tests/spec/stamps_spec.lua replays its histories.
--
--   local s = stamps.new(stored)    { base =, starts = }: kept up to date in place, or {}
--   s:listed(now, available, starts)   what the server lists: connected, or the count changed
--   s:available(now, is)               the server says the sensor can be reached, or not
--   s:started(now, seconds)            the server read the sensor's running time: it started anew
--   s:live(now, stamp)                 an event; true when it is live
--
-- All times but `seconds` are milliseconds. An event carries the time since the sensor
-- started. `base` is the controller's time at which the sensor's clock was
-- at zero; an event much later than base + stamp is an old one.

local stamps = {}
stamps.__index = stamps

stamps.LATE = 10000 -- older than this fires nothing
stamps.WINDOW = 60000 -- after the sensor is back: without a base nothing is trusted
stamps.SAME, stamps.APART = 1000, 3000 -- two late ones that agree, this far apart, are live

function stamps.new(stored)
	return setmetatable({ stored = stored }, stamps)
end

-- What was stored is good while the sensor has not started again.
function stamps:listed(now, available, starts)
	self.stamp, self.odd = nil, nil
	if self.stored.starts == starts then
		return
	end
	-- The running time may come before the count: then the base is new already.
	if not self.told or now - self.told > stamps.LATE then
		if self.stored.starts or not available then
			self.back = now
		end
		self.stored.base = nil
	end
	self.stored.starts = starts
end

function stamps:available(now, is)
	if is then
		self.back = now
	end
end

function stamps:started(now, seconds)
	self.stored.base, self.stamp, self.told = now - seconds * 1000, nil, now
end

function stamps:live(now, stamp)
	local off, base = now - stamp, self.stored.base
	if base and self.stamp and stamp < self.stamp and off - base > stamps.LATE then
		base = nil -- its clock began again, and nobody said when
		if not self:_back(now) then
			self.back = now
		end
	end
	self.stamp = stamp
	local late
	if base then
		late = off - base > stamps.LATE
	else
		late = self:_back(now)
	end
	if late then
		local odd = self.odd
		if not odd or math.abs(off - odd.off) >= stamps.SAME then
			self.odd = { off = off, at = now }
		elseif now - odd.at > stamps.APART then
			late = false
		end
	end
	if late then
		self.stored.base = base
		return false
	end
	self.stored.base, self.odd = off, nil
	return true
end

function stamps:_back(now)
	return self.back ~= nil and now - self.back < stamps.WINDOW
end

return stamps
