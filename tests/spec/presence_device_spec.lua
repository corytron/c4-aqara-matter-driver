-- Both drivers as Director runs them: a Matter server's bytes in, Control4's
-- motion sensors out. docs/design.md sections 4.2, 5 and 6. How they find
-- each other in any order is zone_spec.lua's.
local fake = require("helpers.fake_c4")
local lab = require("helpers.link_lab")
local log = require("common.log")

local ROOM, ZONE = 901, 902 -- the two devices

local function property(env, row, value)
	env.Properties[row] = value
	fake.as(env, env.OnPropertyChanged, row)
end

-- The bridge, connected, and the drivers of two devices that are not started.
local function start(third)
	local t = { lines = {}, dev = {}, ids = { ROOM, ZONE, third }, made = {} }
	log.sink = function(line) t.lines[#t.lines + 1] = line end
	for _, id in ipairs(t.ids) do
		t.dev[id] = fake.load_driver("aqara_presence", {}, { device_id = id })
	end
	t.env, t.c4 = fake.load_driver("aqara_matter", { ["Server Address"] = "10.0.2.180" })
	for _, id in ipairs(t.ids) do
		fake.pair(t.env, t.dev[id], { consumer_id = id })
		fake.as(t.dev[id], t.dev[id].OnDriverInit, "DIT_ADDING")
	end
	function t.c4:AddDevice(driver, room, name, cb)
		local id = t.ids[#t.made + 1]
		t.made[#t.made + 1] = { driver, room, name }
		cb(id, {})
	end
	function t.pump() fake.pump() end
	function t.bytes(b) fake.as(t.env, fake.network_receive, t.env, 6001, 5580, b) t.pump() end
	function t.node(o) t.bytes(lab.text({ event = "node_updated", data = lab.node(o) })) end
	function t.click(action, params)
		params.ACTION = action
		fake.as(t.env, t.env.ExecuteCommand, "LUA_ACTION", params)
		t.pump()
	end
	function t.said(id)
		local out = {}
		for _, m in ipairs(t.dev[id].C4.proxy_messages(5001)) do
			assert.equal("NOTIFY", m[3])
			out[#out + 1] = m[1]
		end
		return table.concat(out, " ")
	end
	function t.row(id, name) return t.dev[id].Properties[name] end
	function t.late(id) fake.as(t.dev[id], t.dev[id].OnDriverLateInit, "DIT_ADDING") t.pump() end
	function t.pass(ms) -- the server's pings go on
		while ms > 0 do
			local step = math.min(ms, 10000)
			for _, env in ipairs({ t.env, t.dev[ROOM], t.dev[ZONE] }) do
				env.C4.advance(step)
			end
			t.bytes(lab.frame(9, ""))
			ms = ms - step
		end
	end
	fake.as(t.env, function()
		t.env.OnDriverInit("DIT_STARTUP")
		t.env.OnDriverLateInit("DIT_STARTUP")
		t.env.OnConnectionStatusChanged(6001, 5580, "ONLINE")
	end)
	t.bytes(lab.UPGRADE .. lab.text(lab.INFO))
	local calls = t.c4.calls_to("SendToNetwork")
	local _, ask = lab.unmask(calls[#calls][3])
	t.bytes(lab.text({ message_id = lab.decode(ask).message_id, result = { lab.node({ occupied = true }) } }))
	return t
end

local function added(third)
	local t = start(third)
	t.click("Add Sensor", { Sensor = "TEST-SERIAL-1", Room = "7" })
	t.late(ROOM)
	t.late(ZONE)
	return t
end

describe("the presence devices", function()
	after_each(function() log.sink = print end)

	it("are added for the room and each zone, and show the state without an event", function()
		local t = start()
		assert.same({ { text = "Spatial Multi-Sensor FP400 (AL-1): room and 1 zone", value = "TEST-SERIAL-1" } },
			fake.custom_select(t.env, "SensorList"))
		assert.same({ { text = "Room A", value = "7" } }, fake.custom_select(t.env, "RoomList"))
		local zones = fake.custom_select(t.env, "ZoneList")
		assert.same({ "TEST-SERIAL-1/0", "TEST-SERIAL-1/1" }, { zones[1].value, zones[2].value })
		t.click("Add Sensor", { Sensor = "TEST-SERIAL-1", Room = "7" })
		assert.same({ { "aqara_presence.c4z", 7, "Presence" }, { "aqara_presence.c4z", 7, "Zone 1 Presence" } }, t.made)
		assert.truthy(t.env.Properties["Last Action"]:find("^Added to Room A: Presence, Zone 1 Presence"))
		assert.equal("", t.said(ZONE), "before late init nothing may be sent")
		t.late(ROOM)
		t.late(ZONE)
		assert.equal("STATE_CLOSED", t.said(ROOM))
		assert.equal("STATE_OPENED", t.said(ZONE))
		assert.equal("Connected", t.row(ZONE, "Status"))
		assert.equal("Yes", t.row(ZONE, "Online"))
		assert.equal("Zone 1", t.row(ZONE, "Kind"))
		assert.equal("Room", t.row(ROOM, "Kind"))
		assert.truthy(t.row(ZONE, "Occupied"):find("^Yes since %d%d:%d%d$"))
		assert.equal("Spatial Multi-Sensor FP400", t.row(ZONE, "Model"))
		assert.equal("1.2.0.6", t.row(ZONE, "Firmware"))
		assert.same({}, t.dev[ZONE].C4.events_fired)
	end)

	it("follow somebody walking in and out, each change once, and measure the driver's own time", function()
		local t = added()
		t.bytes(lab.text({ event = "attribute_updated", data = { 1, "3/1030/0", 0 } }))
		t.bytes(lab.text({ event = "attribute_updated", data = { 1, "3/1030/0", 0 } }))
		t.bytes(lab.text({ event = "attribute_updated", data = { 1, "1/1030/0", 1 } }))
		t.bytes(lab.text({ event = "attribute_updated", data = { 1, "3/1030/0", 1 } }))
		assert.equal("STATE_OPENED CLOSED OPENED", t.said(ZONE))
		assert.equal("STATE_CLOSED OPENED", t.said(ROOM))
		t.click("Log Diagnostics", {})
		assert.truthy(table.concat(t.lines, "\n"):find("From message to event: 3 told", 1, true))
	end)

	it("hold back only empty for Empty Delay", function()
		local t = added()
		property(t.dev[ZONE], "Empty Delay (s)", "20")
		t.pump()
		t.node({ occupied = false })
		t.pass(19000)
		assert.is_nil(t.said(ZONE):find("CLOSED", 1, true))
		t.pass(1500)
		assert.truthy(t.said(ZONE):find("OPENED CLOSED$"))
	end)

	it("keep the state while the sensor is away, and say Offline and Online once", function()
		local t = added()
		local zone = t.dev[ZONE]
		t.node({ available = false, occupied = false })
		t.pass(30000)
		assert.equal("Connected", t.row(ZONE, "Status"))
		t.pass(31000)
		assert.same({ 13 }, zone.C4.events_fired)
		assert.truthy(t.row(ZONE, "Status"):find("^Sensor not reachable since %d%d:%d%d$"))
		assert.equal("0", zone.C4.variables.Online.value)
		assert.is_false(fake.as(zone, zone.TestCondition, "BOOL_ONLINE", { LOGIC = "EQUAL", VALUE = "True" }))
		assert.is_true(fake.as(zone, zone.TestCondition, "BOOL_ONLINE", { LOGIC = "NOT_EQUAL", VALUE = "True" }))
		t.node({ occupied = true })
		assert.same({ 13, 14 }, zone.C4.events_fired)
		assert.equal("Connected", t.row(ZONE, "Status"))
		assert.equal("STATE_OPENED", t.said(ZONE))
	end)

	it("close once when the zone is deleted, without Offline, and the room goes on", function()
		local t = added()
		t.node({ zone = false })
		t.pass(61000)
		assert.equal("STATE_OPENED CLOSED", t.said(ZONE))
		assert.same({}, t.dev[ZONE].C4.events_fired)
		assert.equal("The zone was deleted in the Aqara app", t.row(ZONE, "Status"))
		assert.equal("Connected", t.row(ROOM, "Status"))
	end)

	it("follow a zone that was drawn again after a click, with their settings", function()
		local t = added()
		property(t.dev[ZONE], "Empty Delay (s)", "20")
		t.pump()
		t.node({ zone = false })
		t.pass(61000)
		t.node({ occupied = true })
		t.pass(1000)
		assert.equal("The zone was deleted in the Aqara app", t.row(ZONE, "Status"))
		local list = fake.custom_select(t.env, "DeviceList")
		assert.equal(2, #list)
		assert.truthy((list[1].text .. list[2].text):find("(its zone was deleted)", 1, true))
		t.click("Re-link Device", { Device = tostring(ZONE), Zone = "TEST-SERIAL-1/1" })
		assert.truthy(t.env.Properties["Last Action"]:find("follows Zone 1 now", 1, true))
		assert.equal("Connected", t.row(ZONE, "Status"))
		assert.equal("STATE_OPENED CLOSED OPENED", t.said(ZONE))
		t.node({ occupied = false })
		t.pass(19000)
		assert.equal("STATE_OPENED CLOSED OPENED", t.said(ZONE))
		t.pass(1500)
		assert.equal("STATE_OPENED CLOSED OPENED CLOSED", t.said(ZONE))
		for _, id in ipairs(t.dev[ZONE].C4.events_fired) do
			assert.is_true(id ~= 13 and id ~= 14, "neither Offline nor Online")
		end
	end)

	it("follow a zone of another sensor, also when they were not running at the click", function()
		for _, running in ipairs({ true, false }) do
			local t = added()
			local zone = t.dev[ZONE]
			t.node({ id = 2, serial = "TEST-SERIAL-2", occupied = false })
			if not running then
				fake.as(zone, zone.OnDriverDestroyed)
			end
			t.click("Re-link Device", { Device = tostring(ZONE), Zone = "TEST-SERIAL-2/1" })
			if not running then
				fake.as(zone, zone.OnDriverInit, "DIT_STARTUP")
				t.late(ZONE)
			end
			assert.truthy(t.said(ZONE):find("CLOSED$"), t.said(ZONE))
			t.node({ id = 2, serial = "TEST-SERIAL-2", occupied = true })
			assert.truthy(t.said(ZONE):find("OPENED$"))
			local before = t.said(ZONE)
			t.node({ occupied = false })
			assert.equal(before, t.said(ZONE), "the old zone counts no more")
		end
	end)

	it("are not linked to a taken place, to a room instead of a zone, or to nothing", function()
		local t = added(903)
		local function says(device, zone, text)
			t.click("Re-link Device", { Device = device, Zone = zone })
			assert.truthy(t.env.Properties["Last Action"]:find(text, 1, true), t.env.Properties["Last Action"])
		end
		says(tostring(ZONE), "TEST-SERIAL-1/1", "Nothing to do")
		says(tostring(ZONE), "TEST-SERIAL-1/0", "a room's device follows a room")
		says("", "TEST-SERIAL-1/1", "pick a device")
		says(tostring(ZONE), "", "pick a zone")
		t.node({ id = 2, serial = "TEST-SERIAL-2" })
		says(tostring(ROOM), "TEST-SERIAL-2/0", "follows the whole room now")
		t.click("Add One Zone", { Zone = "TEST-SERIAL-1/0", Room = "7" })
		says(tostring(ROOM), "TEST-SERIAL-1/0", "follows it already")
	end)

	it("answer Control4's question for the state", function()
		local t = added()
		fake.as(t.dev[ZONE], t.dev[ZONE].ReceivedFromProxy, 5001, "GET_STATE", {})
		assert.equal("STATE_OPENED STATE_OPENED", t.said(ZONE))
	end)

	it("are not added twice, and one that was deleted is added again", function()
		local t = added()
		t.click("Add Sensor", { Sensor = "TEST-SERIAL-1", Room = "7" })
		assert.equal(2, #t.made)
		assert.truthy(t.env.Properties["Last Action"]:find("^Nothing added"))
		fake.delete_device(ZONE)
		t.pump()
		t.ids[3] = 903
		t.click("Add One Zone", { Zone = "TEST-SERIAL-1/1", Room = "7" })
		assert.equal(3, #t.made)
	end)

	it("say what is wrong when Composer cannot make the device, or nothing was picked", function()
		local t = start()
		function t.c4:AddDevice(_, _, _, cb) cb(0) end
		t.click("Add Sensor", { Sensor = "TEST-SERIAL-1", Room = "7" })
		assert.truthy(t.env.Properties["Last Action"]:find("aqara_presence.c4z", 1, true))
		t.click("Add Sensor", { Sensor = "", Room = "7" })
		assert.truthy(t.env.Properties["Last Action"]:find("pick a sensor", 1, true))
		t.click("Add One Zone", { Zone = "TEST-SERIAL-1/1", Room = "" })
		assert.truthy(t.env.Properties["Last Action"]:find("pick a room", 1, true))
	end)

	it("are let go when they are unbound, and go on when they are bound again", function()
		local t = added()
		t.c4:Unbind(ZONE, 1)
		t.pump()
		assert.equal("STATE_OPENED CLOSED", t.said(ZONE))
		assert.equal("Not connected to the Aqara Matter driver", t.row(ZONE, "Status"))
		t.node({ occupied = false })
		t.node({ occupied = true })
		assert.equal("STATE_OPENED CLOSED", t.said(ZONE))
		t.c4:Bind(t.c4:GetDeviceID(), 1, ZONE, 1, "AQARA_MATTER")
		t.pump()
		assert.equal("STATE_OPENED CLOSED OPENED", t.said(ZONE))
		assert.equal("Connected", t.row(ZONE, "Status"))
		assert.same({}, t.dev[ZONE].C4.events_fired)
	end)

	it("start working again when the binding shows up only at the next start", function()
		local t = added()
		local zone = t.dev[ZONE]
		local real = zone.C4.GetBoundProviderDevice
		local function restart()
			fake.as(zone, zone.OnDriverDestroyed)
			fake.as(zone, zone.OnDriverInit, "DIT_STARTUP")
			t.late(ZONE)
		end
		function zone.C4:GetBoundProviderDevice() return 0 end
		restart()
		t.pass(70000)
		assert.equal("STATE_OPENED CLOSED", t.said(ZONE))
		zone.C4.GetBoundProviderDevice = real
		restart()
		assert.equal("STATE_OPENED CLOSED OPENED", t.said(ZONE))
		assert.equal("Connected", t.row(ZONE, "Status"))
		t.node({ occupied = false })
		assert.equal("STATE_OPENED CLOSED OPENED CLOSED", t.said(ZONE))
	end)

	it("get the state at once when the bridge takes them back", function()
		local t = added()
		t.c4:Unbind(ZONE, 1)
		t.pump()
		t.click("Add One Zone", { Zone = "TEST-SERIAL-1/0", Room = "7" }) -- lets the unbound one go
		t.c4:Bind(t.c4:GetDeviceID(), 1, ZONE, 1, "AQARA_MATTER")
		t.pump()
		assert.equal("STATE_OPENED CLOSED OPENED", t.said(ZONE))
	end)

	it("end a wait that is running when Empty Delay is set to 0", function()
		local t = added()
		property(t.dev[ZONE], "Empty Delay (s)", "3600")
		t.pump()
		t.node({ occupied = false })
		property(t.dev[ZONE], "Empty Delay (s)", "0")
		t.pump()
		assert.equal("STATE_OPENED CLOSED", t.said(ZONE))
	end)

	it("name the sensor when the server is back without it", function()
		local t = added()
		t.node({ available = false })
		t.pass(61000)
		t.bytes(lab.text({ event = "node_removed", data = 1 }))
		assert.truthy(t.row(ZONE, "Status"):find("^Sensor is not on the Matter server since"))
	end)

	it("a device added by hand says what to do", function()
		local t = start()
		t.late(ZONE)
		t.pass(70000)
		assert.equal("Not connected to the Aqara Matter driver", t.row(ZONE, "Status"))
		t.c4:Bind(t.c4:GetDeviceID(), 1, ZONE, 1, "AQARA_MATTER")
		t.pump()
		assert.truthy(t.row(ZONE, "Status"):find("^No room or zone"))
		assert.equal("", t.said(ZONE))
	end)

	-- People, light, activity and the sensor's own events (stage 4).
	local function set(t, path, value)
		t.bytes(lab.text({ event = "attribute_updated", data = { 1, path, value } }))
	end
	local function event(t, endpoint, state, stamp)
		t.bytes(lab.text({ event = "node_event", data = { node_id = 1, endpoint_id = endpoint, cluster_id = 291503115,
			event_id = 0, event_number = 1, priority = 1, timestamp = stamp, timestamp_type = 0, data = { state = state } } }))
	end
	local function fired(t, id)
		local out = t.dev[id].C4.events_fired
		t.dev[id].C4.events_fired = {}
		return out
	end
	local function var(t, id, name) return t.dev[id].C4.variables[name].value end
	local function test(t, id, name, logic, value)
		return fake.as(t.dev[id], t.dev[id].TestCondition, name, { LOGIC = logic, VALUE = value })
	end

	it("show people, light and activity from the start, without an event", function()
		local t = added()
		assert.same({ "1", "0" }, { var(t, ZONE, "People Count"), var(t, ROOM, "People Count") })
		assert.equal("100", var(t, ROOM, "Light Level"))
		assert.equal("100 lux", t.row(ROOM, "Light Level"))
		assert.equal("10 s", t.row(ROOM, "Absence Confirmation"))
		assert.equal("-1", var(t, ZONE, "Light Level"))
		assert.same({}, fired(t, ROOM))
		assert.same({}, fired(t, ZONE))
		assert.equal(1, t.dev[ZONE].C4.property_attribs["Light Level"])
		assert.equal(0, t.dev[ROOM].C4.property_attribs["Light Level"])
	end)

	it("follow the people count, each place its own", function()
		local t = added()
		set(t, "3/291503115/2", 2)
		set(t, "3/291503115/2", 2)
		assert.same({ 3 }, fired(t, ZONE))
		assert.same({}, fired(t, ROOM))
		assert.equal("2", var(t, ZONE, "People Count"))
		assert.is_true(test(t, ZONE, "NUMBER_PEOPLE_COUNT", "GREATER_THAN", "1"))
		assert.is_false(test(t, ZONE, "NUMBER_PEOPLE_COUNT", "EQUAL", "1"))
		assert.equal("STATE_OPENED", t.said(ZONE))
	end)

	it("say when counting is off, and no comparison is true then", function()
		local t = added()
		t.node({ occupied = true, counting = false })
		assert.equal("Off in the Aqara app", t.row(ZONE, "People Count"))
		assert.equal("-1", var(t, ZONE, "People Count"))
		assert.is_false(test(t, ZONE, "NUMBER_PEOPLE_COUNT", "LESS_THAN", "1"))
		assert.is_false(test(t, ZONE, "NUMBER_PEOPLE_COUNT", "NOT_EQUAL", "5"))
		t.node({ occupied = true })
		assert.equal("1", var(t, ZONE, "People Count"))
		assert.same({}, fired(t, ZONE))
	end)

	it("fire Light Level Changed only for a real step, the variable follows at once", function()
		local t = added()
		set(t, "2/1024/0", 20044) -- 101 lux
		assert.same({}, fired(t, ROOM))
		assert.equal("101", var(t, ROOM, "Light Level"))
		set(t, "2/1024/0", 20087) -- 102: 2 from the last one told
		assert.same({ 4 }, fired(t, ROOM))
		set(t, "2/1024/0", 8451) -- 7
		assert.same({ 4 }, fired(t, ROOM))
		set(t, "2/1024/0", 9543) -- 9
		assert.same({ 4 }, fired(t, ROOM))
		set(t, "2/1024/0", 11462) -- 14
		assert.same({ 4 }, fired(t, ROOM))
		assert.is_true(test(t, ROOM, "NUMBER_LIGHT_LEVEL", "LESS_THAN", "15"))
		assert.is_false(test(t, ZONE, "NUMBER_LIGHT_LEVEL", "LESS_THAN", "15"))
	end)

	it("take a larger step for the light while the room watches a video source", function()
		local t = added()
		local room = t.dev[ROOM].C4:RoomGetId()
		local function flicker() -- a film on a projector, as recorded
			set(t, "2/1024/0", 8451)
			fired(t, ROOM)
			set(t, "2/1024/0", 11462)
			assert.equal("14", var(t, ROOM, "Light Level"))
			return fired(t, ROOM)
		end
		assert.same({ 4 }, flicker())
		fake.set_variable(room, 1000, 1291)
		assert.same({ 4 }, flicker(), "music: selected, but no video")
		fake.set_variable(room, 1002, 1291)
		set(t, "2/1024/0", 8451)
		fired(t, ROOM)
		assert.same({}, flicker())
		set(t, "2/1024/0", 20001) -- 100
		assert.same({ 4 }, fired(t, ROOM), "a lamp still counts")
		set(t, "2/1024/0", 26022) -- 400
		fired(t, ROOM)
		set(t, "2/1024/0", 26336) -- 430: 30 lux, but less than 10 %
		assert.same({}, fired(t, ROOM))
		set(t, "2/1024/0", 20001)
		fired(t, ROOM)
		fake.set_variable(room, 1000, 0)
		fake.set_variable(room, 1002, 0)
		assert.same({ 4 }, flicker(), "the room is off")
	end)

	it("fire Started Moving and Became Still", function()
		local t = added()
		assert.equal("Moving", t.row(ROOM, "Activity"))
		set(t, "1/291503116/7", 2)
		assert.is_false(test(t, ROOM, "BOOL_MOVING", "EQUAL", "True"))
		set(t, "1/291503116/7", 1)
		set(t, "1/291503116/7", 0)
		assert.same({ 6, 5 }, fired(t, ROOM))
		assert.equal("0", var(t, ROOM, "Moving"))
	end)

	it("compare the activity with the last one that was known", function()
		local t = added()
		set(t, "1/291503116/7", 0)
		set(t, "1/291503116/7", 1)
		assert.same({}, fired(t, ROOM))
		set(t, "1/291503116/7", 0)
		set(t, "1/291503116/7", 2)
		assert.same({ 6 }, fired(t, ROOM))
	end)

	it("make no comparison true for a value that is missing", function()
		local t = added()
		set(t, "2/1024/0", {})
		set(t, "1/291503116/7", {})
		assert.equal("-1", var(t, ROOM, "Light Level"))
		assert.equal("", t.row(ROOM, "Light Level"))
		assert.is_false(test(t, ROOM, "NUMBER_LIGHT_LEVEL", "GREATER_THAN", "50"))
		for _, id in ipairs({ ROOM, ZONE }) do
			assert.is_false(test(t, id, "BOOL_MOVING", "EQUAL", "True"))
			assert.is_false(test(t, id, "BOOL_MOVING", "EQUAL", "False"))
		end
		set(t, "2/1024/0", 20001)
		assert.same({}, fired(t, ROOM))
	end)

	describe("Dark For", function()
		local now, real = 1800000000, os.time
		local t
		local function lux(value) set(t, "2/1024/0", value == 0 and 0 or math.floor(10000 * math.log10(value) + 1.5)) end
		local function dark(logic, seconds) return test(t, ROOM, "NUMBER_DARK_FOR", logic, tostring(seconds)) end
		before_each(function()
			now = 1800000000
			os.time = function(at) return at and real(at) or now end -- luacheck: ignore 122
			t = added()
		end)
		after_each(function() os.time = real end) -- luacheck: ignore 122

		it("counts the seconds since the light went below the limit, and starts nothing", function()
			assert.equal("No", t.row(ROOM, "Dark"))
			assert.is_false(dark("GREATER_THAN_OR_EQUAL", 1))
			assert.is_true(dark("LESS_THAN", 60), "bright is 0 seconds")
			lux(2)
			local events = #fired(t, ROOM)
			now = now + 59
			assert.is_false(dark("GREATER_THAN_OR_EQUAL", 60))
			lux(0)
			now = now + 1
			assert.is_true(dark("GREATER_THAN_OR_EQUAL", 60), "darker still is the same dark")
			assert.truthy(t.row(ROOM, "Dark"):find("^Yes since %d%d:%d%d$"))
			assert.is_true(#fired(t, ROOM) - events <= 1, "no event but the light's own")
			lux(3)
			assert.is_false(dark("GREATER_THAN_OR_EQUAL", 1))
			lux(0)
			assert.is_false(dark("GREATER_THAN_OR_EQUAL", 1), "counted anew")
		end)

		it("is not true of a light level that is not known, nor on a zone", function()
			lux(0)
			now = now + 100
			assert.is_false(test(t, ZONE, "NUMBER_DARK_FOR", "GREATER_THAN_OR_EQUAL", "0"))
			assert.equal(1, t.dev[ZONE].C4.property_attribs["Dark Below (lux)"])
			set(t, "2/1024/0", {})
			assert.is_false(dark("GREATER_THAN_OR_EQUAL", 0))
			assert.is_false(dark("LESS_THAN", 60))
			assert.equal("", t.row(ROOM, "Dark"))
			lux(0)
			assert.is_false(dark("GREATER_THAN_OR_EQUAL", 60))
		end)

		it("follows Dark Below, also when the row is not there", function()
			lux(9)
			property(t.dev[ROOM], "Dark Below (lux)", "10")
			now = now + 60
			assert.is_true(dark("GREATER_THAN_OR_EQUAL", 60))
			property(t.dev[ROOM], "Dark Below (lux)", "20")
			assert.is_true(dark("GREATER_THAN_OR_EQUAL", 60), "dark by both")
			property(t.dev[ROOM], "Dark Below (lux)", nil)
			assert.is_false(dark("GREATER_THAN_OR_EQUAL", 1))
		end)

		it("is stored, and stands while the sensor is away until it says otherwise", function()
			lux(0)
			now = now + 30
			t.node({ occupied = true, available = false })
			now = now + 30
			assert.is_true(dark("GREATER_THAN_OR_EQUAL", 60))
			assert.equal(1800000000, t.dev[ROOM].C4:PersistGetValue("state").dark)
			t.node({ occupied = true, available = true }) -- 100 lux
			assert.is_false(dark("GREATER_THAN_OR_EQUAL", 1))
		end)

		it("counts from the next value on when the clock was set back", function()
			lux(0)
			now = now - 3600
			assert.is_true(dark("EQUAL", 0))
			lux(2)
			now = now + 60
			assert.is_true(dark("EQUAL", 60))
		end)
	end)

	it("know the clock of a sensor that was paired before it got a device", function()
		local t = start()
		t.bytes(lab.text({ event = "node_updated", data = lab.node({ starts = 3, occupied = true }) }))
		t.pass(70000)
		event(t, 3, 0, 100000)
		t.click("Add Sensor", { Sensor = "TEST-SERIAL-1", Room = "7" })
		t.late(ROOM)
		t.late(ZONE)
		t.pass(5000)
		event(t, 3, 1, 105000)
		assert.same({ 2 }, fired(t, ZONE))
	end)

	it("pass on the sensor's events to the place they are for, the plain one first", function()
		local t = added()
		event(t, 3, 0, 50000)
		event(t, 1, 2, 50001)
		event(t, 1, 5, 50002)
		event(t, 1, 6, 50003)
		event(t, 1, 7, 50004)
		event(t, 9, 0, 50005)
		event(t, 1, 99, 50006)
		assert.same({ 1 }, fired(t, ZONE))
		assert.same({ 1, 9, 2, 11, 7, 8 }, fired(t, ROOM))
		assert.equal("STATE_OPENED", t.said(ZONE), "an event is no state")
	end)

	it("leave out what the sensor stored while it was away", function()
		local t = added()
		event(t, 3, 0, 50000)
		fired(t, ZONE)
		t.node({ available = false, occupied = true })
		t.pass(40000)
		t.node({ occupied = true })
		event(t, 3, 1, 60000)
		event(t, 3, 0, 61000)
		assert.same({}, fired(t, ZONE))
		event(t, 3, 1, 90100)
		assert.same({ 2 }, fired(t, ZONE))
		t.click("Log Diagnostics", {})
		assert.truthy(table.concat(t.lines, "\n"):find("old events left out: 2", 1, true))
	end)

	it("trust the running time after the sensor has started again", function()
		local t = added()
		event(t, 3, 0, 900000)
		fired(t, ZONE)
		t.node({ available = false, occupied = true })
		t.pass(110000)
		t.node({ occupied = true, starts = 3 })
		set(t, "0/51/2", 100)
		event(t, 3, 0, 2000)
		assert.equal(0, #t.dev[ZONE].C4.events_fired - 2, "Offline and Online only")
		event(t, 3, 1, 100500)
		assert.same({ 13, 14, 2 }, fired(t, ZONE))
	end)

	it("know after a restart of the controller which events are old", function()
		local t = added()
		event(t, 3, 0, 50000)
		local kept = t.c4:PersistGetValue("clocks")["TEST-SERIAL-1"]
		assert.equal(2, kept.starts)
		assert.equal(t.c4:GetTime() - 50000, kept.base)
	end)

	it("keep somebody who only lies still in the people count, and ask for positions for it", function()
		local t = added()
		local function requests()
			local n, last = 0, nil
			for _, call in ipairs(t.c4.calls_to("SendToNetwork")) do
				if call[3]:sub(1, 4) ~= "GET " then
					local opcode, data = lab.unmask(call[3])
					local m = opcode == 1 and lab.decode(data)
					if m and m.command == "device_command" then
						n, last = n + 1, m.args
					end
				end
			end
			return n, last
		end
		local function dots(...)
			local list = {}
			for _, d in ipairs({ ... }) do
				list[#list + 1] = { targetID = d[1], targetXCoordinate = 0, targetYCoordinate = d[2], targetType = 0,
					targetZoneId = 1, trackingState = d[3] or 2000 }
			end
			t.bytes(lab.text({ event = "node_event", data = { node_id = 1, endpoint_id = 1, cluster_id = 291503116,
				event_id = 0, data = { location = list } } }))
		end
		local function people(n)
			t.bytes(lab.text({ event = "attribute_updated", data = { 1, "3/291503115/2", n } }))
		end
		t.pass(180000)
		assert.equal(0, (requests()), "off by default: nobody needs positions")
		property(t.dev[ZONE], "Keep Still People", "On")
		property(t.dev[ROOM], "Keep Still People", "On")
		t.pass(60000)
		local n, args = requests()
		assert.is_true(n >= 1)
		assert.same({ node_id = 1, endpoint_id = 1, cluster_id = 291503116, command_name = "subscribeLocationData",
			payload = { timeout = 120 } }, args)
		t.bytes(lab.text({ event = "attribute_updated", data = { 1, "1/1030/0", 1 } }))
		people(2)
		dots({ 0, 300 }, { 1, 400 })
		dots({ 0, 300 }, { 1, 400, 2300 })
		local events = #t.dev[ZONE].C4.events_fired
		people(1)
		dots({ 0, 300 })
		assert.equal("2 (1 lying still)", t.row(ZONE, "People Count"))
		assert.equal(events, #t.dev[ZONE].C4.events_fired, "nobody left: no People Count Changed")
		-- A broken event takes nothing with it, here the message in the same chunk.
		t.bytes(lab.text({ event = "node_event" }) .. lab.text({ event = "node_event", data = 7 })
			.. lab.text({ event = "attribute_updated", data = { 1, "3/291503115/2", 0 } }))
		assert.equal("1 (1 lying still)", t.row(ZONE, "People Count"))
		people(1)
		t.bytes(lab.text({ event = "node_updated", data = { node_id = 1, available = false } }))
		t.bytes(lab.text({ event = "node_updated", data = { node_id = 1, available = true } }))
		assert.equal("1", t.row(ZONE, "People Count"), "out of reach: the sensor's count alone")
		people(2)
		dots({ 0, 300 }, { 1, 400 })
		dots({ 0, 300 }, { 1, 400, 2300 })
		people(1)
		assert.equal("2 (1 lying still)", t.row(ZONE, "People Count"))
		property(t.dev[ZONE], "Keep Still People", "Off")
		t.pump()
		assert.equal("1", t.row(ZONE, "People Count"))
		property(t.dev[ROOM], "Keep Still People", "Off")
		t.pump()
		local asked = requests()
		t.pass(180000)
		assert.equal(asked, (requests()), "nobody needs positions")
	end)
end)
