-- aqara/frames.lua: the WebSocket opening and frames (docs/design.md 4.3).
local frames = require("aqara.frames")
local lab = require("helpers.link_lab")

local function opened(max)
	local r = frames.reader(max)
	local list, err = r:feed(lab.UPGRADE)
	assert.is_nil(err)
	assert.same({ { kind = "open" } }, list)
	return r
end

describe("the opening", function()
	it("asks as RFC 6455 wants it, with a new key each time", function()
		local a, b = frames.request("10.0.2.180", 5580, "/ws"), frames.request("10.0.2.180", 5580, "/ws")
		assert.truthy(a:find("^GET /ws HTTP/1.1\r\nHost: 10.0.2.180:5580\r\n"))
		assert.truthy(a:find("\r\nSec%-WebSocket%-Version: 13\r\n"))
		assert.equal("\r\n\r\n", a:sub(-4))
		local key = a:match("\r\nSec%-WebSocket%-Key: ([%w+/]+==)\r\n")
		assert.equal(24, #key)
		assert.truthy(("AQgw"):find(key:sub(22, 22), 1, true))
		assert.are_not.equal(a, b)
	end)

	it("puts an IPv6 address in brackets", function()
		assert.truthy(frames.request("2001:db8::1", 5580, "/ws"):find("\r\nHost: [2001:db8::1]:5580\r\n", 1, true))
	end)

	it("reads the answer byte by byte, and what follows it", function()
		local r, got = frames.reader(), {}
		for c in (lab.UPGRADE .. lab.frame(1, "hi")):gmatch(".") do
			local list, err = r:feed(c)
			assert.is_nil(err)
			for _, f in ipairs(list) do
				got[#got + 1] = f
			end
		end
		assert.same({ { kind = "open" }, { kind = "text", data = "hi" } }, got)
	end)

	it("refuses what is no WebSocket server", function()
		local function err(s)
			local _, e = frames.reader():feed(s)
			return e
		end
		assert.equal("HTTP status 404", err("HTTP/1.1 404 Not Found\r\n\r\n"))
		assert.equal("no HTTP answer", err("SSH-2.0-x\r\n"))
		assert.equal("no HTTP answer", err("\129\2hi"))
		assert.equal("an answer that is no WebSocket", err("HTTP/1.1 101 OK\r\nConnection: Upgrade\r\n\r\n"))
		assert.equal("no WebSocket answer", err("HTTP/1.1 101 " .. ("x"):rep(17000)))
		assert.is_nil(err("HTT"))
	end)
end)

describe("reading", function()
	it("takes every length form", function()
		for _, n in ipairs({ 0, 1, 125, 126, 127, 65535, 65536, 300000 }) do
			local list, err = opened():feed(lab.frame(1, ("x"):rep(n)))
			assert.is_nil(err)
			assert.equal(1, #list)
			assert.equal(n, #list[1].data)
		end
	end)

	it("joins a message in parts, with a ping between them", function()
		local r = opened()
		local list = r:feed(lab.frame(1, "ab", false) .. lab.frame(9, "p") .. lab.frame(0, "cd", false) .. lab.frame(0, "e"))
		assert.same({ { kind = "ping", data = "p" }, { kind = "text", data = "abcde" } }, list)
	end)

	it("refuses broken frames, and stays refused", function()
		for name, bytes in pairs({
			reserved = "\193\0", unknown = "\131\0", masked = "\129\128\0\0\0\0", ["long ping"] = "\137\126\0\200",
			["ping in parts"] = "\9\0", ["part of nothing"] = lab.frame(0, "x"),
			["a new one inside"] = lab.frame(1, "x", false) .. lab.frame(1, "y"),
			huge = "\129\127\255\255\255\255\255\255\255\255",
		}) do
			local r = opened()
			local _, err = r:feed(bytes)
			assert.is_string(err, name)
			local list, again = r:feed(lab.frame(1, "ok"))
			assert.same({}, list)
			assert.equal(err, again)
		end
	end)

	it("refuses a message that grows past the limit in parts", function()
		local r = opened(10)
		assert.is_nil(select(2, r:feed(lab.frame(1, "123456", false))))
		assert.is_string(select(2, r:feed(lab.frame(0, "123456"))))
	end)

	it("joins a long message once, not at every piece", function()
		local r = opened()
		local all = lab.frame(1, ("x"):rep(4000000))
		local start = os.clock()
		for i = 1, #all, 1000 do
			r:feed(all:sub(i, i + 999))
		end
		assert.equal(0, r.have)
		assert.is_true(os.clock() - start < 1)
	end)
end)

describe("writing", function()
	it("masks, and is read back as it was", function()
		for _, n in ipairs({ 0, 1, 5, 125, 126, 1000 }) do
			local text = {}
			for i = 1, n do
				text[i] = string.char((i * 37) % 256)
			end
			text = table.concat(text)
			local opcode, data = lab.unmask(frames.encode("text", text))
			assert.equal(1, opcode)
			assert.equal(text, data)
		end
	end)
end)
