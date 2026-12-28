-- Move and rotate gizmo.
-- Hover is tested in viewport screen coordinates through C.ProjectToViewport
-- (point at an axis / ring and it lights up; the hit is exact).
-- Input only inside the Primary Viewport. A click on a bone selects the bone.
-- Halo is off in the nested viewport render (otherwise the frame darkens).
-- Move has plane handles too (the squares between two axes): they move in two
-- axes at once, e.g. along a diagonal on the floor.
-- Rotate has, besides the three axis rings, a ring around the line of sight (the white one),
-- an orange screen ring and a trackball (a0.6): drag the orange ring or anywhere inside the
-- rings and the object turns freely in every direction after the mouse, as in SFM and Blender;
-- a click there without a drag still selects.
-- IK (I): a hand / foot pulls its limb; moving or turning the body keeps the feet
-- planted (C.gizmo.ikFeet). Bone locks (C.SetBoneLock): a physical bone of a ragdoll follows
-- another bone of the same ragdoll during a drag — e.g. the right hand holds on to the left one;
-- with IK on, the locked hand pulls its arm.
SPeditor.Client = SPeditor.Client or {}
local C = SPeditor.Client

local AXIS_COLORS = { Color(255, 80, 80), Color(80, 255, 80), Color(90, 150, 255) }
local HOVER_COLOR = Color(255, 230, 80)
local COL_BONE_HOVER = Color(255, 140, 40)   -- the bone under the cursor (a0.9)
local COL_LINE    = Color(255, 255, 255, 90)
local COL_PHYS    = Color(80, 220, 255)
local COL_MANIP   = Color(210, 210, 210)
local COL_SEL     = Color(255, 220, 60)
local COL_LOCK    = Color(255, 140, 40)
local COL_VIEWRING = Color(235, 235, 235)
local COL_SCREENRING = Color(255, 150, 40)   -- Move: the orange ring slides in the screen plane
local COL_BALL     = Color(255, 255, 255, 60)

C.gizmo = C.gizmo or {}
-- (b0.2.6-misc.1) world by default, as the gizmo already behaved: nil drew the World button off, so its
-- first press seemed to do nothing
C.gizmo.space = C.gizmo.space or "world"
-- IK is on from the start (a0.7: people took a limb that would not bend as a bug) and the
-- choice is remembered
local cvIK = CreateClientConVar("gmfm_ik", "1", true, false)
if C.gizmo.ik == nil then C.gizmo.ik = cvIK:GetBool() end
function C.SetIK(on)
	C.gizmo.ik = on and true or false
	RunConsoleCommand("gmfm_ik", on and "1" or "0")
end
-- Stretch (T): Move takes a bone away from its parent — the bone's own offset (a manip
-- value), as in SFM — instead of moving its physics body; the limb grows longer or shifts
local cvStretch = CreateClientConVar("gmfm_stretch", "0", true, false)
if C.gizmo.stretch == nil then C.gizmo.stretch = cvStretch:GetBool() end
function C.SetStretch(on)
	C.gizmo.stretch = on and true or false
	RunConsoleCommand("gmfm_stretch", on and "1" or "0")
end
-- Planted limbs (b0.2.5, after SFM's rig with IK targets on the feet and the hands): moving or
-- turning the body keeps the feet — and, when asked, the hands — where they are, each kind
-- on its own switch (a walk: the pelvis goes, the feet stay; a push-up: the hands stay too)
local cvIKFeet  = CreateClientConVar("gmfm_ik_feet", "1", true, false)
local cvIKHands = CreateClientConVar("gmfm_ik_hands", "0", true, false)
C.gizmo.ikFeet, C.gizmo.ikHands = cvIKFeet:GetBool(), cvIKHands:GetBool()
function C.SetIKFeet(on)
	C.gizmo.ikFeet = on and true or false
	RunConsoleCommand("gmfm_ik_feet", on and "1" or "0")
end
function C.SetIKHands(on)
	C.gizmo.ikHands = on and true or false
	RunConsoleCommand("gmfm_ik_hands", on and "1" or "0")
end

-- plane handles: index 4 + i is the plane across axis i (spanned by the other two axes)
local PLANE_A, PLANE_B = 0.22, 0.42     -- where the square starts and ends, in gizmo sizes
local function planeAxes(i) return (i % 3) + 1, ((i + 1) % 3) + 1 end

local prepareLocks, postSolve        -- below, next to startDrag
local function IK_END(ent, bone) return SPeditor.IK.IsEndEffector(ent:GetBoneName(bone)) end

-- Size of bone markers in the frame (View → Bone size). Large markers cover the
-- fingers and make it hard to hit the right bone, so they are small by default.
local cvBoneSize = CreateClientConVar("gmfm_bone_size", "0.6", true, false)
C.BONE_SIZES = { 0.3, 0.6, 1, 1.6 }
function C.GetBoneSize() return math.Clamp(cvBoneSize:GetFloat(), 0.1, 3) end
function C.SetBoneSize(v) RunConsoleCommand("gmfm_bone_size", tostring(math.Clamp(tonumber(v) or 0.6, 0.1, 3))) end

-- Snapping (b0.2.3): while the snap key is held (Ctrl by default, Interface settings → Keys) a drag
-- of the gizmo goes in steps — units of the map, degrees, parts of the size. The steps are
-- set in View → Snapping. With a step set in C.gizmo (old scenes, scripts) the key turns it off.
-- b0.2.5: steps of 10 units, 30° and a tenth of the size by default (as in Blender, SFM, Roblox
-- Studio), and "Snap always" (gmfm_snap_always): the gizmo goes in steps by itself and the snap
-- key frees it for a fine move instead.
local cvSnapMove  = CreateClientConVar("gmfm_snap_move", "10", true, false, "Snap step of a move, units (the snap key held)", 0.01, 1024)
local cvSnapRot   = CreateClientConVar("gmfm_snap_rot", "30", true, false, "Snap step of a turn, degrees (the snap key held)", 0.1, 180)
local cvSnapScale = CreateClientConVar("gmfm_snap_scale", "0.1", true, false, "Snap step of a scale (the snap key held)", 0.01, 10)
local cvSnapAlways = CreateClientConVar("gmfm_snap_always", "0", true, false, "The gizmo snaps without the snap key; the key frees it", 0, 1)
function C.SnapAlways() return cvSnapAlways:GetBool() end
function C.SetSnapAlways(on) RunConsoleCommand("gmfm_snap_always", on and "1" or "0") end

function C.SnapStep(kind)
	local fixed = kind == "move" and C.gizmo.snapMove or kind == "rot" and C.gizmo.snapRot or 0
	if C.Keys.Down("snap") == cvSnapAlways:GetBool() then return fixed or 0 end
	if (fixed or 0) > 0 then return 0 end
	if kind == "move" then return math.max(cvSnapMove:GetFloat(), 0.01) end
	if kind == "rot" then return math.max(cvSnapRot:GetFloat(), 0.1) end
	return math.max(cvSnapScale:GetFloat(), 0.01)
end

local function rotateVec(v, k, deg)
	local th = math.rad(deg)
	local c, s = math.cos(th), math.sin(th)
	return v * c + k:Cross(v) * s + k * (k:Dot(v) * (1 - c))
end

-- a turn by deg degrees around the unit axis k, as a matrix
local function axisMatrix(k, deg)
	local x = rotateVec(Vector(1, 0, 0), k, deg)
	local y = rotateVec(Vector(0, 1, 0), k, deg)
	local z = rotateVec(Vector(0, 0, 1), k, deg)
	return Matrix({ { x.x, y.x, z.x, 0 }, { x.y, y.y, z.y, 0 }, { x.z, y.z, z.z, 0 }, { 0, 0, 0, 1 } })
end

local VIEW_RING = 1.18      -- radius of the ring around the line of sight, in ring radii
local SCREEN_RING = 1.38    -- Rotate: the orange screen ring, free turn in every direction
local BALL_SPEED = 0.5      -- trackball: degrees per pixel of the mouse

local function makeBasis(axis)
	local ref = (math.abs(axis.z) < 0.9) and Vector(0, 0, 1) or Vector(1, 0, 0)
	local u = axis:Cross(ref):GetNormalized()
	local v = axis:Cross(u)
	return u, v
end

-- An axis that points (almost) at the camera has no stable closest point to the mouse ray:
-- the drag stalled or jumped. Then, as in SFM and Blender, the mouse moving along the axis as
-- the screen shows it moves the object; an axis seen end-on takes the mouse going up and down.
-- Returns the state for screenAxis, or nil when the ray works.
local function screenAxisStart(p0, ad, size)
	local _, vang = C.GetView()
	if math.abs(ad:Dot(vang:Forward())) < 0.9 then return nil end
	local x0, y0, v0 = C.ProjectToViewport(p0)
	local x1, y1, v1 = C.ProjectToViewport(p0 + ad * size)
	local mx, my = gui.MousePos()
	local s = { mx = mx, my = my, upp = size / 120 }
	if v0 and v1 then
		local dx, dy = x1 - x0, y1 - y0
		local len = math.sqrt(dx * dx + dy * dy)
		if len > 6 then s.dx, s.dy, s.upp = dx / len, dy / len, size / len end
	end
	if not s.dx then
		-- end-on: up the screen is along the axis when it points away from the camera
		s.dx, s.dy = 0, ad:Dot(vang:Forward()) > 0 and -1 or 1
	end
	return s
end
local function screenAxis(s)
	local mx, my = gui.MousePos()
	return ((mx - s.mx) * s.dx + (my - s.my) * s.dy) * s.upp
end

local function axisParam(ro, rd, p0, ad)
	local w0 = p0 - ro
	local b  = ad:Dot(rd)
	local d  = ad:Dot(w0)
	local e  = rd:Dot(w0)
	local denom = 1 - b * b
	if denom < 1e-4 then return nil end
	return (b * e - d) / denom
end

local function getTarget()
	local ent = C.selected
	if not IsValid(ent) then return nil end
	-- (b0.2.6 round 7, as SFM) the Clip Editor only shows: things are moved in the Motion or
	-- Graph editor (cl_saeditor_ui.lua C.ClipEditor)
	if C.ClipEditor and C.ClipEditor() then return nil end
	if ent == C.camera.viewEnt or C.IsLocked(ent) then return nil end
	if C.selBone < 0 or C.IsAux(ent) then
		local p, a = C.GetEntityTransform(ent)
		return { kind = "entity", ent = ent, pos = p, ang = a }
	end
	local p, a = C.GetBoneWorld(ent, C.selBone)
	if not p then return nil end
	local physIdx = C.PhysIndexOfBone(ent, C.selBone)
	-- a physics object cannot change its size: the scale of any bone (a hand, the head)
	-- is a bone manip value, like for clavicles and fingers; so is a stretch
	if C.gizmo.mode == "scale" or (C.gizmo.stretch and C.gizmo.mode == "move") then physIdx = nil end
	return {
		kind = physIdx and "phys" or "manip",
		ent = ent, bone = C.selBone, physIdx = physIdx, pos = p, ang = a,
	}
end

local function gizmoAxes(tgt)
	-- a prop is stretched along its own axes
	local stretch = C.gizmo.mode == "scale" and tgt.kind == "entity" and C.CanScale(tgt.ent)
	if tgt.kind == "manip" or stretch or C.gizmo.space == "local" then
		local a = tgt.ang
		return { a:Forward(), -a:Right(), a:Up() }
	end
	return { Vector(1, 0, 0), Vector(0, 1, 0), Vector(0, 0, 1) }
end

local function effMode(tgt)
	local mode = C.gizmo.mode
	-- a bone without a physics object (clavicle, finger): move, rotate and scale go through manip values
	if tgt.kind == "manip" then return mode end
	-- only props have scale; for everything else the tool works as move
	if mode == "scale" and not (tgt.kind == "entity" and C.CanScale(tgt.ent)) then return "move" end
	return mode
end

-- Size and line width of the gizmo (b0.1, View → Gizmo; a big gizmo covered a face being posed):
-- multipliers of the default
local cvGizmoSize  = CreateClientConVar("gmfm_gizmo_size", "1", true, false, "Gizmo size, times the default (0.3..3)")
local cvGizmoWidth = CreateClientConVar("gmfm_gizmo_width", "1", true, false, "Gizmo line width, times the default (0.3..3)")
C.GIZMO_SIZES = { 0.5, 0.75, 1, 1.5, 2 }
function C.GetGizmoSize() return math.Clamp(cvGizmoSize:GetFloat(), 0.3, 3) end
function C.GetGizmoWidth() return math.Clamp(cvGizmoWidth:GetFloat(), 0.3, 3) end

local function gizmoSize(pos)
	local vp, _, fov = C.GetView()
	return math.max(pos:Distance(vp) * 0.14 * (fov / 75) * C.GetGizmoSize(), 2)
end

local function segDist(ax, ay, bx, by, px, py)
	local abx, aby = bx - ax, by - ay
	local apx, apy = px - ax, py - ay
	local len2 = abx * abx + aby * aby
	local t = len2 > 0 and math.Clamp((apx * abx + apy * aby) / len2, 0, 1) or 0
	local cx, cy = ax + abx * t, ay + aby * t
	return math.sqrt((px - cx) ^ 2 + (py - cy) ^ 2)
end

-- a point inside a convex quad (screen corners in order, either winding)
local function pointInQuad(pts, x, y)
	local sign = 0
	for i = 1, 4 do
		local a, b = pts[i], pts[i % 4 + 1]
		local cr = (b[1] - a[1]) * (y - a[2]) - (b[2] - a[2]) * (x - a[1])
		if cr ~= 0 then
			local sg = cr > 0 and 1 or -1
			if sign ~= 0 and sg ~= sign then return false end
			sign = sg
		end
	end
	return true
end

-- Screen-space hit test through projection into the viewport: stable at any angle
-- a0.9: 8 px wanted aiming ("you have to aim to hit it"); the axis under the cursor is drawn
-- thicker and yellow, so what a press takes is seen before it
local HIT_TOL = 14
local function hitTest(tgt)
	local mx, my = gui.MousePos()
	local axes = gizmoAxes(tgt)
	local size = gizmoSize(tgt.pos)
	local mode = effMode(tgt)
	local best, bestD

	if mode == "move" or mode == "scale" then
		local x0, y0, v0 = C.ProjectToViewport(tgt.pos)
		if v0 then
			if math.sqrt((mx - x0) ^ 2 + (my - y0) ^ 2) < 10 then best, bestD = 4, 0 end
			for i = 1, 3 do
				local x1, y1, v1 = C.ProjectToViewport(tgt.pos + axes[i] * size)
				if v1 then
					local d = segDist(x0, y0, x1, y1, mx, my)
					if d < HIT_TOL and (not bestD or d < bestD) then best, bestD = i, d end
				end
			end
			-- the orange screen-plane ring (move only): drag it to slide the object freely as
			-- seen on the screen, as the orange ring of SFM
			if not best and mode == "move" then
				local _, vang = C.GetView()
				local fwd = vang:Forward()
				local u, v = makeBasis(fwd)
				local ringR = size * 0.85 * VIEW_RING
				local prevx, prevy, prevv = nil, nil, false
				for s = 0, 48 do
					local a = (s / 48) * math.pi * 2
					local px, py, pv = C.ProjectToViewport(tgt.pos + (u * math.cos(a) + v * math.sin(a)) * ringR)
					if pv and prevv then
						local d = segDist(prevx, prevy, px, py, mx, my)
						if d < HIT_TOL and (not bestD or d < bestD) then best, bestD = 8, d end
					end
					prevx, prevy, prevv = px, py, pv
				end
			end
			-- the plane squares (move only): the cursor inside the projected square
			if not best and mode == "move" then
				for i = 1, 3 do
					local j, k = planeAxes(i)
					local pts, ok = {}, true
					for _, c in ipairs({ { PLANE_A, PLANE_A }, { PLANE_B, PLANE_A }, { PLANE_B, PLANE_B }, { PLANE_A, PLANE_B } }) do
						local x, y, v = C.ProjectToViewport(tgt.pos + (axes[j] * c[1] + axes[k] * c[2]) * size)
						if not v then ok = false break end
						pts[#pts + 1] = { x, y }
					end
					if ok and pointInQuad(pts, mx, my) then best = 4 + i break end
				end
			end
		end
	else
		local R = size * 0.85
		local _, vang = C.GetView()
		-- index 5: the ring around the line of sight
		local rings = { axes[1], axes[2], axes[3], vang:Forward() }
		for i, axis in ipairs(rings) do
			local u, v = makeBasis(axis)
			local r = (i == 4) and R * VIEW_RING or R
			local prevx, prevy, prevv = nil, nil, false
			for s = 0, 40 do
				local a = (s / 40) * math.pi * 2
				local px, py, pvis = C.ProjectToViewport(tgt.pos + (u * math.cos(a) + v * math.sin(a)) * r)
				if pvis and prevv then
					local d = segDist(prevx, prevy, px, py, mx, my)
					if d < HIT_TOL and (not bestD or d < bestD) then best, bestD = (i == 4) and 5 or i, d end
				end
				prevx, prevy, prevv = px, py, pvis
			end
		end
		-- index 6: the orange screen ring (as the orange ring of Move, but turns freely on every
		-- axis at once)
		local u, v = makeBasis(vang:Forward())
		local prevx, prevy, prevv = nil, nil, false
		for s = 0, 40 do
			local a = (s / 40) * math.pi * 2
			local px, py, pvis = C.ProjectToViewport(tgt.pos + (u * math.cos(a) + v * math.sin(a)) * (R * SCREEN_RING))
			if pvis and prevv then
				local d = segDist(prevx, prevy, px, py, mx, my)
				if d < HIT_TOL and (not bestD or d < bestD) then best, bestD = 6, d end
			end
			prevx, prevy, prevv = px, py, pvis
		end
		-- index 4: the trackball, anywhere inside the rings
		if not best then
			local x0, y0, v0 = C.ProjectToViewport(tgt.pos)
			local xr, yr, vr = C.ProjectToViewport(tgt.pos + vang:Up() * R)
			if v0 and vr and (mx - x0) ^ 2 + (my - y0) ^ 2 < (xr - x0) ^ 2 + (yr - y0) ^ 2 then best = 4 end
		end
	end
	if best then return { mode = mode, index = best } end
end

local function isDescendant(ent, bone, ancestor)
	local b, guard = bone, 0
	while b and b >= 0 and guard < 256 do
		if b == ancestor then return true end
		b = ent:GetBoneParent(b)
		guard = guard + 1
	end
	return false
end

-- The nearest ancestor of the bone that has a physics object
local function nextPhysAncestor(ent, bone)
	local b, guard = ent:GetBoneParent(bone), 0
	while b and b >= 0 and guard < 256 do
		if C.PhysIndexOfBone(ent, b) then return b end
		b = ent:GetBoneParent(b)
		guard = guard + 1
	end
end

-- IK is available for a hand / foot with two physics ancestors (shoulder-elbow / thigh-knee)
-- (a0.9: the chain may be an own one of the model, SPeditor.Rig; the rig turns IK on for it)
local function ikChain(tgt)
	if not (C.gizmo.ik or C.RigOn()) or tgt.kind ~= "phys" then return nil end
	return SPeditor.Rig.ChainFor(tgt.ent, tgt.bone, true)
end

-- IK without physics: a model with no ragdoll (a prop, a model ported without a physics
-- model) is posed by bone offsets. A hand / foot pulls its two parent bones; their new turns
-- become manip angles (the bone's own turn on top of the animation pose: local = rest * manip).
local function manipIKChain(tgt)
	if not (C.gizmo.ik or C.RigOn()) or C.gizmo.stretch or tgt.kind ~= "manip" or C.IsRagdoll(tgt.ent) then return nil end
	return SPeditor.Rig.ChainFor(tgt.ent, tgt.bone, false)
end

local function buildManipIKItems(tgt, root, mid)
	local ent, items = tgt.ent, {}
	for _, b in ipairs({ root, mid, tgt.bone }) do
		local p, a = C.GetBoneWorld(ent, b)
		local par = ent:GetBoneParent(b)
		local _, pa = C.GetBoneWorld(ent, par)
		if not p or not pa then return nil end
		items[#items + 1] = { bone = b, p0 = p, a0 = a, parentAng = pa,
			m0pos = ent:GetManipulateBonePosition(b), m0ang = ent:GetManipulateBoneAngles(b), m0scale = ent:GetManipulateBoneScale(b) }
	end
	return items
end

-- the manip angle that turns a bone to the world angle want, its parent being at parentNew
local function manipFor(it, want, parentNew) return SPeditor.IK.ManipFor(it, want, parentNew) end

local function applyManipIK(d, off)
	local r, m, e = d.items[1], d.items[2], d.items[3]
	local IK = SPeditor.IK
	local midNew, endNew = IK.Solve(r.p0, m.p0, e.p0, e.p0 + off)
	local rAng = IK.RotateAngle(r.a0, m.p0 - r.p0, midNew - r.p0)
	local mAng = IK.RotateAngle(m.a0, e.p0 - m.p0, endNew - midNew)
	r.m1ang = manipFor(r, rAng, r.parentAng)
	m.m1ang = manipFor(m, mAng, rAng)
	e.m1ang = manipFor(e, e.a0, mAng)              -- the hand keeps its turn in the world
	for _, it in ipairs(d.items) do
		it.m1pos, it.m1scale = it.m0pos, it.m0scale
		C.SendBoneManip(d.ent, it.bone, it.m0pos, it.m1ang, it.m0scale)
	end
end

local function buildIKItems(tgt, root, mid)
	local ent, items = tgt.ent, {}
	local function add(b)
		local pi = C.PhysIndexOfBone(ent, b)
		local p, a = C.GetBoneWorld(ent, b)
		if pi and p then items[#items + 1] = { physIdx = pi, p0 = p, a0 = a } end
	end
	add(root) add(mid) add(tgt.bone)               -- the order matters: shoulder, elbow, hand
	if #items < 3 then return nil end
	for b = 0, ent:GetBoneCount() - 1 do           -- fingers and everything below the hand travel with it
		if b ~= tgt.bone and isDescendant(ent, b, tgt.bone) then add(b) end
	end
	return items
end

local function buildItems(tgt)
	local ent = tgt.ent
	if tgt.kind == "entity" then
		-- the main object and all additionally selected ones
		local items = { { ent = ent, p0 = tgt.pos, a0 = tgt.ang, s0 = C.ModelScale(ent), st0 = C.GetStretch(ent) } }
		for _, e in ipairs(C.multi) do
			local par = IsValid(e) and C.AttachParent(e) or nil
			local follows = par and (par == ent or C.IsMulti(par))   -- will follow its parent by itself
			if IsValid(e) and e ~= ent and not C.IsLocked(e) and e ~= C.camera.viewEnt and not follows then
				local p, a = C.GetEntityTransform(e)
				items[#items + 1] = { ent = e, p0 = p, a0 = a, s0 = C.ModelScale(e), st0 = C.GetStretch(e) }
			end
		end
		return items
	end
	if tgt.kind == "manip" then
		-- (b0.2.7) every bone of the selection that has no physics object moves together with
		-- the one the gizmo is on (fingers of a hand, say); each one keeps its own offset
		local items = {}
		for _, b in ipairs(C.SelectedBones()) do
			if b == tgt.bone or (b >= 0 and C.PhysIndexOfBone(ent, b) == nil) then
				-- a bone offset is given in the space of the parent bone
				local par, pa = ent:GetBoneParent(b), nil
				if par and par >= 0 then pa = select(2, C.GetBoneWorld(ent, par)) end
				local _, wa = C.GetBoneWorld(ent, b)
				items[#items + 1] = {
					bone = b, wa0 = wa,
					m0pos = ent:GetManipulateBonePosition(b),
					m0ang = ent:GetManipulateBoneAngles(b),
					m0scale = ent:GetManipulateBoneScale(b),
					parentAng = pa or ent:GetAngles(),
				}
			end
		end
		return items
	end
	local items = {}
	-- the root physics body (the pelvis) always carries the whole body, even if carryChildren
	-- was switched off: moving only body 0 leaves every other frozen body behind and the
	-- constraints stop the pelvis from moving at all
	local carryAll = C.gizmo.carryChildren or tgt.physIdx == 0
	for b = 0, ent:GetBoneCount() - 1 do
		local pi = C.PhysIndexOfBone(ent, b)
		if pi and (b == tgt.bone or (carryAll and isDescendant(ent, b, tgt.bone))) then
			local p, a = C.GetBoneWorld(ent, b)
			if p then items[#items + 1] = { physIdx = pi, p0 = p, a0 = a } end
		end
	end
	return items
end

---------------------------------------------------------------------
-- Planted feet and bone locks: worked out after the dragged bones got their new places
---------------------------------------------------------------------
local FOOT_PATTERNS, HAND_PATTERNS = SPeditor.LimbNames.FOOT, SPeditor.LimbNames.HAND
local function matches(name, patterns)
	local n = string.lower(name or "")
	for _, p in ipairs(patterns) do
		if string.find(n, p, 1, true) then return true end
	end
	return false
end
local function isFoot(name) return matches(name, FOOT_PATTERNS) end
local function isHand(name) return not isFoot(name) and matches(name, HAND_PATTERNS) end

-- The locks of a ragdoll: { [bone] = { to = bone it follows } }. They are a part of the
-- object's look (S.ApplyLook): saved with the scene, undone with Ctrl+Z.
function C.GetBoneLocks(ent)
	local out = {}
	if not IsValid(ent) or not C.IsRagdoll(ent) then return out end
	for b, t in pairs(C.GetLook(ent).locks or {}) do out[tonumber(b)] = { to = t } end
	return out
end

function C.GetBoneLock(ent, bone)
	return C.GetBoneLocks(ent)[bone]
end

local function sendLocks(ent, locks)
	local t = {}
	for b, l in pairs(locks) do t[tostring(b)] = l.to end
	C.EditLook(ent, { locks = t }, true)
end

-- Lock bone to the bone target of the same ragdoll (target nil — unlock). Both must be
-- physical; the place of bone relative to target is the one it has when a drag starts, so
-- the lock never pulls a bone back to an old pose.
function C.SetBoneLock(ent, bone, target)
	if not IsValid(ent) then return false end
	local locks = C.GetBoneLocks(ent)
	if target == nil then
		locks[bone] = nil
		sendLocks(ent, locks)
		return true
	end
	if bone == target or not C.PhysIndexOfBone(ent, bone) or not C.PhysIndexOfBone(ent, target) then return false end
	-- a bone cannot hold on to its own child, and two bones cannot hold on to each other
	if isDescendant(ent, target, bone) then return false end
	local back = locks[target]
	if back and back.to == bone then return false end
	locks[bone] = { to = target }
	sendLocks(ent, locks)
	return true
end

function C.ClearBoneLocks(ent)
	if IsValid(ent) and next(C.GetBoneLocks(ent)) then sendLocks(ent, {}) end
end

local function physDescendants(ent, bone)
	local out = {}
	for b = 0, ent:GetBoneCount() - 1 do
		if b ~= bone and C.PhysIndexOfBone(ent, b) and isDescendant(ent, b, bone) then out[#out + 1] = b end
	end
	return out
end

-- d.post: what postSolve does after every step of a physics drag
prepareLocks = function(d, tgt)
	if d.kind ~= "phys" or d.mode == "scale" then return end
	local ent = d.ent
	local byPhys = {}
	for _, it in ipairs(d.items) do byPhys[it.physIdx] = it end
	local moving = table.Copy(byPhys)          -- bones the drag itself moves
	-- the item of a bone; a bone the drag does not move is added as an "extra" item that stays put
	local function item(b)
		local pi = C.PhysIndexOfBone(ent, b)
		if not pi then return nil end
		if not byPhys[pi] then
			local p, a = C.GetBoneWorld(ent, b)
			if not p then return nil end
			byPhys[pi] = { physIdx = pi, p0 = p, a0 = a, extra = true }
			d.items[#d.items + 1] = byPhys[pi]
		end
		return byPhys[pi]
	end
	local function items(list)
		local out = {}
		for _, b in ipairs(list) do
			local it = item(b)
			if it then out[#out + 1] = it end
		end
		return out
	end
	local post = {}

	-- planted feet (and hands): the body moves, a leg whose thigh is carried along bends so that
	-- the foot stays; a locked hand follows its lock instead
	local locks = C.GetBoneLocks(ent)
	local function planted(name)
		if C.gizmo.ikFeet and isFoot(name) then return true end
		return C.gizmo.ikHands and isHand(name)
	end
	-- (b0.2.6-misc.1) an Auto pose drag plants them itself (cl_autopose.lua)
	if C.gizmo.ik and (C.gizmo.ikFeet or C.gizmo.ikHands) and not d.ik and not d.auto then
		for b = 0, ent:GetBoneCount() - 1 do
			if b ~= tgt.bone and not locks[b] and planted(ent:GetBoneName(b)) and C.PhysIndexOfBone(ent, b) then
				local mid = nextPhysAncestor(ent, b)
				local root = mid and nextPhysAncestor(ent, mid)
				if root and mid ~= tgt.bone and root ~= tgt.bone and moving[C.PhysIndexOfBone(ent, root)]
					and isDescendant(ent, root, tgt.bone) then
					local c = { foot = true, chain = items({ root, mid, b }), tail = items(physDescendants(ent, b)) }
					-- (b0.2.6-misc.1) the knee keeps bending the way it did at the start, in the world: carried
					-- along with the hips it flipped behind the hip-foot line when they pitched
					-- (auto pose does the same). A straight leg gives no side: the carried one is used.
					if #c.chain == 3 then
						local r, m, e = c.chain[1], c.chain[2], c.chain[3]
						local line = (e.p0 - r.p0):GetNormalized()
						local off = (m.p0 - r.p0) - line * (m.p0 - r.p0):Dot(line)
						if off:Length() > 0.02 * r.p0:Distance(m.p0) then c.pole = off end
					end
					post[#post + 1] = c
				end
			end
		end
	end

	-- bone locks
	for bone, lock in pairs(C.GetBoneLocks(ent)) do
		local T = (bone ~= tgt.bone) and item(lock.to)
		local B = T and item(bone)
		if B then
			local c = { target = T, tail = items(physDescendants(ent, bone)) }
			c.lp, c.la = WorldToLocal(B.p0, B.a0, T.p0, T.a0)
			local mid = C.gizmo.ik and IK_END(ent, bone) and nextPhysAncestor(ent, bone)
			local root = mid and nextPhysAncestor(ent, mid)
			if root and root ~= lock.to and mid ~= lock.to then
				c.chain = items({ root, mid, bone })
			else
				c.chain = { B }
			end
			post[#post + 1] = c
		end
	end
	if #post > 0 then d.post = post end
end

local function moved(it)
	if (it.p1 - it.p0):LengthSqr() > 1e-6 then return true end
	local a, b = it.a1, it.a0
	return math.abs(math.AngleDifference(a.p, b.p)) + math.abs(math.AngleDifference(a.y, b.y))
		+ math.abs(math.AngleDifference(a.r, b.r)) > 1e-3
end

-- move the tail (bones below the end of a chain) rigidly with it: from (p, a) to (np, na)
local function carryTail(tail, p, a, np, na)
	for _, t in ipairs(tail) do
		local lp, la = WorldToLocal(t.p1, t.a1, p, a)
		t.p1, t.a1 = LocalToWorld(lp, la, np, na)
	end
end

-- the end of a three-bone chain to (endPos, endAng); the two upper bones bend (IK). pole: the
-- side the middle bends to (nil: its own side now)
local function solveChain(chain, tail, endPos, endAng, pole)
	local r, m, e = chain[1], chain[2], chain[3]
	local IK = SPeditor.IK
	local midNew, endNew
	if pole then midNew, endNew = IK.SolveToward(r.p1, r.p0:Distance(m.p0), m.p0:Distance(e.p0), endPos, pole) end
	if not midNew then midNew, endNew = IK.Solve(r.p1, m.p1, e.p1, endPos) end
	r.a1 = IK.RotateAngle(r.a1, m.p1 - r.p1, midNew - r.p1)
	m.a1 = IK.RotateAngle(m.a1, e.p1 - m.p1, endNew - midNew)
	m.p1 = midNew
	carryTail(tail, e.p1, e.a1, endNew, endAng)
	e.p1, e.a1 = endNew, endAng
end

postSolve = function(d)
	for _, it in ipairs(d.items) do
		if it.extra or not it.p1 then it.p1, it.a1 = it.p0, it.a0 end
	end
	for _, c in ipairs(d.post or {}) do
		if c.foot then
			local e = c.chain[3]
			if #c.chain == 3 and moved(c.chain[1]) then solveChain(c.chain, c.tail, e.p0, e.a0, c.pole) end
		elseif moved(c.target) then
			local wp, wa = LocalToWorld(c.lp, c.la, c.target.p1, c.target.a1)
			if #c.chain == 3 then
				solveChain(c.chain, c.tail, wp, wa)
			else
				local B = c.chain[1]
				carryTail(c.tail, B.p1, B.a1, wp, wa)
				B.p1, B.a1 = wp, wa
			end
		end
	end
end

local function startDrag(tgt, hit)
	local ro, rd = C.MouseRay()
	local turnFree = hit.mode == "rotate" and hit.index >= 4       -- the trackball or the view ring
	local free = (hit.index == 4 or hit.index == 8) and not turnFree
	local plane = (hit.index > 4 and hit.index < 8 and not turnFree) and hit.index - 4 or nil
	local axis = (not free and not plane and not turnFree) and gizmoAxes(tgt)[hit.index] or nil
	if turnFree and hit.index == 5 then axis = select(2, C.GetView()):Forward() end
	local d = {
		kind = tgt.kind, ent = tgt.ent, bone = tgt.bone, physIdx = tgt.physIdx,
		mode = hit.mode, axisIndex = hit.index, axis = axis,
		startPos = tgt.pos, startAng = tgt.ang, total = 0,
	}
	if hit.mode == "scale" then
		d.size = gizmoSize(tgt.pos)
		if free then
			d.free, d.mx0 = true, gui.MouseX()
		else
			d.scrAxis = screenAxisStart(tgt.pos, axis, d.size)
			-- `or 0` made a failed axisParam (nil) look like a valid start of 0 and the drag jumped
			d.t0 = d.scrAxis and 0 or axisParam(ro, rd, tgt.pos, axis)
			if not d.t0 then return end
		end
	elseif hit.mode == "move" and plane then
		local axes = gizmoAxes(tgt)
		local j, k = planeAxes(plane)
		d.plane, d.planeN, d.planeU, d.planeV = plane, axes[plane], axes[j], axes[k]
		d.h0 = util.IntersectRayWithPlane(ro, rd, tgt.pos, d.planeN)
		if not d.h0 then return end
	elseif hit.mode == "move" and free then
		local _, vang = C.GetView()
		d.free, d.camFwd = true, vang:Forward()
		d.h0 = util.IntersectRayWithPlane(ro, rd, tgt.pos, d.camFwd)
		if not d.h0 then return end
	elseif hit.mode == "move" then
		d.scrAxis = screenAxisStart(tgt.pos, axis, gizmoSize(tgt.pos))
		d.t0 = d.scrAxis and 0 or axisParam(ro, rd, tgt.pos, axis)
		if not d.t0 then return end
	elseif turnFree and (hit.index == 4 or hit.index == 6) then
		local _, vang = C.GetView()
		d.ball, d.M = true, Matrix()
		d.mx, d.my = gui.MousePos()
		d.camRight, d.camUp = vang:Right(), vang:Up()
	else
		d.viewRing = turnFree
		d.U, d.V = makeBasis(axis)
		d.raw = 0
		-- (b0.2.5, as Blender and SFM turn) the angle the mouse goes round the gizmo's centre on the
		-- screen is the turn: a ring seen edge-on — where the point on its plane under the mouse runs
		-- off to infinity — turned in jerks or not at all. Turning the mouse anticlockwise turns the
		-- object anticlockwise as seen from the camera.
		local cx, cy, vis = C.ProjectToViewport(tgt.pos)
		local mx, my = gui.MousePos()
		if vis and (mx - cx) ^ 2 + (my - cy) ^ 2 >= 16 then
			local _, vang = C.GetView()
			d.scrRing = { cx = cx, cy = cy, a = math.deg(math.atan2(my - cy, mx - cx)),
				sign = axis:Dot(vang:Forward()) >= 0 and 1 or -1 }
		else
			local h = util.IntersectRayWithPlane(ro, rd, tgt.pos, axis)
			if not h then return end
			local v = h - tgt.pos
			d.lastA = math.deg(math.atan2(v:Dot(d.V), v:Dot(d.U)))
		end
	end
	local root, mid = nil, nil
	-- the rig's knee / elbow: the bend turns toward where it is pulled, the hand / foot stays
	if hit.mode == "move" and C.RigOn() and tgt.kind == "phys" then
		local endBone, pRoot = SPeditor.Rig.PoleOf(tgt.ent, tgt.bone, true)
		if endBone then
			d.items = buildIKItems({ ent = tgt.ent, bone = endBone }, pRoot, tgt.bone)
			d.pole = d.items ~= nil
		end
	end
	if hit.mode == "move" and not d.pole then root, mid = ikChain(tgt) end
	-- (b0.2.6-misc.1) Auto pose: a hand pulled past the arm's reach takes the body along (cl_autopose.lua)
	-- (a foot too, on a biped)
	if root and C.AutoPoseOn() and SPeditor.AutoPose.Wants(tgt.ent, tgt.bone) then
		local st = SPeditor.AutoPose.Begin(tgt.ent, tgt.bone, root, mid)
		if st then
			d.auto, d.items = st, st.items
			root = nil
		end
	end
	-- (b0.2.6-misc.1) Auto pose: the hips, chest, neck or head of a biped moved or turned (not by the trackball)
	if not d.auto and not d.pole and not root and tgt.kind == "phys" and not d.ball
		and (hit.mode == "move" or hit.mode == "rotate") and C.AutoPoseActive() then
		local st = SPeditor.AutoPose.BeginBody(tgt.ent, tgt.bone)
		if st then d.auto, d.items = st, st.items end
	end
	if root then
		d.items = buildIKItems(tgt, root, mid)
		d.ik = d.items ~= nil
	elseif hit.mode == "move" and not d.auto then
		-- (b0.2.6-misc.1) the middle / last joint of a finger bends the finger (cl_fingers.lua); an own IK
		-- chain set on the bone (the bone menu) wins
		local own = tgt.kind == "manip" and SPeditor.Rig.Custom(tgt.ent:GetModel())[tgt.ent:GetBoneName(tgt.bone) or ""]
		if tgt.kind == "manip" and not own and not C.gizmo.stretch and (C.gizmo.ik or C.RigOn() or C.AutoPoseOn()) and SPeditor.Fingers then
			local st = SPeditor.Fingers.BeginIK(tgt.ent, tgt.bone, C.SelectedBones())
			if st then d.fik, d.items = st, st.items end
		end
		if not d.fik then root, mid = manipIKChain(tgt) end
		if root then
			d.items = buildManipIKItems(tgt, root, mid)
			d.mik = d.items ~= nil
		end
	end
	d.items = d.items or buildItems(tgt)
	prepareLocks(d, tgt)
	C.gizmo.drag = d
end

local function sendItems(d)
	if d.kind == "entity" then
		for _, it in ipairs(d.items) do
			if IsValid(it.ent) then C.SendTransform(it.ent, it.p1, it.a1) end
		end
	elseif d.kind == "phys" then
		postSolve(d)
		C.SendPhysBones(d.ent, d.items)
	end
end

local function applyIK(d, off)
	local g, m, e = d.items[1], d.items[2], d.items[3]
	local midNew, endNew = SPeditor.IK.Solve(g.p0, m.p0, e.p0, e.p0 + off)
	g.p1, g.a1 = g.p0, SPeditor.IK.RotateAngle(g.a0, m.p0 - g.p0, midNew - g.p0)
	m.p1, m.a1 = midNew, SPeditor.IK.RotateAngle(m.a0, e.p0 - m.p0, endNew - midNew)
	e.p1, e.a1 = endNew, e.a0
	local delta = endNew - e.p0
	for i = 4, #d.items do
		local it = d.items[i]
		if not it.extra then it.p1, it.a1 = it.p0 + delta, it.a0 end
	end
	sendItems(d)
end

-- off — offset vector in the world (along an axis or in the screen plane)
-- the pole of the rig: the middle of the chain goes round the shoulder-hand line toward the
-- pulled point; the shoulder and the hand (with what hangs from it) stay
local function applyPole(d, off)
	local g, m, e = d.items[1], d.items[2], d.items[3]
	local midNew = SPeditor.IK.SolvePole(g.p0, m.p0, e.p0, m.p0 + off)
	g.p1, g.a1 = g.p0, SPeditor.IK.RotateAngle(g.a0, m.p0 - g.p0, midNew - g.p0)
	m.p1, m.a1 = midNew, SPeditor.IK.RotateAngle(m.a0, e.p0 - m.p0, e.p0 - midNew)
	for i = 3, #d.items do
		local it = d.items[i]
		if not it.extra then it.p1, it.a1 = it.p0, it.a0 end
	end
	sendItems(d)
end

local function applyMove(d, off)
	if d.auto then
		SPeditor.AutoPose.Solve(d.auto, d.auto.E.p0 + off)
		sendItems(d)
		return
	end
	if d.pole then applyPole(d, off) return end
	if d.ik then applyIK(d, off) return end
	if d.mik then applyManipIK(d, off) return end
	if d.fik then SPeditor.Fingers.SolveIK(d.fik, off) return end
	if d.kind == "manip" then
		for _, it in ipairs(d.items) do
			it.m1pos = it.m0pos + WorldToLocal(off, angle_zero, vector_origin, it.parentAng)
			C.SendBoneManip(d.ent, it.bone or d.bone, it.m1pos, it.m0ang, it.m0scale)
		end
		return
	end
	for _, it in ipairs(d.items) do
		if not it.extra then it.p1, it.a1 = it.p0 + off, it.a0 end
	end
	sendItems(d)
end

-- A turn of any kind, as a matrix M around the gizmo centre (the trackball, the view ring)
local function applyTurn(d, M)
	if d.kind == "manip" then
		-- the bone in the world = base * manip (the manip turn is the bone's own, applied
		-- last), so the new manip turn is base⁻¹ * M * the bone at the start
		for _, it in ipairs(d.items) do
			if not it.w0 then
				it.w0 = Matrix()
				it.w0:SetAngles(it.wa0 or d.startAng)
				local m0 = Matrix()
				m0:SetAngles(it.m0ang)
				it.baseInv = (it.w0 * m0:GetInverseTR()):GetInverseTR()
			end
			it.m1ang = (it.baseInv * (M * it.w0)):GetAngles()
			C.SendBoneManip(d.ent, it.bone or d.bone, it.m0pos, it.m1ang, it.m0scale)
		end
		return
	end
	for _, it in ipairs(d.items) do
		if not it.extra then
			it.p1 = d.startPos + M * (it.p0 - d.startPos)
			it.a1 = (M * it.a0:Forward()):AngleEx(M * it.a0:Up())
		end
	end
	sendItems(d)
end

local function applyRotate(d, total)
	if d.auto then
		SPeditor.AutoPose.SolveTurn(d.auto, d.axis, total)
		sendItems(d)
		return
	end
	if d.viewRing then
		applyTurn(d, axisMatrix(d.axis, total))
		return
	end
	if d.kind == "manip" then
		for _, it in ipairs(d.items) do
			local a = Angle(it.m0ang.p, it.m0ang.y, it.m0ang.r)
			if d.axisIndex == 1 then a.r = a.r + total
			elseif d.axisIndex == 2 then a.p = a.p + total
			else a.y = a.y + total end
			it.m1ang = a
			C.SendBoneManip(d.ent, it.bone or d.bone, it.m0pos, a, it.m0scale)
		end
		return
	end
	for _, it in ipairs(d.items) do
		if not it.extra then
			it.p1 = d.startPos + rotateVec(it.p0 - d.startPos, d.axis, total)
			local f = rotateVec(it.a0:Forward(), d.axis, total)
			local u = rotateVec(it.a0:Up(), d.axis, total)
			it.a1 = f:AngleEx(u)
		end
	end
	sendItems(d)
end

-- factor — how many times to change the scale relative to the start of the drag
-- The gizmo centre is uniform scale, an axis is stretching along it (length, width, height).
local function applyScale(d, factor)
	local axis = (not d.free) and d.axisIndex or nil
	if d.kind == "manip" then
		for _, it in ipairs(d.items) do
			local s = Vector(it.m0scale.x, it.m0scale.y, it.m0scale.z)
			if axis then s[axis] = s[axis] * factor else s = s * factor end
			it.m1scale = Vector(math.Clamp(s.x, 0.01, 20), math.Clamp(s.y, 0.01, 20), math.Clamp(s.z, 0.01, 20))
			C.SendBoneManip(d.ent, it.bone or d.bone, it.m0pos, it.m0ang, it.m1scale)
		end
		return
	end
	for _, it in ipairs(d.items) do
		if C.CanScale(it.ent) then
			if axis then
				local st = Vector(it.st0.x, it.st0.y, it.st0.z)
				st[axis] = math.Clamp(st[axis] * factor, 0.05, 10)
				it.st1 = st
				C.EditLook(it.ent, { stretch = { st.x, st.y, st.z } }, false, true)
			else
				it.s1 = math.Clamp(it.s0 * factor, 0.05, 10)
				C.SendScale(it.ent, it.s1)
			end
		end
	end
end

local function updateDrag()
	local d = C.gizmo.drag
	if not IsValid(d.ent) then
		C.gizmo.drag = nil
		return
	end
	local ro, rd = C.MouseRay()
	if d.mode == "scale" then
		local factor
		if d.free then
			factor = 1 + (gui.MouseX() - d.mx0) / 150
		else
			local t = d.scrAxis and screenAxis(d.scrAxis) or axisParam(ro, rd, d.startPos, d.axis)
			if not t then return end
			factor = 1 + (t - d.t0) / math.max(d.size, 1)
		end
		local snap = C.SnapStep("scale")
		if snap > 0 then factor = 1 + math.Round((factor - 1) / snap) * snap end
		factor = math.max(factor, 0.01)
		d.total = factor - 1
		applyScale(d, factor)
	elseif d.mode == "move" and d.plane then
		local h = util.IntersectRayWithPlane(ro, rd, d.startPos, d.planeN)
		if not h then return end
		local off = h - d.h0
		local a, b = off:Dot(d.planeU), off:Dot(d.planeV)
		local snap = C.SnapStep("move")
		if snap > 0 then a, b = math.Round(a / snap) * snap, math.Round(b / snap) * snap end
		off = d.planeU * a + d.planeV * b
		d.total = off:Length()
		applyMove(d, off)
	elseif d.mode == "move" and d.free then
		local h = util.IntersectRayWithPlane(ro, rd, d.startPos, d.camFwd)
		if not h then return end
		local off = h - d.h0
		local snap = C.SnapStep("move")
		if snap > 0 then off = Vector(math.Round(off.x / snap) * snap, math.Round(off.y / snap) * snap, math.Round(off.z / snap) * snap) end
		d.total = off:Length()
		applyMove(d, off)
	elseif d.mode == "move" then
		local t = d.scrAxis and screenAxis(d.scrAxis) or axisParam(ro, rd, d.startPos, d.axis)
		if not t then return end
		local delta = t - d.t0
		local snap = C.SnapStep("move")
		if snap > 0 then delta = math.Round(delta / snap) * snap end
		d.total = delta
		applyMove(d, d.axis * delta)
	elseif d.ball then
		-- the trackball: the object turns after the mouse, as if a ball in front of it was rolled
		local mx, my = gui.MousePos()
		local dx, dy = mx - d.mx, my - d.my
		if dx == 0 and dy == 0 then return end
		d.mx, d.my = mx, my
		local axis = d.camUp * dx + d.camRight * dy
		local deg = axis:Length() * BALL_SPEED
		d.M = axisMatrix(axis:GetNormalized(), deg) * d.M
		d.total = d.total + deg
		applyTurn(d, d.M)
	else
		if d.scrRing then
			-- the mouse going round the gizmo's centre on the screen turns it as far (see startDrag)
			local r = d.scrRing
			local mx, my = gui.MousePos()
			if (mx - r.cx) ^ 2 + (my - r.cy) ^ 2 < 16 then return end
			local a = math.deg(math.atan2(my - r.cy, mx - r.cx))
			d.raw = d.raw + math.NormalizeAngle(a - r.a) * r.sign
			r.a = a
		else
			local h = util.IntersectRayWithPlane(ro, rd, d.startPos, d.axis)
			if not h then return end
			local v = h - d.startPos
			local a = math.deg(math.atan2(v:Dot(d.V), v:Dot(d.U)))
			d.raw = d.raw + math.NormalizeAngle(a - d.lastA)
			d.lastA = a
		end
		local total = d.raw
		local snap = C.SnapStep("rot")
		if snap > 0 then total = math.Round(total / snap) * snap end
		d.total = total
		applyRotate(d, total)
	end
end

local pickClick          -- below, next to onPress

local function endDrag()
	local d = C.gizmo.drag
	C.gizmo.drag = nil
	C.FlushQueue()
	-- a click inside the rotate rings without a drag is an ordinary click: it selects a bone
	if d and d.ball and d.total == 0 then
		pickClick()
		return
	end
	if not d or d.total == 0 or not IsValid(d.ent) then return end
	local ref = C.Ref(d.ent)
	for _, it in ipairs(d.items) do
		if it.ent then it.ref = C.Ref(it.ent) end
	end
	local function restore(useAfter)
		local ent = C.Deref(ref)
		if d.kind == "entity" then
			-- every selected object has its own reference
			for _, it in ipairs(d.items) do
				local e = it.ref and C.Deref(it.ref)
				if e then
					if d.mode == "scale" then
						if it.s1 then C.SendScale(e, useAfter and it.s1 or it.s0, true) end
						if it.st1 then
							local st = useAfter and it.st1 or it.st0
							C.EditLook(e, { stretch = { st.x, st.y, st.z } }, true, true)
						end
					else
						C.SendTransform(e, useAfter and it.p1 or it.p0, useAfter and it.a1 or it.a0, true)
					end
				end
			end
			return
		end
		if not ent then return end
		if d.kind == "phys" then
			local list = {}
			for _, it in ipairs(d.items) do
				list[#list + 1] = {
					physIdx = it.physIdx,
					p1 = useAfter and it.p1 or it.p0,
					a1 = useAfter and it.a1 or it.a0,
				}
			end
			C.SendPhysBones(ent, list, true)
			return
		end
		for _, it in ipairs(d.items) do
			if d.kind == "manip" then
				C.SendBoneManip(ent, it.bone or d.bone, useAfter and it.m1pos or it.m0pos, useAfter and it.m1ang or it.m0ang,
					useAfter and it.m1scale or it.m0scale, true)
			else
				C.SendTransform(ent, useAfter and it.p1 or it.p0, useAfter and it.a1 or it.a0, true)
			end
		end
	end
	-- which parts of the model the drag changed: the bone keys of SAeditor key only those
	local parts = {}
	if d.kind == "phys" then
		local root = false
		for _, it in ipairs(d.items) do
			-- (b0.2.6-misc.1) Auto pose sends every body: only those it moved are keyed
			if it.physIdx and (not d.auto or (it.p1 and moved(it))) then
				parts[#parts + 1] = "p" .. it.physIdx
				root = root or it.physIdx == 0
			end
		end
		-- the other bodies are kept relative to the root body: when it moves alone, all of
		-- them changed in that sense, and the key holds the whole pose
		if root and IsValid(d.ent) then
			parts = {}
			for b = 0, d.ent:GetBoneCount() - 1 do
				local pi = C.PhysIndexOfBone(d.ent, b)
				if pi then parts[#parts + 1] = "p" .. pi end
			end
		end
	elseif d.kind == "manip" then
		-- every bone the drag moved gets its key: the IK chain (applyManipIK) and the bones of the
		-- selection (b0.2.7); or the others would fall back to their old keys on the next frame
		parts[1] = "b" .. d.bone
		for _, it in ipairs(d.items) do
			if it.bone and it.bone ~= d.bone then parts[#parts + 1] = "b" .. it.bone end
		end
	end
	C.lastEditParts = { ent = d.ent, parts = table.concat(parts, ","), t = RealTime() }
	-- (b0.2.6-misc.1) a camera, light or effect dragged: which of its attributes changed — "a0" the place,
	-- "a1" the turn (SA.ATTRS). Auto key keys only those: turning a camera set a key of its place too
	if d.kind == "entity" and d.mode ~= "scale" then
		local aux = {}
		for _, it in ipairs(d.items) do
			local e = it.ent or d.ent
			if IsValid(e) and C.IsAux(e) and it.p0 and it.p1 then
				local list = {}
				if it.p0:DistToSqr(it.p1) > 1e-4 then list[#list + 1] = "a0" end
				if it.a0 and it.a1 and (math.abs(math.AngleDifference(it.a0.p, it.a1.p)) > 0.01
					or math.abs(math.AngleDifference(it.a0.y, it.a1.y)) > 0.01
					or math.abs(math.AngleDifference(it.a0.r, it.a1.r)) > 0.01) then list[#list + 1] = "a1" end
				if #list > 0 then aux[e] = table.concat(list, ",") end
			end
		end
		C.lastEditAux = next(aux) and { map = aux, t = RealTime() } or nil
	end
	C.PushHistory(d.mode,
		function() restore(false) end,
	function() restore(true) end)
end

local lmbPrev = false
-- A click on a bone in the viewport: selects the bone (the gizmo goes onto the bone)
function pickClick()
	local ent = C.selected
	-- Shift / Ctrl + click (Interface settings → Keys): add to / remove from the selection
	local adding = C.Keys.ClickAny(C.MULTI_CLICK)
	-- a control of the rig: its bone, with the tool it is for (a0.9)
	local rc = not adding and C.hoverRig
	if rc and IsValid(ent) then
		C.Select(ent, rc.bone)
		C.gizmo.mode = rc.kind == "fk" and "rotate" or "move"
		return
	end
	if IsValid(ent) and not C.IsAux(ent) and C.showSkeleton then
		local b = C.PickBone(ent, 16)
		-- a click on the body of the selected ragdoll away from the markers: the body part under
		-- the cursor (the markers are small and hard to hit while animating)
		if not b and C.IsRagdoll(ent) and C.PickEntity() == ent then b = C.PickBodyBone(ent) end
		if b then
			-- (b0.2.7) Shift / Ctrl + click adds the bone to the bones the gizmo moves together
			if adding then C.ToggleBone(ent, b) else C.Select(ent, b) end
			return
		end
	end
	local picked = C.PickEntity()
	-- a press on empty space starts a selection box (b0.2): dragged, it takes every object
	-- inside it; with Shift / Ctrl it adds them to what is selected
	if not IsValid(picked) then
		local mx, my = gui.MousePos()
		C.marquee = { x0 = mx, y0 = my, x1 = mx, y1 = my, add = adding }
	end
	if adding then
		-- a click on empty space resets nothing
		if IsValid(picked) then C.ToggleMulti(picked) end
		return
	end
	C.Select(picked, -1)
end

-- the box is a drag, not a click, once it is this many pixels across
local MARQUEE_MIN = 5

function C.MarqueeShown()
	local m = C.marquee
	return m and (math.abs(m.x1 - m.x0) >= MARQUEE_MIN or math.abs(m.y1 - m.y0) >= MARQUEE_MIN)
end

-- the objects whose middle is inside the box (locked and hidden ones are left out, as by
-- a click); the work camera's own view camera is not one
local function marqueeObjects(m)
	local x0, x1 = math.min(m.x0, m.x1), math.max(m.x0, m.x1)
	local y0, y1 = math.min(m.y0, m.y1), math.max(m.y0, m.y1)
	local out = {}
	for _, obj in ipairs(C.BuildEntityList()) do
		local e = obj.ent
		if IsValid(e) and e ~= C.camera.viewEnt and not C.IsLocked(e) and not C.IsHidden(e) then
			local x, y, vis = C.ProjectToViewport(C.CenterOf(e))
			if vis and x >= x0 and x <= x1 and y >= y0 and y <= y1 then out[#out + 1] = e end
		end
	end
	return out
end

local function endMarquee()
	local m = C.marquee
	C.marquee = nil
	if not m or not (math.abs(m.x1 - m.x0) >= MARQUEE_MIN or math.abs(m.y1 - m.y0) >= MARQUEE_MIN) then return end
	local list = marqueeObjects(m)
	if not m.add then
		if #list == 0 then return end
		C.Select(list[1], -1)
		for i = 2, #list do C.multi[#C.multi + 1] = list[i] end
		if #list > 1 then hook.Run("SPeditor_MultiChanged") end
		return
	end
	local changed = false
	for _, e in ipairs(list) do
		if not IsValid(C.selected) then
			C.Select(e, -1, true)
		elseif e ~= C.selected and not C.IsMulti(e) then
			C.multi[#C.multi + 1] = e
			changed = true
		end
	end
	if changed then hook.Run("SPeditor_MultiChanged") end
end

-- drawn over the Primary Viewport picture (cl_ui_main.lua); ox, oy — the screen place of the panel
function C.DrawMarquee(ox, oy)
	if not C.MarqueeShown() then return end
	local m = C.marquee
	ox, oy = ox or 0, oy or 0
	local x0, y0 = math.min(m.x0, m.x1) - ox, math.min(m.y0, m.y1) - oy
	local w, h = math.abs(m.x1 - m.x0), math.abs(m.y1 - m.y0)
	local UI = SPeditor.UI
	local acc = UI and UI.PAL and UI.PAL.ORANGE or Color(233, 145, 45)
	surface.SetDrawColor(acc.r, acc.g, acc.b, 40)
	surface.DrawRect(x0, y0, w, h)
	surface.SetDrawColor(acc.r, acc.g, acc.b, 230)
	surface.DrawOutlinedRect(x0, y0, w, h, 1)
	-- what the box would take, marked already
	for _, e in ipairs(marqueeObjects(m)) do
		local x, y = C.ProjectToViewport(C.CenterOf(e))
		surface.DrawOutlinedRect(x - ox - 5, y - oy - 5, 10, 10, 1)
	end
end

local function onPress(tgt)
	if tgt then
		local hit = hitTest(tgt)
		if hit then
			startDrag(tgt, hit)
			return
		end
	end
	pickClick()
end

SPeditor.Hook("Think", "SPeditor.GizmoInput", function()
	if not C.active or C.exporting then
		lmbPrev = false
		C.gizmo.drag = nil
		C.marquee = nil
		return
	end
	local g = C.gizmo
	-- the window lost focus (Alt+Tab, minimized): the drag ends where it is (the release may
	-- never reach the game), and a new press counts only after the button is seen released
	if not system.HasFocus() then
		C.marquee = nil
		if g.drag then
			if g.drag.ball and g.drag.total == 0 then g.drag = nil else endDrag() end
		end
		lmbPrev = true
		return
	end
	local lmb = input.IsMouseDown(MOUSE_LEFT)
	local alt = input.IsKeyDown(KEY_LALT) or input.IsKeyDown(KEY_RALT)
	local hovering = C.MouseInViewport() and not C.camMode
	local tgt = getTarget()
	-- the points of the selected effect come before the gizmo (cl_fxpoints.lua)
	local FXP = SPeditor.FxPoints
	local fxHover = hovering and not alt and FXP and (FXP.Dragging() or FXP.Hover() ~= nil)
	if not g.drag then
		g.hover = (tgt and hovering and not fxHover) and hitTest(tgt) or nil
		-- the bone a click would pick (the skeleton is shown, nothing of the gizmo is under the cursor)
		local ent = C.selected
		C.hoverRig = (hovering and not g.hover and SPeditor.Rig) and SPeditor.Rig.Pick(ent) or nil
		C.hoverBone = (hovering and not g.hover and not C.hoverRig and C.showSkeleton and IsValid(ent) and not C.IsAux(ent))
			and C.PickBone(ent, 16) or nil
	else
		C.hoverBone, C.hoverRig = nil, nil
	end
	if lmb and not lmbPrev then
		C.marquee = nil
		-- the viewport takes the mouse by polling, so Derma never sees the press: a menu of the
		-- menu bar stayed open over the viewport (b0.2.3)
		if hovering then
			CloseDermaMenus()
			-- and a text field typed in last (the ASE search) let go of the keyboard: it kept
			-- it, and Ctrl+Z, Space and the other keys did nothing (b0.2.4)
			local f = vgui.GetKeyboardFocus()
			if IsValid(f) and C.TypingIn(f) then f:KillFocus() end
		end
		-- a placing tool (b0.2.1, the NPCs of a take) takes the click instead of the selection
		if hovering and not alt and C.placeTool then
			C.placeTool.click()
		elseif hovering and not alt and FXP and FXP.Press() then
			-- a point of the selected effect taken by the mouse: cl_fxpoints.lua drags it
		elseif hovering and not alt then
			onPress(tgt)
		end
	elseif lmb and g.drag then
		updateDrag()
	elseif lmb and C.marquee then
		C.marquee.x1, C.marquee.y1 = gui.MousePos()
	elseif not lmb and lmbPrev and g.drag then
		endDrag()
	end
	if not lmb and C.marquee then endMarquee() end
	lmbPrev = lmb
end)

local function drawGizmo(tgt)
	local g = C.gizmo
	local axes = gizmoAxes(tgt)
	local size = gizmoSize(tgt.pos)
	local w    = size * 0.025 * C.GetGizmoWidth() / math.sqrt(C.GetGizmoSize())
	local mode = effMode(tgt)
	local hv   = g.drag and { mode = g.drag.mode, index = g.drag.axisIndex } or g.hover
	local R = size * 0.85
	local function ring(axis, r, col, width)
		local u, v = makeBasis(axis)
		local prev
		for s = 0, 48 do
			local a = (s / 48) * math.pi * 2
			local p = tgt.pos + (u * math.cos(a) + v * math.sin(a)) * r
			if prev then render.DrawBeam(prev, p, width, 0, 1, col) end
			prev = p
		end
	end
	render.SetColorMaterialIgnoreZ()
	if mode == "move" or mode == "scale" then
		local half = Vector(w * 2, w * 2, w * 2)
		for i = 1, 3 do
			local hot = hv and hv.mode == mode and hv.index == i
			local col = hot and HOVER_COLOR or AXIS_COLORS[i]
			local tip = tgt.pos + axes[i] * size
			render.DrawBeam(tgt.pos, tip, hot and w * 2 or w, 0, 1, col)
			if mode == "scale" then
				render.DrawBox(tip, tgt.ang, -half, half, col)     -- scale has cubes at the ends
			else
				render.DrawSphere(tip, w * 2.2, 8, 8, col)
			end
		end
		if mode == "move" then
			for i = 1, 3 do
				local j, k = planeAxes(i)
				local hot = hv and hv.mode == "move" and hv.index == 4 + i
				local c = hot and HOVER_COLOR or AXIS_COLORS[i]
				local fill = Color(c.r, c.g, c.b, hot and 150 or 70)
				local function at(u, v) return tgt.pos + (axes[j] * u + axes[k] * v) * size end
				local p1, p2, p3, p4 = at(PLANE_A, PLANE_A), at(PLANE_B, PLANE_A), at(PLANE_B, PLANE_B), at(PLANE_A, PLANE_B)
				render.DrawQuad(p1, p2, p3, p4, fill)
				render.DrawQuad(p4, p3, p2, p1, fill)      -- seen from the other side too
				render.DrawLine(p1, p2, c, false) render.DrawLine(p2, p3, c, false)
				render.DrawLine(p3, p4, c, false) render.DrawLine(p4, p1, c, false)
			end
			-- the orange screen-plane ring of Move
			local fwd = select(2, C.GetView()):Forward()
			local hot = hv and hv.mode == "move" and hv.index == 8
			ring(fwd, R * VIEW_RING, hot and HOVER_COLOR or COL_SCREENRING, hot and w * 2 or w)
		end
	else
		for i = 1, 3 do
			local hot = hv and hv.mode == "rotate" and hv.index == i
			ring(axes[i], R, hot and HOVER_COLOR or AXIS_COLORS[i], hot and w * 2 or w)
		end
		local fwd = select(2, C.GetView()):Forward()
		-- the ring around the line of sight, the outline of the trackball, and the orange
		-- screen ring (free turn on all axes at once)
		local hotScreen = hv and hv.mode == "rotate" and hv.index == 6
		ring(fwd, R * SCREEN_RING, hotScreen and HOVER_COLOR or COL_SCREENRING, hotScreen and w * 2 or w)
		ring(fwd, R * VIEW_RING, (hv and hv.mode == "rotate" and hv.index == 5) and HOVER_COLOR or COL_VIEWRING, w)
		ring(fwd, R, (hv and hv.mode == "rotate" and hv.index == 4) and HOVER_COLOR or COL_BALL, w * 0.5)
	end
	render.DrawSphere(tgt.pos, w * 2, 8, 8, (hv and hv.index == 4) and HOVER_COLOR or color_white)
end

local function drawSkeleton(ent)
	if not C.showSkeleton then return end
	render.SetColorMaterialIgnoreZ()
	local vp = C.GetView()
	local size = C.GetBoneSize()
	local hidden = C.HiddenBones(ent)
	for b = 0, ent:GetBoneCount() - 1 do
		if ent:GetBoneName(b) ~= "__INVALIDBONE__" and not hidden[b] then
			local p = C.GetBoneWorld(ent, b)
			if p then
				local par = ent:GetBoneParent(b)
				if par and par >= 0 then
					local pp = C.GetBoneWorld(ent, par)
					if pp then render.DrawBeam(pp, p, math.Clamp(p:Distance(vp) * 0.0012 * size, 0.02, 0.35), 0, 1, COL_LINE) end
				end
				local isSel = (b == C.selBone) or (C.boneSet and C.boneSet[b]) or false
				local hot   = (b == C.hoverBone and ent == C.selected)
				local phys  = C.PhysIndexOfBone(ent, b) ~= nil
				local col   = isSel and COL_SEL or (hot and COL_BONE_HOVER or (phys and COL_PHYS or COL_MANIP))
				local r     = math.max(p:Distance(vp) * 0.004 * size, 0.04) * ((isSel or hot) and 1.8 or (phys and 1.3 or 0.9))
				render.DrawSphere(p, r, 6, 6, col)
			end
		end
	end
	-- bone locks: a line from the locked bone to the bone it holds on to
	for bone, lock in pairs(C.GetBoneLocks(ent)) do
		local p, q = C.GetBoneWorld(ent, bone), C.GetBoneWorld(ent, lock.to)
		if p and q then render.DrawBeam(p, q, math.Clamp(p:Distance(vp) * 0.002, 0.05, 0.5), 0, 1, COL_LOCK) end
	end
end

-- Hiding bones (b0.2.5): the bone of the menu, and all hidden bones of the object back
function C.BoneHideMenu(m, ent, bone)
	local L = SPeditor.L
	if not IsValid(ent) then return end
	if bone and bone >= 0 then
		local name = string.gsub(ent:GetBoneName(bone) or "", "^ValveBiped%.Bip01_", "")
		m:AddOption(string.format(L("bone_hide"), name), function() C.SetBoneHidden(ent, bone, true) end):SetIcon("icon16/eye.png")
	end
	local n = table.Count(C.HiddenBones(ent))
	if n > 0 then
		m:AddOption(string.format(L("bone_unhide_all"), n), function() C.EditLook(ent, { hidebones = {} }, true) end)
	end
end

-- The lock menu of a bone (the object menu, when a physical bone of a ragdoll is selected)
function C.BoneLockMenu(m, ent, bone)
	local L = SPeditor.L
	if not IsValid(ent) or not C.PhysIndexOfBone(ent, bone) then return end
	local short = function(b) return (string.gsub(ent:GetBoneName(b) or "", "^ValveBiped%.Bip01_", "")) end
	local lock = C.GetBoneLock(ent, bone)
	local sub = m:AddSubMenu(string.format(L("lock_bone_to"), short(bone)))
	for b = 0, ent:GetBoneCount() - 1 do
		if b ~= bone and C.PhysIndexOfBone(ent, b) then
			sub:AddOption(short(b), function()
				if C.SetBoneLock(ent, bone, b) then
					SPeditor.Notify(string.format(L("lock_bone_done"), short(bone), short(b)), 0)
				else
					SPeditor.Notify(L("lock_bone_bad"), 1)
				end
			end):SetChecked(lock ~= nil and lock.to == b)
		end
	end
	if lock then
		m:AddOption(string.format(L("lock_bone_off"), short(bone)), function() C.SetBoneLock(ent, bone, nil) end):SetIcon("icon16/lock_break.png")
	end
	if next(C.GetBoneLocks(ent)) then
		m:AddOption(L("lock_bone_clear"), function() C.ClearBoneLocks(ent) end)
	end
end

-- The helpers (skeleton, rig, frames of the selection, gizmo) are drawn over the finished
-- picture of the Primary Viewport (b0.1, cl_render.lua calls this in a 3D view of the same
-- camera): no longer from a hook inside the scene, where another addon's hook that returns a
-- value stopped them (the gizmo never showed for some players), fullbright turned them black
-- and white, and the render look (a finished frame) had none at all.
function C.DrawHelpers3D()
	if not C.active or C.hideUI or C.vpPass == "secondary" then return end
	local ent = C.selected
	render.SetLightingMode(0)
	local ok, err = pcall(function()
	if IsValid(ent) and not C.IsAux(ent) then
		drawSkeleton(ent)
		if SPeditor.Rig then SPeditor.Rig.Draw(ent) end
	end
	-- frames of the additionally selected objects
	for _, e in ipairs(C.multi) do
		if IsValid(e) and e ~= ent then
			if C.IsRagdoll(e) then
				local mins, maxs = e:WorldSpaceAABB()
				render.DrawWireframeBox(vector_origin, angle_zero, mins, maxs, COL_SEL, false)
			else
				local sc = C.ScaleVec(e)
				render.DrawWireframeBox(e:GetPos(), e:GetAngles(), e:OBBMins() * sc, e:OBBMaxs() * sc, COL_SEL, false)
			end
		end
	end
	local tgt = getTarget()
	if tgt then drawGizmo(tgt) end
	-- helpers of other parts (b0.2.1: the marks of the NPCs of a take)
	hook.Run("GMFM_DrawHelpers3D")
	end)
	if not ok then ErrorNoHalt("[GM:FM] gizmo: " .. tostring(err) .. "\n") end
end
hook.Remove("PostDrawTranslucentRenderables", "SPeditor.Gizmo")

-- Halo only in the main pass: in the nested viewport render it darkens the frame
local HALO_COL, haloList = Color(255, 200, 60), {}
SPeditor.Hook("PreDrawHalos", "SPeditor.Halo", function()
	if not C.active or C.hideUI or C.renderViewEnt or C.vpPass then return end
	local ent = C.selected
	if IsValid(ent) and not C.IsLight(ent) and not C.IsEffect(ent) and ent ~= C.camera.viewEnt then
		haloList[1] = ent
		halo.Add(haloList, HALO_COL, 2, 2, 1, true, true)
	end
end)

SPeditor.Hook("PostRenderVGUI", "SPeditor.GizmoHUD", function()
	local d = C.gizmo.drag
	if not C.active or not d or C.hideUI then return end
	local mx, my = gui.MousePos()
	local text
	if d.mode == "scale" then
		text = string.format("x%.2f", 1 + d.total)
	else
		text = string.format("%.1f %s", d.total, SPeditor.L(d.mode == "move" and "unit_units" or "unit_deg"))
	end
	draw.SimpleTextOutlined(text, "DermaDefaultBold", mx + 18, my + 18, color_white, TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP, 1, color_black)
end)

-- the name of the bone under the cursor, beside the cursor (a0.9: on a model with many bones
-- it was not clear which one a click would take)
SPeditor.Hook("DrawOverlay", "SPeditor.BoneHover", function()
	local b, ent = C.hoverBone, C.selected
	if not C.active or C.hideUI or not b or not IsValid(ent) or C.gizmo.drag then return end
	local name = ent:GetBoneName(b) or ""
	name = string.gsub(name, "^ValveBiped%.Bip01_", "")
	local mx, my = gui.MousePos()
	surface.SetFont("SPeditor.Small")
	local tw, th = surface.GetTextSize(name)
	draw.RoundedBox(3, mx + 14, my + 10, tw + 10, th + 4, Color(20, 20, 20, 220))
	draw.SimpleText(name, "SPeditor.Small", mx + 19, my + 12, COL_BONE_HOVER)
end)
