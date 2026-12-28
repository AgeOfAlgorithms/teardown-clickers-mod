-- acprey.lua: ACPrey, who the AI clicker hunts (server): the players and - when the Villagers mod runs (its plain host
-- registry keys, villagers/mods/villagers/API.md) - its villagers and the AI Squad's soldiers (listed there as guests).
-- After Dreadweaver's prey.lua. A prey id is a player's number or "v:<villager id>"; the people of the Living Humans mod
-- (lhlink.lua) are among the villagers, "v:lh_<n>".
-- Included by main.lua (no #version line). One global: ACPrey.

ACPrey = {}

local cache, list, lastT = {}, {}, -1
local vcache, vlist, vT = {}, {}, -100      -- the villagers' part: read ten times a second at most
local hurtN = 0

function ACPrey.dirty() lastT = -1 end

function ACPrey.refresh()
	local t = GetTime()
	if t == lastT then return end
	lastT = t
	cache, list = {}, {}
	for _, p in ipairs(GetAllPlayers()) do
		if GetPlayerHealth(p) > 0 then
			local feet = GetPlayerTransform(p).pos
			cache[p] = {id = p, feet = feet, chest = VecAdd(feet, Vec(0, 1.1, 0))}
			list[#list + 1] = p
		end
	end
	if t - vT < 0.1 and t >= vT then
		for _, k in ipairs(vlist) do cache[k] = vcache[k]; list[#list + 1] = k end
		return
	end
	vT = t
	vcache, vlist = {}, {}
	local there = GetFloat("villagers.beat") >= t - 2 or GetBool("villagers.present")
	for id in string.gmatch(there and GetString("villagers.list") or "", "[^,%s]+") do
		local b = "villagers.v." .. id .. "."
		if GetBool(b .. "alive") and not GetBool(b .. "carried") then
			local key = "v:" .. id
			local feet = Vec(GetFloat(b .. "x"), GetFloat(b .. "y"), GetFloat(b .. "z"))
			local e = {id = key, vid = id, feet = feet, chest = VecAdd(feet, Vec(0, 1.1, 0)), noise = GetFloat(b .. "noise"),
				downed = GetBool(b .. "downed")}
			cache[key], vcache[key] = e, e
			list[#list + 1] = key
			vlist[#vlist + 1] = key
		end
	end
	for _, h in ipairs(LHLink.list()) do                            -- the Living Humans mod's people
		if not h.carried then
			local key = "v:" .. h.id
			local e = {id = key, vid = h.id, feet = h.feet, chest = h.chest, noise = h.noise}
			cache[key], vcache[key] = e, e
			list[#list + 1] = key
			vlist[#vlist + 1] = key
		end
	end
end

function ACPrey.isPlayer(p) return type(p) == "number" end

-- every living prey, players first
function ACPrey.all() ACPrey.refresh(); return list end

function ACPrey.ok(p) ACPrey.refresh(); return cache[p] ~= nil end

function ACPrey.feet(p)
	ACPrey.refresh()
	local c = cache[p]
	return c and c.feet or Vec(0, 0, 0)
end

function ACPrey.chest(p)
	ACPrey.refresh()
	local c = cache[p]
	return c and c.chest or Vec(0, 0, 0)
end

-- how loud a villager or soldier is, 0..1 (their own estimate: asleep 0.02 .. yelling or firing 1)
function ACPrey.noise(p)
	local c = cache[p]
	return c and c.vid and c.noise or 0
end

-- a swipe taking `frac` of their health (a player's health is 0..1, a villager's 100 points), thrown away from `from`
function ACPrey.hurt(p, frac, from, knock, uid)
	ACPrey.refresh()
	local c = cache[p]
	if not c then return end
	if c.vid then
		if LHLink.is(c.vid) then LHLink.hurt(c.vid, frac, from, uid or ""); return end
		hurtN = GetInt("villagers.hurt.last") + 1
		local k = "villagers.hurt." .. (hurtN % 16) .. "."
		SetString(k .. "target", c.vid)
		SetFloat(k .. "amount", frac * 100)
		SetString(k .. "by", "a clicker")
		SetFloat(k .. "x", from[1]); SetFloat(k .. "y", from[2]); SetFloat(k .. "z", from[3])
		SetFloat(k .. "knock", knock or 6)
		SetInt("villagers.hurt.last", hurtN)
		return
	end
	SetPlayerHealth(math.max(0, GetPlayerHealth(p) - frac), p)
	local push = VecSub(c.chest, from)
	push[2] = 0
	local l = VecLength(push)
	push = l > 0.01 and VecScale(push, 1 / l) or Vec(0, 0, 0)
	SetPlayerVelocity(VecAdd(GetPlayerVelocity(p), VecAdd(VecScale(push, knock or 6), Vec(0, 2.5, 0))), p)
end
