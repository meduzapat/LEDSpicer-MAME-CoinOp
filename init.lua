-- LEDSpicer MAME CoinOp: reports the running game's coins, credits and starts to LEDSpicer (PROTOCOL.md).

local exports = {
	name        = "coinop",
	version     = "0.1.0",
	description = "LEDSpicer MAME CoinOp",
	license     = "GPL-3.0-or-later",
	author      = {name = "Patricio A. Rossi (MeduZa)"},
}

local DEFAULT_PORT = 16163

local folder
-- Notifier subscriptions: dropping one unsubscribes it.
local subscriptions

function exports.set_folder(path)
	folder = path
end

local function settingsPath()
	return manager.machine.options.entries.homepath:value():match("([^;]+)") .. "/coinop/plugin.cfg"
end

local function loadSettings()
	local settings = {port = DEFAULT_PORT}
	local file     = io.open(settingsPath(), "r")
	if file then
		for key, value in pairs(require("json").parse(file:read("a"))) do
			settings[key] = value
		end
		file:close()
	end
	return settings
end

local function saveSettings(settings)
	local path = settingsPath()
	lfs.mkdir(path:match("^(.*)/"))
	local file = assert(io.open(path, "w"))
	file:write(require("json").stringify(settings, {indent = true}))
	file:close()
end

function exports.startplugin()
	local Dat    = dofile(folder .. "/coinop/dat.lua")
	local Server = dofile(folder .. "/coinop/server.lua")
	-- Needs a running machine.
	local Game

	local settings, server, game, missing

	-- Machine start or soft reset: a start opens the game, a reset sends its header again.
	local function reset()
		if game then
			game:reset()
			game:introduce()
			return
		end
		Game     = Game or dofile(folder .. "/coinop/game.lua")
		settings = settings or loadSettings()
		server   = Server.new(settings.port, function() game:introduce() end)
		-- A missing file is a setup error, shown every run; a set without data is normal (-verbose only).
		local path = folder .. "/credits.dat"
		local entry
		missing = lfs.attributes(path) == nil
		if missing then
			emu.print_error("coinop: missing " .. path)
			manager.machine:popmessage("LEDSpicer CoinOp: credits.dat missing")
		else
			entry = Dat.find(path, emu.romname())
			if not entry then
				emu.print_verbose("coinop: no data for " .. emu.romname())
			end
		end
		game = Game.new(entry, function(line) server:send(line) end)
	end

	local function frame()
		if game then
			server:poll()
			game:frame()
		end
	end

	local function stop()
		server:close()
		server, game = nil, nil
	end

	-- MAME 0.254 notifiers, the older register_* calls before that.
	if emu.add_machine_reset_notifier then
		subscriptions = {
			emu.add_machine_reset_notifier(reset),
			emu.add_machine_frame_notifier(frame),
			emu.add_machine_stop_notifier(stop),
		}
	else
		emu.register_start(reset)
		emu.register_frame(frame)
		emu.register_stop(stop)
	end

	local function populate()
		return {
			{"LEDSpicer CoinOp", "", "off"},
			{"---", "", ""},
			-- A connected client keeps its port.
			{"Port", tostring(settings.port), server and server.connected and "off" or "lr"},
			{"Data", game and (game.warning and "settings differ" or game.entry and "found" or missing and "missing" or "unknown") or "-", "off"},
			{"LEDSpicer", server and server.connected and "connected" or "waiting", "off"},
		}
	end

	local function menu(index, event)
		if index ~= 3 or (event ~= "left" and event ~= "right") or server and server.connected then
			return false
		end
		settings.port = settings.port + (event == "left" and -1 or 1)
		saveSettings(settings)
		if server then
			server:close()
			server.port = settings.port
			server:listen()
		end
		return true
	end

	emu.register_menu(menu, populate, "LEDSpicer CoinOp")
end

return exports
