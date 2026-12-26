--[[
 Curves and arrays along them, as in Blender: Create → Curve → a circle, a line, an arc, a
square, a wave, a spiral, or one drawn with clicks.

A curve is an effect object of its own kind ("curve", sh_config.lua) with Bezier points: each
point is an effect "curvept" attached to the curve, so the gizmo moves a point (and the curve
moves them all), its handle is dragged in the viewport (the point's second point, cl_fxpoints.lua:
the other handle mirrors it), and points are keyed on the timeline like any object.
  point   FxFile — its number on the curve; its turn — the tangent; FxLength — the handles' length
  curve   FxName — the shape it was made as; FxFile — "closed count align mode thick R G B"
          (SPeditor.CleanCurveFile); SPeditor_FxOn — the object of its array; FxTime — the copies
          shifted along the curve (0…1, keyed: they slide along it)

The array: `count` copies of the chosen object along the curve, turned along it or not.
  mode s ("the same")   the copies are drawn here and repeat the object: its pose, face, skin,
                        material, as it changes — only the object is edited;
  mode e ("each")       the copies are objects of the scene (made by the server, attached to the
                        curve): each is posed and edited on its own. Back to "the same" removes them.

  SPeditor.Curves.Create(style)      a new curve in front of the camera ("custom": drawn with clicks)
  SPeditor.Curves.Path(curve)        { pts, len, total } — the curve as a polyline
]]
SPeditor.Curves = SPeditor.Curves or {}
local CV = SPeditor.Curves
local C = SPeditor.Client
local L = SPeditor.L

local function addStrings(code, t)
	SPeditor.Lang[code] = SPeditor.Lang[code] or {}
	for k, v in pairs(t) do SPeditor.Lang[code][k] = v end
end
addStrings("en", {
	crv_menu = "Curve",
	crv_style_circle = "Circle", crv_style_line = "Line", crv_style_arc = "Arc", crv_style_square = "Square",
	crv_style_wave = "Wave", crv_style_spiral = "Spiral", crv_style_custom = "Draw with clicks…",
	crv_name = "Curve",
	crv_title = "Curve: %s",
	crv_point = "Point %d",
	crv_point_of = "Point %d of the curve «%s»",
	crv_sec_curve = "Curve",
	crv_closed = "Closed",
	crv_add = "Add points with clicks…",
	crv_draw_hint = "Curve: click where the next point goes   (Esc — done)",
	crv_shown = "Seen in the render",
	crv_thick = "Thickness",
	crv_color = "Colour of the line",
	crv_sec_array = "Array along the curve",
	crv_object = "Object: %s",
	crv_object_none = "No object: choose one",
	crv_pick = "Choose the object with a click…",
	crv_pick_hint = "Array: click the object to repeat along the curve, here or in the list   (Esc — cancel)",
	crv_pick_list = "Choose from the list…",
	crv_count = "Copies",
	crv_align = "Turned along the curve",
	crv_shift = "Shift along the curve",
	crv_tip_shift = "Moves the copies along the curve (0…1). Key it to make them slide along",
	crv_same = "Same: the copies repeat the object",
	crv_each = "Each apart: the copies are objects",
	crv_tip_same = "Only the object is edited, the copies follow it (pose, face, material)",
	crv_tip_each = "The copies become objects of the scene, each one posed and edited on its own",
	crv_realign = "Put the copies on the curve again",
	crv_remake = "Make the copies again",
	crv_need_object = "Choose the object of the array first",
	crv_help = "Points: select one and move it with the gizmo, drag its handle (point 2) in the viewport — the other handle mirrors it. The source object stays where it is; hide it if only the copies are wanted. Copies of a light or an effect are always objects (a drawn light would not shine); in «Same» they follow the object.",
	crv_handles = "Handles",
	crv_smooth = "Smooth this point",
	crv_insert = "Add a point after this one",
	crv_delete_pt = "Delete the point",
	crv_select_curve = "Select the curve",
	hist_curve = "curve",
	hist_curve_target = "object of the array",
})
addStrings("ru", {
	crv_menu = "Кривая",
	crv_style_circle = "Круг", crv_style_line = "Линия", crv_style_arc = "Дуга", crv_style_square = "Квадрат",
	crv_style_wave = "Волна", crv_style_spiral = "Спираль", crv_style_custom = "Нарисовать щелчками…",
	crv_name = "Кривая",
	crv_title = "Кривая: %s",
	crv_point = "Точка %d",
	crv_point_of = "Точка %d кривой «%s»",
	crv_sec_curve = "Кривая",
	crv_closed = "Замкнутая",
	crv_add = "Добавить точки щелчками…",
	crv_draw_hint = "Кривая: щёлкните, куда поставить следующую точку   (Esc — готово)",
	crv_shown = "Видна на рендере",
	crv_thick = "Толщина",
	crv_color = "Цвет линии",
	crv_sec_array = "Массив по кривой",
	crv_object = "Объект: %s",
	crv_object_none = "Нет объекта: выберите",
	crv_pick = "Выбрать объект щелчком…",
	crv_pick_hint = "Массив: щёлкните объект, который повторить вдоль кривой, здесь или в списке   (Esc — отмена)",
	crv_pick_list = "Выбрать из списка…",
	crv_count = "Копий",
	crv_align = "Поворачивать по кривой",
	crv_shift = "Сдвиг по кривой",
	crv_tip_shift = "Сдвигает копии вдоль кривой (0…1). Поставьте ключи — и они поедут по ней",
	crv_same = "Одинаково: копии повторяют объект",
	crv_each = "Каждую отдельно: копии — объекты",
	crv_tip_same = "Редактируется только объект, копии повторяют его (поза, лицо, материал)",
	crv_tip_each = "Копии становятся объектами сцены, каждую можно ставить и менять отдельно",
	crv_realign = "Поставить копии на кривую заново",
	crv_remake = "Сделать копии заново",
	crv_need_object = "Сначала выберите объект массива",
	crv_help = "Точки: выделите точку и двигайте гизмо, ручку (точка 2) тяните мышкой во вьюпорте — вторая ручка зеркальна. Исходный объект остаётся на месте; скройте его, если нужны только копии. Копии света и эффектов — всегда объекты (нарисованный свет не светит); в режиме «Одинаково» они повторяют исходный.",
	crv_handles = "Ручки",
	crv_smooth = "Сгладить точку",
	crv_insert = "Добавить точку после этой",
	crv_delete_pt = "Удалить точку",
	crv_select_curve = "Выделить кривую",
	hist_curve = "кривая",
	hist_curve_target = "объект массива",
})

local STYLES = { "circle", "line", "arc", "square", "wave", "spiral", "custom" }
local R = 64                  -- the size of a new shape
local KAPPA = 0.5523          -- a quarter of a circle as a Bezier: its handles are this much of the radius
local SAMPLES = 20            -- polyline pieces per segment
local SWATCHES = { { 255, 255, 255 }, { 255, 80, 60 }, { 255, 200, 60 }, { 90, 220, 120 }, { 80, 170, 255 }, { 200, 120, 255 } }

---------------------------------------------------------------------
-- What a curve is
---------------------------------------------------------------------
function CV.IsCurve(e) return IsValid(e) and e:GetClass() == "speditor_effect" and e.GetFxSource ~= nil and e:GetFxSource() == "curve" end
function CV.IsPoint(e) return IsValid(e) and e:GetClass() == "speditor_effect" and e.GetFxSource ~= nil and e:GetFxSource() == "curvept" end

function CV.CurveOf(pt)
	local c = IsValid(pt) and pt:GetNW2Entity("SPeditor_Parent")
	return CV.IsCurve(c) and c or nil
end

function CV.Settings(curve)
	local f = SPeditor.CleanCurveFile(curve:GetFxFile())
	if curve.SPCurveFile ~= f then
		local c, n, a, m, t, r, g, b = string.match(f, "^([01]) (%d+) ([01]) ([se]) ([%d%.]+) (%d+) (%d+) (%d+)$")
		curve.SPCurveFile = f
		curve.SPCurveSet = { closed = c == "1", count = tonumber(n), align = a == "1", mode = m,
			thick = tonumber(t), col = Color(tonumber(r), tonumber(g), tonumber(b)) }
	end
	return curve.SPCurveSet
end

local function fileOf(s)
	return string.format("%d %d %d %s %.2f %d %d %d", s.closed and 1 or 0, s.count, s.align and 1 or 0, s.mode,
		s.thick, s.col.r, s.col.g, s.col.b)
end

function CV.Set(curve, patch, now)
	if not CV.IsCurve(curve) then return end
	local s = table.Copy(CV.Settings(curve))
	for k, v in pairs(patch) do s[k] = v end
	C.SendEffectEdit(curve, { src = "curve", name = curve:GetFxName(), file = fileOf(s) }, now ~= false)
end

-- the points of a curve, in their order
function CV.Points(curve)
	local out = {}
	local Fx = SPeditor.Effects
	if not (Fx and CV.IsCurve(curve)) then return out end
	for _, e in ipairs(Fx.All()) do
		if CV.IsPoint(e) and e:GetNW2Entity("SPeditor_Parent") == curve then out[#out + 1] = e end
	end
	table.sort(out, function(a, b)
		local na, nb = tonumber(a:GetFxFile()) or 0, tonumber(b:GetFxFile()) or 0
		if na ~= nb then return na < nb end
		return a:EntIndex() < b:EntIndex()
	end)
	return out
end

function CV.IndexOf(pt)
	local curve = CV.CurveOf(pt)
	if not curve then return 0 end
	for i, p in ipairs(CV.Points(curve)) do if p == pt then return i end end
	return 0
end

---------------------------------------------------------------------
-- The shape: Bezier segments between the points, as a polyline
---------------------------------------------------------------------
local function knot(pt)
	local pos, ang = SPeditor.LivePos(pt)
	local t, len = ang:Forward(), pt:GetFxLength()
	return { p = pos, hin = pos - t * len, hout = pos + t * len }
end

local function bezier(a, b, c, d, t)
	local u = 1 - t
	return a * (u * u * u) + b * (3 * u * u * t) + c * (3 * u * t * t) + d * (t * t * t)
end

local pathCache = {}
function CV.Path(curve)
	local fn = FrameNumber()
	local pc = pathCache[curve]
	if pc and pc.frame == fn then return pc end
	local pts = CV.Points(curve)
	local closed = CV.Settings(curve).closed
	local poly = {}
	local ks = {}
	for i, p in ipairs(pts) do ks[i] = knot(p) end
	local n = #ks
	local segs = closed and n or n - 1
	if n >= 2 then
		for s = 1, segs do
			local a, b = ks[s], ks[s % n + 1]
			for j = 0, SAMPLES - 1 do poly[#poly + 1] = bezier(a.p, a.hout, b.hin, b.p, j / SAMPLES) end
		end
		poly[#poly + 1] = closed and ks[1].p or ks[n].p
	elseif n == 1 then
		poly[1] = ks[1].p
	end
	local len, total = { 0 }, 0
	for i = 2, #poly do
		total = total + poly[i]:Distance(poly[i - 1])
		len[i] = total
	end
	pc = { frame = fn, pts = poly, len = len, total = total, knots = ks, closed = closed }
	pathCache[curve] = pc
	return pc
end

-- the place and the direction of the curve at distance d along it
local function at(path, d)
	local pts, len = path.pts, path.len
	if #pts == 0 then return nil end
	if #pts == 1 then return pts[1], Vector(1, 0, 0) end
	d = math.Clamp(d, 0, path.total)
	local lo, hi = 1, #pts
	while hi - lo > 1 do
		local mid = math.floor((lo + hi) / 2)
		if len[mid] < d then lo = mid else hi = mid end
	end
	local seg = len[hi] - len[lo]
	local f = seg > 0 and (d - len[lo]) / seg or 0
	local dir = pts[hi] - pts[lo]
	if dir:LengthSqr() < 1e-8 then dir = Vector(1, 0, 0) end
	dir:Normalize()
	return LerpVector(f, pts[lo], pts[hi]), dir
end

-- the places of the copies of the array: { { pos, dir } }
function CV.Places(curve)
	local s = CV.Settings(curve)
	local path = CV.Path(curve)
	local out = {}
	if s.count <= 0 or #path.pts < 2 or path.total <= 0 then return out end
	local phase = curve:GetFxTime() % 1
	for i = 1, s.count do
		local t
		if path.closed then
			t = ((i - 1) / s.count + phase) % 1
		else
			t = s.count > 1 and (i - 1) / (s.count - 1) or 0
			t = t + phase
			if t > 1 + 1e-6 then t = t - 1 end
		end
		local p, dir = at(path, t * path.total)
		out[i] = { pos = p, dir = dir }
	end
	return out
end

-- the move that takes the object onto a place of the curve: the object's yaw goes along the
-- curve (or stays, when the copies are not turned), the rest of its pose is kept
-- how high the object's root is above its lowest point: the copies stand on the curve as the
-- object stands on the floor (a body by its feet, not its pelvis)
local heightCache = {}
local function rootHeight(src, sp)
	local hc = heightCache[src]
	if hc and hc.frame == FrameNumber() then return hc.h end
	if C.IsAux(src) then
		-- a light or an effect: as high above the curve as it is above the floor
		local tr = util.TraceLine({ start = sp, endpos = sp - Vector(0, 0, 4000), mask = MASK_SOLID_BRUSHONLY })
		local h = tr.Hit and math.max(sp.z - tr.HitPos.z, 0) or 0
		heightCache[src] = { frame = FrameNumber(), h = h }
		return h
	end
	local low
	local n = src:GetBoneCount() or 0
	if n > 1 then
		for b = 0, n - 1 do
			local m = src:GetBoneMatrix(b)
			if m then
				local z = m:GetTranslation().z
				if not low or z < low then low = z end
			end
		end
		if low then low = low - 3 end
	end
	if not low then low = (src:WorldSpaceAABB()).z end
	local h = math.max(sp.z - low, 0)
	heightCache[src] = { frame = FrameNumber(), h = h }
	return h
end

local function moveOnto(curve, src, place)
	local s = CV.Settings(curve)
	local sp, sa = C.GetEntityTransform(src)
	place = { pos = place.pos + Vector(0, 0, rootHeight(src, sp)), dir = place.dir }
	local base = Matrix()
	base:SetTranslation(sp)
	base:SetAngles(Angle(0, sa.y, 0))
	local m = Matrix()
	m:SetTranslation(place.pos)
	m:SetAngles(s.align and place.dir:Angle() or Angle(0, sa.y, 0))
	local D = m * base:GetInverseTR()
	local root = Matrix()
	root:SetTranslation(sp)
	root:SetAngles(sa)
	local r = D * root
	return D, r:GetTranslation(), r:GetAngles()
end

---------------------------------------------------------------------
-- New curves
---------------------------------------------------------------------
-- the shapes, in the curve's own frame: { closed, { { pos, dir, len } } }
local function smooth(list, closed)
	local n = #list
	for i, k in ipairs(list) do
		local prev = list[i - 1] or (closed and list[n]) or k
		local nxt = list[i + 1] or (closed and list[1]) or k
		local d = nxt.pos - prev.pos
		if d:LengthSqr() < 1e-6 then d = Vector(1, 0, 0) end
		k.dir = d:GetNormalized()
		local near = math.min(prev == k and math.huge or k.pos:Distance(prev.pos), nxt == k and math.huge or k.pos:Distance(nxt.pos))
		k.len = near < math.huge and near / 3 or R / 3
	end
	return list
end

local function shape(style)
	local out = {}
	if style == "circle" or style == "arc" then
		for k = 0, style == "circle" and 3 or 2 do
			local a = math.rad(k * 90)
			out[#out + 1] = { pos = Vector(R * math.cos(a), R * math.sin(a), 0), dir = Vector(-math.sin(a), math.cos(a), 0), len = R * KAPPA }
		end
		return style == "circle", out
	elseif style == "line" then
		return false, { { pos = Vector(-R, 0, 0), dir = Vector(1, 0, 0), len = R * 2 / 3 }, { pos = Vector(R, 0, 0), dir = Vector(1, 0, 0), len = R * 2 / 3 } }
	elseif style == "square" then
		local c = { Vector(R, R, 0), Vector(-R, R, 0), Vector(-R, -R, 0), Vector(R, -R, 0) }
		for i, p in ipairs(c) do out[i] = { pos = p, dir = (c[i % 4 + 1] - p):GetNormalized(), len = 0 } end
		return true, out
	elseif style == "wave" then
		for i, y in ipairs({ 0, R / 2, 0, -R / 2, 0 }) do out[i] = { pos = Vector((i - 3) * R, y, 0) } end
		return false, smooth(out, false)
	elseif style == "spiral" then
		for k = 0, 8 do
			local a, r = math.rad(k * 90), R * (0.35 + 0.12 * k)
			out[#out + 1] = { pos = Vector(r * math.cos(a), r * math.sin(a), k * R * 0.12),
				dir = Vector(-math.sin(a), math.cos(a), 0.12):GetNormalized(), len = r * KAPPA }
		end
		return false, out
	end
	return false, out
end

local pending       -- { style, center, ang, closed, pts, known, untilT }

-- where a new curve goes: the surface in front of the camera, a little above it
local function placeNew()
	local cam = C.camera
	-- a little below the middle of the frame, where the floor is seen
	local fwd = Angle(math.Clamp(cam.ang.p + 7, -89, 89), cam.ang.y, 0):Forward()
	local tr = util.TraceLine({ start = cam.pos, endpos = cam.pos + fwd * 600, mask = MASK_SOLID_BRUSHONLY })
	local pos
	if tr.Hit and tr.HitNormal.z > 0.5 then
		pos = tr.HitPos + tr.HitNormal * 2
	else
		-- the floor below a point in front of the camera
		local ahead = tr.Hit and (tr.HitPos - fwd * 40) or (cam.pos + Angle(0, cam.ang.y, 0):Forward() * 250)
		local down = util.TraceLine({ start = ahead, endpos = ahead - Vector(0, 0, 2000), mask = MASK_SOLID_BRUSHONLY })
		pos = down.Hit and (down.HitPos + Vector(0, 0, 2)) or ahead
	end
	return pos, Angle(0, cam.ang.y, 0)
end

local function spawnPoint(curve, i, pos, dir, len)
	C.SendEffectSpawn({ src = "curvept", name = "pt", file = tostring(i), time = 0, scale = 1, length = len,
		stick = curve:GetNW2Int("SPeditor_UID", 0), bone = -1 }, pos, dir:Angle())
end

function CV.Create(style)
	if not SPeditor.CurveStyles[style] then style = "circle" end
	local center, ang = placeNew()
	local closed, list = shape(style)
	local known = {}
	for _, e in ipairs(SPeditor.Effects.All()) do if CV.IsCurve(e) then known[e] = true end end
	pending = { style = style, center = center, ang = ang, list = list, known = known, untilT = RealTime() + 10 }
	local s = { closed = closed, count = 0, align = true, mode = "s", thick = 0, col = Color(255, 255, 255) }
	C.SendEffectSpawn({ src = "curve", name = style, file = fileOf(s), time = 0, scale = 1, length = 0 }, center, ang)
end

SPeditor.Hook("Think", "GMFM.CurveCreate", function()
	if not pending then return end
	if RealTime() > pending.untilT then pending = nil return end
	local curve
	for _, e in ipairs(SPeditor.Effects.All()) do
		if CV.IsCurve(e) and not pending.known[e] and e:GetFxName() == pending.style and e:GetNW2Int("SPeditor_UID", 0) ~= 0 then curve = e break end
	end
	if not curve then return end
	local p = pending
	pending = nil
	for i, k in ipairs(p.list) do
		local pos = LocalToWorld(k.pos, angle_zero, p.center, p.ang)
		local dir = LocalToWorld(k.dir, angle_zero, vector_origin, p.ang)
		spawnPoint(curve, i, pos, dir, k.len)
	end
	local ref = C.Ref(curve)
	timer.Simple(0.4, function()
		local c = C.Deref(ref)
		if IsValid(c) then C.Select(c, -1) end
		if IsValid(c) and p.style == "custom" then CV.StartDrawing(c) end
	end)
end)

---------------------------------------------------------------------
-- Drawing a curve with clicks (and adding points to one)
---------------------------------------------------------------------
local drawing       -- { curve, tool, added = { { pos } } }

local function surfaceUnderMouse()
	local origin, dir = C.MouseRay()
	local tr = util.TraceLine({ start = origin, endpos = origin + dir * 32768, mask = MASK_SHOT,
		filter = function(e) return not IsValid(e) or not (e == LocalPlayer() or C.IsAux(e)) end })
	if not tr.Hit or tr.HitSky then return nil end
	return tr.HitPos + tr.HitNormal * 2
end

function CV.StartDrawing(curve)
	if not CV.IsCurve(curve) then return end
	local tool
	tool = {
		click = function()
			if not drawing or drawing.tool ~= tool or not IsValid(drawing.curve) then return end
			local p = surfaceUnderMouse()
			if not p then return end
			local pts = CV.Points(drawing.curve)
			local last = pts[#pts]
			local n = 0
			for _, e in ipairs(pts) do n = math.max(n, tonumber(e:GetFxFile()) or 0) end
			n = math.max(n, drawing.lastN or 0) + 1
			drawing.lastN = n
			local prevPos = drawing.lastPos or (IsValid(last) and SPeditor.LivePos(last)) or nil
			local dir = prevPos and (p - prevPos) or Vector(1, 0, 0)
			if dir:LengthSqr() < 1e-6 then dir = Vector(1, 0, 0) end
			local len = prevPos and p:Distance(prevPos) / 3 or R / 3
			spawnPoint(drawing.curve, n, p, dir:GetNormalized(), len)
			-- the point before now looks from the one before it to the new one
			if IsValid(last) and not drawing.lastPos then
				local before = pts[#pts - 1]
				local bp = IsValid(before) and SPeditor.LivePos(before) or SPeditor.LivePos(last)
				local lp = SPeditor.LivePos(last)
				local d = p - bp
				if d:LengthSqr() > 1e-6 then
					C.SendTransform(last, lp, d:GetNormalized():Angle(), true)
					C.SendEffectEdit(last, { length = math.min(lp:Distance(bp), lp:Distance(p)) / 3 }, true, true)
				end
			end
			drawing.lastPos = p
			surface.PlaySound("garrysmod/ui_click.wav")
		end,
	}
	drawing = { curve = curve, tool = tool }
	C.placeTool = tool
end

function CV.Drawing(curve) return drawing ~= nil and C.placeTool == drawing.tool and (curve == nil or drawing.curve == curve) end

SPeditor.Hook("Think", "GMFM.CurveDraw", function()
	if drawing and (C.placeTool ~= drawing.tool or not IsValid(drawing.curve) or not C.active) then
		if C.placeTool == drawing.tool then C.placeTool = nil end
		drawing = nil
	end
end)
SPeditor.Hook("OnPauseMenuShow", "GMFM.CurveDraw", function()
	if drawing then
		if C.placeTool == drawing.tool then C.placeTool = nil end
		drawing = nil
		return false
	end
end)

local HINT_BG, HINT_FG = Color(20, 20, 20, 220), Color(120, 230, 255)
SPeditor.Hook("GMFM_ViewportOverlay", "GMFM.CurveDraw", function(view, ix, iy, iw, ih)
	if not CV.Drawing() then return end
	local text = L("crv_draw_hint")
	surface.SetFont("SPeditor.Bold")
	local w = math.min(surface.GetTextSize(text) + 30, iw - 20)
	draw.RoundedBox(4, ix + iw / 2 - w / 2, iy + 10, w, 26, HINT_BG)
	draw.SimpleText(text, "SPeditor.Bold", ix + iw / 2, iy + 23, HINT_FG, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
end)

---------------------------------------------------------------------
-- Editing points
---------------------------------------------------------------------
function CV.SmoothPoint(pt)
	local curve = CV.CurveOf(pt)
	if not curve then return end
	local pts = CV.Points(curve)
	local i = CV.IndexOf(pt)
	local closed = CV.Settings(curve).closed
	local n = #pts
	local prev = pts[i - 1] or (closed and pts[n]) or pt
	local nxt = pts[i + 1] or (closed and pts[1]) or pt
	local p = SPeditor.LivePos(pt)
	local pp, np = SPeditor.LivePos(prev), SPeditor.LivePos(nxt)
	local d = np - pp
	if d:LengthSqr() < 1e-6 then return end
	local near = math.min(prev == pt and math.huge or p:Distance(pp), nxt == pt and math.huge or p:Distance(np))
	C.SendTransform(pt, p, d:GetNormalized():Angle(), true)
	if near < math.huge then C.SendEffectEdit(pt, { length = near / 3 }, true) end
end

-- a new point halfway to the next one (the next ones get the numbers after it)
function CV.InsertAfter(pt)
	local curve = CV.CurveOf(pt)
	if not curve then return end
	local pts = CV.Points(curve)
	local i = CV.IndexOf(pt)
	local closed = CV.Settings(curve).closed
	local nxt = pts[i + 1] or (closed and pts[1]) or nil
	local a = knot(pt)
	local pos, dir, len
	if IsValid(nxt) and nxt ~= pt then
		local b = knot(nxt)
		pos = bezier(a.p, a.hout, b.hin, b.p, 0.5)
		local p2 = bezier(a.p, a.hout, b.hin, b.p, 0.52)
		dir = (p2 - pos):GetNormalized()
		len = a.p:Distance(b.p) / 6
	else
		local _, ang = SPeditor.LivePos(pt)
		dir = ang:Forward()
		pos = a.p + dir * math.max(pt:GetFxLength() * 3, R)
		len = math.max(pt:GetFxLength(), R / 3)
	end
	local myN = tonumber(pt:GetFxFile()) or i
	for j = i + 1, #pts do
		local e = pts[j]
		C.SendEffectEdit(e, { src = "curvept", name = "pt", file = tostring((tonumber(e:GetFxFile()) or j) + 1) }, true, true)
	end
	spawnPoint(curve, myN + 1, pos, dir, len)
end

---------------------------------------------------------------------
-- The array: copies drawn here (mode "the same")
---------------------------------------------------------------------
local pools = CV.pools or {}       -- [curve] = { model, src, ents = { } }
CV.pools = pools

local function freePool(pool)
	for _, e in ipairs(pool.ents) do if IsValid(e) then e:Remove() end end
	pool.ents = {}
end

-- A copy is a model of its own at its place. A body (a model with bones) is posed as the object
-- just before it is drawn: its bones set up, then each written as the object's bone moved onto the
-- place (only the bones the model uses can be written). Its skin, bodygroups, material, colour,
-- scale and face are the object's, refreshed a few times a second.
local function drawCopy(self, flags)
	local src, D = self.SPCurveSrc, self.SPCurveMove
	if self.SPCurveBones and IsValid(src) and D then
		self:SetupBones()
		local use = self.SPUsedBones
		if not use then
			use = {}
			for b = 0, self:GetBoneCount() - 1 do
				if self:BoneHasFlag(b, BONE_USED_BY_ANYTHING) then use[#use + 1] = b end
			end
			self.SPUsedBones = use
		end
		for _, b in ipairs(use) do
			local m = src:GetBoneMatrix(b)
			if m then self:SetBoneMatrix(b, D * m) end
		end
	end
	self:DrawModel(flags)
end

local function copyLook(e, src)
	e:SetSkin(src:GetSkin())
	for _, bg in ipairs(src:GetBodyGroups() or {}) do e:SetBodygroup(bg.id, src:GetBodygroup(bg.id)) end
	e:SetMaterial(src:GetMaterial())
	for i = 0, math.min(#(src:GetMaterials() or {}), 32) - 1 do e:SetSubMaterial(i, src:GetSubMaterial(i)) end
	e:SetColor(src:GetColor())
	e:SetRenderMode(src:GetRenderMode())
	if src:GetBoneCount() <= 1 then e:SetModelScale(src:GetModelScale(), 0) end
	for i = 0, (src:GetFlexNum() or 0) - 1 do e:SetFlexWeight(i, src:GetFlexWeight(i)) end
end

local function drawn(src)
	return IsValid(src.SPWorn) and src.SPWorn or src
end

SPeditor.Hook("Think", "GMFM.CurveArray", function()
	local Fx = SPeditor.Effects
	if not Fx then return end
	local alive = {}
	local CL = SPeditor.Cloak
	for _, curve in ipairs(Fx.All()) do
		if CV.IsCurve(curve) then
			alive[curve] = true
			local s = CV.Settings(curve)
			local src = CL and CL.Target(curve)
			local pool = pools[curve]
			local aux = IsValid(src) and C.IsAux(src)
			if aux and s.mode == "s" and CV.CanRepeat(src) then
				CV.SyncAux(curve, src)
			elseif s.mode == "s" and (not curve.SPCurveClearAt or RealTime() > curve.SPCurveClearAt) then
				-- in "the same" only a light or an effect has copies that are objects: another object
				-- of the array (or none) takes them away
				curve.SPCurveClearAt = RealTime() + 0.5
				for _, e in ipairs(CV.RealCopies(curve)) do C.SendDelete(e, true) end
			end
			local want = s.mode == "s" and s.count > 0 and IsValid(src) and not aux
				and not curve:GetNW2Bool("SPeditor_Hidden", false) and not src:GetNW2Bool("SPeditor_Hidden", false)
			if not want then
				if pool then freePool(pool) end
			else
				local look = drawn(src)
				local model = look:GetModel()
				if not pool then
					pool = { ents = {} }
					pools[curve] = pool
				end
				if pool.model ~= model or pool.src ~= look then
					freePool(pool)
					pool.model, pool.src = model, look
				end
				local places = CV.Places(curve)
				local mn, mx = look:GetRenderBounds()
				local bones = look:GetBoneCount() > 1
				if bones then look:SetupBones() end
				local refresh = not pool.lookAt or RealTime() > pool.lookAt
				if refresh then pool.lookAt = RealTime() + 0.25 end
				for i, place in ipairs(places) do
					local e = pool.ents[i]
					if not IsValid(e) then
						e = ClientsideModel(model, RENDERGROUP_OPAQUE)
						if not IsValid(e) then break end
						e.SPCurveCopy = true
						e.SPCurveBones = bones
						e.RenderOverride = drawCopy
						copyLook(e, look)
						pool.ents[i] = e
					end
					if refresh then copyLook(e, look) end
					e.SPCurveSrc = look
					local D, pos, ang = moveOnto(curve, src, place)
					e.SPCurveMove = D
					e:SetPos(pos)
					e:SetAngles(ang)
					e:SetRenderBounds(mn - Vector(96, 96, 96), mx + Vector(96, 96, 96))
					if e:GetNoDraw() then e:SetNoDraw(false) end
				end
				for i = #pool.ents, #places + 1, -1 do
					if IsValid(pool.ents[i]) then pool.ents[i]:Remove() end
					pool.ents[i] = nil
				end
			end
		end
	end
	for curve, pool in pairs(pools) do
		if not alive[curve] then
			freePool(pool)
			pools[curve] = nil
		end
	end
end)

-- mode "each": the copies made objects (the server), and back
-- what an array can repeat: a model, a light, an effect — not a camera, not a curve or its point
function CV.CanRepeat(e)
	if not IsValid(e) or C.IsCamera(e) then return false end
	if C.IsEffect(e) and (e:GetFxSource() == "curve" or e:GetFxSource() == "curvept") then return false end
	return true
end

local function realCopies(curve)
	local out = {}
	for _, e in ipairs(C.Objects()) do
		if IsValid(e) and e:GetNW2Entity("SPeditor_Parent") == curve and not CV.IsPoint(e) then out[#out + 1] = e end
	end
	table.sort(out, function(a, b) return a:GetNW2Int("SPeditor_UID", 0) < b:GetNW2Int("SPeditor_UID", 0) end)
	return out
end
CV.RealCopies = realCopies

local function sendRealize(curve, src, places)
	net.Start(SPeditor.Net.CurveRealize)
	net.WriteEntity(curve)
	net.WriteEntity(src)
	net.WriteUInt(math.min(#places, 64), 7)
	for i = 1, math.min(#places, 64) do
		local _, pos, ang = moveOnto(curve, src, places[i])
		SPeditor.WriteVecF(pos)
		SPeditor.WriteAngF(ang)
	end
	net.SendToServer()
end

function CV.MakeEach(curve)
	local src = SPeditor.Cloak.Target(curve)
	if not CV.CanRepeat(src) then SPeditor.Notify(L("crv_need_object"), 1) return end
	for _, e in ipairs(realCopies(curve)) do C.SendDelete(e) end
	sendRealize(curve, src, CV.Places(curve))
	CV.Set(curve, { mode = "e" })
end

-- A light or an effect cannot be drawn as a copy (a drawn light does not shine): its copies are
-- always objects. In the mode "the same" they follow the object here: made again when it
-- changes (its colour, brightness, the effect itself) or the number of copies does, put on their
-- places when the curve moves. They are made and removed without entries in the history.
local function auxSignature(e)
	local parts = { e:GetClass() }
	local function add(v) parts[#parts + 1] = tostring(v) end
	if C.IsLight(e) then
		for _, g in ipairs({ "GetLightType", "GetLightColor", "GetLightRadius", "GetLightBrightness", "GetLightFOV",
			"GetLightEnabled", "GetLightShadows", "GetLightOrtho" }) do
			if e[g] then add(e[g](e)) end
		end
		for _, f in ipairs(SPeditor.LightFields or {}) do if e["Get" .. f.nw] then add(e["Get" .. f.nw](e)) end end
	elseif C.IsEffect(e) then
		add(e:GetFxSource()) add(e:GetFxName()) add(e:GetFxFile())
		for _, f in ipairs(SPeditor.EffectFields or {}) do add(e["Get" .. f.nw](e)) end
	end
	return table.concat(parts, "|")
end

local syncs = {}       -- [curve] = { sig, count, wantSig, since, busyUntil }
function CV.SyncAux(curve, src)
	local st = syncs[curve]
	if not st then st = {} syncs[curve] = st end
	if st.busyUntil and RealTime() < st.busyUntil then return end
	local places = CV.Places(curve)
	local copies = realCopies(curve)
	local sig = auxSignature(src) .. "#" .. #places .. "#" .. src:EntIndex()
	if sig ~= st.sig or #copies ~= #places then
		-- made again once the object stays unchanged a moment (not on every step of a slider)
		if st.wantSig ~= sig then st.wantSig, st.since = sig, RealTime() return end
		if RealTime() - st.since < 0.4 then return end
		for _, e in ipairs(copies) do C.SendDelete(e, true) end
		if #places > 0 then sendRealize(curve, src, places) end
		st.sig, st.busyUntil = sig, RealTime() + 1
		return
	end
	-- on their places
	for i, e in ipairs(copies) do
		local place = places[i]
		if place then
			local _, pos, ang = moveOnto(curve, src, place)
			local p, a = C.GetEntityTransform(e)
			if p:DistToSqr(pos) > 0.25 or math.abs(math.AngleDifference(a.y, ang.y)) > 0.5
				or math.abs(math.AngleDifference(a.p, ang.p)) > 0.5 or math.abs(math.AngleDifference(a.r, ang.r)) > 0.5 then
				C.SendTransform(e, pos, ang)
			end
		end
	end
end

function CV.MakeSame(curve)
	for _, e in ipairs(realCopies(curve)) do C.SendDelete(e) end
	CV.Set(curve, { mode = "s" })
end

function CV.Realign(curve)
	local src = SPeditor.Cloak.Target(curve)
	if not IsValid(src) then return end
	local copies = realCopies(curve)
	local s = CV.Settings(curve)
	local keep = s.count
	-- the places for as many copies as there are
	curve.SPCurveSet = table.Copy(s)
	curve.SPCurveSet.count = #copies
	local places = CV.Places(curve)
	curve.SPCurveSet.count = keep
	for i, e in ipairs(copies) do
		if places[i] then
			local _, pos, ang = moveOnto(curve, src, places[i])
			C.SendTransform(e, pos, ang, true)
		end
	end
end

-- a curve deleted takes its points along
local sendDelete = CV.origSendDelete or C.SendDelete
CV.origSendDelete = sendDelete
function C.SendDelete(ent, noHist)
	if CV.IsCurve(ent) then
		for _, p in ipairs(CV.Points(ent)) do sendDelete(p, noHist) end
	end
	return sendDelete(ent, noHist)
end

---------------------------------------------------------------------
-- Drawing the curve: in the editor the line, its points and handles; in the render its line,
-- when it has a thickness
---------------------------------------------------------------------
local COL_LINE, COL_SEL, COL_HANDLE = Color(120, 220, 255, 220), Color(255, 190, 70, 255), Color(255, 120, 60, 255)
local matLine = CreateMaterial("gmfm_curve_line", "UnlitGeneric", { ["$basetexture"] = "vgui/white", ["$vertexcolor"] = "1", ["$vertexalpha"] = "1" })

local function editorView()
	return C.active and not C.hideUI and not C.exporting and C.vpPass ~= "export" and C.vpPass ~= "secondary"
end

local function selectedCurve()
	local e = C.selected
	if CV.IsCurve(e) then return e end
	if CV.IsPoint(e) then return CV.CurveOf(e) end
end

SPeditor.Hook("PostDrawOpaqueRenderables", "GMFM.CurveLine", function(depth, sky)
	if depth or sky then return end
	local Rn = SPeditor.Render
	if Rn and Rn.DepthPassActive and Rn.DepthPassActive() then return end
	for _, curve in ipairs(SPeditor.Effects.All()) do
		if CV.IsCurve(curve) and not curve:GetNW2Bool("SPeditor_Hidden", false) then
			local s = CV.Settings(curve)
			if s.thick > 0 then
				local path = CV.Path(curve)
				if #path.pts >= 2 then
					render.SetMaterial(matLine)
					render.StartBeam(#path.pts)
					for i, p in ipairs(path.pts) do render.AddBeam(p, s.thick, path.len[i] / 64, s.col) end
					render.EndBeam()
				end
			end
		end
	end
end)

SPeditor.Hook("PostDrawTranslucentRenderables", "GMFM.CurveEditor", function(depth, sky)
	if depth or sky or not editorView() then return end
	local Rn = SPeditor.Render
	local restore = Rn and Rn.HelperLighting and Rn.HelperLighting() or function() end
	local sel = selectedCurve()
	for _, curve in ipairs(SPeditor.Effects.All()) do
		if CV.IsCurve(curve) and not curve:GetNW2Bool("SPeditor_Hidden", false) then
			local path = CV.Path(curve)
			local col = curve == sel and COL_SEL or COL_LINE
			for i = 2, #path.pts do render.DrawLine(path.pts[i - 1], path.pts[i], col, curve ~= sel) end
			if curve == sel then
				for _, k in ipairs(path.knots) do
					if k.hin:DistToSqr(k.hout) > 0.01 then
						render.DrawLine(k.hin, k.hout, COL_HANDLE, false)
						render.DrawWireframeSphere(k.hin, 1.2, 6, 3, COL_HANDLE, false)
						render.DrawWireframeSphere(k.hout, 1.2, 6, 3, COL_HANDLE, false)
					end
				end
			end
		end
	end
	restore()
end)

-- the marker of a point: a small dot (the effect's usual marker would hide the curve)
local function drawPointMarker(pt)
	local pos = SPeditor.LivePos(pt)
	local sel = C.selected == pt
	local col = sel and COL_SEL or (selectedCurve() == CV.CurveOf(pt) and COL_HANDLE or COL_LINE)
	render.DrawWireframeSphere(pos, sel and 2.4 or 1.6, 8, 4, col, false)
end

---------------------------------------------------------------------
-- Names
---------------------------------------------------------------------
function CV.Title(style) return L("crv_style_" .. (style or "circle")) end

function CV.BaseName(e)
	if CV.IsPoint(e) then return string.format(L("crv_point"), CV.IndexOf(e)) end
	local style = IsValid(e) and e:GetFxName() or "circle"
	if style == "custom" then return L("crv_name") end
	return L("crv_name") .. " " .. string.lower(CV.Title(style))
end

---------------------------------------------------------------------
-- The Animation Set Editor
---------------------------------------------------------------------
local function header(controls, text)
	local UI = SPeditor.UI
	local COL = UI.PAL
	local p = vgui.Create("DPanel", controls)
	p:Dock(TOP)
	p:DockMargin(0, 3, 0, 1)
	p:SetTall(UI.S(16))
	p.Paint = function(_, w, h)
		surface.SetDrawColor(COL.HEADER)
		surface.DrawRect(0, 0, w, h)
		draw.SimpleText(text, "SPeditor.Small", 6, h / 2, COL.DIM, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
	end
end

local function textRow(controls, fn, colFn)
	local UI = SPeditor.UI
	local COL = UI.PAL
	local p = vgui.Create("DPanel", controls)
	p:Dock(TOP)
	p:DockMargin(0, 0, 0, 1)
	p:SetTall(UI.S(18))
	p.Paint = function(_, w, h)
		surface.SetDrawColor(COL.ROW_B)
		surface.DrawRect(0, 0, w, h)
		draw.SimpleText(fn(), "SPeditor.Small", w / 2, h / 2, colFn and colFn() or COL.TEXT, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
	end
	return p
end

local function help(controls, text)
	local UI = SPeditor.UI
	local l = vgui.Create("DLabel", controls)
	l:Dock(TOP)
	l:DockMargin(6, 4, 6, 4)
	l:SetFont("SPeditor.Small")
	l:SetTextColor(UI.PAL.DIM)
	l:SetWrap(true)
	l:SetAutoStretchVertical(true)
	l:SetText(text)
end

local function setObject(curve, e)
	SPeditor.Cloak.SetTarget(curve, e:GetNW2Int("SPeditor_UID", 0), "curve target")
end

local function pickObject(curve)
	SPeditor.Cloak.PickTarget(curve, "crv_pick_hint", function(e) setObject(curve, e) end, CV.CanRepeat)
end

-- the objects of the scene as a menu: the object of the array chosen from the list
local function objectMenu(curve)
	local m = SPeditor.UI.Menu()
	local any = false
	for _, e in ipairs(C.Objects()) do
		if IsValid(e) and e ~= curve and CV.CanRepeat(e) then
			any = true
			local icon = C.IsLight(e) and "icon16/lightbulb.png" or C.IsEffect(e) and "icon16/lightning.png"
				or C.IsRagdoll(e) and "icon16/user.png" or "icon16/brick.png"
			m:AddOption(C.DisplayName(e), function() setObject(curve, e) end):SetIcon(icon)
		end
	end
	if not any then m:AddOption(L("crv_object_none")):SetDisabled(true) end
	m:Open()
end

function CV.Controls(controls, ent, ctrl)
	local UI = SPeditor.UI
	local COL = UI.PAL
	local CL = SPeditor.Cloak
	local function S() return IsValid(ent) and CV.Settings(ent) or { closed = false, count = 0, align = true, mode = "s", thick = 0, col = color_white } end

	local title = textRow(controls, function() return string.format(L("crv_title"), IsValid(ent) and CV.Title(ent:GetFxName()) or "") end,
		function() return COL.ORANGE end)
	title:SetTall(UI.S(20))

	header(controls, L("crv_sec_curve"))
	UI.ToggleRow(controls, L("crv_closed"), function() return S().closed end, function(v) CV.Set(ent, { closed = v }) end)
	UI.LinkRow(controls, L("crv_add"), COL.TEXT, function() return CV.Drawing(ent) end, function() CV.StartDrawing(ent) end)
	UI.ToggleRow(controls, L("crv_shown"), function() return S().thick > 0 end, function(v) CV.Set(ent, { thick = v and math.max(S().thick, 2) or 0 }) end)
	ctrl({ label = L("crv_thick"), min = 0, max = 20, value = S().thick, default = 2, decimals = 1,
		onChange = function(v, final) CV.Set(ent, { thick = v }, final) end, getter = function() return IsValid(ent) and S().thick end })
	local row = vgui.Create("DPanel", controls)
	row:Dock(TOP)
	row:DockMargin(0, 0, 0, 1)
	row:SetTall(UI.S(22))
	row.Paint = function(_, w, h)
		surface.SetDrawColor(COL.ROW_B)
		surface.DrawRect(0, 0, w, h)
	end
	for _, sw in ipairs(SWATCHES) do
		local col = Color(sw[1], sw[2], sw[3])
		local b = vgui.Create("DButton", row)
		b:Dock(LEFT)
		b:DockMargin(3, 2, 0, 2)
		b:SetWide(UI.S(22))
		b:SetText("")
		b.Paint = function(s, w, h)
			local cur = S().col
			local on = cur.r == col.r and cur.g == col.g and cur.b == col.b
			surface.SetDrawColor(col)
			surface.DrawRect(0, 0, w, h)
			surface.SetDrawColor((on or s:IsHovered()) and COL.ORANGE or COL.BORDER)
			surface.DrawOutlinedRect(0, 0, w, h, on and 2 or 1)
		end
		b.DoClick = function() CV.Set(ent, { col = col }) end
	end
	local other = UI.LinkRow(controls, L("cloak_color_other"), COL.TEXT, nil, function()
		UI.OpenColorPopup(L("crv_color"), S().col, function(c) CV.Set(ent, { col = Color(c.r, c.g, c.b) }) end)
	end)

	header(controls, L("crv_sec_array"))
	textRow(controls, function()
		local t = IsValid(ent) and CL.Target(ent)
		return t and string.format(L("crv_object"), C.DisplayName(t)) or L("crv_object_none")
	end, function() return (IsValid(ent) and CL.Target(ent)) and COL.TEXT or COL.ORANGE end)
	UI.LinkRow(controls, L("crv_pick"), COL.TEXT, function() return CL.Picking(ent) end, function() pickObject(ent) end)
	UI.LinkRow(controls, L("crv_pick_list"), COL.TEXT, nil, function() objectMenu(ent) end)
	ctrl({ label = L("crv_count"), min = 0, max = 64, value = S().count, default = 8, decimals = 0,
		onChange = function(v, final) CV.Set(ent, { count = math.floor(v + 0.5) }, final) end,
		getter = function() return IsValid(ent) and S().count end })
	UI.ToggleRow(controls, L("crv_align"), function() return S().align end, function(v) CV.Set(ent, { align = v }) end)
	local shift = ctrl({ label = L("crv_shift"), min = 0, max = 1, value = IsValid(ent) and ent:GetFxTime() % 1 or 0, default = 0, decimals = 3,
		onChange = function(v, final) C.SendEffectEdit(ent, { time = v }, final) end,
		getter = function() return IsValid(ent) and ent:GetFxTime() end })
	shift:SetTooltip(L("crv_tip_shift"))
	local same = UI.LinkRow(controls, L("crv_same"), COL.TEXT, function() return S().mode == "s" end, function()
		if S().mode ~= "s" then CV.MakeSame(ent) end
	end)
	same:SetTooltip(L("crv_tip_same"))
	local each = UI.LinkRow(controls, L("crv_each"), COL.TEXT, function() return S().mode == "e" end, function()
		if S().mode ~= "e" then CV.MakeEach(ent) end
	end)
	each:SetTooltip(L("crv_tip_each"))
	UI.LinkRow(controls, L("crv_realign"), COL.TEXT, nil, function() CV.Realign(ent) end)
	UI.LinkRow(controls, L("crv_remake"), COL.TEXT, nil, function() CV.MakeEach(ent) end)
	help(controls, L("crv_help"))
end

function CV.Presets(ent, presetHeader, presetRow)
	presetHeader(L("crv_sec_curve"))
	presetRow(L("crv_add"), function() CV.StartDrawing(ent) end)
	presetRow(L("crv_closed"), function() CV.Set(ent, { closed = not CV.Settings(ent).closed }) end)
	presetHeader(L("crv_sec_array"))
	presetRow(L("crv_pick"), function() pickObject(ent) end)
	presetRow(L("crv_pick_list"), function() objectMenu(ent) end)
	for _, n in ipairs({ 4, 8, 12, 24 }) do
		presetRow(L("crv_count") .. ": " .. n, function() CV.Set(ent, { count = n }) end)
	end
	presetRow(L("crv_same"), function() if CV.Settings(ent).mode ~= "s" then CV.MakeSame(ent) end end)
	presetRow(L("crv_each"), function() if CV.Settings(ent).mode ~= "e" then CV.MakeEach(ent) end end)
end

function CV.PointControls(controls, ent, ctrl)
	local UI = SPeditor.UI
	local COL = UI.PAL
	local title = textRow(controls, function()
		local c = CV.CurveOf(ent)
		return string.format(L("crv_point_of"), CV.IndexOf(ent), c and CV.Title(c:GetFxName()) or "?")
	end, function() return COL.ORANGE end)
	title:SetTall(UI.S(20))
	ctrl({ label = L("crv_handles"), min = 0, max = 500, value = IsValid(ent) and ent:GetFxLength() or 0, default = R / 3, decimals = 1,
		onChange = function(v, final) C.SendEffectEdit(ent, { length = v }, final) end,
		getter = function() return IsValid(ent) and ent:GetFxLength() end })
	UI.LinkRow(controls, L("crv_smooth"), COL.TEXT, nil, function() CV.SmoothPoint(ent) end)
	UI.LinkRow(controls, L("crv_insert"), COL.TEXT, nil, function() CV.InsertAfter(ent) end)
	UI.LinkRow(controls, L("crv_delete_pt"), COL.TEXT, nil, function() C.SendDelete(ent) end)
	UI.LinkRow(controls, L("crv_select_curve"), COL.TEXT, nil, function()
		local c = CV.CurveOf(ent)
		if c then C.Select(c, -1) end
	end)
	help(controls, L("crv_help"))
end

function CV.PointPresets(ent, presetHeader, presetRow)
	presetHeader(L("crv_name"))
	presetRow(L("crv_smooth"), function() CV.SmoothPoint(ent) end)
	presetRow(L("crv_insert"), function() CV.InsertAfter(ent) end)
	presetRow(L("crv_select_curve"), function() local c = CV.CurveOf(ent) if c then C.Select(c, -1) end end)
end

-- the Create menus (cl_ui_main.lua, cl_ui_ase.lua): Curve ▸ the shapes
function CV.AddMenu(m)
	local sub, opt = m:AddSubMenu(L("crv_menu"))
	if opt and opt.SetIcon then opt:SetIcon("icon16/chart_curve.png") end
	for _, s in ipairs(STYLES) do sub:AddOption(CV.Title(s), function() CV.Create(s) end) end
end

SPeditor.Effects.RegisterKind("curve", {
	folder = "crv_menu", icon = "icon16/chart_curve.png",
	BaseName = CV.BaseName, Presets = CV.Presets, Controls = CV.Controls,
})
SPeditor.Effects.RegisterKind("curvept", {
	folder = "crv_menu", icon = "icon16/bullet_orange.png",
	BaseName = CV.BaseName, Presets = CV.PointPresets, Controls = CV.PointControls, DrawMarker = drawPointMarker,
})
