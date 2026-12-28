#version 2
-- Clickers: a global enemy mod (aiclicker/PROJECT.md). The blind clicker of Humans vs Clickers as an AI creature
-- that hunts players, villagers and soldiers by sound alone. Modules (global tables): ACNav (navigation over floors),
-- ACPrey (players + the Villagers mod's villagers and soldiers), Clicker (the brains, server), ClickerView (drawing
-- and sound, every machine). monster_rig.lua / monster_anim.lua and the parts are copied from Humans vs Clickers
-- (tools/build.py).

#include "monster_rig.lua"
#include "monster_anim.lua"
#include "acnav.lua"
#include "lhlink.lua"
#include "acprey.lua"
#include "acbrain.lua"
#include "acview.lua"

-- (test builds add their modules here)

function server.init()
	math.randomseed(GetInt("savegame.mod.seed") + 1)
	SetInt("savegame.mod.seed", (GetInt("savegame.mod.seed") + 7919) % 100000)
	Clicker.serverInit()
	if AC_TEST then AC_TEST.serverInit() end
end

function server.tick(dt)
	Clicker.serverTick(dt)
	if AC_TEST then AC_TEST.serverTick(dt) end
end

function server.update(dt)
	Clicker.serverUpdate(dt)
end

function client.init()
	ClickerView.clientInit()
	if AC_TEST then AC_TEST.clientInit() end
end

function client.render(dt)
	ClickerView.clientRender(dt)
end

function client.draw()
	ClickerView.clientDraw()
	if AC_TEST then AC_TEST.clientDraw() end
end
