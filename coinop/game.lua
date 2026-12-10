-- The running game: its header and facts (PROTOCOL.md), from its credits.dat entry and MAME's inputs.

local Counter = dofile(debug.getinfo(1, "S").source:match("^@(.-)[^/]*$") .. "counter.lua")

local Game = {}
Game.__index = Game

-- Emulated seconds a counter must hold still before it is reported: games write garbage into it while
-- booting (RAM tests).
local SETTLE = 1.0
-- Emulated seconds a start press stays the reason for a credit drop.
local PRESS_WINDOW = 3.0
-- Emulated seconds after a coin before a coin started game counts it as a start: the credit may
-- never show (the game spends it at once).
local COIN_START = 1.0
-- Emulated seconds between DIP switch reads: switches can change while the game runs.
local DIP_CHECK = 1.0

local machine = manager.machine
local ioport  = machine.ioport

local function token(field)
	return ioport:input_type_to_token(field.type, field.player)
end

-- Input fields by MAME input name.
local function fields()
	local list = {}
	for _, port in pairs(ioport.ports) do
		for _, field in pairs(port.fields) do
			list[token(field)] = field
		end
	end
	return list
end

local function isPressed(field)
	return field.port:read() & field.mask ~= field.defvalue & field.mask
end

-- Current setting name of a DIP switch reference ({port, mask}), lower case.
local function dipSetting(dip)
	for _, field in pairs(ioport.ports[dip.port].fields) do
		if field.mask == dip.mask then
			return field.settings[field.user_value]:lower()
		end
	end
	error("no DIP switch " .. dip.port .. "/" .. dip.mask)
end

-- entry: the set's credits.dat entry, nil when it has none.
function Game.new(entry, send)
	local game   = setmetatable({entry = entry, send = send, slots = {}, starts = {}, counters = {}, maxPrice = math.huge}, Game)
	local inputs = fields()
	local names  = {}
	for name in pairs(inputs) do
		names[#names + 1] = name
	end
	table.sort(names, function(a, b) return #a < #b or #a == #b and a < b end)
	-- coinage has one entry per slot; an empty one is a mech that credits nothing.
	local credited
	if entry and entry.coinage then
		credited = {}
		for ratio in (entry.coinage .. "|"):gmatch("([^|]*)|") do
			credited[#credited + 1] = ratio ~= ""
		end
	end
	for _, name in ipairs(names) do
		local number = tonumber(name:match("^COIN(%d+)$"))
		if number and (not credited or credited[number]) then
			game.slots[#game.slots + 1] = {name = name, number = number, field = inputs[name]}
		end
	end
	if entry then
		for player, start in pairs(entry.starts) do
			game.starts[player] = {name = start.input, cost = start.cost or 0, field = assert(inputs[start.input], "no input " .. start.input)}
		end
		-- A drop larger than any price is the game clearing its counter (boot, tests), not a start.
		local most = 0
		for _, start in pairs(game.starts) do
			most = math.max(most, start.cost)
		end
		game.maxPrice = most > 0 and most or math.huge
		for player, location in ipairs(entry.credits) do
			game.counters[player] = Counter.new(machine, location)
		end
	end
	game:reset()
	return game
end

-- Free play from the DIP switches: a free play switch not off, or a coinage switch (coinage, coin_a...) set to
-- free play.
local function freePlay(dips)
	local switch = dips.freeplay and dipSetting(dips.freeplay)
	if switch then
		return switch ~= "off" and switch ~= "no"
	end
	for kind, dip in pairs(dips) do
		if kind:match("^coin") and kind ~= "coin_slots" and dipSetting(dip):find("free ?play") then
			return true
		end
	end
	return false
end

-- Machine (re)started: counters settle again, DIP switches are read again.
function Game:reset()
	self.credits, self.readingText, self.since, self.pressed, self.lastPress = nil, nil, nil, {}, {}
	self.armed, self.coinAt = {}, nil
	self:refresh()
	self.sentHeader, self.checkedAt = self:header(), emu.time()
end
-- Reads the DIP switch facts.
function Game:refresh()
	self.free = self.entry ~= nil and freePlay(self.entry.dips)
end

function Game:header()
	local parts = {"rom " .. emu.romname()}
	local entry = self.entry
	if entry then
		if entry.start_mode == "coin" then
			parts[#parts + 1] = "begin=coin"
		else
			local list = {}
			for player, start in pairs(self.starts) do
				list[#list + 1] = start.name .. ":" .. player
			end
			table.sort(list, function(a, b) return a:match("%d+$") + 0 < b:match("%d+$") + 0 end)
			parts[#parts + 1] = "begin=" .. table.concat(list, ",")
		end
	end
	local slots = {}
	for _, slot in ipairs(self.slots) do
		slots[#slots + 1] = slot.name .. ":" .. (#self.counters > 1 and slot.number or 0)
	end
	if #slots > 0 then
		parts[#parts + 1] = "coin=" .. table.concat(slots, ",")
	end
	if entry then
		if entry.dips.cabinet then
			parts[#parts + 1] = "cabinet=" .. (dipSetting(entry.dips.cabinet):match("cocktail") and "cocktail" or "upright")
		end
		if entry.dips.players then
			parts[#parts + 1] = "players=" .. assert(dipSetting(entry.dips.players):match("%d+"), "players setting without a number")
		end
		-- A coin started game has no start inputs: its price is in coins, not known here.
		if #self.starts > 0 then
			local prices = {}
			for player = 1, #self.starts do
				prices[player] = self.free and 0 or self.starts[player].cost
			end
			parts[#parts + 1] = "price=" .. table.concat(prices, ",")
		end
	end
	return table.concat(parts, " ")
end

-- Current credits as "a,b", nil before the counters settle.
function Game:creditsText()
	return self.credits and table.concat(self.credits, ",")
end

-- Sends the header and the current credits.
function Game:introduce()
	self.sentHeader = self:header()
	self.send(self.sentHeader)
	if self.credits then
		self.send("credits " .. self:creditsText())
	end
end

-- Player whose start explains a credit drop: the counter's own player, else the latest start pressed.
function Game:starter(player, now)
	if #self.counters > 1 then
		return player
	end
	local latest, at = 1, -math.huge
	for index, time in pairs(self.lastPress) do
		if time > at and now - time <= PRESS_WINDOW then
			latest, at = index, time
		end
	end
	return latest
end

-- Credits of all counters together, 0 before they settle.
function Game:total()
	local sum = 0
	for _, credits in ipairs(self.credits or {}) do
		sum = sum + credits
	end
	return sum
end

-- A coin went into `slot`: arms its player's join, and in a coin started game waits to see whether
-- it became a credit or started the play.
function Game:coined(slot, now)
	local player = #self.counters > 1 and slot.number or nil
	for joiner in pairs(self.starts) do
		if not player or joiner == player then
			self.armed[joiner] = true
		end
	end
	if self.entry and self.entry.start_mode == "coin" then
		self.coinAt = {time = now, credits = self:total(), player = player or 1}
	end
end

-- One frame: coins, start presses, credits.
function Game:frame()
	local now = emu.time()
	if now - self.checkedAt >= DIP_CHECK then
		self.checkedAt = now
		self:refresh()
		if self:header() ~= self.sentHeader then
			self:introduce()
		end
	end
	for index, slot in ipairs(self.slots) do
		local pressed = isPressed(slot.field)
		if pressed and not self.pressed[slot] then
			self.send("coin " .. index)
			-- Free play: the game state tells real starts from presses in play (future `game` fact).
			if not self.free then
				self:coined(slot, now)
			end
		end
		self.pressed[slot] = pressed
	end
	for player, start in pairs(self.starts) do
		local pressed = isPressed(start.field)
		if pressed and not self.pressed[start] then
			self.lastPress[player] = now
			-- A join that spends nothing starts once per coin: the same button is used in play (gauntlet's magic).
			if start.cost == 0 and self.armed[player] then
				self.armed[player] = nil
				self.send("started " .. player)
			end
		end
		self.pressed[start] = pressed
	end
	if self.coinAt and now - self.coinAt.time >= COIN_START then
		if self:total() <= self.coinAt.credits then
			self.send("started " .. self.coinAt.player)
		end
		self.coinAt = nil
	end
	if #self.counters == 0 then
		return
	end
	local reading = {}
	for player, counter in ipairs(self.counters) do
		reading[player] = counter()
		if not reading[player] then
			self.readingText = nil
			return
		end
	end
	local text = table.concat(reading, ",")
	if text ~= self.readingText then
		self.readingText, self.since = text, now
	end
	if not self.credits then
		if now - self.since >= SETTLE then
			self.credits = reading
			self.send("credits " .. text)
		end
		return
	end
	if text == self:creditsText() then
		return
	end
	local old = self.credits
	self.credits = reading
	self.send("credits " .. text)
	for player = 1, #reading do
		local spent = old[player] - reading[player]
		-- Free play games clear coined credits.
		if not self.free and spent > 0 and spent <= self.maxPrice then
			self.send("started " .. self:starter(player, now))
		end
	end
end

return Game
