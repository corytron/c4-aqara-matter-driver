-- aqara/client.lua: what the histories of link_spec.lua do not show.
-- docs/design.md 4.3.
local client = require("aqara.client")
local lab = require("helpers.link_lab")

local function start()
	local t = { clock = lab.clock(), log = {}, asked = {}, sent = {} }
	local function note(kind)
		return function(a, b)
			t.log[#t.log + 1] = { kind, a, b }
		end
	end
	t.c = client.new({
		host = "10.0.2.180", port = 5580, timer = t.clock.timer,
		net = {
			connect = note("connect"),
			close = function()
				note("close")()
				if not t.late then
					t.c:closed("closed by us") -- Director may report it at once
				end
			end,
			send = function(bytes)
				if bytes:sub(1, 4) ~= "GET " then
					local opcode, data = lab.unmask(bytes)
					t.sent[#t.sent + 1] = opcode
					if opcode == 1 then
						t.asked[#t.asked + 1] = lab.decode(data)
					end
				end
			end,
		},
		json = { encode = lab.encode, decode = lab.decode },
		log = { info = function() end, warn = note("warn") },
		on = { snapshot = note("snapshot"), event = note("event"), lost = note("lost"), doubt = note("doubt"),
			sure = note("sure"), refused = note("refused") },
	})
	function t.info(change)
		local i = {}
		for k, v in pairs(lab.INFO) do
			i[k] = v
		end
		for k, v in pairs(change or {}) do
			i[k] = v
		end
		t.c:opened()
		t.c:received(lab.UPGRADE .. lab.text(i))
	end
	function t.live()
		t.info()
		t.c:received(lab.text({ message_id = t.asked[1].message_id, result = { lab.node({}) } }))
	end
	function t.kinds()
		local out = {}
		for i, e in ipairs(t.log) do
			out[i] = e[1]
		end
		return table.concat(out, " ")
	end
	t.c:start()
	return t
end

describe("the client", function()
	it("opens, asks once and hands over the nodes", function()
		local t = start()
		t.live()
		assert.equal("connect snapshot", t.kinds())
		assert.equal(1, t.log[2][2][1].node_id)
		assert.equal("matter-server/1.6.2", t.log[2][3].version)
		assert.equal(1, #t.asked)
	end)

	it("says why a server cannot be used, and tries again", function()
		for text, change in pairs({
			["too old"] = { schema_version = 10 },
			["too new"] = { schema_version = 20, min_supported_schema_version = 16 },
			["not a Matter server"] = { schema_version = "15" },
		}) do
			local t = start()
			t.info(change)
			assert.equal("connect refused close lost", t.kinds())
			assert.truthy(t.log[2][2]:find(text, 1, true))
			t.clock.to(100)
			assert.equal("connect refused close lost connect", t.kinds())
		end
	end)

	it("takes a newer server that still knows the driver's schema", function()
		local t = start()
		t.info({ schema_version = 30, min_supported_schema_version = 15 })
		assert.equal("connect", t.kinds())
		assert.equal(1, #t.asked)
	end)

	it("answers a ping, and a goodbye ends the connection once", function()
		local t = start()
		t.live()
		t.c:received(lab.frame(9, "x") .. lab.frame(8, "\3\232") .. lab.text({ event = "node_added", data = {} }))
		assert.same({ 1, 10 }, t.sent)
		assert.equal("connect snapshot close lost", t.kinds())
		t.c:received(lab.frame(9, "late"))
		assert.same({ 1, 10 }, t.sent)
	end)

	it("ignores what is no JSON, and events before the answer", function()
		local t = start()
		t.info()
		t.c:received(lab.text({ event = "node_added", data = {} }))
		t.c:received(lab.frame(1, "{nonsense") .. lab.frame(2, "binary"))
		t.c:received(lab.frame(1, "5") .. lab.text({ event = { "x" } }))
		assert.equal("connect warn warn", t.kinds())
	end)

	it("gives up when start_listening fails", function()
		local t = start()
		t.info()
		t.c:received(lab.text({ message_id = t.asked[1].message_id, error_code = 9, details = "no" }))
		assert.equal("connect close lost", t.kinds())
	end)

	it("answers every request exactly once: result, error, no answer, lost, not connected", function()
		local t = start()
		local got = {}
		local function fn(result, err)
			got[#got + 1] = err or result
		end
		t.c:request("x", nil, fn)
		t.live()
		t.c:request("a", { node_id = 1 }, fn)
		t.c:request("b", nil, fn)
		t.c:request("c", nil, fn)
		t.c:received(lab.text({ message_id = t.asked[2].message_id, result = "fine" }))
		t.c:received(lab.text({ message_id = t.asked[2].message_id, result = "twice" }))
		t.c:received(lab.text({ message_id = t.asked[3].message_id, error_code = 5 }))
		t.c:received(lab.text({ message_id = {}, result = "odd" }))
		t.clock.to(30000)
		t.c:request("d", nil, fn)
		t.c:closed()
		assert.same({ "not connected", "fine", "error 5", "no answer", "connection lost" }, got)
	end)

	it("does not take the late end of an old connection for the new one's", function()
		local t = start()
		t.live()
		t.late = true
		t.c:stop()
		t.c:start() -- a new address
		assert.equal("connect snapshot close", t.kinds())
		t.clock.to(150)
		t.c:received(lab.frame(9, "late"))
		t.c:closed("late")
		assert.equal("connect snapshot close connect", t.kinds())
		t.c:received("late bytes")
		t.info()
		assert.equal(2, #t.asked)
		t.c:closed("the new one")
		assert.equal("connect snapshot close connect lost", t.kinds())
	end)

	it("gives a connection 2 s to open, and has no report to wait for when it did not", function()
		local t = start()
		t.late = true -- Director may say nothing about an attempt that never opened
		t.clock.to(1999)
		assert.equal("connect", t.kinds())
		t.clock.to(2000)
		assert.equal("connect close lost", t.kinds())
		t.clock.to(2100)
		assert.equal("connect close lost connect", t.kinds())
		t.live()
		assert.equal("connect close lost connect snapshot", t.kinds())
	end)

	it("gives an open connection 10 s for the first message", function()
		local t = start()
		t.clock.to(1500)
		t.c:opened()
		t.clock.to(11499)
		assert.equal("connect", t.kinds())
		t.clock.to(11500)
		assert.equal("connect close lost", t.kinds())
	end)

	it("waits at most a second for that report", function()
		local t = start()
		t.live()
		t.late = true
		t.c:received(lab.frame(8, ""))
		t.clock.to(1099)
		assert.equal("connect snapshot close lost", t.kinds())
		t.clock.to(1100)
		assert.equal("connect snapshot close lost connect", t.kinds())
		t.info()
		assert.equal(2, #t.asked)
	end)

	it("stays stopped when a callback stops it", function()
		for _, name in ipairs({ "refused", "lost" }) do
			local t = start()
			t.c.on[name] = function() t.c:stop() end
			t.info({ schema_version = 10 })
			t.clock.to(60000)
			assert.equal(name == "lost" and "connect refused close" or "connect close", t.kinds())
			assert.equal(0, t.clock.count())
		end
		local t = start()
		t.live()
		t.c:request("a", nil, function() t.c:stop() end)
		t.c:closed()
		t.clock.to(60000)
		assert.equal("connect snapshot", t.kinds())
	end)

	it("ends a doubt with a whole message, not with a part of one", function()
		local t = start()
		t.live()
		t.clock.to(40000)
		local all = lab.text({ event = "attribute_updated", data = { 1, "3/1030/0", 1 } })
		t.c:received(all:sub(1, 10))
		assert.equal("connect snapshot doubt", t.kinds())
		t.clock.to(60000)
		t.c:received(all:sub(11))
		assert.equal("connect snapshot doubt event sure", t.kinds())
	end)

	it("stops with no timer left, and starts again", function()
		local t = start()
		t.live()
		t.c:stop()
		assert.equal(0, t.clock.count())
		assert.equal("connect snapshot close", t.kinds())
		t.c:start()
		assert.equal("connect snapshot close connect", t.kinds())
	end)
end)
