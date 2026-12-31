-- Both drivers as Director runs them: a Matter server's bytes in, Control4's
-- motion sensors out. docs/design.md sections 4.2, 5 and 6. How they find
-- each other in any order is zone_spec.lua's.
local fake = require("helpers.fake_c4")
local lab = require("helpers.link_lab")
local log = require("common.log")
local shadow = require("aqara.shadow")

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
	-- The bridge driver starts; with `server`, the Matter server answers and lists the sensor.
	function t.boot(how, server)
		fake.as(t.env, function()
			t.env.OnDriverInit(how)
			t.env.OnDriverLateInit(how)
			if server then
				t.env.OnConnectionStatusChanged(6001, 5580, "ONLINE")
			end
		end)
		t.pump()
		if server then
			t.bytes(lab.UPGRADE .. lab.text(lab.INFO))
			local calls = t.c4.calls_to("SendToNetwork")
			local _, ask = lab.unmask(calls[#calls][3])
			t.bytes(lab.text({ message_id = lab.decode(ask).message_id, result = { lab.node({ occupied = true }) } }))
		end
	end
	-- How often a device has said hello.
	function t.hellos(id)
		local n = 0
		for _, call in ipairs(t.dev[id].C4.calls_to("SendToDevice")) do
			n = n + (call[2] == "AQARA_HELLO" and 1 or 0)
		end
		return n
	end
	t.boot("DIT_STARTUP", true)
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

	it("say their settings again to a bridge that has others, twice at most", function()
		local t = added()
		local room, zone = t.hellos(ROOM), t.hellos(ZONE)
		t.env.C4:PersistSetValue("devices", (function()
			local kept = t.c4:PersistGetValue("devices")
			for _, d in ipairs(kept) do
				d.settings = nil -- as a bridge from before D27 stored them
			end
			return kept
		end)())
		fake.as(t.env, t.env.OnDriverDestroyed)
		t.boot("DIT_UPDATING", true)
		assert.same({ room + 1, zone + 1 }, { t.hellos(ROOM), t.hellos(ZONE) }, "once, and the bridge has them")

		-- A bridge that cannot keep them is not asked for ever.
		local registry = require("aqara.registry") -- the bridge's own, loaded with it
		local most = registry.SETTINGS
		finally(function() registry.SETTINGS = most end)
		registry.SETTINGS = 0
		room = t.hellos(ROOM)
		property(t.dev[ROOM], "Empty Delay (s)", "30")
		t.pump()
		assert.equal(room + 3, t.hellos(ROOM), "its own hello, and two more")
		registry.SETTINGS = most
		property(t.dev[ROOM], "Empty Delay (s)", "40")
		t.pump()
		assert.equal(room + 4, t.hellos(ROOM), "kept again: one hello is enough")
	end)

	-- The house updates the two drivers at different moments. A bridge from before a setting passes over it in the
	-- hello, but keeps the text it is in: said back after the bridge's update, that text looks as if all was heard.
	it("say a setting again that the bridge before its update did not know", function()
		local t = added()
		local function zone_kept()
			for _, d in ipairs(t.c4:PersistGetValue("devices")) do
				if d.zone == 1 then
					return d
				end
			end
		end
		property(t.dev[ZONE], "Forget After (minutes)", "10")
		t.pump()
		assert.equal(10, zone_kept().forget)
		local function bridge_restarts(change)
			local kept = t.c4:PersistGetValue("devices")
			for _, d in ipairs(kept) do
				change(d)
			end
			t.env.C4:PersistSetValue("devices", kept)
			fake.as(t.env, t.env.OnDriverDestroyed)
			local before = { t.hellos(ROOM), t.hellos(ZONE) }
			t.boot("DIT_UPDATING", true)
			return { t.hellos(ROOM) - before[1], t.hellos(ZONE) - before[2] }
		end
		assert.same({ 1, 1 }, bridge_restarts(function(d) d.forget, d.takes = nil, nil end), "each is asked once")
		assert.equal(10, zone_kept().forget)
		assert.same({ 0, 0 }, bridge_restarts(function() end), "and not at every start")
		assert.equal(10, zone_kept().forget)
		assert.same({ 1, 1 }, bridge_restarts(function(d) d.takes = "delay keep" end), "a bridge that took others")

		-- The zone's device is the older one: it names no time, is asked once, and the door has 30 minutes.
		local env = t.dev[ZONE]
		local send, configure = env.C4.SendToDevice, env.ExecuteCommand
		function env.C4:SendToDevice(id, command, p, ...)
			if command == "AQARA_HELLO" then
				p.forget, p.settings = nil, p.settings:gsub("|%d+$", "")
			end
			return send(self, id, command, p, ...)
		end
		function env.ExecuteCommand(command, p)
			if command == "AQARA_CONFIGURE" and p.settings and p.settings ~= "?" then
				p.settings = p.settings .. "|10" -- it compares the text without the time
			end
			return configure(command, p)
		end
		assert.same({ 1, 1 }, bridge_restarts(function(d) d.forget, d.takes = nil, nil end))
		assert.is_nil(zone_kept().forget)
		assert.same({ 0, 0 }, bridge_restarts(function() end))
	end)

	it("have every setting of their hello on the bridge's list of those it takes", function()
		local t = added()
		property(t.dev[ZONE], "Zone Role", "Room Door")
		property(t.dev[ROOM], "Presence Engine", "Shadow")
		t.pump()
		local named = {}
		for _, id in ipairs({ ROOM, ZONE }) do
			for _, call in ipairs(t.dev[id].C4.calls_to("SendToDevice")) do
				if call[2] == "AQARA_HELLO" then
					for name in pairs(call[3]) do
						named[name] = true
					end
				end
			end
		end
		named.device_id, named.key, named.settings = nil, nil, nil
		local taken = {}
		for name in require("aqara.registry").TAKES:gmatch("%S+") do
			taken[name] = true
		end
		assert.same(taken, named)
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

	-- docs/design.md section 5.10: the bridge works out who is up and who is
	-- behind a door, and only shows it.
	describe("with the presence engine in shadow mode", function()
		local scene -- "one person: closet and back" of the reference's scenes
		for line in io.lines("tests/fixtures/presence_vectors.jsonl") do
			scene = scene or lab.decode(line)
		end
		local CLOSET = scene.doors[2][2]

		local function zone_map(t, squares)
			t.bytes(lab.text({ event = "attribute_updated", data = { 1, "1/291503114/16",
				{ { ["0"] = 1, ["1"] = 4, ["2"] = lab.zone_map(squares), ["3"] = 0 } } } }))
		end
		local function requests(t)
			local n = 0
			for _, call in ipairs(t.c4.calls_to("SendToNetwork")) do
				if call[3]:sub(1, 4) ~= "GET " then
					local opcode, data = lab.unmask(call[3])
					local m = opcode == 1 and lab.decode(data)
					n = n + (m and m.command == "device_command" and m.args.command_name == "subscribeLocationData" and 1 or 0)
				end
			end
			return n
		end
		local function reading(t, list, number, stamp)
			local location = {}
			for i, p in ipairs(list) do
				location[i] = { targetID = p[1], targetXCoordinate = p[2], targetYCoordinate = p[3], dynPnts = p[4],
					mmsPnts = p[5], targetType = 0, targetZoneId = 0, trackingState = 2000, targetPosture = 0 }
			end
			t.bytes(lab.text({ event = "node_event", data = { node_id = 1, endpoint_id = 1, cluster_id = 291503116,
				event_id = 0, event_number = number, timestamp = stamp, timestamp_type = stamp and 0 or nil,
				data = { location = location } } }))
		end
		-- Every Engine State the room's device was given, in order.
		local function states(t, id)
			local out = {}
			for _, call in ipairs(t.dev[id or ROOM].C4.calls_to("UpdateProperty")) do
				if call[1] == "Engine State" and call[2] ~= out[#out] then
					out[#out + 1] = call[2]
				end
			end
			return out
		end
		local function logged(t, text)
			local n = 0
			for _, line in ipairs(t.lines) do
				n = n + (line:find(text, 1, true) and 1 or 0)
			end
			return n
		end

		it("is off until it is switched on, and says what it needs", function()
			local t = added()
			assert.equal("Off", t.row(ROOM, "Engine State"))
			assert.equal("", t.row(ZONE, "Engine State"))
			assert.same({ 0, 0, 0, 1 }, { t.dev[ROOM].C4.property_attribs["Presence Engine"],
				t.dev[ROOM].C4.property_attribs["Sensor Position (cm)"], t.dev[ROOM].C4.property_attribs["Engine State"],
				t.dev[ROOM].C4.property_attribs["Zone Role"] }, "the room's rows")
			assert.same({ 1, 1, 1, 0 }, { t.dev[ZONE].C4.property_attribs["Presence Engine"],
				t.dev[ZONE].C4.property_attribs["Sensor Position (cm)"], t.dev[ZONE].C4.property_attribs["Engine State"],
				t.dev[ZONE].C4.property_attribs["Zone Role"] }, "a zone's rows")
			t.pass(180000)
			assert.equal(0, requests(t), "nobody needs positions")
			assert.equal(0, logged(t, "presence engine"))

			property(t.dev[ROOM], "Sensor Position (cm)", "in the left corner")
			property(t.dev[ROOM], "Presence Engine", "Shadow")
			t.pump()
			assert.equal("Sensor Position (cm) needs two numbers on the sensor's grid, such as -400, 0",
				t.row(ROOM, "Engine State"))
			property(t.dev[ROOM], "Sensor Position (cm)", "-400, 1200")
			t.pump()
			assert.truthy(t.row(ROOM, "Engine State"):find("^Sensor Position"))
			t.pass(120000)
			assert.equal(0, requests(t), "an engine that cannot run needs no positions")
			property(t.dev[ROOM], "Sensor Position (cm)", " -400 ,0 ")
			t.pump()
			assert.equal("Up: no", t.row(ROOM, "Engine State"))
			assert.equal(1, requests(t), "asked for positions at once")
			assert.equal(1, logged(t, "presence engine: started in shadow mode, sensor at -400, 0; no zone has a role"))

			property(t.dev[ZONE], "Zone Role", "Room Door")
			t.pump()
			assert.equal("Up: no. Zone 1: its squares are not known", t.row(ROOM, "Engine State"))
			zone_map(t, CLOSET)
			assert.equal("Up: no. Zone 1: off", t.row(ROOM, "Engine State"))
			assert.equal(1, logged(t, "sensor at -400, 0; zone 1 room (3 squares)"))
			zone_map(t, CLOSET)
			t.bytes(lab.text({ event = "attribute_updated", data = { 1, "3/1030/0", 0 } }))
			assert.equal(3, logged(t, "started in shadow mode"), "an unchanged zone starts nothing")
			zone_map(t, { { 1, 0 }, { 2, 0 } })
			assert.equal(1, logged(t, "zone 1 room (2 squares)"))
			property(t.dev[ZONE], "Zone Role", "Path Door")
			t.pump()
			assert.equal(1, logged(t, "zone 1 path (2 squares)"))
			property(t.dev[ZONE], "Zone Role", "Rest")
			t.pump()
			assert.equal(1, logged(t, "zone 1 rest (2 squares)"))
			assert.equal("Up: no", t.row(ROOM, "Engine State"))

			local kept = {}
			for _, d in ipairs(t.c4:PersistGetValue("devices")) do
				kept[d.zone] = { d.engine, d.at, d.role }
			end
			assert.same({ [0] = { "shadow", "-400,0" }, [1] = { nil, "0,0", "rest" } }, kept)

			t.click("Log Diagnostics", {})
			assert.equal(1, logged(t, "presence engine (shadow): Up: no"))
			assert.equal(0, logged(t, "TEST-SERIAL"))

			local asked = requests(t)
			t.pass(120000)
			assert.is_true(requests(t) >= asked + 2, "positions are asked for every minute")
			property(t.dev[ROOM], "Presence Engine", "Off")
			t.pump()
			assert.equal("Off", t.row(ROOM, "Engine State"))
			assert.equal(1, logged(t, "presence engine: stopped (Off)"))
			asked = requests(t)
			t.pass(180000)
			assert.equal(asked, requests(t), "nobody needs positions any more")
		end)

		it("shows what the engine says, and tells Control4 nothing else", function()
			local t = added()
			zone_map(t, CLOSET)
			property(t.dev[ZONE], "Zone Role", "Room Door")
			property(t.dev[ROOM], "Sensor Position (cm)", "-400, 0")
			property(t.dev[ROOM], "Presence Engine", "Shadow")
			t.pump()
			local said = { t.said(ROOM), t.said(ZONE), #t.dev[ROOM].C4.events_fired, #t.dev[ZONE].C4.events_fired }
			local before = #states(t)

			-- The same readings to the engine alone, on a clock of its own.
			local clock, wanted = lab.clock(), {}
			local alone = shadow.new({
				timer = clock.timer, now = function() return clock.now end, log = { always = function() end },
				show = function(text) wanted[#wanted + 1] = text end,
			})
			alone:setup({ at = { -400, 0 }, zones = { { role = "room", squares = CLOSET } } })
			local at = 0
			for _, r in ipairs(scene.readings) do
				clock.to(r[1])
				alone:reading((function()
					local dots = {}
					for i, p in ipairs(r[2]) do
						dots[i] = { id = p[1], x = p[2], y = p[3], dyn = p[4], mms = p[5] }
					end
					return dots
				end)())
				t.pass(r[1] - at)
				at = r[1]
				reading(t, r[2])
			end
			clock.to(at + 60000)
			t.pass(60000)

			local shown = states(t)
			for _ = 1, before - 1 do
				table.remove(shown, 1)
			end
			assert.same(wanted, shown)
			assert.truthy(table.concat(wanted, "; "):find("Up: yes. Zone 1: in use, 1 person; Up: yes. Zone 1: in use; ", 1,
				true))
			assert.equal("Up: no. Zone 1: off", t.row(ROOM, "Engine State"))
			assert.equal(#wanted - 1, logged(t, "presence engine: Up:"), "every change is in the log, once")
			assert.equal(1, logged(t, "[zone 1: 1 person in"))
			assert.same(said, { t.said(ROOM), t.said(ZONE), #t.dev[ROOM].C4.events_fired, #t.dev[ZONE].C4.events_fired },
				"no state, no event: the engine only shows")
			assert.same({}, states(t, ZONE))
		end)

		-- D28: Forget After (minutes) of a door's zone.
		it("takes a door's forget time from its zone's device, and changes it with somebody counted", function()
			local t = added()
			zone_map(t, CLOSET)
			local attribs = t.dev[ZONE].C4.property_attribs
			assert.equal(0, attribs["Forget After (minutes)"], "a zone has the row")
			assert.equal(1, t.dev[ROOM].C4.property_attribs["Forget After (minutes)"], "the room does not")
			assert.equal("30", t.row(ZONE, "Forget After (minutes)"))
			property(t.dev[ZONE], "Zone Role", "Room Door")
			property(t.dev[ROOM], "Sensor Position (cm)", "-400, 0")
			property(t.dev[ROOM], "Presence Engine", "Shadow")
			t.pump()
			local function kept()
				for _, d in ipairs(t.c4:PersistGetValue("devices")) do
					if d.zone == 1 then
						return d.forget
					end
				end
			end
			assert.equal(30, kept())
			local at, inside = 0, "Zone 1: in use, 1 person"
			for _, r in ipairs(scene.readings) do
				t.pass(r[1] - at)
				at = r[1]
				reading(t, r[2])
				if t.row(ROOM, "Engine State"):find(inside, 1, true) then
					break
				end
			end
			t.pass(120000)
			local started = logged(t, "started in shadow mode")
			property(t.dev[ZONE], "Forget After (minutes)", "4")
			t.pump()
			assert.equal(4, kept())
			assert.equal(1, logged(t, "presence engine: zone 1 forgets after 4 min from now on"))
			assert.equal(started, logged(t, "started in shadow mode"), "the engine goes on")
			assert.truthy(t.row(ROOM, "Engine State"):find(inside, 1, true), "with its count")
			t.pass(110000)
			assert.truthy(t.row(ROOM, "Engine State"):find(inside, 1, true), "not before the 4 min")
			t.pass(15000)
			assert.equal("Up: no. Zone 1: off", t.row(ROOM, "Engine State"))

			-- What is no whole number from 1 to 120 counts as 30.
			for text, minutes in pairs({ ["1"] = 1, ["120"] = 120, ["0"] = 30, ["121"] = 30, [""] = 30 }) do
				property(t.dev[ZONE], "Forget After (minutes)", text)
				t.pump()
				assert.equal(minutes, kept(), "'" .. text .. "'")
			end
			property(t.dev[ZONE], "Forget After (minutes)", "12")
			property(t.dev[ZONE], "Zone Role", "Rest")
			t.pump()
			assert.equal(0, logged(t, "zone 1 rest (3 squares, forgets"), "a rest zone has nobody to forget")
			property(t.dev[ZONE], "Zone Role", "Path Door")
			t.pump()
			assert.equal(1, logged(t, "zone 1 path (3 squares, forgets after 12 min)"))
		end)

		-- D31: the squares the owner marked in the Aqara app as entry and exit.
		it("hands the sensor's marks to the engine, at its start and when they change", function()
			local t = added()
			local function mark(squares)
				t.bytes(lab.text({ event = "attribute_updated", data = { 1, "1/291503114/18", lab.zone_map(squares) } }))
			end
			local function stands(from) -- somebody who appears 7 m out and stands there, for two readings
				t.pass(300)
				reading(t, { { from, 330, 170, 30, 0 } })
				t.pass(300)
				reading(t, { { from, 330, 171, 30, 0 } })
			end
			mark({ { 15, 2 } })
			zone_map(t, CLOSET)
			property(t.dev[ZONE], "Zone Role", "Room Door")
			property(t.dev[ROOM], "Sensor Position (cm)", "-400, 0")
			property(t.dev[ROOM], "Presence Engine", "Shadow")
			t.pump()
			assert.is_true(logged(t, "zone 1 room (3 squares), 6 entrance squares") > 0)
			local started = logged(t, "started in shadow mode")
			stands(1)
			assert.equal("Up: yes. Zone 1: off", t.row(ROOM, "Engine State"))
			assert.equal(1, logged(t, "first seen at a marked entrance]"))
			t.pass(60000)
			assert.equal("Up: no. Zone 1: off", t.row(ROOM, "Engine State"))
			mark({})
			assert.equal(1, logged(t, "presence engine: no entrance squares from now on"))
			stands(2)
			assert.equal("Up: no. Zone 1: off", t.row(ROOM, "Engine State"))
			mark({ { 15, 2 } })
			assert.equal(1, logged(t, "presence engine: 6 entrance squares from now on"))
			stands(3)
			assert.equal("Up: yes. Zone 1: off", t.row(ROOM, "Engine State"))
			assert.equal(started, logged(t, "started in shadow mode"), "the engine goes on")
		end)

		it("takes a zone's role from the device that follows the zone, through a re-link too", function()
			local t = added()
			zone_map(t, CLOSET)
			property(t.dev[ZONE], "Zone Role", "Room Door")
			property(t.dev[ROOM], "Sensor Position (cm)", "-400, 0")
			property(t.dev[ROOM], "Presence Engine", "Shadow")
			t.pump()
			assert.equal("Up: no. Zone 1: off", t.row(ROOM, "Engine State"))
			t.node({ zone = false })
			assert.equal("Up: no", t.row(ROOM, "Engine State"), "the zone was deleted in the app")
			t.pass(61000)
			t.node({ occupied = true })
			zone_map(t, CLOSET)
			t.pass(1000)
			assert.equal("The zone was deleted in the Aqara app", t.row(ZONE, "Status"))
			assert.equal("Up: no", t.row(ROOM, "Engine State"), "a new zone 1: the device does not follow it yet")
			local asked, hellos = requests(t), t.hellos(ZONE)
			t.click("Re-link Device", { Device = tostring(ZONE), Zone = "TEST-SERIAL-1/1" })
			assert.equal("Connected", t.row(ZONE, "Status"))
			assert.equal("Up: no. Zone 1: off", t.row(ROOM, "Engine State"))
			assert.equal(hellos, t.hellos(ZONE), "the bridge kept the role: the device does not have to say it again")
			assert.equal(asked + 1, requests(t), "a re-link asks for positions at once")
		end)

		it("stops when its room's device says Off or goes, with the server away too", function()
			local t = added()
			zone_map(t, CLOSET)
			property(t.dev[ZONE], "Zone Role", "Room Door")
			property(t.dev[ROOM], "Sensor Position (cm)", "-400, 0")
			property(t.dev[ROOM], "Presence Engine", "Shadow")
			t.pump()
			local at = 0
			for i = 1, 12 do -- somebody is walking across the room
				local r = scene.readings[i]
				t.pass(r[1] - at)
				at = r[1]
				reading(t, r[2])
			end
			assert.equal("Up: yes. Zone 1: off", t.row(ROOM, "Engine State"))
			fake.as(t.env, t.env.OnConnectionStatusChanged, 6001, 5580, "OFFLINE")
			property(t.dev[ROOM], "Presence Engine", "Off")
			t.pump()
			assert.equal("Off", t.row(ROOM, "Engine State"))
			assert.equal(1, logged(t, "presence engine: stopped (Off)"))
			local lines = #t.lines
			t.env.C4.advance(120000)
			assert.equal(0, logged(t, "presence engine: Up: no"), "a stopped engine says nothing more")
			assert.is_true(#t.lines - lines < 20)

			property(t.dev[ROOM], "Presence Engine", "Shadow")
			t.pump()
			t.click("Log Diagnostics", {})
			local engines = logged(t, "presence engine")
			fake.as(t.env, t.env.ExecuteCommand, "AQARA_GOODBYE", { device_id = tostring(ROOM) })
			t.click("Log Diagnostics", {})
			assert.equal(engines, logged(t, "presence engine"), "no room device: no engine in the diagnostics")
		end)

		it("keeps an error of its own to itself: the sensor's signals go on", function()
			local t = added()
			zone_map(t, CLOSET)
			property(t.dev[ZONE], "Zone Role", "Room Door")
			property(t.dev[ROOM], "Sensor Position (cm)", "-400, 0")
			property(t.dev[ROOM], "Presence Engine", "Shadow")
			t.pump()
			local theirs = require("aqara.shadow") -- the bridge's own, loaded with it
			local reading_was, setup_was = theirs.reading, theirs.setup
			finally(function() theirs.reading, theirs.setup = reading_was, setup_was end)
			theirs.reading = function() error("a rule broke") end
			reading(t, scene.readings[1][2])
			reading(t, scene.readings[2][2])
			assert.equal("Stopped by an error: see the Lua output", t.row(ROOM, "Engine State"))
			assert.equal(1, logged(t, "presence engine: stopped by an error:"))
			assert.equal(1, logged(t, "a rule broke"))
			t.bytes(lab.text({ event = "attribute_updated", data = { 1, "3/1030/0", 0 } }))
			t.bytes(lab.text({ event = "attribute_updated", data = { 1, "3/1030/0", 1 } }))
			assert.equal("STATE_OPENED CLOSED OPENED", t.said(ZONE))
			assert.equal("Stopped by an error: see the Lua output", t.row(ROOM, "Engine State"), "it stays stopped")
			local asked = requests(t)
			t.pass(120000)
			assert.equal(asked, requests(t), "and needs no positions")

			-- A changed setting lets it try again; an error while it is set up is kept in as well.
			theirs.reading = reading_was
			theirs.setup = function() error("the setup broke") end
			property(t.dev[ZONE], "Zone Role", "Path Door")
			t.pump()
			assert.equal(1, logged(t, "the setup broke"))
			assert.equal(2, logged(t, "presence engine: stopped by an error:"))
			t.bytes(lab.text({ event = "attribute_updated", data = { 1, "3/1030/0", 0 } }))
			assert.equal("STATE_OPENED CLOSED OPENED CLOSED", t.said(ZONE))
			assert.equal(1, logged(t, "the setup broke"), "said once, not with every message of the sensor")
			assert.equal("Stopped by an error: see the Lua output", t.row(ROOM, "Engine State"))
			theirs.setup = setup_was
			property(t.dev[ZONE], "Zone Role", "Room Door")
			t.pump()
			assert.equal("Up: no. Zone 1: off", t.row(ROOM, "Engine State"))
		end)

		it("names each reading by the event's number in Debug Mode, and only then", function()
			local t = added()
			zone_map(t, CLOSET)
			property(t.dev[ZONE], "Zone Role", "Room Door")
			property(t.dev[ROOM], "Sensor Position (cm)", "-400, 0")
			property(t.dev[ROOM], "Presence Engine", "Shadow")
			t.pump()
			reading(t, { { 1, 100, 300, 0, 60 } }, 7)
			assert.equal(0, logged(t, "presence engine: reading"))
			property(t.env, "Debug Mode", "On")
			t.pass(300)
			reading(t, { { 1, 100, 310, 0, 60 } }, 8, 68000300)
			t.pass(300)
			reading(t, { { 1, 100, 315, 0, 60 } }, 9)
			property(t.env, "Debug Mode", "Off")
			t.pass(300)
			reading(t, { { 1, 100, 320, 0, 60 } }, 10)
			assert.equal(2, logged(t, "presence engine: reading"))
			assert.equal(1, logged(t, "presence engine: reading 8 at "))
			assert.equal(1, logged(t, "presence engine: reading 9 at "))
			assert.equal(1, logged(t, ", stamped ")) -- the sensor's stamp, where the reading came with one
			assert.equal(1, logged(t, ", stamped 68000300"))
		end)

		it("tells what the sensor says before it looks after the engine", function()
			local t = added()
			zone_map(t, CLOSET)
			property(t.dev[ZONE], "Zone Role", "Room Door")
			property(t.dev[ROOM], "Sensor Position (cm)", "-400, 0")
			property(t.dev[ROOM], "Presence Engine", "Shadow")
			t.pump()
			local before = #t.c4.calls_to("SendToDevice")
			t.node({ occupied = false }) -- the zone is empty now, and its map is gone: both in one message
			local order = {}
			for i, call in ipairs(t.c4.calls_to("SendToDevice")) do
				if i > before then
					order[#order + 1] = call[2]
				end
			end
			assert.same({ "AQARA_STATE", "AQARA_ENGINE" }, order)
			assert.equal("Up: no. Zone 1: its squares are not known", t.row(ROOM, "Engine State"))
		end)

		it("drops the dots of a sensor that is offline, and says its state again to a device that starts", function()
			local t = added()
			zone_map(t, CLOSET)
			property(t.dev[ZONE], "Zone Role", "Room Door")
			property(t.dev[ROOM], "Sensor Position (cm)", "-400, 0")
			property(t.dev[ROOM], "Presence Engine", "Shadow")
			t.pump()
			local at = 0
			for i = 1, 12 do -- somebody is walking across the room
				local r = scene.readings[i]
				t.pass(r[1] - at)
				at = r[1]
				reading(t, r[2])
			end
			assert.equal("Up: yes. Zone 1: off", t.row(ROOM, "Engine State"))
			t.bytes(lab.text({ event = "node_updated", data = { node_id = 1, available = false } }))
			t.pass(30000)
			assert.equal(0, logged(t, "the sensor is offline"), "half a minute out of reach is not offline (D8)")
			t.pass(31000)
			assert.equal(1, logged(t, "presence engine: the sensor is offline; its dots are dropped"))
			assert.equal("No", t.row(ROOM, "Online"))
			t.pass(60000)
			assert.equal("Up: no. Zone 1: off", t.row(ROOM, "Engine State"))

			t.dev[ROOM].Properties["Engine State"] = "" -- as after a restart of the device's driver
			t.late(ROOM)
			assert.equal("Up: no. Zone 1: off", t.row(ROOM, "Engine State"))
		end)

		-- D27: in On programming hears the signals, on the devices that are there.
		describe("switched to On", function()
			local INSIDE = "Up: yes. Zone 1: in use, 1 person"

			local function on(t, mode)
				zone_map(t, CLOSET)
				property(t.dev[ZONE], "Zone Role", "Room Door")
				property(t.dev[ROOM], "Sensor Position (cm)", "-400, 0")
				property(t.dev[ROOM], "Presence Engine", mode or "On")
				t.pump()
			end
			-- The scene's readings from one to another; `at` is the time reached before, and after.
			local function play(t, first, last, at)
				for i = first, last do
					local r = scene.readings[i]
					t.pass(r[1] - at)
					at = r[1]
					reading(t, r[2])
				end
				return at
			end
			-- Up to the reading after which somebody is counted in the closet.
			local function inside(t)
				local i, at = 0, 0
				repeat
					i = i + 1
					at = play(t, i, i, at)
				until t.row(ROOM, "Engine State") == INSIDE
				return i, at
			end
			-- Somebody Up of the room's device; Door In Use and People Behind Door of the zone's.
			local function signals(t)
				return table.concat({ var(t, ROOM, "Somebody Up"), var(t, ZONE, "Door In Use"),
					var(t, ZONE, "People Behind Door") }, " ")
			end
			-- Every event of the two devices from now on: the device, the event, and the signals at that moment.
			local function watch(t)
				local seen = {}
				for _, id in ipairs({ ROOM, ZONE }) do
					local c4 = t.dev[id].C4
					local fire = c4.FireEventByID
					function c4:FireEventByID(number)
						seen[#seen + 1] = table.concat({ id == ROOM and "room" or "zone", number, signals(t) }, " ")
						return fire(self, number)
					end
				end
				return seen
			end

			it("tells programming who is up and which door is in use, the variable before the event", function()
				local t = added()
				local seen = watch(t)
				on(t)
				assert.is_true(logged(t, "presence engine: started with its signals in programming") > 0)
				assert.equal(0, logged(t, "started in shadow mode"))
				assert.equal("0 0 0", signals(t))
				local said = { t.said(ROOM), t.said(ZONE) }
				local at = play(t, 1, #scene.readings, 0)
				t.pass(60000)
				assert.truthy(at > 0)
				assert.same({
					"room 16 1 0 0", -- Somebody Is Up
					"zone 18 1 1 0", -- Door In Use: somebody stands in the closet's doorway
					"zone 19 1 0 0", -- Door Free: out again, and nobody behind it
					"room 17 0 0 0", -- Nobody Is Up
				}, seen)
				local behind = {}
				for _, call in ipairs(t.dev[ZONE].C4.calls_to("SetVariable")) do
					if call[1] == "People Behind Door" then
						behind[#behind + 1] = call[2]
					end
				end
				assert.same({ "0", "1", "0" }, behind, "the first word, then counted in and out: no event of its own")
				assert.equal("Up: no. Zone 1: off", t.row(ROOM, "Engine State"))
				assert.same(said, { t.said(ROOM), t.said(ZONE) }, "the sensor's own signals are not touched")
				t.click("Log Diagnostics", {})
				assert.equal(1, logged(t, "presence engine (on): Up: no. Zone 1: off"))
			end)

			it("says nothing to programming in Shadow, and ends what was on when it leaves On", function()
				local t = added()
				local seen = watch(t)
				on(t, "Shadow")
				local i, at = inside(t)
				assert.same({}, seen)
				assert.equal("0 0 0", signals(t))
				local starts = logged(t, "presence engine: started ")

				property(t.dev[ROOM], "Presence Engine", "On") -- somebody is in the closet at this moment
				t.pump()
				assert.same({ "room 16 1 0 0", "zone 18 1 1 1" }, seen)
				assert.equal(INSIDE, t.row(ROOM, "Engine State"), "the engine went on as it was")
				assert.equal(starts, logged(t, "presence engine: started "))
				assert.equal(1, logged(t, "presence engine: its signals go to programming from now on"))

				property(t.dev[ROOM], "Presence Engine", "Shadow")
				t.pump()
				assert.same({ "room 16 1 0 0", "zone 18 1 1 1", "room 17 0 1 1", "zone 19 0 0 0" }, seen)
				assert.equal(INSIDE, t.row(ROOM, "Engine State"))
				play(t, i + 1, #scene.readings, at)
				t.pass(60000)
				assert.equal(4, #seen, "the rest of the scene is the log's alone")
				assert.equal("Up: no. Zone 1: off", t.row(ROOM, "Engine State"))
			end)

			it("ends what was on when the engine starts again, stops or loses its door", function()
				-- Another place for the sensor: the engine starts again with nobody counted.
				local t = added()
				local seen = watch(t)
				on(t)
				inside(t)
				assert.same({ "room 16 1 0 0", "zone 18 1 1 0" }, seen)
				assert.equal("1 1 1", signals(t))
				property(t.dev[ROOM], "Sensor Position (cm)", "400, 0")
				t.pump()
				assert.same({ "room 16 1 0 0", "zone 18 1 1 0", "room 17 0 1 1", "zone 19 0 0 0" }, seen)
				assert.equal("Up: no. Zone 1: off", t.row(ROOM, "Engine State"))

				-- An error of its own.
				t = added()
				seen = watch(t)
				on(t)
				inside(t)
				local theirs = require("aqara.shadow") -- the bridge's own, loaded with it
				local reading_was = theirs.reading
				finally(function() theirs.reading = reading_was end)
				theirs.reading = function() error("a rule broke") end
				reading(t, scene.readings[1][2])
				theirs.reading = reading_was
				assert.equal("Stopped by an error: see the Lua output", t.row(ROOM, "Engine State"))
				assert.same({ "room 16 1 0 0", "zone 18 1 1 0", "room 17 0 1 1", "zone 19 0 0 0" }, seen)

				-- The zone is no door any more.
				t = added()
				seen = watch(t)
				on(t)
				inside(t)
				property(t.dev[ZONE], "Zone Role", "None")
				t.pump()
				assert.same({ "room 16 1 0 0", "zone 18 1 1 0", "room 17 0 1 1", "zone 19 0 0 0" }, seen)
				assert.equal("Up: no", t.row(ROOM, "Engine State"))

				-- Off.
				t = added()
				seen = watch(t)
				on(t)
				inside(t)
				property(t.dev[ROOM], "Presence Engine", "Off")
				t.pump()
				assert.same({ "room 16 1 0 0", "zone 18 1 1 0", "room 17 0 1 1", "zone 19 0 0 0" }, seen)
				assert.equal("Off", t.row(ROOM, "Engine State"))
			end)

			it("fires nothing by itself when a device starts again, and nothing twice", function()
				local t = added()
				local seen = watch(t)
				on(t)
				local i, at = inside(t)
				assert.equal(2, #seen)
				local sent = #t.c4.calls_to("SendToDevice")
				t.late(ZONE) -- the zone's driver starts again: it says hello and is told where things stand
				t.late(ROOM)
				assert.is_true(#t.c4.calls_to("SendToDevice") > sent)
				assert.equal(2, #seen, "what it stored is what it hears")
				assert.equal("1 1 1", signals(t))
				play(t, i + 1, #scene.readings, at)
				t.pass(60000)
				assert.same({ "room 16 1 0 0", "zone 18 1 1 0", "zone 19 1 0 0", "room 17 0 0 0" }, seen)
			end)

			it("ends what was on when the Aqara Matter driver starts again, with the server away too", function()
				local t = added()
				local seen = watch(t)
				on(t)
				inside(t)
				assert.equal("1 1 1", signals(t))
				fake.as(t.env, t.env.OnDriverDestroyed)
				t.boot("DIT_UPDATING", false) -- nothing answers at the server's address
				assert.same({ "room 16 1 0 0", "zone 18 1 1 0", "room 17 0 1 1", "zone 19 0 0 0" }, seen,
					"no engine runs: that needs no word from the server")
				assert.equal("0 0 0", signals(t))
				assert.equal("Waiting for the sensor", t.row(ROOM, "Engine State"))
				for _ = 1, 360 do
					for _, env in ipairs({ t.env, t.dev[ROOM], t.dev[ZONE] }) do
						env.C4.advance(10000)
					end
				end
				assert.equal(4, #seen)
			end)

			it("hears a setting that was changed while the Aqara Matter driver was not running", function()
				local t = added()
				local seen = watch(t)
				on(t)
				fake.as(t.env, t.env.OnDriverDestroyed)
				property(t.dev[ROOM], "Presence Engine", "Shadow") -- nobody hears this hello
				t.pump()
				local room, zone = t.hellos(ROOM), t.hellos(ZONE)
				t.boot("DIT_UPDATING", true) -- the bridge has kept On
				zone_map(t, CLOSET)
				assert.equal(room + 1, t.hellos(ROOM), "told the settings the bridge has kept, it says its own")
				assert.equal(zone, t.hellos(ZONE), "the zone's are as the bridge has them: no hello")
				inside(t)
				assert.same({}, seen, "Shadow: programming hears nothing")
				assert.equal("0 0 0", signals(t))
				t.click("Log Diagnostics", {})
				assert.equal(1, logged(t, "presence engine (shadow): " .. INSIDE))
			end)

			-- The bridge's development commands (docs/dev-loop.md), as a signed command of the dev loop runs them.
			describe("with the development commands", function()
				local function run(t, command, params)
					local err = fake.as(t.env, require("common.devloop").execute, command, params)
					t.pump()
					return err
				end
				local function forget(t) return t.row(ZONE, "Forget After (minutes)") end

				it("changes a wait of the running engine, in On and in Shadow, and loses nothing", function()
					for _, mode in ipairs({ "On", "Shadow" }) do
						local t = added()
						on(t, mode)
						inside(t)
						local started, configured = logged(t, "presence engine: started"), t.hellos(ZONE)
						t.pass(60000)
						assert.equal(INSIDE, t.row(ROOM, "Engine State"), "3 min with somebody behind a door")
						assert.is_nil(run(t, "Engine Wait", { NAME = "behind", SECONDS = "30" }))
						t.pass(1000)
						assert.equal("Up: no. Zone 1: in use, 1 person", t.row(ROOM, "Engine State"), "the count stays")
						assert.equal(started, logged(t, "presence engine: started"), "the engine goes on")
						assert.equal(configured, t.hellos(ZONE))
						assert.equal(1, logged(t,
							"up ends after 30 s while somebody is behind a door from now on (development command)"))
						assert.equal(mode == "On" and "0 1 1" or "0 0 0", signals(t))
					end
				end)

				it("keeps a wait across a reload, names it when the engine starts, and puts it back", function()
					local t = added()
					on(t)
					run(t, "Engine Wait", { NAME = "up", SECONDS = "90" })
					run(t, "Engine Wait", { NAME = "path", SECONDS = "20" })
					local function reload()
						fake.as(t.env, t.env.OnDriverDestroyed)
						t.boot("DIT_UPDATING", true)
						zone_map(t, CLOSET)
						return logged(t, "zone 1 room (3 squares), up ends after 90 s"), logged(t, "a path door ends after 20 s,")
					end
					local named, path = reload()
					assert.is_true(named > 0)
					assert.equal(0, path, "20 s is what it is anyway")
					assert.same({ up = 90, path = 20 }, t.c4:PersistGetValue("dev_waits"))
					run(t, "Engine Wait", { NAME = "up", SECONDS = "default" })
					assert.equal(1, logged(t, "up ends after 45 s from now on, its default (development command)"))
					assert.same({ path = 20 }, t.c4:PersistGetValue("dev_waits"))
					assert.equal(named, (reload()), "not named any more")
				end)

				it("refuses another name or another time, with one warning", function()
					local t = added()
					on(t)
					for i, p in ipairs({
						{ NAME = "up", SECONDS = "4" }, { NAME = "up", SECONDS = "1801" }, { NAME = "up", SECONDS = "45.5" },
						{ NAME = "up" }, { NAME = "down", SECONDS = "60" }, { SECONDS = "60" }, { NAME = "down", SECONDS = "default" },
					}) do
						run(t, "Engine Wait", p)
						assert.equal(i, logged(t, "Engine Wait: nothing changed"))
					end
					assert.is_nil(t.c4:PersistGetValue("dev_waits"))
					for i, p in ipairs({
						{ ZONE = "1", MINUTES = "0" }, { ZONE = "1", MINUTES = "121" }, { ZONE = "1" }, { MINUTES = "5" },
						{ ZONE = "0", MINUTES = "5" }, { ZONE = "2", MINUTES = "5" }, { ZONE = "1", MINUTES = "5", DEVICE = "7" },
					}) do
						run(t, "Zone Forget", p)
						assert.equal(i, logged(t, "Zone Forget: nothing changed"))
					end
					assert.equal("30", forget(t))
					for _, limit in ipairs({ "5", "1800" }) do
						run(t, "Engine Wait", { NAME = "up", SECONDS = limit })
						assert.equal(tonumber(limit), t.c4:PersistGetValue("dev_waits").up)
					end
				end)

				it("sets a door's forget time on the zone's device, which tells the bridge", function()
					local t = added()
					on(t)
					inside(t)
					run(t, "Zone Forget", { ZONE = "1", MINUTES = "12" })
					assert.equal("12", forget(t), "Composer shows it")
					assert.equal(1, logged(t, "presence engine: zone 1 forgets after 12 min from now on"))
					assert.equal(INSIDE, t.row(ROOM, "Engine State"))
					assert.equal(1, logged(t, "Forget After (minutes): 12, it was 30 (development command)"))
					run(t, "Zone Forget", { ZONE = "1", MINUTES = "default" })
					assert.equal("30", forget(t))
					assert.equal(1, logged(t, "presence engine: zone 1 forgets after 30 min from now on"))
					property(t.dev[ZONE], "Zone Role", "Rest")
					t.pump()
					run(t, "Zone Forget", { ZONE = "1", MINUTES = "5" })
					assert.equal("30", forget(t), "no door")
					-- Only for the zone the device follows, and only within the property's bounds.
					local key = "TEST-SERIAL-1/1"
					for _, p in ipairs({ { key = "OTHER/1", minutes = "5" }, { minutes = "5" }, { key = key, minutes = "0" },
						{ key = key, minutes = "121" }, { key = key } }) do
						t.c4:SendToDevice(ZONE, "DEV_FORGET", p)
						t.pump()
						assert.equal("30", forget(t))
					end
				end)

				it("asks which sensor, when two have a door of that number", function()
					local t = added()
					on(t)
					local commands = require("aqara.devcmds").new({
						log = log, send = function(...) t.sent = { ... } end,
						devices = function()
							return { devices = {
								[11] = { id = 11, zone = 1, role = "room", serial = "A", stored = {} },
								[12] = { id = 12, zone = 1, role = "path", serial = "B", stored = {}, forget = 10 },
								[13] = { id = 13, zone = 1, role = "path", serial = "C", stored = { ended = "deleted" } },
							} }
						end,
					}).commands
					commands.Zone_Forget({ ZONE = "1", MINUTES = "7" })
					assert.is_nil(t.sent)
					assert.equal(1, logged(t, "add DEVICE=11 or 12"))
					commands.Zone_Forget({ ZONE = "1", MINUTES = "7", DEVICE = "12" })
					assert.same({ 12, "DEV_FORGET", { key = "B/1", minutes = 7 } }, t.sent)
				end)

				it("are not in a release build: it runs with its own waits, whatever is stored, and its devices stay", function()
					package.preload["common.build_kind"] = function() return "release" end
					finally(function() package.preload["common.build_kind"] = nil end)
					local t = added()
					assert.is_nil(package.loaded["aqara.devcmds"])
					t.c4:PersistSetValue("dev_waits", { up = 90, behind = 30 })
					fake.as(t.env, t.env.OnDriverDestroyed)
					t.boot("DIT_UPDATING", true)
					on(t)
					assert.is_true(logged(t, "presence engine: started") > 0)
					assert.equal(0, logged(t, "up ends after"))
					inside(t)
					t.pass(60000)
					assert.equal(INSIDE, t.row(ROOM, "Engine State"), "3 min, not 30 s")
					t.c4:SendToDevice(ZONE, "DEV_FORGET", { key = "TEST-SERIAL-1/1", minutes = "5" })
					for _, name in ipairs({ "Engine Wait", "Zone Forget" }) do
						fake.as(t.env, t.env.ExecuteCommand, name, { NAME = "up", SECONDS = "90", ZONE = "1", MINUTES = "5" })
					end
					t.pump()
					assert.equal("30", forget(t))
					assert.equal(0, logged(t, "development command"))
				end)

				it("cannot be run through the dispatch table of a development build", function()
					local t = added()
					on(t)
					fake.as(t.env, t.env.ExecuteCommand, "Engine Wait", { NAME = "up", SECONDS = "90" })
					t.click("Engine Wait", { NAME = "up", SECONDS = "90" })
					assert.is_nil(t.c4:PersistGetValue("dev_waits"))
				end)
			end)

			it("ends what was on for a device that is let go", function()
				local t = added()
				local seen = watch(t)
				on(t)
				inside(t)
				t.c4:Unbind(ZONE, 1)
				t.pump()
				assert.equal("Not connected to the Aqara Matter driver", t.row(ZONE, "Status"))
				assert.equal("zone 19 1 0 0", seen[#seen])
				assert.equal("0", var(t, ZONE, "People Behind Door"))
			end)
		end)
	end)
end)
