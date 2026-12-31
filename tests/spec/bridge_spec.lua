-- The bridge driver as a whole (driver.lua, aqara/net.lua, bridge.lua) on the
-- fake runtime, with a Matter server made of real WebSocket bytes.
-- docs/design.md section 4.
local bridge = require("aqara.bridge")
local fake = require("helpers.fake_c4")
local lab = require("helpers.link_lab")
local log = require("common.log")

local HOST, PORT = "10.0.2.180", 5580

local function start(properties)
	local t = { lines = {} }
	local p = { ["Server Address"] = HOST, ["Server Port"] = tostring(PORT) }
	for k, v in pairs(properties or {}) do
		p[k] = v
	end
	log.sink = function(line) t.lines[#t.lines + 1] = line end
	t.env, t.c4 = fake.load_driver("aqara_matter", p)
	t.env.OnDriverInit("DIT_STARTUP")
	t.env.OnDriverLateInit("DIT_STARTUP")
	function t.is(row) return t.env.Properties[row] end
	function t.status(status, port) t.env.OnConnectionStatusChanged(6001, port or PORT, status) end
	function t.bytes(b, port) fake.network_receive(t.env, 6001, port or PORT, b) end
	function t.count(name) return #t.c4.calls_to(name) end
	function t.asked()
		for i = #t.c4.calls_to("SendToNetwork"), 1, -1 do
			local bytes = t.c4.calls_to("SendToNetwork")[i][3]
			if bytes:sub(1, 4) ~= "GET " then
				local opcode, data = lab.unmask(bytes)
				if opcode == 1 then
					return lab.decode(data)
				end
			end
		end
	end
	function t.live(...)
		t.status("ONLINE")
		t.bytes(lab.UPGRADE .. lab.text(lab.INFO))
		t.bytes(lab.text({ message_id = t.asked().message_id, result = { ... } }))
	end
	function t.set(row, value)
		t.env.Properties[row] = value
		t.env.OnPropertyChanged(row)
	end
	return t
end

describe("the bridge", function()
	after_each(function() log.sink = print end)

	it("connects over TCP with Director's own reconnecting off, and lists the sensor", function()
		local t = start()
		assert.same({ { 6001, HOST, "TCP" } }, t.c4.calls_to("CreateNetworkConnection"))
		local options = t.c4.calls_to("NetPortOptions")[1]
		assert.same({ 6001, PORT, "TCP" }, { options[1], options[2], options[3] })
		assert.same({ false, false, false }, { options[4].AUTO_CONNECT, options[4].MONITOR_CONNECTION,
			options[4].KEEP_CONNECTION })
		assert.equal("Connecting", t.is("Status"))
		t.live(lab.node({ occupied = true }))
		assert.equal("Connected; 1 sensor", t.is("Status"))
		assert.equal("1.6.2 (schema 15)", t.is("Server Version"))
		assert.equal("1 sensor, 1 zone", t.is("Sensors"))
		assert.equal("", t.is("Attention"))
		t.bytes(lab.text({ event = "endpoint_removed", data = { node_id = 1, endpoint_id = 3 } }))
		assert.equal("1 sensor, 0 zones", t.is("Sensors"))
	end)

	it("reads a sensor's zone list from the sensor itself, and again while an offered zone is missing", function()
		-- Z9, M24: the server's copy can be days old, and a read does not renew it.
		local t = start()
		local function reads()
			local out = {}
			for _, call in ipairs(t.c4.calls_to("SendToNetwork")) do
				local opcode, data
				if call[3]:sub(1, 4) ~= "GET " then
					opcode, data = lab.unmask(call[3])
				end
				local m = opcode == 1 and lab.decode(data)
				if m and m.command == "read_attribute" and m.args.attribute_path:find("/16$") then
					out[#out + 1] = m
				end
			end
			return out
		end
		local node = lab.node({})
		node.attributes["0/29/3"] = { 1, 2, 3, 4 }
		node.attributes["4/1030/0"], node.attributes["4/291503115/1"] = 0, 2
		t.live(node)
		local function wait(ms) -- with the server's traffic, so that the connection stays
			for _ = 1, ms / 20000 do
				t.c4.advance(20000)
				t.bytes(lab.text({ event = "attribute_updated", data = { 1, "2/1024/0", 20001 } }))
			end
		end
		local function parts() t.bytes(lab.text({ event = "attribute_updated", data = { 1, "0/29/3", { 1, 2, 3, 4 } } })) end
		assert.equal(1, #reads(), "once after the listing")
		assert.same({ node_id = 1, attribute_path = "1/291503114/16" }, reads()[1].args)
		parts()
		assert.equal(1, #reads(), "one read at a time")
		t.bytes(lab.text({ message_id = reads()[1].message_id, error_code = 1, details = "no answer from the node" }))
		wait(bridge.ASK)
		assert.equal(2, #reads(), "again with the next round: zone 2 is offered and not listed")
		local list = {
			{ ["0"] = 1, ["1"] = 4, ["2"] = "", ["3"] = true }, { ["0"] = 2, ["1"] = 0, ["2"] = "", ["3"] = true },
		}
		t.bytes(lab.text({ message_id = reads()[2].message_id, result = { ["1/291503114/16"] = list } }))
		wait(3 * bridge.ASK)
		assert.equal(2, #reads(), "the list has every offered zone: no more reads")
		parts()
		assert.equal(3, #reads(), "its endpoints changed: read again")
		t.bytes(lab.text({ message_id = reads()[3].message_id, result = {} }))
		wait(bridge.ASK)
		assert.equal(3, #reads(), "an answer without the list changes nothing: the last one still counts")
		assert.equal("", t.is("Attention"))
	end)

	-- P14: the marks. The server reports a change of them; what it held before the driver came may be old.
	it("reads the squares marked as entry and exit from the sensor, after a listing and a change of its parts", function()
		local t = start()
		local path = "1/291503114/18"
		local function reads()
			local out = {}
			for _, call in ipairs(t.c4.calls_to("SendToNetwork")) do
				local opcode, data
				if call[3]:sub(1, 4) ~= "GET " then
					opcode, data = lab.unmask(call[3])
				end
				local m = opcode == 1 and lab.decode(data)
				assert.is_nil(m and m.command and m.command:find("write") or nil, "the driver never writes")
				if m and m.command == "read_attribute" and m.args.attribute_path == path then
					out[#out + 1] = m
				end
			end
			return out
		end
		local function parts() t.bytes(lab.text({ event = "attribute_updated", data = { 1, "0/29/3", { 1, 2, 3 } } })) end
		t.live(lab.node({}))
		assert.equal(1, #reads(), "once after the listing")
		assert.same({ node_id = 1, attribute_path = path }, reads()[1].args)
		parts()
		assert.equal(1, #reads(), "one read at a time")
		t.bytes(lab.text({ message_id = reads()[1].message_id, error_code = 1, details = "no answer from the node" }))
		t.bytes(lab.text({ event = "attribute_updated", data = { 1, path, lab.zone_map({ { 15, 2 } }) } }))
		assert.equal(1, #reads(), "a map the sensor reports needs no read")
		parts()
		assert.equal(2, #reads(), "its endpoints changed: read again")
		t.bytes(lab.text({ message_id = reads()[2].message_id, result = { [path] = lab.zone_map({ { 15, 2 } }) } }))
		assert.equal("", t.is("Attention"))
	end)

	it("says when there is no sensor", function()
		local t = start()
		t.live()
		assert.equal("Connected; no Aqara presence sensor", t.is("Status"))
	end)

	it("understands what people paste as an address", function()
		local function parse(s) return { bridge.parse(s) } end
		assert.same({ "10.0.2.180" }, parse("  10.0.2.180 "))
		assert.same({ "server.example", 5581 }, parse("server.example:5581"))
		assert.same({ "10.0.2.180", 5580 }, parse("ws://10.0.2.180:5580/ws"))
		assert.same({ "2001:db8::1", 5580 }, parse("[2001:db8::1]:5580"))
		assert.same({ "2001:db8::1" }, parse("2001:db8::1"))
		assert.same({ "" }, parse(nil))
	end)

	it("keeps quiet about a restart of the server, and says an outage after a minute", function()
		local t = start()
		t.live(lab.node({}))
		t.status("OFFLINE")
		assert.equal("Connected; 1 sensor", t.is("Status"))
		t.c4.advance(100)
		assert.equal(2, t.count("NetConnect"))
		t.c4.advance(59000)
		assert.equal("Connected; 1 sensor", t.is("Status"))
		t.c4.advance(1000)
		assert.truthy(t.is("Status"):find("^Matter server not answering since %d%d:%d%d$"))
		local tries = t.count("NetConnect")
		assert.is_true(tries >= 10) -- 2 s to open, 5 s between tries at most
		repeat
			t.c4.advance(100)
		until t.count("NetConnect") > tries
		t.live(lab.node({}))
		assert.equal("Connected; 1 sensor", t.is("Status"))
	end)

	it("says what answers instead of a Matter server, and what is too old", function()
		local t = start()
		t.status("ONLINE")
		t.bytes("HTTP/1.1 404 Not Found\r\n\r\n")
		assert.equal("Not a Matter server at that address", t.is("Status"))
		t.status("OFFLINE")
		t.c4.advance(100)
		t.status("ONLINE")
		t.bytes(lab.UPGRADE .. lab.text({ schema_version = 9, min_supported_schema_version = 9 }))
		assert.equal("Matter server too old: schema 9, needs 11", t.is("Status"))
	end)

	it("moves to a new address, without mixing up the old connection's end", function()
		local t = start()
		t.live(lab.node({}))
		t.set("Server Address", "10.0.2.181:5599")
		assert.same({ 6001, PORT }, t.c4.calls_to("NetDisconnect")[1])
		assert.equal("Connecting", t.is("Status"))
		assert.equal("", t.is("Sensors"))
		t.c4.advance(1000) -- nobody reported the end
		assert.same({ 6001, "10.0.2.181" }, t.c4.calls_to("SetBindingAddress")[1])
		assert.same({ 6001, 5599 }, t.c4.calls_to("NetConnect")[2])
		t.status("OFFLINE", PORT) -- now it comes
		t.status("ONLINE", 5599)
		t.bytes(lab.UPGRADE .. lab.text(lab.INFO), 5599)
		t.bytes(lab.text({ message_id = t.asked().message_id, result = {} }), 5599)
		assert.equal("Connected; no Aqara presence sensor", t.is("Status"))
		t.set("Server Address", "")
		assert.equal("Enter the Matter server's address", t.is("Status"))
		t.c4.advance(120000)
		assert.equal(2, t.count("NetConnect"))
	end)

	it("reports a sensor that is away for a minute, not one that is back sooner", function()
		local t = start()
		t.live(lab.node({ available = false }))
		t.c4.advance(5000)
		t.bytes(lab.text({ event = "node_updated", data = lab.node({}) }))
		t.c4.advance(20000)
		assert.equal("", t.is("Attention"))
		t.bytes(lab.text({ event = "node_updated", data = lab.node({ available = false }) }))
		t.c4.advance(30000)
		t.bytes(lab.frame(9, ""))
		t.c4.advance(29999)
		assert.equal("", t.is("Attention"))
		t.c4.advance(1)
		assert.truthy(t.is("Attention"):find("^Sensor offline since %d%d:%d%d$"))
		local said = t.is("Attention")
		t.status("OFFLINE") -- a short loss of the connection does not start the count again
		t.c4.advance(100)
		t.live(lab.node({ available = false }))
		assert.equal(said, t.is("Attention"))
		t.bytes(lab.text({ event = "node_updated", data = lab.node({}) }))
		assert.equal("", t.is("Attention"))
	end)

	it("points at the Thread network when every sensor is away", function()
		local t = start()
		t.live(lab.node({ available = false }), lab.node({ id = 2, serial = "TEST-SERIAL-2", available = false }))
		t.c4.advance(35000)
		t.bytes(lab.frame(9, ""))
		t.c4.advance(25000)
		assert.truthy(t.is("Attention"):find("^All sensors are offline since .* Thread network$"))
	end)

	it("keeps one sensor's time when the other is away for a moment", function()
		local t = start()
		local function other(available) return lab.node({ id = 2, serial = "TEST-SERIAL-2", available = available }) end
		t.live(lab.node({ available = false }), other(true))
		t.c4.advance(35000)
		t.bytes(lab.frame(9, ""))
		t.c4.advance(25000)
		local said = t.is("Attention")
		assert.truthy(said:find("^Sensor AL%-1 offline since"))
		t.bytes(lab.text({ event = "node_updated", data = other(false) }))
		assert.equal(said, t.is("Attention"))
		t.bytes(lab.text({ event = "node_updated", data = other(true) }))
		assert.equal(said, t.is("Attention"))
	end)

	it("forgets the old server's problems at a new address", function()
		local t = start()
		t.live(lab.node({ available = false }))
		t.c4.advance(35000)
		t.bytes(lab.frame(9, ""))
		t.c4.advance(25000)
		assert.are_not.equal("", t.is("Attention"))
		t.set("Server Address", "10.0.2.181")
		assert.equal("", t.is("Attention"))
	end)

	it("stops blaming a wrong server when nothing answers any more", function()
		local t = start()
		t.status("ONLINE")
		t.bytes("HTTP/1.1 503 Busy\r\n\r\n")
		t.status("OFFLINE")
		t.c4.advance(100)
		t.status("OFFLINE")
		assert.equal("Connecting", t.is("Status"))
		t.c4.advance(60000)
		assert.truthy(t.is("Status"):find("^Matter server not answering since"))
	end)

	it("says when the server sends too much", function()
		local t = start()
		t.status("ONLINE")
		t.bytes(lab.UPGRADE .. lab.text(lab.INFO) .. "\129\127\0\0\0\0\1\0\0\0")
		assert.equal("The Matter server sent more than the driver can take", t.is("Status"))
	end)

	it("takes a typed port only when it is one", function()
		assert.equal(PORT, start({ ["Server Address"] = HOST .. ":70000" }).c4.calls_to("NetConnect")[1][2])
		assert.equal(5599, start({ ["Server Address"] = HOST .. ":5599" }).c4.calls_to("NetConnect")[1][2])
	end)

	it("reports a zone that is drawn but not offered", function()
		local t = start()
		local node = lab.node({})
		node.attributes["1/291503114/16"][2] = { ["0"] = 4, ["1"] = 0 }
		t.live(node)
		t.c4.advance(35000)
		t.bytes(lab.frame(9, ""))
		t.c4.advance(25000)
		assert.equal("Sensor: zone 4 is drawn in the app, but the server does not offer it", t.is("Attention"))
	end)

	it("writes diagnostics without names, serial numbers and addresses", function()
		local t = start()
		t.live(lab.node({ occupied = true, people = 1 }))
		t.lines = {}
		t.env.ExecuteCommand("LUA_ACTION", { ACTION = "Log Diagnostics" })
		local text = table.concat(t.lines, "\n")
		assert.truthy(text:find("zone 1: endpoint 3, type 4, occupied yes, people 1", 1, true))
		assert.is_nil(text:find("TEST-SERIAL", 1, true))
		assert.is_nil(text:find(HOST, 1, true))
		assert.truthy(t.is("Last Action"):find("^Diagnostics written"))
	end)

	it("writes a property only when it changes", function()
		local t = start()
		t.live(lab.node({}))
		local before = t.count("UpdateProperty")
		for i = 1, 20 do
			t.bytes(lab.text({ event = "attribute_updated", data = { 1, "3/1030/0", i % 2 } }))
			t.bytes(lab.text({ event = "node_updated", data = lab.node({}) }))
		end
		assert.equal(before, t.count("UpdateProperty"))
	end)

	it("logs an error in its own code and goes on", function()
		local t = start()
		t.live(lab.node({}))
		t.c4.json_decode_raises = true
		assert.has_no.errors(function() t.bytes(lab.frame(1, "{broken")) end)
		t.bytes(lab.text({ event = "node_removed", data = { node_id = 1 } }))
		assert.equal("Connected; no Aqara presence sensor", t.is("Status"))
	end)

	it("closes its connection and leaves no timer when it is destroyed", function()
		local t = start()
		t.live(lab.node({ available = false }))
		t.env.OnDriverDestroyed()
		assert.equal(1, t.count("NetDisconnect"))
		assert.same({}, t.c4.active_timers())
	end)
end)
