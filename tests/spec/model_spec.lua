-- aqara/model.lua: nodes to sensors, zones and values (docs/design.md D6, 5).
local lab = require("helpers.link_lab")
local model = require("aqara.model")

local S = "TEST-SERIAL-1"

local function with(...)
	local m = model.new()
	m:reset({ ... })
	return m
end

describe("the model", function()
	it("finds the room, the zone and their values", function()
		local s = with(lab.node({ occupied = true, people = 2, room = 1 })):sensor(S)
		assert.is_true(s.available)
		assert.same({ "Spatial Multi-Sensor FP400", "1.2.0.6" }, { s.product, s.firmware })
		assert.same({ true, 2, "Moving", 100, 10 },
			{ s.room.occupied, s.room.people, s.room.activity, s.room.lux, s.room.waiting })
		assert.same({ true, 1, 4, 3 }, { s.zones[1].occupied, s.zones[1].people, s.zones[1].type, s.zones[1].endpoint })
		assert.equal(1, s.endpoints[3])
	end)

	it("leaves other makes, sensors without presence and nonsense out", function()
		local other, door = lab.node({ id = 2, serial = "X" }), lab.node({ id = 3, serial = "Y", zone = false })
		other.attributes["0/40/2"] = 1
		door.attributes["1/1030/0"] = nil
		assert.same({ S }, with(other, door, "x", {}, { node_id = "1" }, { node_id = 9, attributes = 3 }, lab.node({}))
			:sensors())
		assert.same({}, with():sensors())
	end)

	it("follows one value without a look at the rest", function()
		local m = with(lab.node({}))
		local serial, all = m:event("attribute_updated", { 1, "3/1030/0", 1 })
		assert.same({ S, false }, { serial, all })
		assert.is_true(m:sensor(S).zones[1].occupied)
		assert.is_nil(m:event("attribute_updated", { 7, "3/1030/0", 1 }))
	end)

	it("keeps the sensor through a new node number, and picks the one that answers", function()
		local old, new = lab.node({ id = 1, available = false }), lab.node({ id = 2 })
		assert.equal(2, with(old, new):sensor(S).node)
		assert.equal(2, with(new, old):sensor(S).node)
		old.available, new.available = true, true
		assert.equal(2, with(old, new):sensor(S).node)
		assert.equal(2, with(new, old):sensor(S).node)
	end)

	it("still has the other entry when one of two is removed", function()
		local m = with(lab.node({ id = 1 }), lab.node({ id = 2 }))
		assert.same({ nil, S }, { m:serial(1), m:serial(2) })
		m:event("node_removed", 2)
		assert.equal(1, m:sensor(S).node)
		assert.equal(S, m:serial(1))
	end)

	it("takes news without values as news about reaching it", function()
		local m = with(lab.node({ occupied = true }))
		assert.equal(S, (m:event("node_updated", { node_id = 1, available = false })))
		assert.is_false(m:sensor(S).available)
		assert.is_true(m:sensor(S).zones[1].occupied)
	end)

	it("drops a deleted zone, by its endpoint or by the list", function()
		local m = with(lab.node({}))
		local serial, all = m:event("endpoint_removed", { node_id = 1, endpoint_id = 3 })
		assert.same({ S, true }, { serial, all })
		assert.is_nil(m:sensor(S).zones[1])
		m = with(lab.node({}))
		m:event("attribute_updated", { 1, "0/29/3", { 1, 2 } })
		assert.is_nil(m:sensor(S).zones[1])
		assert.is_table(m:sensor(S).room)
	end)

	it("knows a sensor that was removed", function()
		local m = with(lab.node({}))
		assert.equal(S, (m:event("node_removed", 1)))
		assert.is_nil(m:sensor(S))
	end)

	it("turns the light level into lux, 0 for too dark to measure", function()
		local m = with(lab.node({}))
		for level, lux in pairs({ [0] = 0, [1] = 1, [20001] = 100, [50001] = 100000, [65535] = false }) do
			m:event("attribute_updated", { 1, "2/1024/0", level })
			assert.equal(lux or nil, m:sensor(S).room.lux)
		end
	end)

	it("counts a wrong type as no value", function()
		local m = with(lab.node({ occupied = true }))
		for _, bad in ipairs({ {}, "1", -1, 0.5, true, 0 / 0, 1 / 0 }) do
			for _, path in ipairs({ "3/1030/0", "3/291503115/2", "2/1024/0", "1/291503116/7", "1/291503114/16" }) do
				m:event("attribute_updated", { 1, path, bad })
			end
			local s = m:sensor(S)
			assert.is_nil(s.zones[1].occupied)
			assert.is_nil(s.zones[1].people)
			assert.is_nil(s.room.lux)
			assert.is_nil(s.room.activity)
			assert.same({}, s.drawn)
		end
	end)

	it("names motion, and sorts positions by distance", function()
		local function event(cluster, data)
			return { node_id = 1, endpoint_id = 1, cluster_id = cluster, event_id = 0, timestamp = 5,
				timestamp_type = 0, data = data }
		end
		assert.same({ 1, "Entered", 5 }, { model.motion(event(model.ZONE_CLUSTER, { state = 0 })) })
		local dated = event(model.ZONE_CLUSTER, { state = 1 })
		dated.timestamp_type = 1 -- a clock time, not the time since the start
		assert.same({ 1, "Left" }, { model.motion(dated) })
		assert.equal(110, model.uptime({ 1, "0/51/2", 110 }))
		assert.is_nil(model.uptime({ 1, "0/51/1", 3 }))
		assert.is_nil(model.motion(event(model.ZONE_CLUSTER, { state = 99 })))
		assert.is_nil(model.motion(event(model.LOCATION_CLUSTER, { state = 0 })))
		assert.same({ { x = 0, y = 50 }, { x = -100, y = 200, zone = 1 } }, model.positions(event(model.LOCATION_CLUSTER, {
			location = { { targetXCoordinate = -100, targetYCoordinate = 200, targetZoneId = 1 }, "x",
				{ targetXCoordinate = {}, targetYCoordinate = 3 }, { targetXCoordinate = 0, targetYCoordinate = 50 } },
		})))
		assert.same({}, model.positions(event(model.LOCATION_CLUSTER, { location = {} })))
		-- the sensor's own time for the reading: ms since it started, and no other kind of stamp
		local stamped = event(model.LOCATION_CLUSTER, { location = {} })
		assert.equal(5, model.stamp(stamped))
		stamped.timestamp = 5.5
		assert.is_nil(model.stamp(stamped))
		stamped.timestamp, stamped.timestamp_type = 5, 1
		assert.is_nil(model.stamp(stamped))
		stamped.timestamp, stamped.timestamp_type = {}, 0
		assert.is_nil(model.stamp(stamped))
		assert.is_nil(model.stamp(nil))
		assert.is_nil(model.positions(event(model.LOCATION_CLUSTER, {})))
		assert.same({ { x = 10, y = 20, id = 4, zone = 2, person = true, reason = 3, dyn = 12, mms = 0 } },
			model.positions(event(model.LOCATION_CLUSTER, { location = { { targetXCoordinate = 10, targetYCoordinate = 20,
				targetID = 4, targetZoneId = 2, targetType = 0, trackingState = 2300, dynPnts = 12, mmsPnts = 0,
				targetPosture = 1 } } })), "the radar points of a dot (P8)")
		assert.same({ { x = 10, y = 20 } }, model.positions(event(model.LOCATION_CLUSTER, {
			location = { { targetXCoordinate = 10, targetYCoordinate = 20, dynPnts = "many", mmsPnts = 1.5 } } })))
	end)

	it("reads the squares of a zone from its map", function()
		local function squares(map)
			local node = lab.node({})
			node.attributes["1/291503114/16"] = { { ["0"] = 1, ["1"] = 54, ["2"] = map, ["3"] = 1 } }
			return with(node):sensor(S).squares[1]
		end
		-- 20 rows of 16 bits, the high byte first: row 0 is the one at the sensor, bit 0 the far left (P9).
		assert.same({ { 0, 0 }, { 6, 6 }, { 7, 6 }, { 5, 7 }, { 6, 7 }, { 7, 7 }, { 8, 7 }, { 15, 19 } },
			squares("AAEAAAAAAAAAAAAAAMAB4AAAAAAAAAAAAAAAAAAAAAAAAAAAAACAAA=="))
		local drawn = { { 0, 3 }, { 0, 4 }, { 0, 5 }, { 9, 11 }, { 15, 19 } }
		assert.same(drawn, squares(lab.zone_map(drawn)))
		assert.equal(squares(lab.zone_map(drawn)), squares(lab.zone_map(drawn)), "the same table for the same map")
		assert.same({}, squares(lab.zone_map({})))
		for _, map in ipairs({ "", "AAEA", "AAEAAAAAAAAAAAAAAMAB4AAAAAAAAAAAAAAAAAAAAAAAAAAAAACA*A==", 7, {} }) do
			assert.is_nil(squares(map), "not a map: " .. tostring(map))
		end
		assert.same({}, with(lab.node({})):sensor(S).squares, "a zone without a map has no squares")
	end)

	it("has the squares marked as entry and exit, a read before the server's copy until that changes", function()
		local path = "1/291503114/18"
		local node = lab.node({})
		assert.is_nil(with(node):sensor(S).marks, "a firmware without the map")
		node.attributes[path] = lab.zone_map({ { 15, 2 }, { 0, 3 } })
		local m = with(node)
		assert.same({ { 15, 2 }, { 0, 3 } }, m:sensor(S).marks)
		assert.same({ 1, path }, { m:marks_map(S) })
		assert.equal(S, m:marks_read(1, lab.zone_map({ { 4, 4 } })))
		assert.same({ { 4, 4 } }, m:sensor(S).marks)
		m:event("node_updated", node) -- the server's news still holds its old copy
		assert.same({ { 4, 4 } }, m:sensor(S).marks)
		assert.equal(S, (m:event("attribute_updated", { 1, path, lab.zone_map({}) })))
		assert.same({}, m:sensor(S).marks, "nothing is marked")
		for _, map in ipairs({ "", "AAEA", 7, {} }) do
			assert.is_nil(m:marks_read(1, map), "not a map: " .. tostring(map))
			m:event("attribute_updated", { 1, path, map })
			assert.is_nil(m:sensor(S).marks)
		end
		assert.is_nil(m:marks_read(1, nil))
		assert.is_nil(m:marks_read(9, lab.zone_map({})), "an unknown node")
		assert.is_nil(m:marks_map("NOBODY"))
	end)

	it("takes the zone list read from the sensor over the server's copy, until the server reports a change", function()
		-- Z9: a second zone is offered, but the server's copy of the list has the first only.
		local node = lab.node({})
		local old = { { ["0"] = 1, ["1"] = 54, ["2"] = lab.zone_map({ { 5, 5 } }), ["3"] = true } }
		node.attributes["0/29/3"] = { 1, 2, 3, 4 }
		node.attributes["4/1030/0"], node.attributes["4/291503115/1"] = 0, 2
		node.attributes["1/291503114/16"] = old
		local m = with(node)
		assert.is_true(m:sensor(S).unlisted)
		assert.is_nil(m:sensor(S).squares[2])
		assert.is_nil(m:sensor(S).zones[2].type)
		assert.same({ 1, "1/291503114/16" }, { m:zone_list(S) })
		local read = { old[1], { ["0"] = 2, ["1"] = 0, ["2"] = lab.zone_map({ { 0, 0 }, { 1, 0 } }), ["3"] = true } }
		assert.equal(S, m:zones_read(1, read))
		assert.same({ { 0, 0 }, { 1, 0 } }, m:sensor(S).squares[2])
		assert.equal(0, m:sensor(S).zones[2].type)
		assert.is_nil(m:sensor(S).unlisted)
		m:event("node_updated", node) -- the server's news still holds its old copy
		assert.same({ { 0, 0 }, { 1, 0 } }, m:sensor(S).squares[2])
		m:event("attribute_updated", { 1, "1/291503114/16", old }) -- a change it does report is newer
		assert.is_nil(m:sensor(S).squares[2])
		assert.is_true(m:sensor(S).unlisted)
		assert.is_nil(m:zones_read(9, read), "an unknown node")
		assert.is_nil(m:zones_read(1, "no list"))
		assert.is_nil(m:zone_list("NOBODY"))
		m:reset({ node }) -- a new listing starts from the server's copy again
		assert.is_nil(m:sensor(S).squares[2])
	end)
end)
