-- acbrain.lua: Clicker, the AI clickers' brains and bodies (server). Contract: aiclicker/PROJECT.md.
-- The creature is the unupgraded clicker of Humans vs Clickers (echohunt/): 3.6 m, eyeless, it walks 7 m/s and runs
-- 11 for a few seconds, swipes every 0.9 s for half a human's health and tears holes through walls, 100 health.
-- It is BLIND: it finds prey only by what it hears - world sounds (GetLastSound, every frame), players' footsteps
-- (not while crouched), what they say over Proximity Comms, the villagers' and soldiers' own noise (Villagers mod),
-- and anyone who bumps into it. It goes where it heard something, swipes at the spot when it gets there, and
-- listens again. Standing still and silent, you are invisible to it.
-- Included by main.lua (no #version line). One global table: Clicker; constants AC_*.

Clicker = {}

AC_HP = 100
AC_WANDER, AC_PROWL, AC_WALK, AC_RUN = 2.4, 4.5, 7.0, 11.0     -- m/s: drifting, to a faint sound, hunting, a burst
AC_STAMINA, AC_STAMINA_REGEN = 6.0, 0.75                      -- s of running, s back per s (as the players' clicker)
AC_TURN = 7                                                   -- rad/s
AC_MANTLE, AC_DROP = 2.6, 8                                   -- m it pulls itself up a ledge / drops down, unhurt (a plan's drops)
AC_JUMP = 3.2                                                 -- m its jump rises (the players' clicker)
AC_LEAP = 5.6                                                 -- m up it gets: a jump, then a pull-up from its chest (~5.8)
AC_VAULT = 0.8                                                -- m higher it goes to get over a railing on an edge
AC_LEAP_EDGE = 2.0                                            -- m over its feet the edge is when it grabs it at a leap's top
AC_SWIPE_CD = 0.9                                             -- s between swipes
AC_SWIPE_T = 0.6                                              -- s a swipe takes (its blow lands at AC_SWIPE_HIT)
AC_SWIPE_HIT = 0.25
AC_REACH = 6.1                                                -- m from its head to a chest it can strike
AC_CONE = 0.72                                                -- cos of the cone it strikes in (~44 deg)
AC_SWIPE_RANGE = 7.1                                          -- m its claws reach into a wall
AC_HOLE = {1.5, 1.2, 0.9}                                     -- hole radii: soft / medium / hard
AC_HIT = 0.5                                                  -- of a human's health a strike takes
AC_SHOVE, AC_SHOVE_MASS = 9, 400                              -- m/s given to a loose thing it strikes, up to this mass
AC_STRIKE_AT = 4.6                                            -- m: a sound this close and fresh, it strikes at it
AC_FRESH = 2.0                                                -- s a sound stays fresh enough to strike at
AC_FORGET_HUNT, AC_FORGET_LOOK = 7, 14                        -- s it keeps going to a sound when hunting / investigating
AC_FORGET_LEVEL = 20                                          -- s for a sound on another level (its way there is longer)
-- heartbeats (the user, 2026-12-13: "after not moving around much for 7 seconds, clicker should be able to sense the
-- general location of the closest prey, similar to how clickers can sense heartbeats in humans vs clickers")
AC_BEAT_STILL, AC_BEAT_DRIFT, AC_BEAT_RANGE = 7, 1.5, 30      -- s barely moving (within m of where it began), m it senses
AC_BEAT_ERR, AC_BEAT_ERR_PER = 2, 0.15                        -- m off the prey: the general place, never the spot
AC_HUNT_SCORE = 2.2                                           -- a sound this strong (or heard twice) makes it hunt
AC_HEAR_PER_VOL, AC_HEAR_MAX = 60, 150                        -- m a world sound of volume 1 carries, and the most
AC_STEP_WALK, AC_STEP_RUN = 10, 18                            -- m players' footsteps are heard (crouched: not at all)
-- everything else a player does that makes a sound (the user, 2026-12-13: "remember it's not just walking that makes
-- sounds"), worked out every frame by the host - never masked by a louder world sound - with Humans vs Clickers' reaches
-- (echohunt/: eh_monster.lua), so the same things are heard in both: m each carries
AC_VEH_MIN, AC_VEH_PER, AC_VEH_MAX = 25, 5, 120               -- a vehicle with someone in it (idling 25), + per m/s
AC_BOAT_MIN, AC_BOAT_PER, AC_BOAT_MAX = 80, 8, 200            -- the same in water
AC_SPLASH, AC_SWIM_MIN, AC_SWIM_PER, AC_SWIM_MAX = 50, 30, 6, 55   -- getting into water; swimming, + per m/s
AC_CLIMB_N = 14                                               -- climbing, mantling (Clamber's climbing.on.<p>), moving
AC_JUMP_N = 12                                                -- a jump
AC_LAND_MIN, AC_LAND_PER, AC_LAND_MAX = 8, 3, 40              -- landing from a fall faster than 4 m/s, + per m/s
AC_HURT_N = 25                                                -- a cry: hurt
AC_GRAB_N, AC_USE_N = 6, 8                                    -- grabbing / letting go of a thing; a door, a button
AC_TOOLS = {
	gun = 120, shotgun = 140, rifle = 160, rocket = 200, sledge = 25, plank = 45, pipebomb = 0, bomb = 0, explosive = 0,
	blowtorch = -15, extinguisher = -12, leafblower = -20, spraycan = -6,     -- (negative: while held, every 0.5 s)
}
AC_TOOL_DEFAULT = 80                                          -- any other tool fired (weapon mods name their own)
-- (other mods' own sounds need nothing from them: PlaySound registers a sound for GetLastSound unless told not to)
AC_LH_BLOW = 14                                               -- damage of a blow by one of the Living Humans mod's people
AC_VIL_REACH = 25                                             -- m a villager's or soldier's noise 1 carries (noise x this)
AC_BUMP = 2.2                                                 -- m: closer than this it feels them
AC_SELF = 3                                                   -- m: world sounds this close to a clicker are its own
AC_LAYER, AC_MODEL_LAYER = 128, 32                            -- its hit boxes, its drawn parts (both mask 0)
AC_MASK = 255 - 128 - 64 - 32                                 -- its own rays: not its boxes, models, the villagers' boxes
AC_DMG = {head = 20, torso = 12, legs = 8, explosion = 70, sledge = 10, melee = 40, torch = 4}
AC_CORPSE_T, AC_RESPAWN_T = 25, 90                            -- s a body lies there; s before a roaming one comes again
AC_MAX = 8                                                    -- at most this many at once (spawn menu included)
AC_SPAWN_MARK_T = 5                                           -- s the spawn-menu marker counts down
AC_GOLD = 50                                                  -- gold it leaves (McPuppet Inventory System) when it dies
AC_SENSE_HZ, AC_PUBLISH_HZ = 5, 10
AC_HIT_BOXES = {
	{part = "legs", c = {0, 0.95, 0}, size = {6, 18, 5}},
	{part = "torso", c = {0, 2.35, 0}, size = {8, 11, 6}},
	{part = "head", c = {0, 3.3, -0.1}, size = {6, 7, 7}},
}
AC_DOING = {listen = "standing still, listening", wander = "wandering, clicking", investigate = "stalking toward a sound",
	hunt = "charging at a sound", dead = "dead"}

local list, hitShapes, hitBodies, nextId = {}, {}, {}, 1
local heardWorld = {}                                          -- this sense window's loudest world sounds
local heardMade = {}                                           -- this sense window's player-made noises
local pm = {}                                                  -- per player: last frame's water, grab, health, air speed
local saidSeen, strikeSeen, shotSeen, meleeSeen = nil, nil, nil, nil
local meleeSwing, sledgeT, ramT = {}, {}, {}
local seq, pubT, senseT, maskT, vlT = 0, 0, 0, 0, 0
local vlThings, marks, markT0, respawnAt = {}, {}, {}, {}
local hpLast = nil
local roam = 1

local function now() return GetTime() end
local function dist(a, b) return VecLength(VecSub(a, b)) end
local function flatDist(a, b) local dx, dz = a[1] - b[1], a[3] - b[3]; return math.sqrt(dx * dx + dz * dz) end

-- a point within r of anything tagged "ladder" (its box): no holes there. A blow at the ground beside a ladder's foot
-- (only the ground was struck) cut the foot off with the hole round it, the ladder no longer reached a floor and was
-- never linked again (in game, Frustrum and Villa Gordon, 2026-12-13). The marks, not the nav's ladder list: that is
-- built 3 s late, and Frustrum's ladder broke before.
local function boxNear(p, lo, hi, r)
	local d2 = 0
	for i = 1, 3 do
		local v = p[i] < lo[i] and lo[i] - p[i] or (p[i] > hi[i] and p[i] - hi[i] or 0)
		d2 = d2 + v * v
	end
	return d2 < r * r
end
local function nearLadder(p, r)
	for _, sh in ipairs(FindShapes("ladder", true) or {}) do
		local lo, hi = GetShapeBounds(sh)
		if lo and boxNear(p, lo, hi, r) then return true end
	end
	for _, b in ipairs(FindBodies("ladder", true) or {}) do
		local lo, hi = GetBodyBounds(b)
		if lo and boxNear(p, lo, hi, r) then return true end
	end
	return false
end
local function rnd(a, b) return a + math.random() * (b - a) end
local function fwdOf(yaw) return Vec(math.sin(yaw), 0, math.cos(yaw)) end
local function yawTo(d) return math.atan2(d[1], d[3]) end
local function angDiff(a, b)
	local d = (b - a) % (2 * math.pi)
	if d > math.pi then d = d - 2 * math.pi end
	return d
end

function acMask()
	QueryCollisionMask(AC_MASK)
	if #hitBodies > 0 then QueryRejectBodies(hitBodies) end
end
local function ray(o, d, len, r)
	acMask()
	return QueryRaycast(o, d, len, r or 0)
end

----- hit boxes: invisible, static (a spawned body is dynamic unless told: gravity then pulls it away between our
----- moves and bullets miss - Dreadweaver's lesson), on AC_LAYER with mask 0: bullets find them, nothing collides

local function rebuildHits()
	hitShapes, hitBodies = {}, {}
	for _, s in ipairs(list) do
		for _, b in ipairs(s.boxes or {}) do
			hitBodies[#hitBodies + 1] = b.body
			for _, sh in ipairs(b.shapes) do hitShapes[sh] = {s = s, part = b.hb.part} end
		end
	end
end

local function boxesSpawn(s)
	s.boxes = {}
	for _, hb in ipairs(AC_HIT_BOXES) do
		local sx, sy, sz = hb.size[1], hb.size[2], hb.size[3]
		local xml = string.format("<body tags='aiclickerhit acowner=%d' dynamic='false'><voxbox tags='invisible unbreakable nohole aiclickerhit' pos='%.2f %.2f %.2f' size='%d %d %d' color='0 0 0'/></body>",
			s.id, -sx * 0.05, -sy * 0.05, -sz * 0.05, sx, sy, sz)
		for _, e in ipairs(Spawn(xml, Transform(Vec(0, -300, 0))) or {}) do
			if GetEntityType(e) == "body" then
				SetBodyDynamic(e, false)
				local shapes = GetBodyShapes(e) or {}
				for _, sh in ipairs(shapes) do SetShapeCollisionFilter(sh, AC_LAYER, 0) end
				s.boxes[#s.boxes + 1] = {body = e, hb = hb, shapes = shapes}
			end
		end
	end
	rebuildHits()
end

local function boxesDelete(s)
	for _, b in ipairs(s.boxes or {}) do if IsHandleValid(b.body) then Delete(b.body) end end
	s.boxes = {}
	rebuildHits()
end

local function boxPos(s, hb)
	local f = fwdOf(s.yaw)
	return Vec(s.pos[1] + f[1] * hb.c[3], s.pos[2] + hb.c[2], s.pos[3] + f[3] * hb.c[3])
end

local function boxesMove(s)
	local rot = QuatEuler(0, math.deg(s.yaw), 0)
	for _, b in ipairs(s.boxes or {}) do
		SetBodyTransform(b.body, Transform(boxPos(s, b.hb), rot))
		SetBodyVelocity(b.body, Vec(0, 0, 0))
	end
end

local function headPos(s) return VecAdd(s.pos, Vec(0, 3.2, 0)) end
local function torsoPos(s) return VecAdd(s.pos, Vec(0, 2.3, 0)) end

----- the ground

-- the floor under p (searched from `up` m above it down to `down` m below): its point and height, or nil
local function floorAt(p, up, down)
	local o = Vec(p[1], p[2] + up, p[3])
	local hit, d, n = ray(o, Vec(0, -1, 0), up + down, 0.2)
	if not hit then return nil end
	if d > 0.02 then return Vec(p[1], o[2] - d - 0.2, p[3]), n end   -- (a thick ray: d is how far its sphere's centre went)
	-- the sphere started touching something (a wall it stands against): that is no floor 0.2 m under the start - it
	-- read as one, and the clicker stepped up 0.7 m a frame, up any wall (in-game, Villa Gordon, 2026-12-12). A thin ray
	hit, d, n = ray(o, Vec(0, -1, 0), up + down, 0)
	if not hit then return nil end
	if d > 0.02 then return Vec(p[1], o[2] - d, p[3]), n end
	return nil, true                                                -- (inside something: a second value with no floor)
end

----- life and death

local function newClicker(pos, yaw)
	local s = {id = nextId, pos = VecCopy(pos), yaw = yaw or rnd(0, 2 * math.pi), vy = 0, air = false, hp = AC_HP,
		alive = true, state = "listen", stateT = now(), listenUntil = now() + rnd(1, 3), heard = nil, heardN = 0,
		stam = AC_STAMINA, running = false, nextSwipe = 0, act = nil, actN = 0, actKind = "", speed = 0,
		path = nil, planning = false, planGoal = nil, planT = 0, replan = false, stuckT = now(), stuckD = 1e9, stuckN = 0,
		ev = {hiss = 0, hurt = 0, die = 0}, deadT = 0, hurtT = -100, wanderGoal = nil, wanderT = 0}
	nextId = nextId + 1
	-- (on the list before its boxes are made: rebuildHits goes through the list. Listed after, its boxes were nobody's and
	-- no bullet hurt it until another clicker came or died - since 1.0; in game, 2026-12-27)
	list[#list + 1] = s
	boxesSpawn(s)
	boxesMove(s)
	return s
end

local function setState(s, st)
	if s.state == st then return end
	if st == "hunt" and s.state ~= "hunt" then s.ev.hiss = s.ev.hiss + 1 end   -- (its shriek: the hunt is on)
	s.state, s.stateT = st, now()
	s.replan = true
	if st == "listen" then s.listenUntil = now() + rnd(3, 7) end
end

local function dropGold(s)
	if not GetBool("inventory.present") then return end
	local g = GetInt("savegame.mod.gold")                         -- (stored +1: 0 = the default)
	local amount = g > 0 and g - 1 or AC_GOLD
	if amount <= 0 then return end
	local cur = GetString("inventory.dropgold")
	SetString("inventory.dropgold", (cur == "" and "" or cur .. " ") .. string.format("%.2f,%.2f,%.2f,%d", s.pos[1], s.pos[2] + 0.3, s.pos[3], amount))
end

local function die(s)
	if not s.alive then return end
	s.alive = false
	s.state, s.stateT, s.deadT = "dead", now(), now()
	s.ev.die = s.ev.die + 1
	s.act = nil
	ACNav.cancel(s.id)
	boxesDelete(s)
	dropGold(s)
end

-- d of its health; from: where it came from (it turns on it: a hurt clicker hunts whoever is there)
local function damage(s, d, from)
	if not s.alive or d <= 0 then return end
	s.hp = s.hp - d
	s.ev.hurt = s.ev.hurt + 1
	s.hurtT = now()
	if s.hp <= 0 then return die(s) end
	if from then
		s.heard = {pos = VecCopy(from), t = now(), who = nil, score = 3}
		setState(s, "hunt")
	end
end
Clicker.damage = damage

----- hearing: everything heard this sense window, as {pos, reach (m a sound carries), who (a prey id or nil)}

local function hearWorldFrame()
	local vol, pos = GetLastSound()
	if not vol or vol < 0.04 or not pos then return end
	-- (the walls it breaks and their debris: just after a swipe of its own. Its steps and voice are never registered.
	-- Always ignoring sounds this close, it missed a player's noise 3 m off for 30 s - in game, Villa Gordon, 2026-12-13)
	local t = now()
	-- (each filter counts what it drops, per clicker: s.mute, for the in-game test)
	local function mute(s, k) s.mute = s.mute or {}; s.mute[k] = (s.mute[k] or 0) + 1 end
	for _, s in ipairs(list) do
		if s.alive then
			if t - (s.nextSwipe - AC_SWIPE_CD) < 2.5 and flatDist(pos, s.pos) < AC_SELF and pos[2] > s.pos[2] - 1
				and pos[2] < s.pos[2] + 4.5 then mute(s, "swipe"); return end
			-- (the rubble of a hole it made, rolling away down a slope: it chased that 7 m down - Villa Gordon, 2026-12-13.
			-- Below the hole or right by it only: wedged and clawing at what blocked it, every blow a hole, it was deaf to
			-- the player 7 m over it for 35 s - Marina, round 9)
			if s.holeAt and t - s.holeT < 4 and (dist(pos, s.holeAt) < 3 or (dist(pos, s.holeAt) < 12 and pos[2] < s.holeAt[2] + 0.5)) then
				mute(s, "hole"); return
			end
			-- (what it landed on: after a drop off Villa Gordon's roof it went to investigate its own landing, 2026-12-13)
			if s.landT and t - s.landT < 2 and dist(pos, s.pos) < 5 then mute(s, "land"); return end
			-- (and while it drops: the floor it falls toward rang out under it - what it broke or knocked off on the way - and
			-- it hunted that floor instead of the player's; the same on Villa Gordon in two rounds, 2026-12-13)
			if s.air and dist(pos, s.pos) < 9 then mute(s, "air"); return end
			-- (what fell after it, landing further down: on the player's level after its drop, a crash 7 m straight under it
			-- took it down again, away from the player - Villa Gordon, round 8, 2026-12-13; and down a hole's shaft)
			if s.landT and t - s.landT < 4 and flatDist(pos, s.pos) < 4 and pos[2] < s.pos[2] - 1.5 then mute(s, "fell"); return end
			if s.holeAt and t - s.holeT < 6 and flatDist(pos, s.holeAt) < 5 and pos[2] < s.holeAt[2] - 1.5 then mute(s, "shaft"); return end
		end
	end
	for _, h in ipairs(heardWorld) do
		if dist(h.pos, pos) < 1.5 then
			if vol > h.vol then h.vol, h.pos = vol, VecCopy(pos) end
			return
		end
	end
	if #heardWorld < 12 then heardWorld[#heardWorld + 1] = {vol = vol, pos = VecCopy(pos)} end
end

local function made(pos, reach, who)
	if reach <= 0 or #heardMade >= 24 then return end
	heardMade[#heardMade + 1] = {pos = VecCopy(pos), reach = reach, who = who}
end

-- every frame: what the players do that makes a sound (presses last one frame: at the sense rate they were missed)
local function hearPlayersFrame()
	local t = now()
	for _, p in ipairs(GetAllPlayers()) do
		local m = pm[p]
		if not m then m = {}; pm[p] = m end
		if GetPlayerHealth(p) > 0 then
			local tr = GetPlayerTransform(p)
			local feet = tr.pos
			local veh = GetPlayerVehicle(p)
			if veh ~= 0 then
				if t >= (m.vehT or 0) then
					m.vehT = t + 0.6
					local v = GetBodyVelocity(GetVehicleBody(veh))
					local sp = VecLength(v)
					local vp = GetVehicleTransform(veh).pos
					if IsPointInWater(vp) or IsPointInWater(VecAdd(vp, Vec(0, -0.6, 0))) then made(vp, math.min(AC_BOAT_MAX, AC_BOAT_MIN + AC_BOAT_PER * sp), p)
					else made(vp, math.min(AC_VEH_MAX, AC_VEH_MIN + AC_VEH_PER * sp), p) end
				end
				m.wet, m.vy = nil, 0
			else
				local v = GetPlayerVelocity(p)
				local sp = math.sqrt(v[1] * v[1] + v[3] * v[3])
				local wet = IsPointInWater(VecAdd(feet, Vec(0, 0.8, 0)))
				if wet and not m.wet then made(feet, AC_SPLASH, p); m.swimT = t + 0.6
				elseif wet and sp > 0.6 and t >= (m.swimT or 0) then m.swimT = t + 0.6; made(feet, math.min(AC_SWIM_MAX, AC_SWIM_MIN + AC_SWIM_PER * sp), p) end
				m.wet = wet
				local grounded = IsPlayerGrounded(p)
				if grounded and (m.vy or 0) < -4 then made(feet, math.min(AC_LAND_MAX, AC_LAND_MIN + AC_LAND_PER * -m.vy), p) end
				m.vy = grounded and 0 or v[2]
				if grounded and InputPressed("jump", p) then made(feet, AC_JUMP_N, p) end
				if GetBool("climbing.on." .. p) and VecLength(v) > 0.3 and t >= (m.climbT or 0) then m.climbT = t + 0.6; made(feet, AC_CLIMB_N, p) end
				local tool = GetPlayerTool(p)
				if tool ~= "" and tool ~= "none" then
					local r = AC_TOOLS[tool] or AC_TOOL_DEFAULT
					if r < 0 then
						if InputDown("usetool", p) and t >= (m.holdT or 0) then m.holdT = t + 0.5; made(feet, -r, p) end
					elseif InputPressed("usetool", p) then made(feet, r, p) end
				end
				if InputPressed("interact", p) then made(feet, AC_USE_N, p) end
				local g = GetPlayerGrabBody(p) or 0
				if g ~= (m.grab or 0) then made(feet, AC_GRAB_N, p) end
				m.grab = g
			end
			local h = GetPlayerHealth(p)
			if m.hp and h < m.hp - 0.04 then made(VecAdd(feet, Vec(0, 1.5, 0)), AC_HURT_N, p) end
			m.hp = h
		else
			m.hp = nil
		end
	end
end

local function gatherNoises()
	local out = {}
	for _, n in ipairs(heardMade) do out[#out + 1] = n end
	heardMade = {}
	for _, h in ipairs(heardWorld) do
		out[#out + 1] = {pos = h.pos, reach = math.min(AC_HEAR_MAX, h.vol * AC_HEAR_PER_VOL)}
	end
	heardWorld = {}
	for _, p in ipairs(GetAllPlayers()) do                          -- players' footsteps (crouched: silent), their cars
		if GetPlayerHealth(p) > 0 then
			local feet = GetPlayerTransform(p).pos
			local veh = GetPlayerVehicle(p)
			local v = veh ~= 0 and GetBodyVelocity(GetVehicleBody(veh)) or GetPlayerVelocity(p)
			local sp = math.sqrt(v[1] * v[1] + v[3] * v[3])
			if veh ~= 0 then
				-- (its engine: hearPlayersFrame)
			elseif sp > 1.5 and GetPlayerCrouch(p) < 0.5 and IsPlayerGrounded(p) then
				out[#out + 1] = {pos = feet, reach = sp > 8.5 and AC_STEP_RUN or AC_STEP_WALK, who = p}
			end
		end
	end
	local last = GetInt("proxchat.said.last")                       -- what they say over Proximity Comms
	if saidSeen == nil or last < saidSeen then saidSeen = last end
	for n = math.max(saidSeen + 1, last - 15), last do
		local k = "proxchat.said." .. (n % 16) .. "."
		local mode = GetString(k .. "mode")
		if GetString(k .. "agent") == "" and GetString(k .. "channel") == "" and mode ~= "global" and mode ~= "g"
			and not GetBool(k .. "lobby") then
			local r = GetFloat(k .. "radius")
			if r <= 0 then r = 25 end
			local p = GetInt(k .. "player")
			out[#out + 1] = {pos = Vec(GetFloat(k .. "x"), GetFloat(k .. "y"), GetFloat(k .. "z")), reach = math.min(r, 60),
				who = (p ~= 0 and IsPlayerValid(p)) and p or nil}
		end
	end
	saidSeen = last
	for _, q in ipairs(ACPrey.all()) do                             -- villagers and soldiers: their own noise
		if not ACPrey.isPlayer(q) then
			local nz = ACPrey.noise(q)
			if nz > 0.03 then out[#out + 1] = {pos = ACPrey.feet(q), reach = nz * AC_VIL_REACH, who = q} end
		end
	end
	return out
end

local function sense(s, noises, t)
	local best, bestScore = nil, 0
	for _, n in ipairs(noises) do
		local d = math.max(1, dist(n.pos, torsoPos(s)))
		local sc = n.reach / d
		if sc > bestScore then best, bestScore = n, sc end
	end
	for _, q in ipairs(ACPrey.all()) do                             -- touch: whoever is right against it
		local feet = ACPrey.feet(q)
		if flatDist(feet, s.pos) < AC_BUMP and math.abs(feet[2] - s.pos[2]) < 2.5 and 6 > bestScore then
			best, bestScore = {pos = feet, reach = 6, who = q}, 6
		end
	end
	if not best or bestScore < 1 then return end
	-- (the same one heard again, or something near where it last heard: it hunts)
	local again = s.heard and t - s.heard.t < 8 and ((best.who and best.who == s.heard.who) or dist(best.pos, s.heard.pos) < 12)
	s.heard = {pos = VecCopy(best.pos), t = t, who = best.who, score = bestScore}
	if s.state == "hunt" then return end
	if bestScore >= AC_HUNT_SCORE or again then setState(s, "hunt") else setState(s, "investigate") end
end

----- heartbeats: barely moved for AC_BEAT_STILL s and nothing fresh heard - it senses where the nearest prey roughly is
----- (2-6.5 m off, more the further away) and goes to look; a place it can't strike at, only listen at

local function heartbeat(s, t)
	if s.air or s.climb or s.lad or s.hang then s.stillAt = nil; return end
	if not s.stillAt or flatDist(s.pos, s.stillAt) > AC_BEAT_DRIFT or math.abs(s.pos[2] - s.stillAt[2]) > 1.0 then
		s.stillAt, s.stillT = VecCopy(s.pos), t
		return
	end
	if t - s.stillT < AC_BEAT_STILL then return end
	s.stillT = t                                                       -- (the next one after another AC_BEAT_STILL s)
	if s.heard and t - s.heard.t < 4 and not s.heard.beat then return end
	local best, bd = nil, AC_BEAT_RANGE
	for _, q in ipairs(ACPrey.all()) do
		local d = dist(ACPrey.feet(q), s.pos)
		if d < bd then best, bd = q, d end
	end
	if not best then return end
	local f = ACPrey.feet(best)
	-- (on its own side of them, within 60 degrees: a place behind them took its path right through a still player in the
	-- mock, and the touch got them struck)
	local a = math.atan2(s.pos[1] - f[1], s.pos[3] - f[3]) + rnd(-1, 1) * math.pi / 3
	local r = AC_BEAT_ERR + AC_BEAT_ERR_PER * bd * rnd(0.5, 1)
	local at = Vec(f[1] + math.sin(a) * r, f[2] + 0.2, f[3] + math.cos(a) * r)
	s.heard = {pos = at, t = t, who = nil, score = 1, beat = true}
	s.beats = (s.beats or 0) + 1
	if s.state ~= "hunt" then setState(s, "investigate") end
end

----- deciding

local function think(s, t)
	local st = s.state
	if st == "hunt" or st == "investigate" then
		local h = s.heard
		local forget = st == "hunt" and AC_FORGET_HUNT or AC_FORGET_LOOK
		-- (on another level: the way there drops through floors and comes back up, out of earshot for a while - on Villa
		-- Gordon it was 24 m off on the level under the player's after its drop, and gave up after 7 s, rounds 8-10)
		if h and math.abs((h.ground or h.pos)[2] - s.pos[2]) > 2.5 then forget = math.max(forget, AC_FORGET_LEVEL) end
		if not h or t - h.t > forget then setState(s, "listen"); return end
		-- (there: on the sound's own floor, not under it - under a player it listened and stood still, in game and mock)
		local g = h.ground or h.pos
		if flatDist(h.pos, s.pos) < 1.6 and math.abs(g[2] - s.pos[2]) < 1.5 and t - h.t > 1.2 then setState(s, "listen") end
	elseif st == "listen" then
		if t > s.listenUntil then setState(s, "wander") end
	elseif st == "wander" then
		if not s.wanderGoal or t > s.wanderT or flatDist(s.wanderGoal, s.pos) < 1.5 then
			if s.wanderGoal and t <= s.wanderT then setState(s, "listen"); s.wanderGoal = nil; return end
			local base = (s.heard and math.random() < 0.4) and s.heard.pos or s.pos   -- (back toward where it last heard)
			local a, r = rnd(0, 2 * math.pi), rnd(10, 28)
			local g = floorAt(Vec(base[1] + math.sin(a) * r, base[2], base[3] + math.cos(a) * r), 6, 10)
			s.wanderGoal = g or s.pos
			s.wanderT = t + rnd(12, 25)
		end
	end
end

local function goalOf(s)
	if s.state == "hunt" or s.state == "investigate" then                -- (the floor under the sound: a voice is up in the air)
		local h = s.heard
		if not h then return nil end
		if not h.ground then h.ground = floorAt(h.pos, 0.6, 4) or h.pos end
		return h.ground
	end
	if s.state == "wander" then return s.wanderGoal end
	return nil
end

----- the path

local function straightOk(s, goal)
	local d = flatDist(goal, s.pos)
	if d > 25 or math.abs(goal[2] - s.pos[2]) > 1.2 then return false end
	local o = VecAdd(s.pos, Vec(0, 0.9, 0))
	local to = VecAdd(goal, Vec(0, 0.9, 0))
	local v = VecSub(to, o)
	local l = VecLength(v)
	if l < 0.1 then return true end
	return not ray(o, VecScale(v, 1 / l), l, 0.35)
end

local function aimAt(s, goal, t)
	local d = flatDist(goal, s.pos)
	-- (close across AND at its height: right under a player 12 m up it dropped a 55 m way up and stood there - in game,
	-- Villa Gordon and Marina, 2026-12-13)
	if d < 1.2 and math.abs(goal[2] - s.pos[2]) < 1.2 then s.path = nil; return goal end
	if t >= (s.straightT or 0) then
		s.straightT = t + 0.3
		s.straight = straightOk(s, goal)
	end
	if s.straight then s.path = nil; return goal end
	-- (a working route is kept 20 s: replanned every 6 s from where it stood, each plan was another detour and it went back
	-- and forth under a player 10 m up - Cullington, 2026-12-13)
	local replan = not s.planGoal or dist(s.planGoal, goal) > math.max(2, 0.2 * d) or t - s.planT > (s.planOk and s.path and 20 or 6) or s.replan
	if replan and not s.planning and t >= (s.planHold or 0) then
		ACNav.request(s.id, s.pos, goal)
		s.planGoal, s.planT, s.planning, s.replan = VecCopy(goal), t, true, false
	end
	if s.planning then
		local r = ACNav.result(s.id)
		if r then
			s.planning = false
			s.planOk = r.ok
			s.planInfo = r                                              -- (the tests read how it went)
			if #r.points >= 2 then s.path, s.pathI = r.points, 1
			else s.path, s.planHold = nil, t + 1.5 end
		end
	end
	local P = s.path
	if P then
		local i = s.pathI
		for j = i + 1, math.min(#P, i + 4) do
			if P[j].lad or P[j].tear then break end                    -- (never past a ladder or a hole: climbed, clawed)
			if flatDist(P[j], s.pos) < flatDist(P[i], s.pos) then i = j end
		end
		while i < #P and not P[i].tear and flatDist(P[i], s.pos) < 0.9 and math.abs(P[i][2] - s.pos[2]) < 1.0 do i = i + 1 end
		s.pathI = i
		if i >= #P and flatDist(P[i], s.pos) < 1.0 and math.abs(P[i][2] - s.pos[2]) < 1.0 then
			if s.planOk then return goal end
			s.pathEnd = true                                           -- (as far as the floor goes: it breaks through)
			return goal
		end
		return P[i]
	end
	return goal
end

----- striking

local function swipeStart(s, at, tear)
	s.act = {kind = (s.actN % 2 == 0) and "swing_l" or "swing_r", t0 = now(), at = VecCopy(at), done = false, tear = tear}
	s.actN = s.actN + 1
	s.actKind = s.act.kind
	s.nextSwipe = now() + AC_SWIPE_CD
	local d = VecSub(at, s.pos)
	d[2] = 0
	if VecLength(d) > 0.1 then s.yaw = yawTo(d) end
end

-- the blow lands: the prey nearest the line it struck along, in reach; else the wall it struck
local function swipeLand(s)
	local head = headPos(s)
	local aim = VecNormalize(VecSub(VecAdd(s.act.at, Vec(0, 1.1, 0)), head))
	local best, bd = nil, 1e9
	for _, q in ipairs(ACPrey.all()) do
		local v = VecSub(ACPrey.chest(q), head)
		local d = VecLength(v)
		if d <= AC_REACH and VecDot(VecScale(v, 1 / math.max(d, 0.01)), aim) >= AC_CONE and d < bd then
			local dd = VecNormalize(v)
			if not ray(head, dd, math.max(0, d - 0.8), 0.1) then best, bd = q, d end
		end
	end
	if best then
		ACPrey.hurt(best, AC_HIT, s.pos, 6, "clicker_" .. s.id)
		s.lastHitT = now()
		return
	end
	local hit, d, _, shape = ray(head, aim, AC_SWIPE_RANGE, 0.1)  -- claws into what it struck
	if hit then
		local p = VecAdd(head, VecScale(aim, d + 0.3))
		-- (the floor it stands on only on purpose: a blow at a sound on its own floor clawed a hole under itself and it
		-- fell back down where it had climbed from - in the mock, 2026-12-13)
		if not s.act.tear and p[2] < s.pos[2] + 0.1 and flatDist(p, s.pos) < 2.8 then return end
		-- (never a ladder: it climbs them - its blows at what blocked its knees broke the test's ladder on 3 maps, 2026-12-13)
		local lb = shape and shape ~= 0 and GetShapeBody(shape) or 0
		if shape and shape ~= 0 and (HasTag(shape, "ladder") or (lb ~= 0 and HasTag(lb, "ladder"))) then return end
		if nearLadder(p, AC_HOLE[1] + 0.3) then return end
		MakeHole(p, AC_HOLE[1], AC_HOLE[2], AC_HOLE[3])
		s.holeAt, s.holeT = VecCopy(p), now()
		ACNav.forget(p, 2.5)
		local b = shape and shape ~= 0 and GetShapeBody(shape) or 0
		if b ~= 0 and IsBodyDynamic(b) then
			local m = GetBodyMass(b)
			local k = m > AC_SHOVE_MASS and AC_SHOVE_MASS / m or 1
			SetBodyVelocity(b, VecAdd(GetBodyVelocity(b), VecScale(aim, AC_SHOVE * k)))
		end
	end
end

local function canStrike(s, t)
	if s.act or t < s.nextSwipe or s.air then return false end
	local h = s.heard
	if h and not h.beat and t - h.t < AC_FRESH and (s.state == "hunt" or s.state == "investigate") then
		local d = flatDist(h.pos, s.pos)
		local g = h.ground or h.pos                                     -- (the floor under it: a voice is up in the air)
		local up = g[2] - s.pos[2]
		if d <= AC_STRIKE_AT and up > -3.5 and up < 3.5 then
			-- (above it: only a blow that can land - else it gets up there instead of clawing at the ledge's edge)
			if up < 1.2 then return h.pos end
			local head = headPos(s)
			local v = VecSub(VecAdd(g, Vec(0, 1.1, 0)), head)
			local l = VecLength(v)
			if l <= AC_REACH and not ray(head, VecScale(v, 1 / math.max(l, 0.01)), math.max(0, l - 0.8), 0.1) then return h.pos end
		end
	end
	return false
end

----- moving (60 Hz)

local function stepBody(s, aim, want, dt)
	local k = want > s.speed and 6 or 12
	s.speed = s.speed + (want - s.speed) * math.min(1, k * dt)
	if aim then
		local d = VecSub(aim, s.pos)
		d[2] = 0
		if VecLength(d) > 0.05 then
			local da = angDiff(s.yaw, yawTo(d))
			local turn = AC_TURN * dt
			s.yaw = s.yaw + math.max(-turn, math.min(turn, da))
		end
	end
	local f = fwdOf(s.yaw)
	local headway = 1
	if aim then
		local d = VecSub(aim, s.pos)
		d[2] = 0
		local l = VecLength(d)
		if l > 0.05 then headway = math.max(0.1, VecDot(f, VecScale(d, 1 / l))) end
	end
	local step = s.speed * dt * headway
	if step < 0.0005 then
		local fl, inside = floorAt(s.pos, 0.6, 0.6)
		if fl then s.pos = fl elseif not inside then s.air, s.vel = true, Vec(0, 0, 0) end   -- (standing: on the floor, or falling)
		s.blocked = false
		return
	end
	local knee = VecAdd(s.pos, Vec(0, 0.9, 0))
	-- (a thin ray: no fatter than the plan's own check, or a path along a wall can never be walked - seen on Villa Gordon)
	local hit, hd, hn, bsh = ray(knee, f, step + 0.2, 0.12)
	if hit then s.blockAt, s.blockT = VecAdd(knee, VecScale(f, hd)), now() end
	-- loose things it could throw (a door, furniture: up to AC_SHOVE_MASS) are shoved along and walked through; the
	-- swipe from its head passes over a door, so a door stopped it for good (in-game run on Villa Gordon, 2026-12-12)
	local shoved = {}
	for _ = 1, 3 do
		local bb = (hit and bsh and bsh ~= 0) and GetShapeBody(bsh) or 0
		if bb == 0 or not IsBodyDynamic(bb) or GetBodyMass(bb) > AC_SHOVE_MASS then break end
		local v = GetBodyVelocity(bb)
		local push = s.speed + 1.5 - VecDot(v, f)
		if push > 0 then SetBodyVelocity(bb, VecAdd(v, VecScale(f, push))) end
		shoved[#shoved + 1] = bb
		acMask()
		for _, ob in ipairs(shoved) do QueryRejectBody(ob) end
		hit, hd, hn, bsh = QueryRaycast(knee, f, step + 0.2, 0.12)
	end
	local dir = f
	if hit then
		s.blocked, s.blockWhy = true, "knee"
		local bb = (bsh and bsh ~= 0) and GetShapeBody(bsh) or 0      -- (what stopped it: the tests read it)
		s.blockBy = bb ~= 0 and (IsBodyDynamic(bb) and "dynamic" or "static") or "?"
		-- it slides along what is in its way (the part of its step across the wall's face), if that way is clear
		local slide = hn and Vec(f[1] - hn[1] * VecDot(f, hn), 0, f[3] - hn[3] * VecDot(f, hn)) or Vec(0, 0, 0)
		local sl = VecLength(slide)
		if sl > 0.2 and not ray(knee, VecScale(slide, 1 / sl), step * sl + 0.2, 0.12) then
			dir, step = VecScale(slide, 1 / sl), step * sl
		else
			step = math.max(0, math.min(step, hd - 0.2))
		end
	else
		s.blocked = false
	end
	local cand = VecAdd(s.pos, VecScale(dir, step))
	local fl, inside = floorAt(cand, 0.9, 1.0)
	if not fl and inside then                                      -- (that step would put it inside something: a bar at its
		s.blocked, s.blockWhy = true, "inside"                         --  knees - what its unsticking blow goes for: wedged on a
		s.blockAt, s.blockT = VecAdd(cand, Vec(0, 0.9, 0)), now()      --  frame it struck the floor ahead, 30 s, Villa Gordon)
		return
	end                    -- (that step would put it inside something)
	if not fl then                                                 -- nothing under it: it falls
		s.falls = (s.falls or 0) + 1
		s.air, s.vel = true, VecScale(f, s.speed)
		s.pos = cand
		return
	end
	if fl[2] - s.pos[2] > 0.85 then                               -- (too high a step: in its way - or a ledge to pull up on)
		s.blocked, s.blockWhy = true, "high"
		if fl[2] - s.pos[2] <= AC_MANTLE then s.ledge = fl end
		return
	end
	s.pos = fl
end

local function airBody(s, dt)
	s.vel[2] = s.vel[2] - 10 * dt
	local d = VecScale(s.vel, dt)
	local np = VecAdd(s.pos, d)
	if s.vel[2] <= 0 then
		local fl = floorAt(np, 0.5 + math.abs(d[2]), 0.05)
		if fl then
			s.pos, s.air, s.vel, s.speed = fl, false, Vec(0, 0, 0), 0
			s.landT = now()
			s.path, s.planGoal = nil, nil
			return
		end
	end
	s.pos = np
	if s.pos[2] < -200 then die(s) end
end

----- pulling itself up a ledge (AC_MANTLE m at most): up along the wall, then over onto it

-- higher than its pull-up: a leap first (ballistic, up to the edge at its chest), then the pull-up over it
local function startClimb(s, to)
	local dy = to[2] - s.pos[2]
	local rise = dy > AC_MANTLE and dy - AC_LEAP_EDGE or 0
	local pull = dy - rise
	-- (a railing or a parapet on the edge: over it, up to AC_VAULT higher - Villa Gordon's roofs, 2026-12-13)
	local over, hd = 0, flatDist(to, s.pos)
	if hd > 0.1 and ray(Vec(s.pos[1], to[2] + 0.6, s.pos[3]), Vec((to[1] - s.pos[1]) / hd, 0, (to[3] - s.pos[3]) / hd), hd, 0.2) then over = AC_VAULT end
	s.climb = {a = VecCopy(s.pos), b = VecCopy(to), t0 = now(), dur = (rise > 0 and 0.35 or 0.5) + 0.25 * (pull + over), dy = pull,
		rise = rise, over = over, jt = rise > 0 and math.sqrt(2 * rise / 10) or 0}
	s.leaps = (s.leaps or 0) + (rise > 0 and 1 or 0)
	local d = VecSub(to, s.pos)
	d[2] = 0
	if VecLength(d) > 0.05 then s.yaw = yawTo(d) end
	s.speed, s.ledge = 0, nil
end

local function climbStep(s, t)
	local c = s.climb
	local tt = t - c.t0
	if tt < c.jt then                                              -- (the leap: slowing as it rises, as a jump does)
		local u = 1 - tt / c.jt
		s.pos = Vec(c.a[1], c.a[2] + c.rise * (1 - u * u), c.a[3])
		return
	end
	local k = (tt - c.jt) / c.dur
	if k >= 1 then
		s.pos, s.climb = VecCopy(c.b), nil
		s.stuckT, s.stuckD, s.straightT = t, 1e9, 0
		return
	end
	if k < 0.7 then
		s.pos = Vec(c.a[1], c.a[2] + c.rise + (c.dy + c.over) * (k / 0.7), c.a[3])
	else
		local u = (k - 0.7) / 0.3
		s.pos = Vec(c.a[1] + (c.b[1] - c.a[1]) * u, c.b[2] + c.over * (1 - u), c.a[3] + (c.b[3] - c.a[3]) * u)
	end
end

-- a wall in its way: the top of it just beyond, if it is a ledge it can pull itself onto (room above it, and above
-- the clicker for the climb)
local function ledgeAhead(s)
	local f = fwdOf(s.yaw)
	local p = VecAdd(s.pos, VecScale(f, 1.0))
	local fl = floorAt(Vec(p[1], s.pos[2], p[3]), AC_LEAP + 0.4, -0.85)
	if not fl then return nil end
	local dy = fl[2] - s.pos[2]
	if dy <= 0.85 or dy > AC_LEAP then return nil end
	if ray(VecAdd(s.pos, Vec(0, 0.5, 0)), Vec(0, 1, 0), dy + 1.0, 0.25) then return nil end
	if ray(VecAdd(fl, Vec(0, 0.5, 0)), Vec(0, 1, 0), 1.3, 0.3) then return nil end
	-- (a wall along that edge, too tall to vault: no pull-up through it - in the mock it climbed through a 2.5 m wall
	-- round a block's top; the second value is a spot to hang at and claw through it from)
	local hd = flatDist(fl, s.pos)
	if hd > 0.1 then
		local v = VecScale(Vec(fl[1] - s.pos[1], 0, fl[3] - s.pos[3]), 1 / hd)
		if ray(Vec(s.pos[1], fl[2] + 0.6, s.pos[3]), v, hd, 0.2) and (dy + AC_VAULT > AC_LEAP + 0.5
			or ray(VecAdd(s.pos, Vec(0, 0.5, 0)), Vec(0, 1, 0), dy + 1.1 + AC_VAULT, 0.25)
			or ray(Vec(s.pos[1], fl[2] + 0.6 + AC_VAULT, s.pos[3]), v, hd, 0.2)) then
			return nil, {p = VecCopy(s.pos), fl = fl, dir = v, r = hd}
		end
	end
	return fl
end

-- the floor it hunts is above and close, and no plan got it there (the search gave up, or ended under it): up at it
-- from a take-off spot on its own level round that floor, 1-3.5 m out - the nearest to it with a clear shaft over it,
-- clear across at the floor's height (or over a railing), room on the floor. Round the floor, not round itself: under a
-- canopy every spot near it is roofed over (in game, Villa Gordon, 2026-12-13). The user, 2026-12-13: "It's got a good
-- jump, so why can't it jump up to where the player is?" Returns the floor and the take-off spot; s.leapWhy says why not
local LEAP_R = {0, 1.2, 1.8, 2.4, 3.0, 3.5}
local function leapAt(s, goal)
	local dy = goal[2] - s.pos[2]
	local d = flatDist(goal, s.pos)
	if dy <= 0.85 or dy > AC_LEAP or d > 7 then s.leapWhy = "range"; return nil end
	local fl = floorAt(goal, 0.4, 0.4)
	if not fl or ray(VecAdd(fl, Vec(0, 0.5, 0)), Vec(0, 1, 0), 1.3, 0.3) then s.leapWhy = "noroom"; return nil end
	dy = fl[2] - s.pos[2]
	local vault = dy + AC_VAULT <= AC_LEAP + 0.5
	local cands = {}
	for _, r in ipairs(LEAP_R) do
		for i = 0, (r == 0 and 0 or 11) do
			local a = i / 12 * 2 * math.pi
			local x, z = fl[1] + math.sin(a) * r, fl[3] + math.cos(a) * r
			cands[#cands + 1] = {x = x, z = z, r = r, d = (x - s.pos[1]) ^ 2 + (z - s.pos[3]) ^ 2}
		end
	end
	table.sort(cands, function(u, v) return u.d < v.d end)
	local why, claw = nil, nil
	s.leapRoof, s.leapClaw = nil, nil
	for _, c in ipairs(cands) do
		local w = nil
		local f = nil
		if ray(Vec(c.x, s.pos[2] + 0.5, c.z), Vec(0, 1, 0), dy + 1.0, 0.25) then  -- (roofed over: no need to look further)
			w = "shaft"
			if c.r == 0 then s.leapRoof = true end                     -- (right under the floor it hunts)
		else
			f = floorAt(Vec(c.x, s.pos[2], c.z), 0.9, 1.0)
			if not f or math.abs(f[2] - s.pos[2]) > 0.6 then w = "nofloor" end
		end
		if not w then
			local p = f
			local up = fl[2] - p[2]
			if ray(VecAdd(p, Vec(0, 0.5, 0)), Vec(0, 1, 0), up + 1.0, 0.25) then w = "shaft"
			else
				local acr, v = false, nil
				if c.r > 0.1 then
					v = VecScale(Vec(fl[1] - p[1], 0, fl[3] - p[3]), 1 / c.r)
					if ray(Vec(p[1], fl[2] + 0.6, p[3]), v, c.r, 0.2) then
						if not vault or ray(VecAdd(p, Vec(0, 0.5, 0)), Vec(0, 1, 0), up + 1.1 + AC_VAULT, 0.25)
							or ray(Vec(p[1], fl[2] + 0.6 + AC_VAULT, p[3]), v, c.r, 0.2) then acr = true end
					end
				end
				-- (and the walk there: on its own floor all the way, nothing at its knees - straight off a terrace's
				-- edge, it fell 4 m - in game, Villa Gordon, 2026-12-13)
				if not w then
					local v = VecSub(Vec(p[1], s.pos[2], p[3]), s.pos)
					local l = VecLength(v)
					if l > 0.3 then
						local k0 = VecAdd(s.pos, Vec(0, 0.9, 0))
						if ray(k0, VecScale(v, 1 / l), l, 0.12) then w = "walk" end
						for j = 1, math.floor(l / 0.5) do
							if w then break end
							local q = floorAt(VecAdd(s.pos, VecScale(v, j * 0.5 / l)), 0.9, 1.0)
							if not q or math.abs(q[2] - s.pos[2]) > 0.6 then w = "edge" end
						end
					end
				end
				if not w and not acr then s.leapWhy = nil; return fl, p end
				-- (only a wall across the top in the way: the nearest such spot, to leap up and claw through it from
				-- the hang - Marina, round 7: a wall too tall to vault at the edge, 40 s under the player)
				if not w then w = "across"; claw = claw or {p = p, fl = fl, dir = v, r = c.r} end
			end
		end
		why = why or w
	end
	s.leapWhy, s.leapClaw = why, claw
	return nil
end

-- up beside that wall, hanging at the height of the floor beyond it: claws at the wall (3 blows at most), and over
-- onto the floor once it is open; else it lets go (and leaves that spot alone a while)
local function clawKey(k) return string.format("%.0f,%.0f,%.0f", k.p[1], k.p[2], k.p[3]) end
local function clawOk(s, k, t) return t >= ((s.clawBan or {})[clawKey(k)] or 0) end
local function startHang(s, k)
	s.hang = {fl = k.fl, dir = k.dir, r = k.r, n = 0, untilT = now() + 8, key = clawKey(k)}
	s.hangs = (s.hangs or 0) + 1
	startClimb(s, Vec(k.p[1], k.fl[2], k.p[3]))
end

local function hangStep(s, t)
	local h = s.hang
	if s.act then
		local a = s.act
		if not a.done and t - a.t0 >= AC_SWIPE_HIT then a.done = true; swipeLand(s) end
		if t - a.t0 >= AC_SWIPE_T then s.act = nil end
		return
	end
	local v, top = h.dir, h.fl[2]
	if not ray(Vec(s.pos[1], top + 0.6, s.pos[3]), v, h.r, 0.2) then s.hang = nil; startClimb(s, h.fl); return end
	if h.n >= 3 or t > h.untilT then
		s.clawBan = s.clawBan or {}
		s.clawBan[h.key] = t + 20
		s.hang, s.air, s.vel = nil, true, Vec(0, 0, 0)
		return
	end
	if t >= s.nextSwipe then
		h.n = h.n + 1
		s.hangClaws = (s.hangClaws or 0) + 1
		local r = math.min(h.r, 1.2)
		swipeStart(s, Vec(s.pos[1] + v[1] * r, top - 0.2, s.pos[3] + v[3] * r), true)
	end
end

----- ladders and climbable patches (acnav.lua finds them from Clamber's marks): onto the rung line, along it facing
----- the rungs, off onto the floor at the far end

AC_LADDER_SPEED = 2.2                                          -- m/s along a ladder (a strong creature: a human climbs ~1)

local function startLadder(s, to)
	local L, up = to.lad, to.up
	local base = VecSub(Vec(L.F[1], L.F[2], L.F[3]), VecScale(Vec(L.f[1], 0, L.f[3]), L.back))
	local function on(u) return VecAdd(base, VecScale(Vec(L.A[1], L.A[2], L.A[3]), u)) end
	s.lad = {pts = {on(up and 0 or L.sTop), on(up and L.sTop or 0), Vec(to[1], to[2], to[3])}, seg = 1, up = up}
	s.yaw = yawTo(Vec(L.f[1], 0, L.f[3]))
	s.speed = 0
end

local function ladderStep(s, dt)
	local c = s.lad
	local goal = c.pts[c.seg]
	local v = VecSub(goal, s.pos)
	local d = VecLength(v)
	local sp = c.seg == 2 and AC_LADDER_SPEED or 3
	if d <= sp * dt then
		s.pos = VecCopy(goal)
		c.seg = c.seg + 1
		if c.seg > 3 then s.lad = nil; s.stuckT, s.stuckD, s.straightT = now(), 1e9, 0 end
		return
	end
	s.pos = VecAdd(s.pos, VecScale(v, sp * dt / d))
end

local function update(s, dt)
	local t = now()
	if not s.alive then
		if s.hang then s.hang, s.air, s.vel = nil, true, Vec(0, 0, 0) end
		if s.air then airBody(s, dt) end
		return
	end
	if s.air then airBody(s, dt); return end
	if s.climb then climbStep(s, t); return end
	if s.hang then hangStep(s, t); return end
	if s.lad then ladderStep(s, dt); return end
	if s.act then
		local a = s.act
		if not a.done and t - a.t0 >= AC_SWIPE_HIT then a.done = true; swipeLand(s) end
		if t - a.t0 >= AC_SWIPE_T then s.act = nil end
		s.speed = 0
		if not floorAt(s.pos, 0.6, 0.6) then s.air, s.vel, s.act = true, Vec(0, 0, 0), nil end   -- (the floor went: it falls)
		return
	end
	local strike = canStrike(s, t)
	if strike then swipeStart(s, strike); return end
	local goal = goalOf(s)
	local aim = goal and aimAt(s, goal, t) or nil
	local base = ({wander = AC_WANDER, investigate = AC_PROWL, hunt = AC_WALK})[s.state] or 0
	s.running = false
	if s.state == "hunt" and goal and flatDist(goal, s.pos) > 6 and s.stam > 0.3 and not s.tired then
		base, s.running = AC_RUN, true
	end
	if s.running then
		s.stam = s.stam - dt
		if s.stam <= 0 then s.stam, s.tired = 0, true end
	else
		s.stam = math.min(AC_STAMINA, s.stam + AC_STAMINA_REGEN * dt)
		if s.tired and s.stam > AC_STAMINA * 0.5 then s.tired = false end
	end
	local want = aim and base or 0
	if aim and s.planning and not s.path and not s.straight then want = want * 0.5 end
	local P = s.path
	if aim and P and s.pathI and s.pathI > 1 and P[s.pathI] and P[s.pathI].lad and aim == P[s.pathI] then
		local st = P[s.pathI - 1]                                       -- (a ladder next: to its near end, then up or down it)
		if flatDist(st, s.pos) < 1.0 and math.abs(st[2] - s.pos[2]) < 0.9 then startLadder(s, P[s.pathI]); return end
		aim = st
	end
	-- a hole in the plan (acnav's tear links): from the point under / over it, claw through the slab - up: the ceiling over
	-- it, then the leap through; down: the floor at its feet, then the drop. Something it can't break: 4 blows, then that
	-- step is forgotten and it plans again
	if aim and P and s.pathI and s.pathI > 1 and P[s.pathI] and P[s.pathI].tear and aim == P[s.pathI] then
		local st, to = P[s.pathI - 1], P[s.pathI]
		local tk = string.format("%.0f,%.0f,%.0f,%s", st[1] * 2, st[2] * 2, st[3] * 2, tostring(to.up))   -- (per spot, over plans)
		if s.tearKey ~= tk then s.tearKey, s.tearTries = tk, 0 end
		if flatDist(st, s.pos) < 0.8 and math.abs(st[2] - s.pos[2]) < 0.9 then
			s.speed = 0
			if to.up and not ray(VecAdd(s.pos, Vec(0, 0.5, 0)), Vec(0, 1, 0), to[2] - s.pos[2] + 1.0, 0.25) then
				-- (the hole took the floor straight over it: up through it, onto the floor beside it)
				local land = nil
				for _, r in ipairs({1.6, 2.0, 2.4}) do
					for i = 0, 7 do
						if not land then
							local a = i / 8 * 2 * math.pi
							local f = floorAt(Vec(s.pos[1] + math.sin(a) * r, to[2], s.pos[3] + math.cos(a) * r), 0.5, 0.5)
							if f and math.abs(f[2] - to[2]) < 0.4 and ray(VecAdd(f, Vec(0, 0.3, 0)), Vec(0, -1, 0), 0.5, 0)
								and not ray(VecAdd(f, Vec(0, 0.5, 0)), Vec(0, 1, 0), 1.3, 0.3)
								and not ray(Vec(s.pos[1], f[2] + 0.6, s.pos[3]), VecNormalize(Vec(f[1] - s.pos[1], 0, f[3] - s.pos[3])), r, 0.2) then
								land = f
							end
						end
					end
				end
				startClimb(s, land or to)
				return
			end
			if not to.up and not floorAt(s.pos, 0.6, 0.6) then s.air, s.vel = true, Vec(0, 0, 0); return end
			if t >= s.nextSwipe then
				if s.tearTries >= 4 then
					ACNav.banTear(st)
					s.tearKey = nil                                         -- (the next spot gets its own 4 blows)
					ACNav.forget(s.pos, 2)
					s.path, s.replan = nil, true
					return
				end
				s.tearTries = s.tearTries + 1
				s.tearUps = (s.tearUps or 0) + 1
				swipeStart(s, to.up and Vec(s.pos[1], to[2] - 0.3 - 1.1, s.pos[3]) or VecAdd(s.pos, Vec(0, -1.4, 0)), true)
			end
			return
		end
		aim = st
	end
	if s.takeoff then
		local k = s.takeoff
		if t > k.t or not goal then s.takeoff = nil
		elseif flatDist(k.p, s.pos) < 0.3 then
			s.takeoff = nil
			if k.claw then startHang(s, k.claw) else startClimb(s, k.fl) end
			return
		else aim, want = k.p, math.max(want, AC_PROWL) end
	end
	local onPath = aim and s.path and aim == s.path[s.pathI]            -- (only a planned floor point is a ledge to climb)
	if onPath and aim[2] - s.pos[2] > 0.85 and aim[2] - s.pos[2] <= AC_LEAP + 0.3 and flatDist(aim, s.pos) < 1.8 then
		startClimb(s, aim)
		return
	end
	s.ledge = nil
	stepBody(s, aim, want, dt)
	-- a drop over a railing (the nav plans drops over parapets up to AC_VAULT): its walk stops at the rail, so it hops it.
	-- Wedged at a glass railing on Villa Gordon's roof edge for 30 s, its drop planned right over it (2026-12-13)
	local nx = s.blocked and s.path and s.pathI and s.path[s.pathI]
	if nx and not nx.lad and not nx.tear and nx[2] < s.pos[2] - 1.0 and flatDist(nx, s.pos) < 4 and flatDist(nx, s.pos) > 0.3
		and t >= (s.hopT or 0) then
		s.hopT = t + 1.0
		local dir = VecNormalize(Vec(nx[1] - s.pos[1], 0, nx[3] - s.pos[3]))
		-- (clear over the rail at the nav's own vault height: 0.6 + AC_VAULT over its floor)
		if not ray(VecAdd(s.pos, Vec(0, 0.6 + AC_VAULT, 0)), dir, 1.4, 0.05) then
			s.hops = (s.hops or 0) + 1
			s.air, s.vel, s.blocked = true, VecAdd(VecScale(dir, 2.5), Vec(0, 6, 0)), false
			s.path, s.planGoal = nil, nil
			return
		end
	end
	-- its next point right under it (a hole that took it down too far, onto a slab over that point): claws the floor
	-- at its feet. Villa Gordon, round 7: 40 s on a slab 1.7 m over its next point (4 blows, then it plans again)
	local nb = s.path and s.pathI and s.path[s.pathI]
	if nb and not nb.lad and not nb.tear and nb[2] < s.pos[2] - 1.0 and flatDist(nb, s.pos) < 0.6 and floorAt(s.pos, 0.6, 0.6) then
		s.underT = s.underT or t
		if t - s.underT > 1.0 and t >= s.nextSwipe then
			s.digN = (s.digN or 0) + 1
			if s.digN > 4 then
				s.digN, s.underT = 0, nil
				ACNav.forget(s.pos, 2)
				s.path, s.planGoal, s.replan = nil, nil, true
				return
			end
			s.digs = (s.digs or 0) + 1
			swipeStart(s, VecAdd(s.pos, Vec(0, -1.4, 0)), true)
			return
		end
	else
		s.underT, s.digN = nil, 0
	end
	if s.ledge and goal and goal[2] > s.pos[2] + 0.5 then startClimb(s, s.ledge); return end
	if goal and goal[2] > s.pos[2] + 0.85 and (s.blocked or s.pathEnd or not s.path) and t >= (s.ledgeT or 0) then
		s.ledgeT = t + 0.5
		local fl, wk = nil, nil
		if s.blocked then fl, wk = ledgeAhead(s) end
		if fl then startClimb(s, fl); return end
		if wk and clawOk(s, wk, t) then startHang(s, wk); return end
		local p
		fl, p = leapAt(s, goal)
		if fl and flatDist(p, s.pos) < 0.3 then startClimb(s, fl); return end
		if fl then s.takeoff = {p = p, fl = fl, t = t + 3} end            -- (a step or two to its take-off spot first)
		local k = not fl and s.leapClaw
		if k and clawOk(s, k, t) then
			if flatDist(k.p, s.pos) < 0.3 then startHang(s, k); return end
			s.takeoff = {p = k.p, fl = k.fl, t = t + 3, claw = k}
		end
		-- right under the floor it hunts, in a leap's reach, and no spot round it to leap from: it tears its way up
		-- through that floor (a hole over its head, then the leap goes through it)
		if not fl and not s.takeoff and s.leapRoof and flatDist(goal, s.pos) < 2 and t >= s.nextSwipe then
			-- (1.6 m from the floor under the sound, its own side: a hole right under them would drop them, and the floor
			-- it leaps onto would be gone)
			local under = floorAt(goal, 0.4, 0.4) or goal
			local w = Vec(s.pos[1] - under[1], 0, s.pos[3] - under[3])
			if VecLength(w) < 0.3 then w = VecScale(fwdOf(s.yaw), -1) end
			w = VecScale(VecNormalize(w), 1.6)
			swipeStart(s, VecAdd(under, Vec(w[1], -1.1 - 0.3, w[3])), true)
			s.tearUps = (s.tearUps or 0) + 1
			return
		end
	end
	if not aim then s.stuckT, s.stuckD = t, 1e9; return end
	-- stuck: no headway toward the aim -> it tears through what is in the way (a swipe), forgets the cells, plans again
	local d = flatDist(aim, s.pos)
	if d < s.stuckD - 0.25 then
		s.stuckD, s.stuckT = d, t
	elseif want > 0.5 and t - s.stuckT > 1.2 then
		s.stuckT, s.stuckD = t, 1e9
		s.stuckN = s.stuckN + 1
		s.replan = true
		ACNav.forget(s.pos, 1.5)
		-- (at what stops its knees, if anything: a blow from its head at a point 3 m ahead passed over a low thing
		-- right in front of it, and it stood there - in game, Villa Gordon, 2026-12-13)
		if t >= s.nextSwipe then
			local at = (s.blockAt and t - s.blockT < 0.5) and VecSub(s.blockAt, Vec(0, 1.1, 0)) or VecAdd(s.pos, VecScale(fwdOf(s.yaw), 3))
			swipeStart(s, at)
		end
		if s.stuckN >= 4 then
			s.stuckN = 0
			if s.state == "wander" then s.wanderGoal = nil else setState(s, "listen") end
		end
	end
	if d > s.stuckD + 2 then s.stuckD = d end
	if s.pathEnd and goal and flatDist(goal, s.pos) < 6 and t >= s.nextSwipe then   -- (the plan ends at a wall: through it)
		s.pathEnd = false
		swipeStart(s, goal)
	end
end

----- hurt: every weapon

local function takeHits(dt)
	local t = now()
	for i = 1, GetEventCount("projectilehit") do
		local shape, point = GetEvent("projectilehit", i)
		local h = hitShapes[shape]
		if h and h.s.alive then damage(h.s, AC_DMG[h.part] or 8, nil) end
	end
	for i = 1, GetEventCount("explosion") do
		local point, strength = GetEvent("explosion", i)
		strength = strength or 1
		ACNav.forget(point, 2 + 2 * strength)
		for _, s in ipairs(list) do
			if s.alive then
				local d = dist(point, torsoPos(s))
				local r = 4 * strength
				if d < r then damage(s, AC_DMG.explosion * strength * (1 - d / r), point) end
			end
		end
	end
	for _, p in ipairs(GetAllPlayers()) do                          -- the game's sledge, one blow per swing
		if GetPlayerTool(p) == "sledge" and InputPressed("usetool", p) and GetPlayerHealth(p) > 0 and t - (sledgeT[p] or -100) >= 0.8 then
			sledgeT[p] = t
			local eye = GetPlayerEyeTransform(p)
			local fw = TransformToParentVec(eye, Vec(0, 0, -1))
			for _, s in ipairs(list) do
				if s.alive then
					local v = VecSub(torsoPos(s), eye.pos)
					local d = VecLength(v)
					if d < 3.2 and VecDot(VecScale(v, 1 / math.max(d, 0.01)), fw) > 0.6 then damage(s, AC_DMG.sledge, eye.pos) end
				end
			end
		end
		local sh = GetBool("mctools.torch." .. p) and GetInt("mctools.torch." .. p .. ".shape") or 0   -- the Tools Pack's torch
		local h = sh ~= 0 and hitShapes[sh] or nil
		if h and h.s.alive then damage(h.s, AC_DMG.torch * dt, GetPlayerTransform(p).pos) end
		local veh = GetPlayerVehicle(p)                              -- a car driven into it
		if veh ~= 0 and t >= (ramT[veh] or 0) then
			local vb = GetVehicleBody(veh)
			local vv = GetBodyVelocity(vb)
			local vp = GetVehicleTransform(veh).pos
			for _, s in ipairs(list) do
				if s.alive and flatDist(vp, s.pos) < 3.2 and math.abs(vp[2] - s.pos[2] - 1) < 2.5 and VecLength(vv) > 6 then
					ramT[veh] = t + 1
					damage(s, math.min(60, (VecLength(vv) - 6) * 6), vp)
				end
			end
		end
	end
	if GetBool("inventory.melee.hits") then                         -- the McPuppet Inventory's melee weapons
		local last = GetInt("inventory.melee.hit.last")
		if meleeSeen == nil then meleeSeen = last end
		for n = math.max(meleeSeen + 1, last - 15), last do
			local k = "inventory.melee.hit." .. (n % 16) .. "."
			local h = hitShapes[GetInt(k .. "shape")]
			local mid = not h and AC_MODEL_BODIES and AC_MODEL_BODIES[GetInt(k .. "body")] or nil   -- (or its drawn parts:
			if mid then                                                --  the host draws them too)
				for _, s in ipairs(list) do if s.id == mid then h = {s = s, part = "torso"} end end
			end
			local key = h and (GetInt(k .. "swing") .. ":" .. h.s.id) or nil
			if h and h.s.alive and not meleeSwing[key] then
				meleeSwing[key] = true
				local by = GetInt(k .. "attacker")
				damage(h.s, AC_DMG.melee * math.max(0, math.min(1, GetFloat(k .. "power"))),
					IsPlayerValid(by) and GetPlayerTransform(by).pos or nil)
			end
		end
		meleeSeen = last
	end
	local function ring(prefix, seen, amountOf)                     -- villagers' strikes, soldiers' rounds
		local last = GetInt(prefix .. ".last")
		if seen == nil or last < seen then seen = last end
		for n = math.max(seen + 1, last - 15), last do
			local k = prefix .. "." .. (n % 16) .. "."
			local id = tonumber(string.match(GetString(k .. "thing"), "^ac(%d+)$") or "")
			if id and not GetBool(k .. "handled") then              -- (handled: the squad put it in aiclicker.damage too)
				for _, s in ipairs(list) do
					if s.alive and s.id == id then
						local x, y, z = GetFloat(k .. "fx"), GetFloat(k .. "fy"), GetFloat(k .. "fz")
						if x == 0 and y == 0 and z == 0 then x, y, z = GetFloat(k .. "x"), GetFloat(k .. "y"), GetFloat(k .. "z") end
						damage(s, amountOf(k), Vec(x, y, z))
					end
				end
			end
		end
		return last
	end
	if GetFloat("villagers.beat") > t - 2 or GetBool("villagers.present") then
		strikeSeen = ring("villagers.strike", strikeSeen, function(k) return math.max(2, GetFloat(k .. "amount") * 0.5) end)
		shotSeen = ring("squad.shot", shotSeen, function(k) return GetFloat(k .. "amount") end)
	end
end

----- other mods: the Villagers mod (and the AI Squad, which reads the same keys); bullets of the squad by hit points

local function villagersInit()
	SetString("villagers.kind.clicker.name", "a clicker")
	SetString("villagers.kind.clicker.feel", "fear")
	SetString("villagers.kind.clicker.note", "a tall eyeless creature, twice a man's height, that clicks as it moves; blind, it hunts by sound - footsteps, voices, gunshots - and its claws tear through walls; whoever keeps still and silent, it passes by")
	SetFloat("villagers.kind.clicker.danger", 0.85)
	SetFloat("villagers.kind.clicker.flee", 25)
	SetString("villagers.kind.clicker.doing", "clicking, listening")
	SetString("villagers.kind.clicker.sound", "a rapid clicking")
	SetFloat("villagers.kind.clicker.hear", 25)
end

local function villagersTick()
	local live = {}
	for _, s in ipairs(list) do
		if s.alive then
			live[s.id] = true
			local k = "villagers.thing.ac" .. s.id .. "."
			SetString(k .. "kind", "clicker")
			SetFloat(k .. "x", s.pos[1]); SetFloat(k .. "y", s.pos[2]); SetFloat(k .. "z", s.pos[3])
			SetString(k .. "doing", AC_DOING[s.state] or "clicking")
			SetFloat(k .. "hear", s.state == "hunt" and 40 or 25)
			SetBool(k .. "gone", false)
		end
	end
	for id in pairs(vlThings) do
		if not live[id] then SetBool("villagers.thing.ac" .. id .. ".gone", true); vlThings[id] = nil end
	end
	for id in pairs(live) do vlThings[id] = true end
end

-- the Living Humans mod (lhlink.lua): its people see the clickers and fear them; what they swing at one hurts it
local function livingHumansTick()
	local out = {}
	for _, s in ipairs(list) do
		if s.alive then
			out[#out + 1] = {uid = "clicker_" .. s.id, pos = torsoPos(s), size = 3.4, body = s.boxes[1] and s.boxes[1].body,
				status = s.state, threat = s.state == "hunt" and 1 or 0.85}
		end
	end
	LHLink.publish("clicker", out)
	LHLink.swings(function()
		local pts = {}
		for _, s in ipairs(list) do
			if s.alive then
				for _, hb in ipairs(AC_HIT_BOXES) do pts[#pts + 1] = {pos = boxPos(s, hb), r = math.max(hb.size[1], hb.size[3]) * 0.05 + 0.15, ref = s} end
			end
		end
		return pts
	end, function(s, p, by)
		local h = LHLink.get(by)
		damage(s, AC_LH_BLOW, h and h.feet or p)
	end)
end

-- "id x y z r head;" per hit box, for mods whose bullets are their own ray tests (the AI Squad)
local function publishHitpoints()
	local out = {}
	for _, s in ipairs(list) do
		if s.alive then
			for _, hb in ipairs(AC_HIT_BOXES) do
				local p = boxPos(s, hb)
				local r = math.max(hb.size[1], hb.size[3]) * 0.05 + 0.15
				out[#out + 1] = string.format("%d %.2f %.2f %.2f %.2f %d;", s.id, p[1], p[2], p[3], r, hb.part == "head" and 1 or 0)
			end
		end
	end
	local str = table.concat(out)
	if str ~= hpLast then SetString("aiclicker.hitpoints", str); hpLast = str end
end

-- "x y z amount;" entries any mod may append to aiclicker.damage: the clicker within 2 m of the point takes it
local function takeApiDamage()
	local q = GetString("aiclicker.damage")
	if q == "" then return end
	SetString("aiclicker.damage", "")
	local n = 0
	for entry in string.gmatch(q, "[^;]+") do
		n = n + 1
		if n > 32 then break end
		local x, y, z, a = string.match(entry, "^%s*(%S+)%s+(%S+)%s+(%S+)%s+(%S+)%s*$")
		x, y, z, a = tonumber(x), tonumber(y), tonumber(z), tonumber(a)
		if x and y and z and a and a > 0 and a == a then
			local p = Vec(x, y, z)
			for _, s in ipairs(list) do
				if s.alive and flatDist(p, s.pos) < 2 and p[2] > s.pos[2] - 0.5 and p[2] < s.pos[2] + 4.2 then
					damage(s, math.min(a, AC_HP), nil)
					break
				end
			end
		end
	end
end

----- spawning

local function aliveCount()
	local n = 0
	for _, s in ipairs(list) do if s.alive then n = n + 1 end end
	return n
end

-- a floor far from every player (roaming clickers start out of earshot)
local function spawnSpot()
	local ps = GetAllPlayers()
	if #ps == 0 then return nil end
	local c = GetPlayerTransform(ps[math.random(#ps)]).pos
	for _ = 1, 24 do
		local a, r = rnd(0, 2 * math.pi), rnd(45, 90)
		local p = floorAt(Vec(c[1] + math.sin(a) * r, c[2] + 40, c[3] + math.cos(a) * r), 0, 120)
		if p and not IsPointInWater(VecAdd(p, Vec(0, 1, 0))) then
			local far = true
			for _, q in ipairs(ps) do if dist(GetPlayerTransform(q).pos, p) < 40 then far = false end end
			if far and not ray(VecAdd(p, Vec(0, 0.5, 0)), Vec(0, 1, 0), 3.1, 0.3) then return p end   -- (room to stand)
		end
	end
	return nil
end

local function spawnTick(t)
	for i = #respawnAt, 1, -1 do
		if t >= respawnAt[i] and aliveCount() < AC_MAX then
			local p = spawnSpot()
			if p then
				newClicker(p)
				table.remove(respawnAt, i)
			else
				respawnAt[i] = t + 5
			end
		end
	end
end

-- the spawn menu's marker (prefab/spawner.xml): counted down once it is put down (the menu's preview copy has every
-- shape at mask 0 - Dreadweaver's lesson), then a clicker where it stands
local function spawnMenu(t)
	local seen, out = {}, {}
	for _, b in ipairs(FindBodies("aiclickerspawn", true) or {}) do
		seen[b] = true
		if not markT0[b] then
			local shapes = GetBodyShapes(b) or {}
			local preview = #shapes > 0
			for _, sh in ipairs(shapes) do
				local _, mask = GetShapeCollisionFilter(sh)
				if (mask or 0) ~= 0 then preview = false end
			end
			if not preview then
				markT0[b] = t
				SetTag(b, "account")                                -- (taken on: prefab/spawner.lua says nothing)
			end
		end
		local t0 = markT0[b]
		if t0 then
			local p = GetBodyTransform(b).pos
			local left = AC_SPAWN_MARK_T - (t - t0)
			if left <= 0 then
				Delete(b)
				markT0[b] = nil
				if aliveCount() < AC_MAX then
					local yaw = rnd(0, 2 * math.pi)
					local ps = GetAllPlayers()
					if #ps > 0 then yaw = yawTo(VecSub(GetPlayerTransform(ps[1]).pos, p)) end
					local s = newClicker(floorAt(p, 1, 3) or p, yaw)
					s.roaming = false                                   -- (placed by hand: it doesn't come back)
				end
			else
				out[#out + 1] = {p[1], p[2], p[3], left}
			end
		end
	end
	for b in pairs(markT0) do if not seen[b] then markT0[b] = nil end end
	marks = out
end

----- publishing (every machine draws them: acview.lua)

local function publish(t)
	seq = seq + 1
	local out = {n = seq, t = t, c = {}, marks = marks}
	for i, s in ipairs(list) do
		out.c[i] = {id = s.id, alive = s.alive, x = s.pos[1], y = s.pos[2], z = s.pos[3], yaw = s.yaw, spd = s.speed,
			air = s.air, st = s.state, act = s.actN, ak = s.actKind, hiss = s.ev.hiss, hurt = s.ev.hurt, die = s.ev.die,
			run = s.running, lad = s.lad ~= nil}
		local c = s.climb
		if c and t - c.t0 < c.jt then out.c[i].air = true                -- (leaping: drawn in the air, then pulling up)
		elseif c then out.c[i].cl, out.c[i].cd, out.c[i].ch = t - c.t0 - c.jt, c.dur, c.dy end
	end
	shared.ac = out
end

----- callbacks

function Clicker.serverInit()
	list, hitShapes, hitBodies, nextId = {}, {}, {}, 1
	for _, b in ipairs(FindBodies("aiclickerhit", true) or {}) do Delete(b) end
	ACNav.init({cell = 0.5, head = 1.8, clear = 0.32, step = 0.8, budget = 400, maxNodes = 40000, expand = 150,
		mantle = AC_LEAP, drop = AC_DROP, vault = AC_VAULT, mask = AC_MASK})
	villagersInit()
	SetString("aiclicker.hitpoints", "")
	SetString("aiclicker.damage", "")
	SetBool("aiclicker.present", true)
	roam = HasKey("savegame.mod.roam") and GetInt("savegame.mod.roam") or 1
	respawnAt = {}
	for i = 1, roam do respawnAt[#respawnAt + 1] = 20 + (i - 1) * 10 end
	shared.ac = {n = 0, t = 0, c = {}, marks = {}}
end

function Clicker.serverTick(dt)
	local t = now()
	ACPrey.dirty()
	ACNav.tick()
	hearWorldFrame()
	hearPlayersFrame()
	spawnTick(t)
	if math.floor(t * 10) ~= math.floor((t - dt) * 10) then spawnMenu(t) end
	takeHits(dt)
	takeApiDamage()
	local doSense = t - senseT >= 1 / AC_SENSE_HZ
	if doSense then
		senseT = t
		local noises = gatherNoises()
		for _, s in ipairs(list) do
			if s.alive then sense(s, noises, t); heartbeat(s, t); think(s, t) end
		end
	end
	for i = #list, 1, -1 do
		local s = list[i]
		if s.alive then
			boxesMove(s)
		elseif t - s.deadT > AC_CORPSE_T then
			table.remove(list, i)
			if s.roaming ~= false and #respawnAt + aliveCount() < roam then respawnAt[#respawnAt + 1] = t + AC_RESPAWN_T end
		end
	end
	publishHitpoints()
	livingHumansTick()
	if t - vlT >= 0.5 then vlT = t; villagersTick() end
	if t - maskT > 0.25 then                                        -- players walk through its boxes and its drawn parts
		maskT = t
		for _, p in ipairs(GetAllPlayers()) do
			local m = GetPlayerParam("CollisionMask", p)
			if type(m) == "number" then
				local want = m
				if math.floor(want / AC_LAYER) % 2 == 1 then want = want - AC_LAYER end
				if math.floor(want / AC_MODEL_LAYER) % 2 == 1 then want = want - AC_MODEL_LAYER end
				if want ~= m then SetPlayerParam("CollisionMask", want, p) end
			end
		end
	end
	if t - pubT >= 1 / AC_PUBLISH_HZ then pubT = t; publish(t) end
end

function Clicker.serverUpdate(dt)
	for _, s in ipairs(list) do update(s, dt) end
end

-- (tests) the clickers' own states
function Clicker.list() return list end
function Clicker.spawnAt(p, yaw) return newClicker(p, yaw) end
