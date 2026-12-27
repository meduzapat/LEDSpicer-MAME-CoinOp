-- The running game: its header and facts (PROTOCOL.md), from its credits.dat entry and MAME's inputs.

local Counter = dofile(debug.getinfo(1, "S").source:match("^@(.-)[^/]*$") .. "counter.lua")

local Game = {}
Game.__index = Game

-- Emulated seconds a counter must hold still before it is reported: games write garbage into it while
-- booting (RAM tests).
local SETTLE = 1.0
-- Emulated seconds a credit label must hold still before a change counts.
local TEXT_STEADY = 0.1
-- Emulated seconds a game state byte must hold a state before it is reported: games pass through values.
local STATE_STEADY = 0.1
-- Emulated seconds a start press stays the reason for a credit drop.
local PRESS_WINDOW = 3.0
-- Emulated seconds after a coin before a coin started game counts it as a start: the credit may
-- never show (the game spends it at once).
local COIN_START = 1.0
-- Profiles (credits.dat header): how the game starts a play.
local PROFILES = {press = true, press_timer = true, coin = true, extend = true, pool = true}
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

-- DIP switch field of a reference ({port, mask}).
local function dipField(dip)
	for _, field in pairs(ioport.ports[dip.port].fields) do
		if field.mask == dip.mask then
			return field
		end
	end
	error("no DIP switch " .. dip.port .. "/" .. dip.mask)
end

-- Current setting name of a DIP switch reference, lower case.
local function dipSetting(dip)
	local field = dipField(dip)
	return field.settings[field.user_value]:lower()
end

-- entry: the set's credits.dat entry, nil when it has none.
function Game.new(entry, send)
	local game   = setmetatable({entry = entry, send = send, slots = {}, starts = {}, counters = {}, maxPrice = math.huge, steady = 0}, Game)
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
		assert(PROFILES[entry.profile], "unknown profile " .. tostring(entry.profile))
		for player, start in pairs(entry.starts) do
			local list = {}
			for _, name in ipairs(start.inputs) do
				list[#list + 1] = {name = name, field = assert(inputs[name], "no input " .. name)}
			end
			-- Without a counter to measure it (extend), a start takes one credit.
			game.starts[player] = {inputs = list, cost = start.cost or 1}
		end
		-- A drop larger than any price is the game clearing its counter (boot, tests), not a start.
		local most = 0
		for _, start in pairs(game.starts) do
			most = math.max(most, start.cost)
		end
		game.maxPrice = most > 0 and most or math.huge
		for player, location in ipairs(entry.credits) do
			game.counters[player] = Counter.new(machine, location)
			-- A label is drawn a character at a time: "1" for a frame before "10".
			if location.encoding:match("^text") then
				game.steady = TEXT_STEADY
			end
		end
	else
		-- No data: MAME's own start inputs, reported as presses (LEDSpicer's compatibility mode).
		for name, field in pairs(inputs) do
			local player = tonumber(name:match("^START(%d+)$"))
			if player then
				game.starts[player] = {inputs = {{name = name, field = field}}, cost = 0}
			end
		end
	end
	if entry and entry.game then
		game.stateByte = Counter.byte(machine, entry.game)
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
	self.state, self.reading, self.readingAt, self.begun = nil, nil, nil, false
	self:refresh()
	self.sentHeader, self.checkedAt, self.resetAt = self:header(), emu.time(), emu.time()
end
-- Reads the DIP switch facts, and warns once per change when a switch differs from the data's settings.
function Game:refresh()
	self.free = self.entry ~= nil and freePlay(self.entry.dips)
	local differ = {}
	for _, required in ipairs(self.entry and self.entry.requires or {}) do
		local field = dipField(required)
		local live  = field.settings[field.user_value]
		if live ~= required.setting then
			differ[#differ + 1] = field.name .. " is " .. live .. ", data needs " .. required.setting
		end
	end
	local warning = differ[1] and table.concat(differ, "; ")
	if warning and warning ~= self.warning then
		emu.print_error("coinop: " .. warning)
		manager.machine:popmessage("LEDSpicer CoinOp: " .. warning)
	end
	self.warning = warning
end

function Game:header()
	local parts = {"rom " .. emu.romname()}
	local entry = self.entry
	if entry and entry.profile == "coin" then
		parts[#parts + 1] = "begin=coin"
	elseif next(self.starts) then
		local players = {}
		for player in pairs(self.starts) do
			players[#players + 1] = player
		end
		table.sort(players)
		local list = {}
		for _, player in ipairs(players) do
			for _, input in ipairs(self.starts[player].inputs) do
				list[#list + 1] = input.name .. ":" .. player
			end
		end
		parts[#parts + 1] = "begin=" .. table.concat(list, ",")
	end
	local slots = {}
	for _, slot in ipairs(self.slots) do
		slots[#slots + 1] = slot.name .. ":" .. (self:slotPlayer(slot) or 0)
	end
	if #slots > 0 then
		parts[#parts + 1] = "coin=" .. table.concat(slots, ",")
	end
	if entry then
		-- A coin started game has no start inputs: its price is in coins, not known here.
		if #self.starts > 0 then
			local prices = {}
			for player = 1, #self.starts do
				prices[player] = self.free and 0 or self.starts[player].cost
			end
			parts[#parts + 1] = "price=" .. table.concat(prices, ",")
		end
		if entry.game then
			parts[#parts + 1] = "state=" .. table.concat(entry.game.names, ",")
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
	if self.state then
		self.send("game " .. self.state)
	end
	if self.credits then
		self.send("credits " .. self:creditsText())
	end
end

-- Player whose start explains a drop on `player`'s counter, nil when nothing started: a start press uses it
-- up (the counter's own player, or the latest presser on a shared counter); without one, only a press game
-- did not start (a coin turned into play).
function Game:starter(player, now)
	local perPlayer = #self.counters > 1
	local latest, at
	for index, time in pairs(self.lastPress) do
		if (not perPlayer or index == player) and now - time <= PRESS_WINDOW and (not at or time > at) then
			latest, at = index, time
		end
	end
	if latest then
		self.lastPress[latest] = nil
		return latest
	end
	if self.entry.profile ~= "press" then
		return perPlayer and player or 1
	end
end

-- Whether `player` has a credit waiting: only then a start input press can be a start, it is a game button too.
function Game:waiting(player)
	return self.credits ~= nil and self.credits[#self.counters > 1 and player or 1] > 0
end

-- Credits of all counters together, 0 before they settle.
function Game:total()
	local sum = 0
	for _, credits in ipairs(self.credits or {}) do
		sum = sum + credits
	end
	return sum
end

-- Player a coin slot belongs to, nil when it is shared: per player counters, or an extend game's slot with
-- its own player's join (no counter tells).
function Game:slotPlayer(slot)
	if #self.counters > 1 or self.entry and self.entry.profile == "extend" and self.starts[slot.number] then
		return slot.number
	end
end

-- A coin went into `slot`: in an extend game arms its player's join, in a coin game waits to see whether
-- it became a credit or started the play.
function Game:coined(slot, now)
	local profile = self.entry and self.entry.profile
	local player  = self:slotPlayer(slot)
	if profile == "extend" then
		for joiner in pairs(self.starts) do
			if not player or joiner == player then
				self.armed[joiner] = true
			end
		end
	elseif profile == "coin" then
		self.coinAt = {time = now, credits = self:total(), player = player or 1}
	end
end

-- Reports a start: from now the game state can turn to playing.
function Game:started(player)
	self.begun = true
	self.send("started " .. player)
end

-- Reports the game state once the byte holds it. A value the data does not name is playing: modes differ by
-- player count, while idle holds still through attract. After a reset the first state is idle: boot code clears
-- the byte, which can read as any state.
function Game:watchState(now)
	local state = self.entry.game.byValue[self.stateByte()] or "playing"
	if not self.state and state ~= "idle" then
		state = nil
	end
	if state ~= self.reading then
		self.reading, self.readingAt = state, now
	end
	-- Many games show the playing value on the credit screen already: play begins with a start.
	if state and state ~= self.state and now - self.readingAt >= STATE_STEADY and (state ~= "playing" or self.begun) then
		self.state = state
		self.begun = self.begun and state ~= "idle"
		self.send("game " .. state)
	end
end

-- One frame: coins, start presses, credits, game state.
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
			-- A press is no proof the game took the coin: with a counter, its rise is the fact.
			if #self.counters == 0 then
				self.send("coin " .. index)
			end
			-- Free play: the game state tells real starts from presses in play (future `game` fact).
			if not self.free then
				self:coined(slot, now)
			end
		end
		self.pressed[slot] = pressed
	end
	for player, start in pairs(self.starts) do
		local hit = false
		for _, input in ipairs(start.inputs) do
			local pressed = isPressed(input.field)
			hit = hit or pressed and not self.pressed[input]
			self.pressed[input] = pressed
		end
		if hit and not self.entry then
			self.send("press " .. player)
		elseif hit then
			-- Free play sends no started: the press begins the play.
			self.begun = self.begun or self.free
			if self:waiting(player) then
				self.lastPress[player] = now
			end
			-- An extend join starts once per coin: the same button is used in play (gauntlet's magic).
			if self.armed[player] then
				self.armed[player] = nil
				self:started(player)
			end
		end
	end
	if self.coinAt and now - self.coinAt.time >= COIN_START then
		if self:total() <= self.coinAt.credits then
			self:started(self.coinAt.player)
		end
		self.coinAt = nil
	end
	if self.stateByte then
		self:watchState(now)
	end
	if #self.counters == 0 then
		return
	end
	local reading = {}
	for player, counter in ipairs(self.counters) do
		reading[player] = counter()
		if not reading[player] then
			self.readingText = nil
			-- A label stays hidden until the game has credits to show: none yet.
			if self.steady > 0 and not self.credits and now - self.resetAt >= SETTLE then
				self.credits = {}
				for index in ipairs(self.counters) do
					self.credits[index] = 0
				end
				self.send("credits " .. self:creditsText())
			end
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
	if text == self:creditsText() or now - self.since < self.steady then
		return
	end
	local old = self.credits
	self.credits = reading
	self.send("credits " .. text)
	for player = 1, #reading do
		local spent = old[player] - reading[player]
		-- Free play games clear coined credits.
		if not self.free and spent > 0 and spent <= self.maxPrice then
			local starter = self:starter(player, now)
			if starter then
				self:started(starter)
			end
		end
	end
end

return Game
