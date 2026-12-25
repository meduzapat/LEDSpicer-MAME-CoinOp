dofile(debug.getinfo(1, "S").source:match("^@(.-)[^/]*$") .. "test.lua")
local Counter = dofile(here() .. "../coinop/counter.lua")

local bytes = {[0x10] = 0x42, [0x11] = 0x07, [0x12] = 0x24}

-- Minimal MAME machine: one byte space, one word space, a share, a RAM device and a save item.
emu = {item = function(item) return item end}
local machine = {
	memory  = {shares = {[":nvram"] = {read_u8 = function(_, address) return bytes[address] end}}},
	devices = {
		[":maincpu"] = {spaces = {
			program = {shift = 0, read_u8 = function(_, address) return bytes[address] end},
			data    = {shift = -1, read_u16 = function(_, word) return 0x1234 + word end},
		}},
		[":ram"]  = {items = {["0/m_pointer"] = {read = function(_, address) return bytes[address] end}}},
		[":chip"] = {items = {["0/m_ram"] = {size = 2, read = function(_, index) return index == 8 and 0x4207 or 0 end}}},
	},
}

local function credits(cpu, space, address, encoding)
	return Counter.new(machine, {cpu = cpu, space = space, address = address, size = 1, encoding = encoding})()
end

test("encodings", function()
	assert(credits(":maincpu", "program", 0x10, "bin") == 0x42)
	bytes[0x13] = 99
	assert(credits(":maincpu", "program", 0x13, "bin") == 99)
	assert(credits(":maincpu", "program", 0x10, "any") == 0x42)
	assert(credits(":maincpu", "program", 0x10, "bcd") == 42)
	assert(credits(":maincpu", "program", 0x12, "bin/12") == 3)
	bytes[0x30], bytes[0x31] = 4, 2
	assert(credits(":maincpu", "program", 0x30, "digits") == 42)
	assert(credits(":maincpu", "program", 0x30, "digits_le") == 24)
end)

test("byte", function()
	assert(Counter.byte(machine, {cpu = ":maincpu", space = "program", address = 0x10})() == 0x42)
end)

test("bytes that cannot hold the encoding read nil", function()
	bytes[0x20], bytes[0x21] = 0x4e, 0x0c
	assert(credits(":maincpu", "program", 0x20, "bcd") == nil)
	assert(credits(":maincpu", "program", 0x20, "digits") == nil)
	assert(credits(":maincpu", "program", 0x20, "digits_le") == nil)
	assert(credits(":maincpu", "program", 0x20, "bin") == 0x4e)
	bytes[0x22] = 0xff
	assert(credits(":maincpu", "program", 0x22, "bin") == nil)
end)

test("text label: digits in the cells, blanks skipped, no digits is hidden", function()
	local function label(cells, encoding)
		return Counter.new(machine, {cpu = ":maincpu", space = "program", address = 0x40, size = cells, encoding = encoding})()
	end
	bytes[0x40], bytes[0x42], bytes[0x44] = 0x20, 0x31, 0x31
	assert(label(3, "text/2") == 11)
	bytes[0x41] = 0x39
	assert(label(2, "text") == 9)
	bytes[0x40], bytes[0x42], bytes[0x44] = 0, 0, 0
	assert(label(3, "text/2") == nil)
	bytes[0x3e], bytes[0x40] = 0x32, 0x31
	assert(label(2, "text/-2") == 12)
end)

test("unknown encoding crashes", function()
	assert(not pcall(credits, ":maincpu", "program", 0x10, "hex"))
end)

test("word space: low byte at even addresses", function()
	assert(credits(":maincpu", "data", 4, "bin") == 0x36)
	assert(credits(":maincpu", "data", 5, "bin") == 0x12)
end)

test("share, ram and save item", function()
	assert(credits(":nvram", "share", 0x10, "bcd") == 42)
	assert(credits(":ram", "ram", 0x11, "bin") == 7)
	assert(credits(":chip", "item:0/m_ram", 16, "bin") == 0x07)
	assert(credits(":chip", "item:0/m_ram", 17, "bin") == 0x42)
end)

test("missing device or space crashes", function()
	assert(not pcall(credits, ":nope", "program", 0, "bin"))
	assert(not pcall(credits, ":maincpu", "io", 0, "bin"))
end)

done()
