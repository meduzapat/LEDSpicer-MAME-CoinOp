-- One LEDSpicer client over TCP (PROTOCOL.md, Connection).
-- MAME cannot see a closed connection and writing to one terminates it (SIGPIPE): the client says hi after
-- connecting and bye before closing, and nothing is written outside of that.

local Server = {}
Server.__index = Server

-- Lines the client says, each with its easter egg.
local HELLO = {["hi"] = true, ["READY PLAYER ONE"] = true}
local BYE   = {["bye"] = true, ["GAME OVER"] = true}
-- Longest line the client says: an unfinished line past it is garbage.
local LONGEST = #"READY PLAYER ONE"

-- Listens on 127.0.0.1:port; onHello() runs when a client says hi.
function Server.new(port, onHello)
	local server = setmetatable({port = port, onHello = onHello}, Server)
	server:listen()
	return server
end

function Server:listen()
	self.socket    = emu.file("", 7)
	self.connected = false
	self.pending   = ""
	local err      = self.socket:open("socket.127.0.0.1:" .. self.port)
	if err then
		emu.print_error("coinop: cannot listen on port " .. self.port .. ": " .. tostring(err))
		self.socket = nil
	end
end

-- Reads what the client sent; accepts it first. Runs once per frame.
function Server:poll()
	if not self.socket then
		return
	end
	-- A line may arrive over several reads.
	self.pending = self.pending .. self.socket:read(64)
	-- \r\n too: telnet, nc -C.
	for line in self.pending:gmatch("([^\r\n]*)\r?\n") do
		if BYE[line] then
			self:close()
			self:listen()
			return
		end
		if not self.connected and HELLO[line] then
			self.connected = true
			self.onHello()
		end
	end
	self.pending = self.pending:match("[^\n]*$"):sub(-LONGEST)
end

function Server:send(line)
	if self.connected then
		self.socket:write(line .. "\n")
	end
end

function Server:close()
	if self.socket then
		self.socket:close()
		self.socket = nil
	end
	self.connected = false
end

return Server
