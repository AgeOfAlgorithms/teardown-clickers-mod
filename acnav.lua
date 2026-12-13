-- acnav.lua: ACNav, the AI clicker's navigation over floors (server). After Dreadweaver's snav.lua (spider/), cut down
-- to a creature that walks: a lazy, sparse grid of CELL m cells, a cell is walkable when a floor lies inside its height
-- span (a ray down, the surface facing up), there is room above the floor for the clicker's crawl (HEAD m) and nothing
-- within CLEAR m of its knees. Each cell is tested once, when A* reaches it, and cached (3 queries for a floor cell,
-- 1 for air). Only static geometry counts (QueryRequire "physical static"): loose props and cars never block a plan.
-- A* (26 neighbours, weighted) runs across frames on a per-frame query budget and a cap on expansions. An edge between
-- two floor cells is checked lazily with a ray at knee height when the node is popped (two cells either side of a
-- thin wall). Steps up or down of at most STEP m between neighbours (stairs, kerbs). Partial paths toward the best
-- node so far when the goal can't be reached.
-- Included by main.lua (no #version line). One global: ACNav.

ACNav = {}

local CELL, HEAD, CLEAR, STEP, BUDGET, MAXN, MASK, WEIGHT, EXPAND, MAXCELLS, LEAF, MANTLE, DROP, VAULT, SLAB, TEAR
local probes                  -- [cell key * 64 + slot] = the floor cell row a leap or drop reaches, or false
local noTear = {}             -- spots where a hole through the slab failed (it held): none planned within 3 m again
-- a hole from or to p's floor is out: a failed one within 3 m, or 3 within 8 m (the whole slab is something it can't
-- break - on Marina it tried 9 spots of one pier deck, 4 blows each, round 8, 2026-12-13)
local function tearBanned(p)
	local near = 0
	for _, b in ipairs(noTear) do
		local h2, dy = (b[1] - p[1]) ^ 2 + (b[3] - p[3]) ^ 2, math.abs(b[2] - p[2])
		if h2 < 9 and dy < 1 then return true end
		if h2 < 64 and dy < 1.5 then near = near + 1; if near >= 3 then return true end end
	end
	return false
end
local cells, cellN            -- key -> false | {x, y, z, leaf} (the floor point a creature stands on, its cost factor)
local edges                   -- edges[a][b] = true (clear) | false (banned), a < b
local reqs, order
local used, usedTotal, expanded
local NB, DIRS, SNAPS
local qv, dv = {0, 0, 0}, {0, -1, 0}

local K1, K2, OFF = 4096, 16777216, 2048
local function key(ix, iy, iz) return (ix + OFF) * K2 + (iy + OFF) * K1 + (iz + OFF) end
local function unkey(k)
	local iz = k % K1
	local iy = (k - iz) / K1 % K1
	local ix = (k - iz - iy * K1) / K2
	return ix - OFF, iy - OFF, iz - OFF
end
local function cellOf(x, y, z) return math.floor(x / CELL), math.floor(y / CELL), math.floor(z / CELL) end

local function filter()
	QueryRequire("physical static")
	QueryCollisionMask(MASK)
end

-- test cell k: the floor in its height span, room above it, nothing against its knees. Cached.
local function test(k, ix, iy, iz)
	local v = cells[k]
	if v ~= nil then return v end
	used = used + 1
	local cx, cz = (ix + 0.5) * CELL, (iz + 0.5) * CELL
	qv[1], qv[2], qv[3] = cx, (iy + 1) * CELL, cz
	dv[1], dv[2], dv[3] = 0, -1, 0
	filter()
	local hit, d, n, shape = QueryRaycast(qv, dv, CELL)
	v = false
	if hit and d > 0.001 and n and n[2] > 0.6 then
		local fy = (iy + 1) * CELL - d
		-- (a thick ray must not start touching the floor - nor the next steps of a stair: from 0.45 m up with 0.3 m it
		-- did, and a third of a staircase's cells read as roofed over; found in the mock, 2026-12-13)
		qv[2] = fy + 1.0
		dv[2] = 1
		used = used + 1
		filter()
		if not QueryRaycast(qv, dv, HEAD - 1.0, 0.25) then              -- room for its crawl above
			qv[2] = fy + 0.8
			used = used + 1
			filter()
			if not QueryClosestPoint(qv, CLEAR) then                    -- nothing against its knees
				local leaf = 1
				if shape and shape ~= 0 and GetShapeMaterialAtPosition then
					qv[2] = fy - 0.05
					if GetShapeMaterialAtPosition(shape, qv) == "foliage" then leaf = LEAF end
				end
				v = {cx, fy, cz, leaf}
			end
		end
	end
	if cellN >= MAXCELLS then cells, cellN, edges, probes = {}, 0, {}, {} end   -- (a huge map: start over)
	cells[k] = v
	cellN = cellN + 1
	return v
end

local function edgeState(a, b)
	if a > b then a, b = b, a end
	local e = edges[a]
	return e and e[b]
end
local function edgeSet(a, b, ok)
	if a > b then a, b = b, a end
	local e = edges[a]
	if not e then e = {}; edges[a] = e end
	e[b] = ok
end
-- the step a -> b: a ray at knee height between the two floor points the first time
local function edgeOk(a, b)
	local s = edgeState(a, b)
	if s ~= nil then return s end
	local va, vb = cells[a], cells[b]
	-- (ACNav.forget drops cells while a search runs: test them again, else the answer would never be cached and
	-- step's re-parenting could pick the same edge forever - a hang seen in the mock after a hole, 2026-12-12)
	if va == nil then va = test(a, unkey(a)) end
	if vb == nil then vb = test(b, unkey(b)) end
	if not va or not vb then edgeSet(a, b, false); return false end
	if math.abs(vb[2] - va[2]) > STEP then                         -- a pull-up or a drop: a clear shaft above the lower
		local lo, hi = va, vb                                         -- floor, then clear across at the upper one's height
		if lo[2] > hi[2] then lo, hi = vb, va end
		qv[1], qv[2], qv[3] = lo[1], lo[2] + 0.5, lo[3]
		dv[1], dv[2], dv[3] = 0, 1, 0
		used = used + 1
		filter()
		local ok = not QueryRaycast(qv, dv, hi[2] - lo[2] + 1.0, 0.25)
		if ok then
			local hx, hz = hi[1] - lo[1], hi[3] - lo[3]
			local hl = math.sqrt(hx * hx + hz * hz)
			if hl > 1e-4 then
				qv[1], qv[2], qv[3] = lo[1], hi[2] + 0.6, lo[3]
				dv[1], dv[2], dv[3] = hx / hl, 0, hz / hl
				used = used + 1
				filter()
				ok = not QueryRaycast(qv, dv, hl, 0.2)
				-- (a railing or a parapet on the edge: over it, VAULT higher, if that is still in reach and clear)
				if not ok and hi[2] - lo[2] + VAULT <= MANTLE + 0.5 then
					qv[1], qv[2], qv[3] = lo[1], hi[2] + 1.5, lo[3]
					dv[1], dv[2], dv[3] = 0, 1, 0
					used = used + 2
					filter()
					if not QueryRaycast(qv, dv, VAULT + 0.1, 0.25) then
						qv[2] = hi[2] + 0.6 + VAULT
						dv[1], dv[2], dv[3] = hx / hl, 0, hz / hl
						filter()
						ok = not QueryRaycast(qv, dv, hl, 0.2)
					end
				end
			end
		end
		edgeSet(a, b, ok)
		return ok
	end
	local ax, ay, az = va[1], va[2] + 0.9, va[3]
	local dx, dy, dz = vb[1] - va[1], vb[2] - va[2], vb[3] - va[3]
	local l = math.sqrt(dx * dx + dy * dy + dz * dz)
	if l < 1e-4 then edgeSet(a, b, true); return true end
	qv[1], qv[2], qv[3] = ax, ay, az
	dv[1], dv[2], dv[3] = dx / l, dy / l, dz / l
	used = used + 1
	filter()
	local hit = QueryRaycast(qv, dv, l, 0.2)
	edgeSet(a, b, not hit)
	return not hit
end

----- ladders and climbable patches (the user, 2026-12-12, via the hub: "I want AI villagers, squad, and clickers to be
----- able to use ladders and climbable surfaces for pathfinding"). As AI Villagers' vl_nav.lua (its scanLadders etc.):
----- the marks Clamber reads (climbing/mods/climbing/API.md) - <location tags="ladder=<len>[,<lean>]"> (pos: the foot
----- of the rung line, local -z: the way the climber faces), bodies / shapes tagged "ladder" (longest axis: the climb,
----- thinnest: the depth), <location tags="climbable=<w>,<h>">. Each is a link between the floor cell at its foot and
----- the floor cell over its top, both ways: one more neighbour in A* (cost: its climb x LAD_COST + 2). The path point at
----- a link's far end carries .lad (the ladder) and .up; the brain climbs it (acbrain.lua).

local LAD_COST, LAD_BACK, LAD_RESCAN = 3.0, 0.5, 3.0
local LINKS, ladSig, ladT = {}, nil, -1e9
ACNav.ladders = {}

local function flatDir(v)
	local l = math.sqrt(v[1] * v[1] + v[3] * v[3])
	if l < 1e-4 then return nil end
	return {v[1] / l, 0, v[3] / l}
end

-- the walkable cell nearest a point (its own cell and the 26 round it), now
local function snapNow(x, y, z)
	local ix, iy, iz = cellOf(x, y, z)
	local best, bd = nil, nil
	for dx = -1, 1 do for dy = -1, 1 do for dz = -1, 1 do
		local k = key(ix + dx, iy + dy, iz + dz)
		local v = test(k, ix + dx, iy + dy, iz + dz)
		if v then
			local d = (v[1] - x) ^ 2 + 4 * (v[2] - y) ^ 2 + (v[3] - z) ^ 2
			if not bd or d < bd then best, bd = k, d end
		end
	end end end
	return best
end

-- the floor over the top: beyond the rung line (a roof edge, a ledge), up to 1.8 m under the top or 0.5 m over it
local function ladderExit(top, f)
	for _, d in ipairs({0.55, 0.85, 1.25}) do
		local x, z = top[1] + f[1] * d, top[3] + f[3] * d
		qv[1], qv[2], qv[3] = x, top[2] + 1.0, z
		dv[1], dv[2], dv[3] = 0, -1, 0
		filter()
		local hit, dd = QueryRaycast(qv, dv, 3.2, 0)
		if hit and dd > 0.05 then
			local fy = top[2] + 1.0 - dd
			if fy > top[2] - 1.8 and fy < top[2] + 0.5 then
				local k = snapNow(x, fy + 0.05, z)
				if k and math.abs(cells[k][2] - fy) < 0.35 then return k end
			end
		end
	end
	return nil
end

-- F: the foot of the rung line, A: the unit axis up it, len: its length, f: the way the climber faces (level)
local function addLadder(F, A, len, f)
	if A[2] < 0.7 then return end                                -- (over 45 degrees from upright: a slope)
	local top = {F[1] + A[1] * len, F[2] + A[2] * len, F[3] + A[3] * len}
	-- (the floor at its foot: right in front, else up to 1 m further back - a slope or a kerb there, and Frustrum's ladder
	-- was never linked, 2026-12-13)
	local bk = nil
	for _, back in ipairs({LAD_BACK + 0.1, LAD_BACK + 0.5, LAD_BACK + 1.0}) do
		local k = snapNow(F[1] - f[1] * back, F[2] + 0.05, F[3] - f[3] * back)
		if k and math.abs(cells[k][2] - F[2]) <= 0.6 then bk = k; break end
	end
	if not bk then return end
	local tk = ladderExit(top, f)
	if not tk or cells[tk][2] - cells[bk][2] < 0.8 then return end
	local sTop = math.min(len, math.max(0, (cells[tk][2] - F[2]) / A[2]))
	local L = {F = {F[1], F[2], F[3]}, A = {A[1], A[2], A[3]}, len = len, f = f, sTop = sTop, back = LAD_BACK, bk = bk, tk = tk}
	local cost = sTop / CELL * LAD_COST + 2
	local function link(a, b, up)
		local l = LINKS[a]
		if not l then l = {}; LINKS[a] = l end
		l[#l + 1] = {to = b, L = L, up = up, cost = cost}
	end
	link(bk, tk, true)
	link(tk, bk, false)
	ACNav.ladders[#ACNav.ladders + 1] = L
end

local function shapeLadder(s)
	local tr = GetShapeWorldTransform(s)
	local sx, sy, sz, sc = GetShapeSize(s)
	sc = sc or 0.1
	local dims = {sx * sc, sy * sc, sz * sc}
	local li, ti = 1, 1
	for i = 2, 3 do
		if dims[i] > dims[li] then li = i end
		if dims[i] < dims[ti] then ti = i end
	end
	if li == ti then return end
	local wi = 6 - li - ti
	if dims[ti] > 0.6 or dims[wi] > 2.5 or dims[li] < 0.6 then return end   -- (Clamber's size limits)
	local unit = {Vec(1, 0, 0), Vec(0, 1, 0), Vec(0, 0, 1)}
	local A = TransformToParentVec(tr, unit[li])
	if A[2] < 0 then A = VecScale(A, -1) end
	local c = TransformToParentPoint(tr, Vec(dims[1] / 2, dims[2] / 2, dims[3] / 2))
	local F = VecSub(c, VecScale(A, dims[li] / 2))
	local lean = flatDir(A)
	if lean and math.sqrt(A[1] * A[1] + A[3] * A[3]) > 0.15 then
		addLadder(F, A, dims[li], lean)                              -- (leaning: the climber faces the way it leans)
	else
		local n = flatDir(TransformToParentVec(tr, unit[ti]))
		if not n then return end
		-- (upright: whichever side has floors at both ends). The rung line is on the face the climber stands at, not
		-- the box's centre: from the centre the foot cell was 0.1 m off a solid ladder, no step could reach it and the
		-- link was never used (in game, Villa Gordon, 2026-12-12; the mock's ladder is a location, with no box)
		local h = dims[ti] / 2
		addLadder(VecSub(F, VecScale(n, h)), A, dims[li], n)
		addLadder(VecAdd(F, VecScale(n, h)), A, dims[li], {-n[1], 0, -n[3]})
	end
end

-- every LAD_RESCAN s; the links are rebuilt only when the marks changed (a spawned, moved or broken ladder)
local function scanLadders()
	local locs = FindLocations("ladder", true) or {}
	local patches = FindLocations("climbable", true) or {}
	local shapes = FindShapes("ladder", true) or {}
	local bodies = FindBodies("ladder", true) or {}
	local sig, list, seen = {#locs, #patches}, {}, {}
	for _, s in ipairs(shapes) do if not seen[s] then seen[s] = true; list[#list + 1] = s end end
	for _, b in ipairs(bodies) do
		local best, bv = nil, 0
		for _, s in ipairs(GetBodyShapes(b) or {}) do
			local x, y, z = GetShapeSize(s)
			if x * y * z > bv then best, bv = s, x * y * z end
		end
		if best and not seen[best] then seen[best] = true; list[#list + 1] = best end
	end
	for _, s in ipairs(list) do
		local p = GetShapeWorldTransform(s).pos
		sig[#sig + 1] = string.format("%d:%.1f,%.1f,%.1f", s, p[1], p[2], p[3])
	end
	sig = table.concat(sig, ";")
	if sig == ladSig then return end
	ladSig = sig
	LINKS, ACNav.ladders = {}, {}
	for _, l in ipairs(locs) do
		local len, lean = string.match(GetTagValue(l, "ladder") or "", "^%s*([%d%.]+)%s*,?%s*([%-%d%.]*)")
		len, lean = tonumber(len), tonumber(lean) or 0
		if len and len > 0.5 then
			local tr = GetLocationTransform(l)
			local f = flatDir(TransformToParentVec(tr, Vec(0, 0, -1)))
			if f then
				local r = math.rad(lean)
				addLadder(tr.pos, {f[1] * math.sin(r), math.cos(r), f[3] * math.sin(r)}, len, f)
			end
		end
	end
	for _, l in ipairs(patches) do
		local h = tonumber(string.match(GetTagValue(l, "climbable") or "", "^%s*[%d%.]+%s*,%s*([%d%.]+)") or "")
		if h and h > 0.5 then
			local tr = GetLocationTransform(l)
			local f = flatDir(TransformToParentVec(tr, Vec(0, 0, -1)))
			if f then addLadder(tr.pos, {0, 1, 0}, h, f) end
		end
	end
	for _, s in ipairs(list) do if IsHandleValid(s) then shapeLadder(s) end end
end

----- the open list: a binary heap of (f, key) -----

local function hpush(q, f, k)
	local hf, hk = q.hf, q.hk
	local i = #hf + 1
	while i > 1 do
		local p = math.floor(i / 2)
		if hf[p] <= f then break end
		hf[i], hk[i] = hf[p], hk[p]
		i = p
	end
	hf[i], hk[i] = f, k
end

local function hpop(q)
	local hf, hk = q.hf, q.hk
	local n = #hf
	if n == 0 then return nil end
	local topK = hk[1]
	local f, k = hf[n], hk[n]
	hf[n], hk[n] = nil, nil
	n = n - 1
	if n > 0 then
		local i = 1
		while true do
			local c = i * 2
			if c > n then break end
			if c < n and hf[c + 1] < hf[c] then c = c + 1 end
			if hf[c] >= f then break end
			hf[i], hk[i] = hf[c], hk[c]
			i = c
		end
		hf[i], hk[i] = f, k
	end
	return topK
end

----- a request -----

-- the goal more than a leap above or below (q.climb): height counts six times what the way across does, so the search
-- goes for whatever gains height first - stairs, a ladder, a ledge, a box to leap from - and from there for the next;
-- what leads nowhere (a crate, a balcony) stays in the open list, and it backs down to the next best. The user,
-- 2026-12-13: "find the nearest stairs and/or ladders and/or raised surfaces and then calculate recursively from there"
local function heur(q, ix, iy, iz)
	local dx, dy, dz = ix - q.gx, iy - q.gy, iz - q.gz
	if q.climb then return 0.5 * math.sqrt(dx * dx + dz * dz) + 3 * math.abs(dy) end
	return math.sqrt(dx * dx + dy * dy + dz * dz)
end

-- the floor points from the clicker's end on: forward, its start .. e; backwards, e .. the goal
local function chain(q, e)
	local pts = {}
	local k, guard, prev = e, 0, nil
	while k and guard < 20000 do
		local v = cells[k]
		if v then
			local pt = {v[1], v[2], v[3]}
			if q.rev then                                               -- (backwards: e is the clicker's end, par leads on)
				local lk = prev and q.via[prev]
				if lk then pt.lad, pt.up, pt.tear = lk.L, lk.up, lk.tear end
				pts[#pts + 1] = pt
			else
				local lk = q.via[k]
				if lk then pt.lad, pt.up, pt.tear = lk.L, lk.up, lk.tear end
				table.insert(pts, 1, pt)
			end
		end
		prev = k
		k = q.par[k]
		guard = guard + 1
	end
	return pts
end

-- reached: true, false (a partial path toward the best node), or "met" - the two searches closed the same floor cell
-- e: the clicker's way up to it and the backward search's way on from it to the goal, joined
local function finish(q, reached, e)
	local pts, len, met = chain(q, e), 0, nil
	if reached == "met" then
		local o = q.partner
		local fw, bw = q, o
		if q.rev then fw, bw = o, q end
		pts = chain(fw, e)
		local b = chain(bw, e)
		for i = 2, #b do pts[#pts + 1] = b[i] end
		reached, met = true, true
		ACNav.meets = (ACNav.meets or 0) + 1
		local gap = 0                                                   -- (the tests read how well the halves join)
		for i = 2, #pts do
			local u, v = pts[i - 1], pts[i]
			gap = math.max(gap, math.sqrt((u[1] - v[1]) ^ 2 + (u[3] - v[3]) ^ 2))
		end
		ACNav.meetGap = math.max(ACNav.meetGap or 0, gap)
	end
	for i = 2, #pts do
		local a, b = pts[i - 1], pts[i]
		len = len + math.sqrt((a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2 + (a[3] - b[3]) ^ 2)
	end
	q.result = {ok = reached, partial = not reached, points = pts, len = len, nodes = q.nodes, ticks = q.ticks, links = q.links or 0,
		rev = q.rev or nil, met = met}
	q.stage = "done"
	q.hf, q.hk, q.g, q.par, q.closed, q.via = nil, nil, nil, nil, nil, nil
end

-- the walkable cell nearest to a point within SNAPS (pauses on budget): "wait", a key, or false
local function snap(q, x, y, z, slot)
	local s = q[slot]
	if not s then
		local ix, iy, iz = cellOf(x, y, z)
		s = {i = 1, ix = ix, iy = iy, iz = iz, best = nil, bestD = 1e9, stop = 1e9}
		q[slot] = s
	end
	while s.i <= #SNAPS do
		local o = SNAPS[s.i]
		if o[4] > s.stop then break end
		if used >= BUDGET then return "wait" end
		local ix, iy, iz = s.ix + o[1], s.iy + o[2], s.iz + o[3]
		local k = key(ix, iy, iz)
		local v = test(k, ix, iy, iz)
		if v then
			local d = (v[1] - x) ^ 2 + (v[2] - y) ^ 2 * 4 + (v[3] - z) ^ 2     -- (height counts more: not the floor above)
			if d < s.bestD then s.best, s.bestD = k, d end
			if s.stop > 1e8 then s.stop = o[4] + 1.01 end
		end
		s.i = s.i + 1
	end
	return s.best or false
end

local function step(q)
	if q.stage == "snap" then
		local a = snap(q, q.from[1], q.from[2], q.from[3], "snapA")
		if a == "wait" then return end
		local b = snap(q, q.to[1], q.to[2], q.to[3], "snapB")
		if b == "wait" then return end
		if not a or not b then
			q.result = {ok = false, partial = true, points = {}, len = 0, nodes = 0, ticks = q.ticks, nostart = not a, nogoal = not b}
			q.stage = "done"
			return
		end
		q.sk, q.gk = a, b
		q.gx, q.gy, q.gz = unkey(b)
		local rise = cells[b][2] - cells[a][2]
		q.climb = rise > MANTLE or -rise > DROP
		q.vert = math.abs(rise) > 1.5
		q.hf, q.hk, q.g, q.par, q.closed, q.via = {}, {}, {[a] = 0}, {}, {}, {}
		q.nodes = 0
		q.best, q.bestH = a, heur(q, unkey(a))
		hpush(q, WEIGHT * q.bestH, a)
		q.stage = "astar"
		return
	end
	if q.stage ~= "astar" then return end
	local g, par, closed = q.g, q.par, q.closed
	while used < BUDGET and expanded < EXPAND do
		local k = hpop(q)
		if not k then return finish(q, false, q.best) end
		if not closed[k] and g[k] then
			local p = par[k]
			local fine = true
			if p and not q.via[k] and not edgeOk(p, k) then             -- (a ladder's link needs no ray)
				fine = false
				expanded = expanded + 1                                     -- (a re-parent counts: never an unbounded loop)
				g[k], par[k], q.via[k] = nil, nil, nil
				local ix, iy, iz = unkey(k)
				local bg, bn = 1e18, nil
				for i = 1, #NB do
					local o = NB[i]
					local n = key(ix + o[1], iy + o[2], iz + o[3])
					if closed[n] and edgeState(n, k) ~= false then
						local ng = g[n] + o[4]
						if ng < bg then bg, bn = ng, n end
					end
				end
				if bn then
					g[k], par[k] = bg, bn
					hpush(q, bg + WEIGHT * heur(q, ix, iy, iz), k)
				end
			end
			if fine then
				closed[k] = true
				q.nodes = q.nodes + 1
				expanded = expanded + 1
				local ix, iy, iz = unkey(k)
				local h = heur(q, ix, iy, iz)
				if h < q.bestH then q.best, q.bestH = k, h end
				if k == q.gk then return finish(q, true, k) end
				local o = q.partner                                         -- (the other search closed it too: they meet)
				if o and o.stage == "astar" and o.closed and o.closed[k] then return finish(q, "met", k) end
				if q.nodes >= MAXN then return finish(q, false, q.best) end
				local gk, vk = g[k], cells[k]
				local function offer(n, jx, jy, jz, cost, lk)
					if closed[n] or (not lk and edgeState(k, n) == false) then return end
					local ng = gk + cost
					local og = g[n]
					if not og or ng < og - 1e-6 then
						g[n], par[n], q.via[n] = ng, k, lk
						hpush(q, ng + WEIGHT * heur(q, jx, jy, jz), n)
					end
				end
				for _, lk in ipairs(LINKS[k] or {}) do                    -- (a ladder from here)
					q.links = (q.links or 0) + 1
					local jx, jy, jz = unkey(lk.to)
					if test(lk.to, jx, jy, jz) then offer(lk.to, jx, jy, jz, lk.cost, q.rev and {L = lk.L, up = not lk.up} or lk) end
				end
				-- leaps (the user, 2026-12-13: "It's got a good jump, so why can't it jump up to where the player is?"):
				-- a floor up to MANTLE m above (its jump and its reach together), one ray down a column beside it. Where
				-- the floor ends that way (a wall, an edge: also drops), and beside a walkable cell when a wall is near
				-- (a ledge over a slope, a counter, a canopy); one cell further when the near column gave nothing (a wall
				-- face in the far half of the next cell: the column's centre ray falls past it). Never higher than its
				-- own headroom allows. Probes don't wait for the budget: a node's probes dropped mid-way were lost.
				-- (searching backwards, from the floor it hunts: a cell below is one it leaps up from, one above one it
				-- drops down from - the limits swap)
				local top, wall = nil, nil
				local UPR, DNR = MANTLE, DROP
				if q.rev then UPR, DNR = DROP, MANTLE end
				-- through the slab over it or under it (the user, 2026-12-13: "remember that clicker can also just punch a
				-- hole in the ground/ceiling too"): a floor straight above or below with at most SLAB m of slab between,
				-- in reach (up: a leap, down: a drop; backwards the two swap) - a link costing a hole (TEAR) and the height,
				-- so it is taken where the way round is longer. The map's ground is thicker than SLAB: never through it
				local banned = q.vert and vk and tearBanned(vk)
				if q.vert and vk and not banned then
					for side = 0, 1 do
						local pk = k * 64 + 30 + side + (q.rev and 32 or 0)
						local pr = probes[pk]
						if pr == nil then
							pr = false
							used = used + 3
							if side == 0 then                                    -- up: the ceiling over it, its top
								qv[1], qv[2], qv[3] = vk[1], vk[2] + 0.5, vk[3]
								dv[1], dv[2], dv[3] = 0, 1, 0
								filter()
								local hit, d = QueryRaycast(qv, dv, UPR + 0.5, 0)
								if hit then
									qv[2] = vk[2] + 0.5 + d + SLAB + 0.05
									dv[2] = -1
									filter()
									local h2, d2, n2 = QueryRaycast(qv, dv, SLAB + 0.05, 0)
									if h2 and d2 > 0.01 and n2 and n2[2] > 0.6 then
										local dy = qv[2] - d2 - vk[2]
										if dy > STEP and dy <= UPR then pr = math.floor((qv[2] - d2) / CELL + 1e-4) end
									end
								end
							else                                                 -- down: the floor's underside, the floor below
								qv[1], qv[2], qv[3] = vk[1], vk[2] - SLAB - 0.05, vk[3]
								dv[1], dv[2], dv[3] = 0, 1, 0
								filter()
								local hit, d = QueryRaycast(qv, dv, SLAB + 0.05, 0)
								if hit and d > 0.01 then
									qv[2] = qv[2] + d - 0.05
									dv[2] = -1
									filter()
									local h2, d2, n2 = QueryRaycast(qv, dv, DNR + 0.5, 0)
									if h2 and d2 > 0.01 and n2 and n2[2] > 0.6 then
										local dy = vk[2] - (qv[2] - d2)
										if dy > STEP and dy <= DNR then pr = math.floor((qv[2] - d2) / CELL + 1e-4) end
									end
								end
							end
							probes[pk] = pr
						end
						if pr then
							local n = key(ix, pr, iz)
							local v = test(n, ix, pr, iz)
							-- (the other end too: searching backwards the node is the upper floor, and a ban is kept where the
							-- clicker stood, below - on Marina the same unbreakable hole was planned 60 times, round 10)
							if v and not tearBanned(v) then
								local dyv = v[2] - vk[2]
								local up = dyv > 0
								if q.rev then up = not up end                        -- (the way the clicker goes)
								offer(n, ix, pr, iz, TEAR + math.abs(dyv) * (up and 1.2 or 0.3), {tear = true, up = up})
							end
						end
					end
				end
				local function probe(slot, jx, jz, d2, drops)
					local pk = k * 64 + slot + (q.rev and 32 or 0)
					local pr = probes[pk]
					if pr == nil then
						if not top then                                          -- (once a node: how high it may rise)
							used = used + 1
							qv[1], qv[2], qv[3] = vk[1], vk[2] + 0.5, vk[3]
							dv[1], dv[2], dv[3] = 0, 1, 0
							filter()
							local hit, d = QueryRaycast(qv, dv, UPR + 1.5, 0.25)
							top = hit and math.min(UPR, d - 1.0) or UPR          -- (edgeOk wants 1 m over the upper floor)
						end
						local rise = top > STEP and top or (drops and STEP or nil)
						pr = false
						if rise then
							used = used + 1
							qv[1], qv[2], qv[3] = (jx + 0.5) * CELL, vk[2] + rise + 0.4, (jz + 0.5) * CELL
							dv[1], dv[2], dv[3] = 0, -1, 0
							filter()
							local hit, d, nn = QueryRaycast(qv, dv, rise + 0.4 + (drops and DNR or 0), 0)
							if hit and d > 0.001 and nn and nn[2] > 0.6 then
								local fy = qv[2] - d
								local dyv = fy - vk[2]
								if (dyv > STEP and dyv <= top) or (drops and dyv < -STEP and -dyv <= DNR) then
									pr = math.floor(fy / CELL + 1e-4)
								end
							end
						end
						probes[pk] = pr
					end
					if not pr then return false end
					local n = key(jx, pr, jz)
					local v = test(n, jx, pr, jz)
					if not v then return false end
					local dyv = v[2] - vk[2]
					if q.rev then dyv = -dyv end                                -- (the way the clicker will go)
					offer(n, jx, pr, jz, math.sqrt(d2) + (dyv > 0 and (2 + 1.2 * dyv) or (1 - dyv * 0.3)))
					return true
				end
				for i = 1, #DIRS do
					local o = DIRS[i]
					local jx, jz = ix + o[1], iz + o[2]
					local found = false
					for dy = -1, 1 do
						local jy = iy + dy
						local n = key(jx, jy, jz)
						local v = test(n, jx, jy, jz)
						if v and vk and math.abs(v[2] - vk[2]) <= STEP then
							found = true
							offer(n, jx, jy, jz, math.sqrt(o[3] + dy * dy * 0.25) * v[4])
						end
					end
					if vk then
						if found and wall == nil then                            -- (once a node: anything solid beside it)
							used = used + 1
							qv[1], qv[2], qv[3] = vk[1], vk[2] + 1.7, vk[3]
							filter()
							wall = QueryClosestPoint(qv, 1.25) and true or false
							if not wall and MANTLE > 3 then                          -- (higher up: a canopy, a balcony's edge)
								used = used + 1
								qv[2] = vk[2] + 3.9
								filter()
								wall = QueryClosestPoint(qv, 1.7) and true or false
							end
						end
						if not found or wall then
							if not probe(i * 2, jx, jz, o[3], not found) and not found then
								probe(i * 2 + 1, ix + 2 * o[1], iz + 2 * o[2], 4 * o[3], false)
							end
						end
					end
				end
			end
		end
	end
end

----- API -----

function ACNav.init(opts)
	opts = opts or {}
	CELL = opts.cell or 0.5
	HEAD = opts.head or 1.8
	CLEAR = opts.clear or 0.32
	STEP = opts.step or 0.8
	BUDGET = opts.budget or 400
	MAXN = opts.maxNodes or 12000
	MASK = opts.mask or 31
	WEIGHT = opts.weight or 2
	EXPAND = opts.expand or 150
	MAXCELLS = opts.maxCells or 200000
	LEAF = opts.leaf or 4
	MANTLE = opts.mantle or 2.6
	DROP = opts.drop or 5
	VAULT = opts.vault or 0.8
	SLAB = opts.slab or 0.8
	TEAR = opts.tear or 10
	cells, cellN, edges, probes, noTear = {}, 0, {}, {}, {}
	LINKS, ladSig, ladT, ACNav.ladders = {}, nil, -1e9, {}
	reqs, order = {}, {}
	used, usedTotal, expanded = 0, 0, 0
	NB, DIRS = {}, {}
	for dx = -1, 1 do for dz = -1, 1 do
		if dx ~= 0 or dz ~= 0 then
			DIRS[#DIRS + 1] = {dx, dz, dx * dx + dz * dz}
			for dy = -1, 1 do NB[#NB + 1] = {dx, dy, dz, math.sqrt(dx * dx + dy * dy * 0.25 + dz * dz)} end
		end
	end end
	SNAPS = {}
	local R = opts.snap or 3
	for dx = -R, R do for dy = -R, R do for dz = -R, R do
		SNAPS[#SNAPS + 1] = {dx, dy, dz, math.sqrt(dx * dx + dy * dy + dz * dz)}
	end end end
	table.sort(SNAPS, function(a, b) return a[4] < b[4] end)
end

function ACNav.tick()
	used, expanded = 0, 0
	local t = GetTime()
	if t - ladT >= LAD_RESCAN or t < ladT then ladT = t; scanLadders() end
	local n = #order
	if n == 0 then return end
	table.insert(order, table.remove(order, 1))                     -- (round robin: last frame's first goes last)
	for _, id in ipairs(order) do
		local r = reqs[id]
		local won = r and ((r.fw.result and r.fw.result.ok) or (r.bw and r.bw.result and r.bw.result.ok))
		if r and not won then
			r.flip = not r.flip
			local a, b = r.fw, r.bw
			if r.flip and b then a, b = b, a end                         -- (the two searches take turns going first)
			for _, q in ipairs({a, b}) do
				if q.stage ~= "done" and used < BUDGET and expanded < EXPAND then
					q.ticks = q.ticks + 1
					step(q)
				end
			end
		end
		if used >= BUDGET or expanded >= EXPAND then break end
	end
	usedTotal = usedTotal + used
end

-- a goal above or below it (the user, 2026-12-13: "it should be able to pathfind its way up vertically if jump won't
-- make it"): a second search runs backwards from the goal's floor, taking turns with the first; whichever reaches the other
-- end first is the plan. Few cells lead up to a roof, so from there the way down to the clicker is often the shorter
-- search. When neither reaches, the forward one's partial path (toward the goal) is the plan.
local function search(id, from, to, rev)
	return {id = id, from = {from[1], from[2], from[3]}, to = {to[1], to[2], to[3]}, stage = "snap", ticks = 0, nodes = 0, rev = rev}
end

function ACNav.request(id, from, to)
	if not reqs[id] then order[#order + 1] = id end
	-- (down as well as up: the user, 2026-12-13, "make sure clicker can also find a path down to a player")
	local r = {fw = search(id, from, to, false), bw = math.abs(to[2] - from[2]) > 1.5 and search(id, to, from, true) or nil}
	if r.bw then r.fw.partner, r.bw.partner = r.bw, r.fw end
	reqs[id] = r
end

function ACNav.result(id)
	local r = reqs[id]
	if not r then return nil end
	local f, b = r.fw.result, r.bw and r.bw.result
	if f and f.ok then return f end
	if b and b.ok then return b end
	if f and (not r.bw or b) then return f end
	return nil
end

function ACNav.cancel(id)
	if not reqs[id] then return end
	reqs[id] = nil
	for i, o in ipairs(order) do if o == id then table.remove(order, i); break end end
end

-- the cells within r of p are tested again when next needed (something broke there)
function ACNav.forget(p, r)
	local n = math.ceil(r / CELL)
	local ix, iy, iz = cellOf(p[1], p[2], p[3])
	for dx = -n, n do for dy = -n, n do for dz = -n, n do
		local k = key(ix + dx, iy + dy, iz + dz)
		if cells[k] ~= nil then cells[k] = nil; cellN = cellN - 1 end
	end end end
	edges, probes = {}, {}
end

function ACNav.noTearList() return noTear end

-- a hole through the slab over or under p's cell failed (something it can't break): not planned there again
function ACNav.banTear(p)
	if #noTear >= 64 then table.remove(noTear, 1) end
	noTear[#noTear + 1] = {p[1], p[2], p[3]}
end

-- the floor point of p's cell, if it is walkable (cached or tested now)
function ACNav.at(p)
	local ix, iy, iz = cellOf(p[1], p[2], p[3])
	return test(key(ix, iy, iz), ix, iy, iz) or nil
end

function ACNav.stats() return {queries = usedTotal, cells = cellN, last = used} end

-- for the TEST copy's reports: each ladder's foot line, facing, climb and the floor cells its link joins
function ACNav.ladderInfo()
	local out = {}
	for _, L in ipairs(ACNav.ladders) do
		local b, t = L.bk and cells[L.bk], L.tk and cells[L.tk]
		out[#out + 1] = string.format("F=%.1f,%.1f,%.1f f=%.1f,%.1f s=%.1f bk=%s tk=%s", L.F[1], L.F[2], L.F[3], L.f[1], L.f[3], L.sTop,
			b and string.format("%.1f,%.1f,%.1f", b[1], b[2], b[3]) or tostring(b), t and string.format("%.1f,%.1f,%.1f", t[1], t[2], t[3]) or tostring(t))
	end
	return table.concat(out, " / ")
end
