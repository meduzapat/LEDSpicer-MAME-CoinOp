dofile(debug.getinfo(1, "S").source:match("^@(.-)[^/]*$") .. "test.lua")
local Dat = dofile(here() .. "../coinop/dat.lua")

local path = os.tmpname()
local file = assert(io.open(path, "w"))
file:write([[
; header comment
; credits=cpu,space,address,size,encoding

@neogeo:
credits=:maincpu,program,d00034,1,bcd

gauntlet:
gauntlets:
credits=:maincpu,program,904a35,1,bin
profile=extend
start1=P1_BUTTON2

mslug:
family=neogeo
profile=press
start1=START1,1
start2=START2,2
coinage=1/1
dips=freeplay=:DSW/40,cabinet=:IN0/1
requires=:DSW/80=Dipswitch;:IN0/3=1 Coin/1 Credit
game=:maincpu,program,10fd82,idle=1,playing=0a

gap:
credits=:maincpu,program,10,1,bin
start2=START2,2

tmnt:
credits1=:maincpu,program,60101,1,bcd
credits2=:maincpu,item:0/m_ram,60102,2,digits_le
profile=press
start1=START1/P1_BUTTON1/P1_BUTTON2,1

]])
file:close()

test("missing set", function()
	assert(Dat.find(path, "pacman") == nil)
end)

test("set sharing an entry, start without cost", function()
	local entry = Dat.find(path, "gauntlets")
	assert(entry.credits[1].address == 0x904a35 and entry.credits[1].encoding == "bin")
	assert(entry.profile == "extend")
	assert(entry.starts[1].inputs[1] == "P1_BUTTON2" and entry.starts[1].cost == nil)
end)

test("family credits, starts and dips", function()
	local entry = Dat.find(path, "mslug")
	assert(entry.credits[1].cpu == ":maincpu" and entry.credits[1].address == 0xd00034)
	assert(entry.starts[2].inputs[1] == "START2" and entry.starts[2].cost == 2)
	assert(entry.dips.freeplay.port == ":DSW" and entry.dips.freeplay.mask == 0x40)
	assert(entry.dips.cabinet.port == ":IN0" and entry.coinage == "1/1")
	assert(#entry.requires == 2 and entry.requires[1].mask == 0x80 and entry.requires[2].setting == "1 Coin/1 Credit")
end)

test("game states", function()
	local game = Dat.find(path, "mslug").game
	assert(game.cpu == ":maincpu" and game.address == 0x10fd82)
	assert(game.names[1] == "idle" and game.names[2] == "playing" and game.byValue[1] == "idle" and game.byValue[10] == "playing")
end)

test("per player credits", function()
	local entry = Dat.find(path, "tmnt")
	assert(#entry.credits == 2 and entry.credits[2].space == "item:0/m_ram" and entry.credits[2].size == 2)
end)

test("alternative start inputs", function()
	local inputs = Dat.find(path, "tmnt").starts[1].inputs
	assert(#inputs == 3 and inputs[1] == "START1" and inputs[3] == "P1_BUTTON2")
end)

test("players with a gap crash", function()
	assert(not pcall(Dat.find, path, "gap"))
end)

test("family name is not a set", function()
	assert(Dat.find(path, "neogeo") == nil)
end)

os.remove(path)
done()
