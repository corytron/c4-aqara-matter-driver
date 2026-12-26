-- The connection, the data and the presence rules together, against the
-- histories of the simulation (linksim, docs/simulation.md G1): what reached
-- the driver goes in as WebSocket bytes, and what the driver does must be the
-- same, to the millisecond. A changed rule needs a changed simulation and new
-- histories: tools/gpu/link_histories.sh.

local client = require("aqara.client")
local lab = require("helpers.link_lab")
local model = require("aqara.model")
local presence = require("aqara.presence")

local FILE = os.getenv("LINK_HISTORIES") or "tests/fixtures/link_histories.jsonl"
local INPUT = { boot = true, info = true, answer = true, view = true, rx = true, closed = true, opened = true }
local quiet = { info = function() end, warn = function() end }

local function bits(v)
	return { available = v % 2 == 1, zone = math.floor(v / 2) % 2 == 1, occupied = v >= 4 }
end

local function run(h)
	local clock, did = lab.clock(), {}
	local stored = { occupied = h.sent, online = true }
	local link, zone, m, asked, last

	local function out(kind, value)
		did[#did + 1] = { clock.now, kind, value }
	end

	local function look()
		local s = m:sensor("TEST-SERIAL-1")
		if s then
			local z = s.zones[1]
			zone:view({ available = s.available, present = z ~= nil, occupied = z and z.occupied })
		end
	end

	local net = {
		connect = function() out("connect") end,
		close = function() out("drop") link:closed() end,
		send = function(bytes)
			if bytes:sub(1, 4) == "GET " then
				return
			end
			local opcode, data = lab.unmask(bytes)
			if opcode == 9 then
				out("ping")
			elseif opcode == 1 then
				asked = lab.decode(data)
				assert.equal("start_listening", asked.command)
			end
		end,
	}

	local function boot()
		if link then
			for t in pairs(clock.timers) do
				t:Cancel()
			end
		end
		m = model.new()
		zone = presence.new({
			timer = clock.timer, stored = stored,
			empty_delay = function() return h.empty_delay end,
			contact = function(occupied, same) out(same and "state" or "contact", occupied and 1 or 0) end,
			online = function(on) out(on and "online" or "offline") end,
			ended = function() out("ended") end,
		})
		link = client.new({
			host = "10.0.2.180", port = 5580, net = net, timer = clock.timer, log = quiet,
			json = { encode = lab.encode, decode = lab.decode },
			on = {
				snapshot = function(nodes) m:reset(nodes) look() end,
				event = function(name, data)
					if m:event(name, data) then
						look()
					end
				end,
				lost = function() zone:link_lost() end,
				doubt = function() zone:doubt() end,
				sure = function() zone:sure() end,
				refused = function(reason) error("refused: " .. reason) end,
			},
		})
		zone:start()
		link:start()
	end

	local feed = {
		boot = boot,
		opened = function()
			clock.to(clock.now) -- it answers the connect of this very millisecond
			link:opened()
		end,
		info = function()
			local all = lab.UPGRADE .. lab.text(lab.INFO)
			link:received(all:sub(1, 40))
			link:received(all:sub(41, 150))
			link:received(all:sub(151))
		end,
		answer = function(v)
			last = bits(v)
			link:received(lab.text({ message_id = asked.message_id, result = { lab.node(last) } }))
		end,
		view = function(v)
			local now = bits(v)
			if now.available == last.available and now.zone and last.zone then
				link:received(lab.text({ event = "attribute_updated", data = { 1, "3/1030/0", now.occupied and 1 or 0 } }))
			else
				link:received(lab.text({ event = "node_updated", data = lab.node(now) }))
			end
			last = now
		end,
		rx = function() link:received(lab.frame(9, "")) end,
		closed = function() link:closed() end,
	}

	local want, i = {}, 1
	while i <= #h.log do
		local at = h.log[i][1]
		clock.to(at - 1)
		clock.now = at
		while h.log[i] and h.log[i][1] == at do
			local e = h.log[i]
			if INPUT[e[2]] then
				feed[e[2]](e[3])
			else
				want[#want + 1] = e
			end
			i = i + 1
		end
		clock.to(at)
	end
	return want, did
end

-- Two things in the same millisecond have no order.
local function lines(list)
	local out = {}
	for i, e in ipairs(list) do
		out[i] = string.format("%8d %s %s", e[1], e[2], tostring(e[3] or ""))
	end
	table.sort(out)
	return table.concat(out, "\n")
end

describe("the simulation's histories", function()
	local n = 0
	for line in io.lines(FILE) do
		local h = lab.decode(line)
		n = n + 1
		it("trial " .. h.trial .. " (Empty Delay " .. h.empty_delay / 1000 .. " s)", function()
			local want, did = run(h)
			assert.equal(lines(want), lines(did))
		end)
	end

	it("are all there", function()
		assert.is_true(n >= 25)
	end)
end)
