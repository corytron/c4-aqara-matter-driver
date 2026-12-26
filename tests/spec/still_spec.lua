-- People who only lie still stay counted: docs/design.md section 5.9. The
-- times are the sensor's own (docs/edge-cases-fp400.md F19), the places made up.
local still = require("aqara.still")

local ROOM, BED, SIDE = 0, 1, 2

describe("people who lie still", function()
	local s, now
	local function dot(id, x, y, zone, reason)
		return { id = id, x = x, y = y, zone = zone or BED, reason = reason or 0, person = true }
	end
	local function at(ms) now = now + ms end
	local function see(...) return s:reading({ ... }, now) end
	local function count(room, bed)
		return { s:count(ROOM, room, now), s:count(BED, bed, now) }
	end
	local A, B = dot(0, 0, 300), dot(1, 0, 400)

	before_each(function()
		s, now = still.new(), 1000000
		see(A, B)
		assert.same({ 2, 2 }, count(2, 2))
	end)

	-- B is lost as the sensor loses somebody: the reason, the count, the position.
	local function lose()
		at(60000)
		see(A, dot(1, 0, 400, BED, still.TOO_STILL))
		assert.same({ 2, 2 }, count(2, 2))
		at(80)
		assert.same({ 2, 2 }, count(1, 1))
		at(210)
		see(A)
		assert.same({ 2, 2 }, count(1, 1))
	end

	it("stay in the count, without a jump on the way out or back", function()
		lose()
		assert.equal(1, s:kept(BED))
		at(60000)
		see(A, dot(2, 60, 360))
		assert.same({ 2, 2 }, count(1, 1))
		at(200)
		assert.same({ 2, 2 }, count(2, 2))
		assert.equal(0, s:kept(ROOM))
	end)

	it("do not hide that somebody else gets up, or comes back", function()
		lose()
		at(1000)
		see(dot(0, 0, 180, SIDE))
		assert.same({ 2, 1 }, count(1, 0))
		at(30000)
		see(dot(0, 0, 300))
		assert.same({ 2, 2 }, count(1, 1))
	end)

	it("are gone at once when they walk out", function()
		at(60000)
		see(A, dot(1, 0, 400, BED, still.WALKED_OUT))
		assert.same({ 1, 1 }, count(1, 1))
		see(A)
		assert.same({ 1, 1 }, count(1, 1))
	end)

	it("leave the old zone when they are first seen in another", function()
		lose()
		at(60000)
		assert.is_true(see(A, dot(2, 0, 480, SIDE)))
		assert.same({ 2, 1 }, count(1, 1))
		at(100)
		assert.same({ 2, 1 }, count(2, 1))
	end)

	it("are not taken for one whose position went without a reason", function()
		lose()
		see()
		assert.same({ 1, 1 }, count(0, 0))
		at(60000)
		see(dot(0, 20, 290))
		at(300)
		assert.same({ 2, 2 }, count(1, 1))
	end)

	it("are given up when the place is empty, or without positions", function()
		lose()
		s:empty(SIDE)
		assert.equal(1, s:kept(BED))
		s:empty(BED)
		assert.same({ 2, 1 }, count(1, 1))
		s:empty(ROOM)
		assert.same({ 1, 1 }, count(1, 1))
		s = still.new()
		see(A, B)
		count(2, 2)
		see(A, dot(1, 0, 400, BED, still.TOO_STILL))
		count(1, 1)
		at(still.SILENCE + 1)
		assert.is_true(see(A))
		assert.same({ 1, 1 }, count(1, 1))
	end)

	it("count again when the sensor changes its mind", function()
		see(A, dot(1, 0, 400, BED, still.TOO_STILL))
		assert.same({ 2, 2 }, count(1, 1))
		see(A, B)
		assert.same({ 2, 2 }, count(2, 2))
	end)

	it("are not made of anything else: no person, no value", function()
		see(A, B, { id = 5, x = 0, y = 0, reason = still.TOO_STILL })
		assert.same({ 1, 1 }, count(1, 1))
		assert.is_nil(s:count(ROOM, nil, now))
	end)
end)
