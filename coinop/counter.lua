-- Reads a credit counter from a credits.dat location (as the profiler's discover.lua finds it).

local Counter = {}

-- Most credits a game shows: more is garbage while the game boots (RAM tests, 0 - 1 as 255).
local MAX_CREDITS = 99

-- A decimal digit, nil when the byte cannot be one (garbage while the game boots).
local function digit(value)
	return value <= 9 and value or nil
end

local function tens(high, low)
	return high and low and high * 10 + low
end

-- Credits from the counter's bytes, by encoding, nil when the bytes cannot hold that encoding;
-- peek(n) is the byte n after the counter's address.
local DECODERS = {
	bin       = function(peek) return peek(0) end,
	any       = function(peek) return peek(0) end,
	bcd       = function(peek) local value = peek(0) return tens(digit(value >> 4), digit(value & 15)) end,
	digits    = function(peek) return tens(digit(peek(0)), digit(peek(1))) end,
	digits_le = function(peek) return tens(digit(peek(1)), digit(peek(0))) end,
}

-- An on screen credit label: `cells` characters `step` bytes apart (negative: right to left). Its digits are
-- the count, other characters are blanks; a label without digits is hidden.
local function text(cells, step)
	return function(peek)
		local digits = ""
		for cell = 0, cells - 1 do
			local value = peek(cell * step)
			if value >= 0x30 and value <= 0x39 then
				digits = digits .. (value - 0x30)
			end
		end
		return tonumber(digits)
	end
end

local function decoder(encoding, size)
	local unit = tonumber(encoding:match("^bin/(%d+)$"))
	if unit then
		return function(peek) return peek(0) // unit end
	end
	if encoding:match("^text") then
		return text(size, tonumber(encoding:match("^text/(%-?%d+)$")) or 1)
	end
	return assert(DECODERS[encoding], "unknown encoding " .. encoding)
end

-- Byte reader at an address for a location's cpu and space.
local function reader(machine, cpu, space)
	if space == "share" then
		local share = assert(machine.memory.shares[cpu], "no share " .. cpu)
		return function(address) return share:read_u8(address) end
	end
	local device = assert(machine.devices[cpu], "no device " .. cpu)
	if space == "ram" then
		local block = emu.item(device.items["0/m_pointer"])
		return function(address) return block:read(address) end
	end
	local name = space:match("^item:(.+)$")
	if name then
		-- Elements of `size` bytes, low byte first.
		-- Parentheses: assert returns the message too, emu.item takes one argument.
		local item = emu.item((assert(device.items[name], "no item " .. name .. " in " .. cpu)))
		return function(address) return (item:read(address // item.size) >> (8 * (address % item.size))) & 0xff end
	end
	local memory = assert(device.spaces[space], "no space " .. space .. " in " .. cpu)
	if memory.shift == -1 then
		-- Word addressed: the low byte at even addresses.
		return function(address)
			local word = memory:read_u16(address >> 1)
			return address % 2 == 0 and word & 0xff or word >> 8
		end
	end
	return function(address) return memory:read_u8(address) end
end

-- Function returning the byte at a location (cpu, space, address).
function Counter.byte(machine, location)
	local read, address = reader(machine, location.cpu, location.space), location.address
	return function()
		return read(address)
	end
end

-- Function returning the counter's credits (nil while they are not readable), from a location table (Dat).
function Counter.new(machine, location)
	local read, decode, address = reader(machine, location.cpu, location.space), decoder(location.encoding, location.size), location.address
	local function peek(offset)
		return read(address + offset)
	end
	return function()
		local credits = decode(peek)
		return credits and credits <= MAX_CREDITS and credits or nil
	end
end

return Counter
