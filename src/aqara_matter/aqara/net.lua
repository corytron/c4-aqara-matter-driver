-- Director's dynamic network connection, as aqara/client.lua wants it.
-- docs/design.md section 4.3; docs/edge-cases-control4.md C20 to C23.
--
--   local n = net.new(log, { opened = f(), received = f(bytes), closed = f(reason) })
--   n:address(host, port)
--   n:connect()   n:send(bytes)   n:close()
--   n:status(binding, port, status)   from OnConnectionStatusChanged; true when it was this connection's
--   n:data(binding, port, bytes)      from ReceivedFromNetwork; the same
--
-- DriverWorks calls [verified: API 32_serial_network_device/
-- _1-CreateNetworkConnection.md, _16-SetBindingAddress.md,
-- _25-NetPortOptions.md, _23-NetConnect.md, _20-SendToNetwork.md,
-- _24-NetDisconnect.md, _27-OnConnectionStatusChanged.md]. None may run in
-- OnDriverInit. The options are those of the owner's Hue project
-- (corytron/c4-hue-driver src/hue_bridge/bridge/netstream.lua), without TLS.

local net = {}
net.__index = net

net.BINDING = 6001
net.KIND = "TCP"

function net.new(log, on)
	return setmetatable({ log = log, on = on }, net)
end

function net:address(host, port)
	self.host, self.port = host, port
end

function net:connect()
	local host, port = self.host, self.port
	if not self.created then
		C4:CreateNetworkConnection(net.BINDING, host, net.KIND)
	elseif self.created ~= host then
		C4:SetBindingAddress(net.BINDING, host)
	end
	self.created, self.used = host, port
	C4:NetPortOptions(net.BINDING, port, net.KIND, {
		AUTO_CONNECT = false, -- only when the client says so
		MONITOR_CONNECTION = false, -- a quiet connection would count as down (C21)
		KEEP_CONNECTION = false, -- the client tries again, not Director
		KEEP_ALIVE = true,
		DELIMITER = "", -- data is handed over as it arrives
	})
	C4:NetConnect(net.BINDING, port)
end

function net:send(bytes)
	C4:SendToNetwork(net.BINDING, self.used, bytes)
end

function net:close()
	-- An error here must not keep the client from trying again.
	local ok, err = pcall(C4.NetDisconnect, C4, net.BINDING, self.used)
	if not ok then
		self.log.warn("NetDisconnect failed: %s", tostring(err))
	end
end

-- Is this report about the port the connection uses now?
function net:_mine(binding, port)
	return tonumber(binding) == net.BINDING and tonumber(port) == self.used
end

function net:status(binding, port, status)
	if tonumber(binding) ~= net.BINDING then
		return false
	end
	self.log.debug("network: port %s is %s", tostring(port), tostring(status))
	if self:_mine(binding, port) then
		if status == "ONLINE" then
			self.on.opened()
		elseif status == "OFFLINE" then
			self.on.closed("closed")
		end
	end
	return true
end

function net:data(binding, port, bytes)
	if tonumber(binding) ~= net.BINDING then
		return false
	end
	if self:_mine(binding, port) and type(bytes) == "string" then
		self.on.received(bytes)
	end
	return true
end

return net
