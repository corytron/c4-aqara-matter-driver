-- Ported from corytron/c4-appletv-companion@3b8734d .luacheckrc, with this
-- project's driver file.
--
-- Controller drivers run under LuaJIT (5.1 semantics): <script jit="1"> in
-- every driver.xml [verified: XML reference, 15_common_xml/_71-script.md;
-- Fundamentals 7_driverworks_and_luajit/_1-OS3LUAJIT.md: LuaJIT holds
-- drivers to the Lua 5.1 language standard]. tools/check.sh lints src, tests
-- and tools with this file; tools has no section of its own, so any Lua there
-- gets the defaults below.
std = "lua51"
max_line_length = 120

-- Globals the DriverWorks runtime provides to every driver.
read_globals = {
	"C4",
	"Properties",
	"C4SystemEvents",
}

files["src/aqara_matter/driver.lua"] = {
	-- DriverWorks entry points are globals the controller calls by name
	-- (common/dispatch.lua sets ExecuteCommand, ReceivedFromProxy and
	-- OnPropertyChanged; the driver defines the rest it needs). The skeleton
	-- defines the three lifecycle ones; the others are the network, binding
	-- and variable entry points the driver is expected to define (its
	-- connection to the Matter server, its contact bindings), listed now so the first driver PR does not have to touch
	-- this file. The last line has the CUSTOM_SELECT list functions
	-- driver.xml names.
	globals = {
		"OnDriverInit", "OnDriverLateInit", "OnDriverDestroyed", "OnDriverRemovedFromProject",
		"ExecuteCommand", "OnPropertyChanged", "ReceivedFromProxy", "OnBindingChanged", "OnBindingValidate",
		"OnSystemEvent", "TestCondition", "ReceivedFromNetwork", "OnNetworkBindingChanged", "OnWatchedVariableChanged",
		"OnConnectionStatusChanged", "OnServerDataIn",
		"SensorList", "ZoneList", "DeviceList", "RoomList",
	},
}
files["src/aqara_presence/driver.lua"] = files["src/aqara_matter/driver.lua"]

files["tests"] = {
	std = "+busted",
	globals = { "C4", "Properties" },
	-- The fake C4 methods mirror the real colon-call signatures.
	self = false,
}
