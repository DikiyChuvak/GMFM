--[[
 The two points of an effect, taken by the mouse in the viewport.

An effect with a Length has two points: 1 — where it is, 2 — its second point, where a tracer
flies or a beam goes. GM:FM moved them only together (the gizmo), and the second one only with
the Length slider and a turn of the effect. Here both are handles in the Primary Viewport, as the
points of a rope in Garry's Mod: drag one and only it moves — the other stays where it is, and
the turn and the Length of the effect follow. The gizmo (its arrows, planes and ring) still moves
the whole effect. The Animation Set Editor also gets the tool gun's way: put point 1 or point 2
where the next click in the viewport hits (a wall, the floor, a model).

One drag or click is one undo step, and with Auto key on it keys the place, turn and length of
the effect only (SA.ATTRS.effect).

  FX.Hover()                 the handle under the cursor { ent, which = 1 | 2 } or nil
  FX.Press()                 the viewport's left press: true when a handle took it (cl_gizmo.lua)
  FX.Dragging()              a handle is being dragged
  FX.PickPoint(ent, which)   the next click in the viewport puts that point there
]]
SPeditor.FxPoints = SPeditor.FxPoints or {}
local FX = SPeditor.FxPoints
local C  = SPeditor.Client
local L  = SPeditor.L

local function addStrings(code, t)
	SPeditor.Lang[code] = SPeditor.Lang[code] or {}
	for k, v in pairs(t) do SPeditor.Lang[code][k] = v end
end
addStrings("en", {
	fxp_hint = "Point %d of the effect: drag it, the other point stays",
	fxp_pick1 = "Put point 1 (the start) with a click…",
	fxp_pick2 = "Put point 2 (the end) with a click…",
	fxp_pick_hint = "Effect: click where point %d goes   (Esc — cancel)",
	fxp_help = "The points of the effect are dragged in the viewport: 1 — where it starts, 2 — where a tracer flies or a beam goes. The gizmo moves both.",
	fxp_mounted = "Point 1 of this effect is the muzzle it is held at.",
	hist_effect_point = "effect point",
})
addStrings("ru", {
	fxp_hint = "Точка %d эффекта: тяните, вторая точка останется на месте",
	fxp_pick1 = "Поставить точку 1 (начало) щелчком…",
	fxp_pick2 = "Поставить точку 2 (конец) щелчком…",
	fxp_pick_hint = "Эффект: щёлкните, куда поставить точку %d   (Esc — отмена)",
	fxp_help = "Точки эффекта таскаются мышкой во вьюпорте: 1 — откуда он идёт, 2 — куда летит трассер или идёт луч. Гизмо двигает обе сразу.",
	fxp_mounted = "Точка 1 этого эффекта — дуло, к которому он прикреплён.",
	hist_effect_point = "точка эффекта",
})

local HIT = 9          -- how near the cursor must be to a handle, pixels
local MIN_LEN = 1      -- a dragged second point never falls onto the first (Length 0 — one point)

local function maxLen()
	for _, f in ipairs(SPeditor.EffectFields or {}) do
		if f.key == "length" then return f.max end
	end
	return 8000
end

local function mounted(ent)
	local E = SPeditor.Effects
	return E and E.Mount and E.Mount(ent) ~= nil
end

-- the selected effect, if its points can be taken now (the same rules as the gizmo)
local function target()
	local ent = C.selected
	if not C.active or C.hideUI or C.exporting or not IsValid(ent) or not C.IsEffect(ent) then return nil end
	if C.IsLocked(ent) or ent == C.camera.viewEnt then return nil end
	if C.ClipEditor and C.ClipEditor() then return nil end
	return ent
end

-- the place, turn and length of an effect, and its points (p1 nil: held at a muzzle; p2 nil: one point)
local function state(ent)
	local pos, ang = C.GetEntityTransform(ent)
	local len = ent:GetFxLength()
	return {
		pos = pos, ang = ang, len = len,
		-- the point of a curve moves with its handles (cl_curves.lua)
		whole = ent:GetFxSource() == "curvept",
		p1 = not mounted(ent) and pos or nil,
		p2 = len > 0 and pos + ang:Forward() * len or nil,
	}
end

-- ang turned the shortest way so that it looks along v (the roll of the effect is kept)
local function turnTo(ang, v)
	local out = Angle(ang.p, ang.y, ang.r)
	if v:LengthSqr() < 1e-6 then return out end
	local f, t = ang:Forward(), v:GetNormalized()
	local axis = f:Cross(t)
	local s, c = axis:Length(), f:Dot(t)
	if s < 1e-6 then
		if c < 0 then out:RotateAroundAxis(ang:Up(), 180) end
		return out
	end
	local deg = math.deg(math.atan2(s, c))
	out:RotateAroundAxis(axis / s, deg)
	if out:Forward():Dot(t) < 0.999 then
		out = Angle(ang.p, ang.y, ang.r)
		out:RotateAroundAxis(axis / s, -deg)
	end
	return out
end

-- the effect with point `which` at p and the other point where it was: { pos, ang, len }
local function solve(st, which, p)
	if which == 2 then
		local v = p - st.pos
		return { pos = st.pos, ang = turnTo(st.ang, v), len = math.Clamp(v:Length(), MIN_LEN, maxLen()) }
	end
	if not st.p2 or st.whole then return { pos = p, ang = st.ang, len = st.len } end
	local v = st.p2 - p
	return { pos = p, ang = turnTo(st.ang, v), len = math.Clamp(v:Length(), MIN_LEN, maxLen()) }
end

local function send(ent, s, now)
	C.SendTransform(ent, s.pos, s.ang, now)
	C.SendEffectEdit(ent, { length = s.len }, now, true)
end

local function attr(field)
	local comp = SPeditor.Component and SPeditor.Component("saeditor")
	local SA = comp and comp.SA
	local i = SA and SA.AttrIndex and SA.AttrIndex("effect", field)
	return i and ("a" .. i) or nil
end

-- one undo step from `before` to `after`; Auto key keys only what changed
local function commit(ent, before, after)
	if not IsValid(ent) then return end
	local parts, whole = {}, false
	local function mark(field, changed)
		if not changed then return end
		local a = attr(field)
		if a then parts[#parts + 1] = a else whole = true end
	end
	mark("pos", before.pos:DistToSqr(after.pos) > 1e-4)
	mark("ang", math.abs(math.AngleDifference(before.ang.p, after.ang.p)) > 0.01
		or math.abs(math.AngleDifference(before.ang.y, after.ang.y)) > 0.01
		or math.abs(math.AngleDifference(before.ang.r, after.ang.r)) > 0.01)
	mark("length", math.abs(before.len - after.len) > 1e-3)
	if #parts == 0 and not whole then return end
	C.lastEditAux = (not whole) and { map = { [ent] = table.concat(parts, ",") }, t = RealTime() } or nil
	local ref = C.Ref(ent)
	C.PushHistory("effect point",
		function() local e = C.Deref(ref) if e then send(e, before, true) end end,
	function() local e = C.Deref(ref) if e then send(e, after, true) end end)
end

---------------------------------------------------------------------
-- Dragging a handle
---------------------------------------------------------------------
local drag      -- { ent, which, st (before), plane, normal, off, cur (after) }
local pick      -- { ent, which, tool }: "put point N with a click" waiting for its click

function FX.Dragging() return drag ~= nil end

function FX.Hover()
	if drag or not C.MouseInViewport() then return nil end
	local ent = target()
	if not ent or ent:GetFxLength() <= 0 then return nil end
	local st = state(ent)
	local mx, my = gui.MousePos()
	local best, bestD
	for which = 2, 1, -1 do
		local p = which == 1 and st.p1 or st.p2
		if p then
			local x, y, vis = C.ProjectToViewport(p)
			if vis then
				local d = math.sqrt((mx - x) ^ 2 + (my - y) ^ 2)
				if d < HIT and (not bestD or d < bestD) then best, bestD = which, d end
			end
		end
	end
	return best and { ent = ent, which = best } or nil
end

function FX.Press()
	local h = FX.Hover()
	if not h then return false end
	local st = state(h.ent)
	local p = h.which == 1 and st.p1 or st.p2
	local _, vang = C.GetView()
	local normal = vang:Forward()
	local origin, dir = C.MouseRay()
	local hit = util.IntersectRayWithPlane(origin, dir, p, normal) or p
	drag = { ent = h.ent, which = h.which, st = st, plane = p, normal = normal, off = p - hit }
	return true
end

local function updateDrag()
	local d = drag
	local origin, dir = C.MouseRay()
	local hit = util.IntersectRayWithPlane(origin, dir, d.plane, d.normal)
	if not hit then return end
	local s = solve(d.st, d.which, hit + d.off)
	if d.cur and d.cur.pos:DistToSqr(s.pos) < 1e-6 and math.abs(d.cur.len - s.len) < 1e-3
		and d.cur.ang == s.ang then return end
	d.cur = s
	send(d.ent, s, false)
end

local function endDrag()
	local d = drag
	drag = nil
	if not d.cur or not IsValid(d.ent) then return end
	C.FlushQueue()
	commit(d.ent, { pos = d.st.pos, ang = d.st.ang, len = d.st.len }, d.cur)
end

---------------------------------------------------------------------
-- Putting a point with a click (the tool gun's way)
---------------------------------------------------------------------
-- the point under the cursor in the viewport (what the tool gun's trace would hit)
local function cursorPoint()
	local origin, dir = C.MouseRay()
	local lp = LocalPlayer()
	local tr = util.TraceLine({ start = origin, endpos = origin + dir * 32768,
		filter = function(e) return e ~= lp and not C.IsAux(e) end })
	if tr.Hit and not tr.HitSky then return tr.HitPos end
	return origin + dir * 1000
end

function FX.PickPoint(ent, which)
	if not IsValid(ent) or not C.IsEffect(ent) then return end
	if which == 1 and mounted(ent) then SPeditor.Notify(L("fxp_mounted"), 1) return end
	local tool
	tool = {
		click = function()
			C.placeTool = nil
			pick = nil
			if not IsValid(ent) then return end
			local st = state(ent)
			local after = solve(st, which, cursorPoint())
			send(ent, after, true)
			commit(ent, st, after)
			surface.PlaySound("garrysmod/ui_click.wav")
		end,
	}
	pick = { ent = ent, which = which, tool = tool }
	C.placeTool = tool
end

function FX.Picking() return pick ~= nil and C.placeTool == pick.tool end

SPeditor.Hook("Think", "GMFM.FxPoints", function()
	if pick and (C.placeTool ~= pick.tool or not C.active or not IsValid(pick.ent)) then
		if C.placeTool == pick.tool then C.placeTool = nil end
		pick = nil
	end
	if not drag then return end
	if not C.active or not IsValid(drag.ent) then drag = nil return end
	-- the button let go (or the window lost focus, the release may never come): the drag ends there
	if not input.IsMouseDown(MOUSE_LEFT) or not system.HasFocus() then endDrag() return end
	updateDrag()
end)

-- Esc ends "put a point with a click" instead of opening the game menu
SPeditor.Hook("OnPauseMenuShow", "GMFM.FxPoints", function()
	if pick then
		if C.placeTool == pick.tool then C.placeTool = nil end
		pick = nil
		return false
	end
end)

---------------------------------------------------------------------
-- The handles over the frame
---------------------------------------------------------------------
local COL_P1, COL_P2 = Color(120, 220, 255), Color(255, 170, 60)
local COL_HOT, COL_RIM = Color(255, 240, 120), Color(0, 0, 0, 200)
local HINT_BG, GREEN = Color(0, 0, 0, 190), Color(0, 255, 0)

local function dot(x, y, col, r, label)
	draw.RoundedBox(r + 2, x - r - 2, y - r - 2, (r + 2) * 2, (r + 2) * 2, COL_RIM)
	draw.RoundedBox(r, x - r, y - r, r * 2, r * 2, col)
	draw.SimpleTextOutlined(label, "DermaDefaultBold", x + r + 3, y - r - 3, col, TEXT_ALIGN_LEFT, TEXT_ALIGN_BOTTOM, 1, COL_RIM)
end

SPeditor.Hook("GMFM_ViewportOverlay", "GMFM.FxPoints", function(view, ix, iy, iw, ih)
	if FX.Picking() then
		local text = string.format(L("fxp_pick_hint"), pick.which)
		surface.SetFont("SPeditor.Bold")
		local w = math.min(surface.GetTextSize(text) + 30, iw - 20)
		draw.RoundedBox(4, ix + iw / 2 - w / 2, iy + 10, w, 26, HINT_BG)
		draw.SimpleText(text, "SPeditor.Bold", ix + iw / 2, iy + 23, GREEN, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
	end
	local ent = drag and drag.ent or target()
	if not IsValid(ent) then return end
	local st
	if drag then
		local s = drag.cur or drag.st
		st = { pos = s.pos, p1 = not mounted(ent) and s.pos or nil, p2 = s.pos + s.ang:Forward() * s.len, len = s.len }
	else
		if ent:GetFxLength() <= 0 then return end
		st = state(ent)
	end
	local ox, oy = view:LocalToScreen(0, 0)
	local hover = not drag and FX.Hover()
	local hot = drag and drag.which or (hover and hover.which)
	local x1, y1, v1, x2, y2, v2
	if st.p1 then x1, y1, v1 = C.ProjectToViewport(st.p1) end
	if st.p2 then x2, y2, v2 = C.ProjectToViewport(st.p2) end
	if drag and v1 and v2 then
		surface.SetDrawColor(COL_HOT)
		surface.DrawLine(x1 - ox, y1 - oy, x2 - ox, y2 - oy)
	end
	if v1 then dot(x1 - ox, y1 - oy, hot == 1 and COL_HOT or COL_P1, hot == 1 and 6 or 5, "1") end
	if v2 then dot(x2 - ox, y2 - oy, hot == 2 and COL_HOT or COL_P2, hot == 2 and 6 or 5, "2") end
	if hot then
		local mx, my = gui.MousePos()
		local text = drag and string.format("%s: %.0f", L("eff_length"), st.len) or string.format(L("fxp_hint"), hot)
		-- beside the cursor, on its other side near the edge of the frame
		surface.SetFont("DermaDefaultBold")
		local tw, th = surface.GetTextSize(text)
		local tx, ty = mx - ox + 16, my - oy + 16
		if tx + tw > ix + iw - 4 then tx = mx - ox - 16 - tw end
		if ty + th > iy + ih - 4 then ty = my - oy - 16 - th end
		draw.SimpleTextOutlined(text, "DermaDefaultBold", tx, ty, color_white, TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP, 1, COL_RIM)
	end
end)
