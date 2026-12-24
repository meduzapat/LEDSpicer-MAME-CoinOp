-- Reads one set's entry from credits.dat (format: the file's own header, written by the LEDSpicer-Tools profiler).

local Dat = {}

-- "cpu,space,address,size,encoding" as a location table.
local function location(value)
	local cpu, space, address, size, encoding = value:match("^([^,]+),([^,]+),(%x+),(%d+),([^,]+)$")
	assert(cpu, "bad credits value: " .. value)
	return {cpu = cpu, space = space, address = tonumber(address, 16), size = tonumber(size), encoding = encoding}
end

-- "cpu,space,address,state=value,..." as a location table with the states in file order and by byte value.
local function states(value)
	local cpu, space, address, list = value:match("^([^,]+),([^,]+),(%x+),(.+)$")
	assert(cpu, "bad game value: " .. value)
	local game = {cpu = cpu, space = space, address = tonumber(address, 16), names = {}, byValue = {}}
	for name, byte in list:gmatch("([%w_]+)=(%x+)") do
		game.names[#game.names + 1] = name
		game.byValue[tonumber(byte, 16)] = name
	end
	return game
end

-- "kind=port/mask,..." as {kind = {port = , mask = }}.
local function dips(value)
	local list = {}
	for kind, port, mask in value:gmatch("([%w_]+)=([^/,]+)/(%x+)") do
		list[kind] = {port = port, mask = tonumber(mask, 16)}
	end
	return list
end

-- Adds one "key=value" line to the entry; credits lines go to entry.credits in player order.
local function add(entry, line, families)
	local key, value = line:match("^([%w_]+)=(.+)$")
	assert(key, "bad line: " .. line)
	local player = key:match("^credits(%d?)$")
	if player then
		entry.credits[player == "" and 1 or tonumber(player)] = location(value)
	elseif key == "family" then
		for _, credits in ipairs(assert(families[value], "unknown family " .. value)) do
			add(entry, credits, families)
		end
	elseif key:match("^start%d$") then
		-- Any of the "/" separated inputs starts the player.
		local list, cost = value:match("^([^,]+),?(%d*)$")
		local inputs = {}
		for input in list:gmatch("[^/]+") do
			inputs[#inputs + 1] = input
		end
		entry.starts[tonumber(key:sub(6))] = {inputs = inputs, cost = tonumber(cost)}
	elseif key == "game" then
		entry.game = states(value)
	elseif key == "dips" then
		entry.dips = dips(value)
	elseif key == "requires" then
		-- "port/mask=setting;...": the DIP settings the data was measured with.
		for port, mask, setting in (value .. ";"):gmatch("([^/;]+)/(%x+)=([^;]+);") do
			entry.requires[#entry.requires + 1] = {port = port, mask = tonumber(mask, 16), setting = setting}
		end
	else
		entry[key] = value
	end
end

-- The entry of `set`, nil when the file has none. Families come first in the file, so one pass finds both.
function Dat.find(path, set)
	local families, family, names, lines = {}, nil, {}, {}
	for line in io.lines(path) do
		if line == "" then
			if names[set] then
				local entry = {credits = {}, starts = {}, dips = {}, requires = {}}
				for _, entryLine in ipairs(lines) do
					add(entry, entryLine, families)
				end
				-- Players are numbered 1..n: the plugin counts them with #.
				for _, list in ipairs({entry.credits, entry.starts}) do
					for player in pairs(list) do
						assert(player <= #list, set .. ": players are not numbered 1..n")
					end
				end
				return entry
			end
			if family then
				families[family] = lines
			end
			family, names, lines = nil, {}, {}
		elseif line:sub(1, 1) ~= ";" then
			local name = line:match("^(.+):$")
			if name then
				family = name:match("^@(.+)$")
				names[name] = true
			else
				lines[#lines + 1] = line
			end
		end
	end
	return nil
end

return Dat
