-- acview.lua: ClickerView, every machine draws the AI clickers and plays their sounds (client). The host publishes
-- shared.ac ten times a second (acbrain.lua); each machine eases its models between the last two snapshots.
-- The model is the Humans vs Clickers clicker (monster_rig.lua + monster_anim.lua, copied by tools/build.py): 17 parts,
-- each its own body on AC_MODEL_LAYER with mask 0 (it collides with nothing), placed from client.render with
-- MonsterPose. Its own sounds are played with registerVolume = false: no creature hears a clicker as noise.
-- Included by main.lua (no #version line). One global table: ClickerView; AC_MODEL_BODIES (body -> clicker id).

ClickerView = {}
AC_MODEL_BODIES = {}

local VOX_SCALE = 0.5                -- the parts are 0.05 m voxels (echohunt tools/make_monster.py)
CLICK_LEN = {0.9, 1.1, 1.3, 1.5}     -- s each click burst (snd/monster_click0-3.ogg) lasts
local HEADROOM_MAX = 4.2
local models = {}                    -- [id] = model
local snapPrev, snapCur, snapT, snapN = nil, nil, 0, -1
local snd = {}
local modelShapes = {}

local function rnd(a, b) return a + math.random() * (b - a) end
local function angDiff(a, b)
	local d = (b - a) % (2 * math.pi)
	if d > math.pi then d = d - 2 * math.pi end
	return d
end
local function pick(t) return t[math.random(#t)] end

local function rebuildShapes()
	modelShapes, AC_MODEL_BODIES = {}, {}
	for id, M in pairs(models) do
		for _, q in ipairs(M.parts) do
			AC_MODEL_BODIES[q.body] = id
			for _, s in ipairs(q.shapes) do modelShapes[#modelShapes + 1] = s end
		end
	end
end

local function spawnPart(file)
	local ok, ents = pcall(Spawn, string.format("<body dynamic='true' tags='aiclickermodel'><vox tags='aiclickermodel' file='%s' scale='%.3f'/></body>",
		file, VOX_SCALE), Transform(Vec(0, -400, 0)))
	if not ok or type(ents) ~= "table" then return nil, {} end
	local body = nil
	for _, h in ipairs(ents) do if GetEntityType(h) == "body" and not body then body = h end end
	if not body then return nil, {} end
	local shapes = GetBodyShapes(body) or {}
	for _, s in ipairs(shapes) do SetShapeCollisionFilter(s, AC_MODEL_LAYER, 0) end
	return body, shapes
end

-- each part's voxel box centred on its body's origin, once the engine reports its size (Humans vs Clickers)
local function centre(q)
	if q.centred then return end
	for _, sh in ipairs(q.shapes) do
		if not IsHandleValid(sh) then return end
		local x, _, _, vs = GetShapeSize(sh)
		if not x or x <= 0 or not vs or vs <= 0 then return end
	end
	for _, sh in ipairs(q.shapes) do
		local t = GetShapeLocalTransform(sh)
		local x, y, z, vs = GetShapeSize(sh)
		local c = TransformToParentPoint(t, Vec(x * vs / 2, y * vs / 2, z * vs / 2))
		SetShapeLocalTransform(sh, Transform(VecSub(t.pos, c), t.rot))
	end
	q.centred = true
end

local function newModel(id, c)
	local M = {id = id, parts = {}, out = {}, anim = {st = "idle", t = 0, phase = 0, speed = 0, look = 0, time = 0, seed = id * 7},
		st = "idle", stT0 = GetTime(), pos = Vec(c.x, c.y, c.z), yaw = c.yaw, headroom = HEADROOM_MAX, lastPos = nil,
		act = c.act, hiss = c.hiss, hurt = c.hurt, die = c.die, actKind = nil, actT0 = -100, hissT0 = -100, dieT0 = nil,
		clickT = GetTime() + rnd(0.2, 1), painT = -100, stepHalf = 0}
	if not c.alive then M.dieT0 = GetTime() - 5 end
	for _, pt in ipairs(RIG.parts) do
		local body, shapes = spawnPart(pt.file)
		if body then
			M.parts[#M.parts + 1] = {name = pt.name, body = body, shapes = shapes,
				rest = Transform(Vec(pt.center[1], pt.center[2], pt.center[3]), Quat())}
		end
	end
	return M
end

local function deleteModel(M)
	for _, q in ipairs(M.parts) do if IsHandleValid(q.body) then Delete(q.body) end end
end

local function headroom(M, feet, dt)
	QueryCollisionMask(AC_MASK)
	if #modelShapes > 0 then QueryRejectShapes(modelShapes) end
	local hit, d = QueryRaycast(VecAdd(feet, Vec(0, 0.6, 0)), Vec(0, 1, 0), HEADROOM_MAX - 0.6, 0.25)
	local want = hit and (d + 0.6 + 0.25) or HEADROOM_MAX
	if want < M.headroom then M.headroom = math.max(want, M.headroom - dt * 6)
	else M.headroom = math.min(want, M.headroom + dt * 3) end
	return M.headroom
end

local function play(list, pos, vol, pitch)
	if #list == 0 then return end
	PlaySound(pick(list), pos, vol, false, pitch or rnd(0.92, 1.08))
end

-- the snapshot's events (counters that change) -> one-shot poses and sounds
local function events(M, c, now)
	local head = VecAdd(M.pos, Vec(0, 3.3, 0))
	if c.act ~= M.act then M.act, M.actKind, M.actT0 = c.act, c.ak, now; play(snd.swipe, head, 0.9) end
	if c.hiss ~= M.hiss then M.hiss, M.hissT0 = c.hiss, now; play(snd.hiss, head, 1.0) end
	if c.hurt ~= M.hurt then
		M.hurt = c.hurt
		if now - M.painT > 0.6 then M.painT = now; play(snd.pain, head, 0.9) end
	end
	if c.die ~= M.die then M.die, M.dieT0 = c.die, now; play(snd.fall, head, 1.0, 0.9) end
end

local function stateOf(M, c, speed, now)
	if not c.alive then return "dead", now - (M.dieT0 or now) end
	if c.cl then return "pullup", math.min(c.cd or 1, c.cl + (now - snapT)) end   -- (pulling itself up a ledge)
	if c.lad then return "climb", 0 end                         -- (on a ladder: the limbs' rhythm, by the height climbed)
	local at = now - M.actT0
	if (M.actKind == "swing_l" or M.actKind == "swing_r") and at < MONSTER_ANIM.swing then return M.actKind, at end
	if now - M.hissT0 < MONSTER_ANIM.scream then return "scream", now - M.hissT0 end
	local st = c.air and "run" or (speed > 0.4 and "walk" or "idle")
	if st ~= M.st then M.st, M.stT0 = st, now end
	return st, now - M.stT0
end

local function render(M, c, prev, k, dt, now)
	local x, y, z, yaw = c.x, c.y, c.z, c.yaw
	if prev and prev.id == c.id then
		x, y, z = prev.x + (c.x - prev.x) * k, prev.y + (c.y - prev.y) * k, prev.z + (c.z - prev.z) * k
		yaw = prev.yaw + angDiff(prev.yaw, c.yaw) * k
	end
	local feet = Vec(x, y, z)
	local moved = M.lastPos and VecLength(Vec(x - M.lastPos[1], 0, z - M.lastPos[3])) or 0
	local rose = M.lastPos and math.abs(y - M.lastPos[2]) or 0
	M.lastPos = VecCopy(feet)
	M.pos, M.yaw = feet, yaw
	local speed = dt > 0 and math.min(14, moved / dt) or 0
	if moved > 3 then speed = 0 end                                 -- (a teleport: no gait)
	events(M, c, now)
	local st, t = stateOf(M, c, speed, now)
	local hr = headroom(M, feet, dt)
	local a = M.anim
	if c.lad then
		if rose < 2 then a.phase = (a.phase + rose / MONSTER_ANIM.climbStride * 2 * math.pi) % (2 * math.pi) end
	elseif moved < 3 and not c.air then
		local stride = MonsterStride(speed, hr)
		a.phase = (a.phase + moved / math.max(0.3, stride) * 2 * math.pi) % (2 * math.pi)
		local half = a.phase < math.pi and 0 or 1                     -- (a foot down at each half of the cycle)
		if half ~= M.stepHalf then
			M.stepHalf = half
			if moved > 0.005 and c.alive then play(snd.step, feet, speed > 9 and 0.9 or 0.6) end
		end
	end
	a.st, a.t, a.speed, a.time, a.headroom = st, t, speed, now, hr
	a.dur, a.edgeH = c.cd, c.ch
	a.look = (c.alive and c.st == "listen") and (0.18 + 0.12 * math.sin(now * 0.9 + c.id)) or 0   -- (listening: head up, turning)
	if not pcall(MonsterPose, a, M.out) then return end
	local root = Transform(feet, QuatEuler(0, math.deg(yaw), 0))
	local zero = Vec(0, 0, 0)
	for _, q in ipairs(M.parts) do centre(q) end
	for _, q in ipairs(M.parts) do
		if IsHandleValid(q.body) then
			SetBodyTransform(q.body, TransformToParentTransform(root, M.out[q.name] or q.rest))
			SetBodyVelocity(q.body, zero)
			SetBodyAngularVelocity(q.body, zero)
		end
	end
	if c.alive and now >= M.clickT then                             -- its clicking: one burst at a time (each sound is a
		local hunting = c.st == "hunt"                                --  burst of clicks, 0.9-1.5 s: never over each other),
		local i = math.random(#snd.click)                             --  the pause after it shortest when it hunts
		PlaySound(snd.click[i], VecAdd(feet, Vec(0, 3.3, 0)), hunting and 0.9 or 0.6, false, rnd(0.95, 1.05))
		M.clickT = now + CLICK_LEN[i] + (hunting and rnd(0.3, 0.6) or (c.st == "listen" and rnd(1.5, 3) or rnd(1, 2)))
	end
end

function ClickerView.clientInit()
	local function load(base, n)
		local t = {}
		for i = 0, n - 1 do t[#t + 1] = LoadSound("MOD/snd/" .. base .. i .. ".ogg") end
		return t
	end
	snd.click = load("monster_click", 4)
	snd.step = load("monster_step", 4)
	snd.swipe = load("monster_swipe", 3)
	snd.hiss = load("monster_hiss", 3)
	snd.pain = load("monster_pain", 2)
	snd.fall = load("monster_stun", 1)
	for _, b in ipairs(FindBodies("aiclickermodel", true) or {}) do Delete(b) end
end

function ClickerView.clientRender(dt)
	local S = shared.ac
	if type(S) ~= "table" then return end
	local now = GetTime()
	if S.n ~= snapN then                                            -- a new snapshot: ease from the one before
		snapN = S.n
		local byId = {}
		for _, c in ipairs(snapCur or {}) do byId[c.id] = {id = c.id, x = c.x, y = c.y, z = c.z, yaw = c.yaw} end
		snapPrev = byId
		snapCur = {}
		for i, c in ipairs(S.c or {}) do snapCur[i] = c end
		snapT = now
	end
	local k = math.min(1, (now - snapT) * AC_PUBLISH_HZ)
	local live, changed = {}, false
	for _, c in ipairs(snapCur or {}) do
		live[c.id] = true
		local M = models[c.id]
		if not M then M = newModel(c.id, c); models[c.id] = M; changed = true end
		render(M, c, snapPrev and snapPrev[c.id], k, dt, now)
	end
	for id, M in pairs(models) do
		if not live[id] then deleteModel(M); models[id] = nil; changed = true end
	end
	if changed then rebuildShapes() end
end

-- the spawn-menu markers' countdown, over each marker
function ClickerView.clientDraw()
	local S = shared.ac
	if type(S) ~= "table" or type(S.marks) ~= "table" then return end
	for _, m in ipairs(S.marks) do
		local x, y, d = UiWorldToPixel(Vec(m[1], m[2] + 0.8, m[3]))
		if d and d > 0 then
			UiPush()
			UiTranslate(x, y)
			UiAlign("center middle")
			UiFont("bold.ttf", 36)
			UiColor(1, 0.85, 0.5, 1)
			UiText(tostring(math.ceil(m[4])))
			UiPop()
		end
	end
end
