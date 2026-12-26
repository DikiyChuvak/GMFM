--[[
 A change of material: an object of the scene goes over from its own material to another
one (gold, chrome, glass, a force field…) — sweeping up from the feet, down from the head, along
the arrow of the effect, or dissolving — with a glowing edge where the new material comes. It is an
effect object of its own kind ("matfx", the speditor_effect entity, sh_config.lua): Effects window
→ "Change of material", or the ASE controls of such an effect. What the effect keeps:
  SPeditor_FxOn   the UID of the object that changes (chosen with a click, as an invisibility's);
  FxName          the way it goes: up, down, arrow (along the arrow of the effect), fade;
  FxFile          "material|R G B E W": the new material, the colour of the edge, E = 1 — the
                  edge glows, W = 1 — the objects attached to it change too (worn clothes always);
  FxTime          how far it has gone, 0 (its own material) … 1 (all of it the new one), keyed:
                  "Change / Change back from this frame" put the keys;
  FxScale         the width of the edge.

How it is drawn: the engine draws the object as always (its shadows stay), and after the opaque
things of every view (the viewports, the camera preview, the render) the part that has changed
is drawn over it again with the new material, cut off by a clip plane that sweeps over the object;
the edge is a glowing band between two planes. A new material that lets light through (glass, a
force field) would show the old one under it: then the object is not drawn by the engine (NoDraw,
as an invisibility does) and both of its parts are drawn here.

  SPeditor.MatFx.Spawn(style)          a new change on the selected object
  SPeditor.MatFx.Amount(fx)            0…1 now
]]
SPeditor.MatFx = SPeditor.MatFx or {}
local M = SPeditor.MatFx
local C = SPeditor.Client
local L = SPeditor.L
local CL = SPeditor.Cloak

local function addStrings(code, t)
	SPeditor.Lang[code] = SPeditor.Lang[code] or {}
	for k, v in pairs(t) do SPeditor.Lang[code][k] = v end
end
addStrings("en", {
	mfx_folder = "Change of material",
	mfx_hint = "A double click puts a change of material on the selected object. The new material, the object and when it changes are set in the Animation Set Editor.",
	mfx_name = "Change of material",
	mfx_style_up = "From the feet up", mfx_style_down = "From the head down",
	mfx_style_arrow = "Along the arrow of the effect", mfx_style_fade = "Dissolve",
	mfx_style = "How it goes",
	mfx_material = "New material",
	mfx_mat_choose = "Choose a material…",
	mfx_mat_eyedrop = "Take it from an object with a click…",
	mfx_eyedrop_hint = "Change of material: click the object whose material to take   (Esc — cancel)",
	mfx_pick_hint = "Change of material: click the object that changes   (Esc — cancel)",
	mfx_picker_title = "New material",
	mfx_picker_custom = "Any material:",
	mfx_picker_apply = "Use",
	mfx_mat_bad = "There is no such material",
	mfx_edge = "Glowing edge",
	mfx_edge_color = "Colour of the edge",
	mfx_width = "Edge width",
	mfx_tip_width = "How wide the glowing edge where the new material comes is",
	mfx_amount = "Change",
	mfx_tip_amount = "0 — its own material, 1 — all of it the new one. Keyed on the timeline like the moment of an effect",
	mfx_pct = "Changed %d%%",
	mfx_secs = "Transition, s",
	mfx_tip_secs = "How long the change takes (for the buttons below)",
	mfx_keys = "Keys from the playhead",
	mfx_go = "Change from this frame",
	mfx_back = "Change back from this frame",
	mfx_preview = "Preview",
	mfx_help = "The object changes in the viewports and in the render; its shadow stays. A material that lets light through (glass, a force field) replaces the old one completely.",
	mfx_spawn_pick = "Change of material added: choose its object with a click (its controls are in the Animation Set Editor)",
	hist_matfx_target = "object of the change of material",
	hist_matfx = "change of material",
})
addStrings("ru", {
	mfx_folder = "Смена материала",
	mfx_hint = "Двойной щелчок ставит смену материала на выделенный объект. Новый материал, объект и когда он меняется — в редакторе набора анимаций.",
	mfx_name = "Смена материала",
	mfx_style_up = "Снизу вверх", mfx_style_down = "Сверху вниз",
	mfx_style_arrow = "По стрелке эффекта", mfx_style_fade = "Растворение",
	mfx_style = "Как меняется",
	mfx_material = "Новый материал",
	mfx_mat_choose = "Выбрать материал…",
	mfx_mat_eyedrop = "Взять с объекта щелчком…",
	mfx_eyedrop_hint = "Смена материала: щёлкните объект, чей материал взять   (Esc — отмена)",
	mfx_pick_hint = "Смена материала: щёлкните объект, который изменится   (Esc — отмена)",
	mfx_picker_title = "Новый материал",
	mfx_picker_custom = "Любой материал:",
	mfx_picker_apply = "Применить",
	mfx_mat_bad = "Такого материала нет",
	mfx_edge = "Светящаяся кромка",
	mfx_edge_color = "Цвет кромки",
	mfx_width = "Ширина кромки",
	mfx_tip_width = "Насколько широка светящаяся кромка там, где приходит новый материал",
	mfx_amount = "Переход",
	mfx_tip_amount = "0 — свой материал, 1 — весь новый. Ставится ключами на таймлайне, как момент эффекта",
	mfx_pct = "Переход %d%%",
	mfx_secs = "Переход, с",
	mfx_tip_secs = "Сколько длится смена (для кнопок ниже)",
	mfx_keys = "Ключи от текущего кадра",
	mfx_go = "Сменить с этого кадра",
	mfx_back = "Вернуть с этого кадра",
	mfx_preview = "Предпросмотр",
	mfx_help = "Объект меняется во вьюпортах и на рендере, тень у него остаётся. Материал, который пропускает свет (стекло, силовое поле), заменяет старый полностью.",
	mfx_spawn_pick = "Смена материала добавлена: выберите её объект щелчком (настройки — в редакторе набора анимаций)",
	hist_matfx_target = "объект смены материала",
	hist_matfx = "смена материала",
})

local STYLES = { "up", "down", "arrow", "fade" }
local SWATCHES = {
	{ 255, 190, 90 }, { 90, 200, 255 }, { 255, 255, 255 }, { 120, 255, 140 }, { 255, 90, 70 }, { 200, 130, 255 },
}
-- the materials of the sandbox's Material tool, and a few more (those the game has are listed)
local MATERIALS = {
	"models/shiny", "models/player/player_chrome1", "models/debug/debugwhite", "debug/env_cubemap_model",
	"models/wireframe", "models/shadertest/shader3", "models/shadertest/shader4", "models/shadertest/shader5",
	"models/effects/comball_sphere", "models/effects/comball_tape", "models/effects/splodearc_sheet",
	"models/effects/vol_light001", "models/props_combine/stasisshield_sheet", "models/props_combine/portalball001_sheet",
	"models/props_combine/com_shield001a", "models/props_combine/tprings_globe", "models/props_c17/frostedglass_01a",
	"models/props_lab/tank_glass001", "brick/brick_model", "models/props_pipes/guttermetal01a",
	"models/props_pipes/pipesystem01a_skin3", "models/props_wasteland/wood_fence01a",
	"models/props_foliage/tree_deciduous_01a_trunk", "models/props_c17/furniturefabric003a",
	"models/props_c17/furnituremetal001a", "models/props_c17/paper01", "models/flesh",
	"models/gibs/metalgibs/metal_gibs", "phoenix_storms/metalset_1-2", "phoenix_storms/metalfloor_2-3",
	"phoenix_storms/plastic", "phoenix_storms/wood", "phoenix_storms/bluemetal", "phoenix_storms/cube",
	"phoenix_storms/dome", "phoenix_storms/gear", "phoenix_storms/stripes", "phoenix_storms/wire/pcb_green",
	"phoenix_storms/wire/pcb_red", "phoenix_storms/wire/pcb_blue", "hunter/myplastic", "models/xqm/lightlinesred_tool",
}

local cvSecs = CreateClientConVar("gmfm_matfx_secs", "1", true, false,
	"GM:FM: how long a change of material takes (the buttons that key it), seconds", 0.05, 10)
local function secs() return math.Clamp(cvSecs:GetFloat(), 0.05, 10) end

---------------------------------------------------------------------
-- What an effect says
---------------------------------------------------------------------
function M.IsMatFx(e) return IsValid(e) and e:GetClass() == "speditor_effect" and e.GetFxSource ~= nil and e:GetFxSource() == "matfx" end

function M.List()
	local out = {}
	for _, s in ipairs(STYLES) do out[#out + 1] = { name = s, title = L("mfx_style_" .. s) } end
	return out
end

function M.BaseName() return L("mfx_name") end

-- a picture of a material for the windows: a model's material drawn flat comes out dark, so its
-- texture is shown by an unlit copy
local thumbs = {}
function M.Thumb(path)
	local t = thumbs[path]
	if t then return t end
	local m = Material(path)
	t = m
	if m and not m:IsError() and string.find(string.lower(m:GetShader() or ""), "vertexlit", 1, true) then
		local tex = m:GetTexture("$basetexture")
		if tex and not tex:IsError() then
			t = CreateMaterial("gmfm_matfx_thumb_" .. util.CRC(path), "UnlitGeneric", {
				["$basetexture"] = tex:GetName(), ["$vertexcolor"] = "1", ["$vertexalpha"] = "1" })
		end
	end
	thumbs[path] = t
	return t
end

local available
function M.Materials()
	if available then return available end
	available = {}
	for _, p in ipairs(MATERIALS) do
		local m = Material(p)
		if m and not m:IsError() then available[#available + 1] = p end
	end
	return available
end

-- material, edge colour (0…255), the edge glows, with attached
function M.Look(fx)
	local s = SPeditor.CleanMatFxFile(fx:GetFxFile())
	if fx.SPMatFxFile ~= s then
		local m, r, g, b, e, w = string.match(s, "^([^|]+)|(%d+) (%d+) (%d+) ([01]) ([01])$")
		fx.SPMatFxFile = s
		fx.SPMatFxPath = m
		fx.SPMatFxMat = Material(m)
		fx.SPMatFxCol = Color(tonumber(r), tonumber(g), tonumber(b))
		fx.SPMatFxEdge = e == "1"
		fx.SPMatFxAll = w == "1"
	end
	return fx.SPMatFxPath, fx.SPMatFxCol, fx.SPMatFxEdge, fx.SPMatFxAll, fx.SPMatFxMat
end

local function fileOf(path, col, edge, all)
	return string.format("%s|%d %d %d %d %d", path, col.r, col.g, col.b, edge and 1 or 0, all and 1 or 0)
end

-- how far it has gone, 0…1 (a preview plays the change — a pause — and back)
function M.Amount(fx)
	local pv = fx.SPMatFxPreview
	if pv then
		local D, t = secs(), RealTime() - pv
		if t < D then return t / D end
		t = t - D
		if t < 0.7 then return 1 end
		t = t - 0.7
		if t < D then return 1 - t / D end
		fx.SPMatFxPreview = nil
	end
	return math.Clamp(fx:GetFxTime(), 0, 1)
end

function M.Preview(fx)
	if M.IsMatFx(fx) then fx.SPMatFxPreview = RealTime() end
end

---------------------------------------------------------------------
-- Every frame: which objects change, and how far
---------------------------------------------------------------------
local active = {}     -- [effect] = { a, style, mat, col (0…1), edge, width, axis, list, hide }
local managed = {}    -- [object] = true: kept NoDraw here (a new material that lets light through)

local function drawableOf(o)
	if IsValid(o.SPWorn) then return o.SPWorn end
	return o
end

local function release(o)
	if not IsValid(o) or (CL and CL.Hiding and CL.Hiding(o)) then return end
	local own = o.SPHidden or false
	if o:GetNoDraw() ~= own then o:SetNoDraw(own) end
end

-- a material that lets light through: what is under it would show (IMaterial has no IsTranslucent:
-- its flags, its key values and its shader tell)
local SEE_THROUGH = { "refract", "water", "sprite", "wireframe" }
local seeThrough = {}      -- [material name] = true / false
local function translucent(mat)
	if not mat or mat:IsError() then return false end
	local name = mat:GetName()
	if seeThrough[name] ~= nil then return seeThrough[name] end
	local kv = mat:GetKeyValues() or {}
	local function on(k) local v = kv[k] return v == true or v == 1 or v == "1" end
	local flags = tonumber(kv["$flags"]) or mat:GetInt("$flags") or 0
	local st = bit.band(flags, 128 + 256 + 2097152) ~= 0      -- additive, alphatest, translucent
		or on("$translucent") or on("$additive") or on("$alphatest") or on("$vertexalpha")
		or (tonumber(kv["$alpha"]) or 1) < 0.99
	local shader = string.lower(mat:GetShader() or "")
	for _, s in ipairs(SEE_THROUGH) do
		if string.find(shader, s, 1, true) then st = true end
	end
	seeThrough[name] = st
	return st
end

SPeditor.Hook("Think", "GMFM.MatFx", function()
	for k in pairs(active) do active[k] = nil end
	local want = {}
	local Fx = SPeditor.Effects
	if Fx and CL then
		local objs
		for _, fx in ipairs(Fx.All()) do
			if M.IsMatFx(fx) and not fx:GetNW2Bool("SPeditor_Hidden", false) then
				local t = CL.Target(fx)
				local a = t and M.Amount(fx) or 0
				local _, col, edge, all, mat = M.Look(fx)
				if t and a > 0.0005 and mat and not mat:IsError() and not t.SPHidden then
					local st = { a = a, style = fx:GetFxName(), mat = mat, col = Vector(col.r / 255, col.g / 255, col.b / 255),
						edge = edge, width = math.Clamp(fx:GetFxScale(), 0, 20) * 4, fx = fx, hide = translucent(mat) }
					-- the target, clothing worn on it, and with "all" what is attached to it
					local list, seen = {}, {}
					local function add(o)
						if seen[o] or o.SPHidden or (CL.Hiding and CL.Hiding(o)) then return end
						seen[o] = true
						local d = drawableOf(o)
						if IsValid(d) then list[#list + 1] = d end
						if st.hide then want[o] = true end
					end
					add(t)
					objs = objs or C.Objects()
					for _, e in ipairs(objs) do
						if IsValid(e) and e ~= t and not C.IsAux(e) and (all or (C.IsWorn and C.IsWorn(e))) then
							local p, n = C.AttachParent(e), 0
							while p and n < 8 do
								if p == t then add(e) break end
								p, n = C.AttachParent(p), n + 1
							end
						end
					end
					st.list = list
					if #list > 0 then active[fx] = st end
				end
			end
		end
	end
	for o in pairs(want) do
		if not o:GetNoDraw() then o:SetNoDraw(true) end
		managed[o] = true
	end
	for o in pairs(managed) do
		if not want[o] then
			managed[o] = nil
			release(o)
		end
	end
end)

---------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------
local matEdge = CreateMaterial("gmfm_matfx_edge", "UnlitGeneric", {
	["$basetexture"] = "vgui/white",
	["$additive"] = "1",
	["$model"] = "1",
	["$nocull"] = "1",
})

-- the way it goes (a unit vector) and the span of the objects along it
local function sweep(st)
	local axis
	if st.style == "down" then
		axis = Vector(0, 0, -1)
	elseif st.style == "arrow" then
		local _, ang = SPeditor.LivePos(st.fx)
		axis = ang:Forward()
	else
		axis = Vector(0, 0, 1)
	end
	local lo, hi = math.huge, -math.huge
	for _, d in ipairs(st.list) do
		if IsValid(d) then
			local mn, mx = d:WorldSpaceAABB()
			for i = 0, 7 do
				local p = Vector(bit.band(i, 1) ~= 0 and mx.x or mn.x, bit.band(i, 2) ~= 0 and mx.y or mn.y, bit.band(i, 4) ~= 0 and mx.z or mn.z)
				local v = axis:Dot(p)
				if v < lo then lo = v end
				if v > hi then hi = v end
			end
		end
	end
	return axis, lo, hi
end

local function clipped(planes, fn)
	local was = render.EnableClipping(true)
	for _, p in ipairs(planes) do render.PushCustomClipPlane(p[1], p[2]) end
	local ok, err = pcall(fn)
	for _ = 1, #planes do render.PopCustomClipPlane() end
	render.EnableClipping(was)
	if not ok then error(err, 0) end
end

local function drawOver(list, mat)
	render.MaterialOverride(mat)
	for _, d in ipairs(list) do if IsValid(d) then d:DrawModel() end end
	render.MaterialOverride()
end

-- the object as the editor draws it (its tint, its light: cl_scene.lua, cl_render.lua)
local function drawOwn(list)
	for _, d in ipairs(list) do
		if IsValid(d) then
			if d.RenderOverride then d:RenderOverride(STUDIO_RENDER) else d:DrawModel() end
		end
	end
end

local function drawEdge(st, axis, front, w)
	if not st.edge or w <= 0 then return end
	render.SetColorModulation(st.col.x, st.col.y, st.col.z)
	-- a soft wide glow, and the bright line in it
	for _, band in ipairs({ { 2.2, 0.35 }, { 1, 1 } }) do
		local half = w * band[1] / 2
		render.SetBlend(band[2])
		clipped({ { axis, front - half }, { -axis, -(front + half) } }, function() drawOver(st.list, matEdge) end)
	end
	render.SetBlend(1)
	render.SetColorModulation(1, 1, 1)
end

-- overlay: the engine has drawn the object, the changed part goes over it
local function drawOverlay(st)
	if st.style == "fade" then
		render.SetBlend(st.a)
		drawOver(st.list, st.mat)
		render.SetBlend(1)
		return
	end
	local axis, lo, hi = sweep(st)
	local w = st.edge and st.width or 0
	local front = lo - w + (hi - lo + 2 * w) * st.a
	clipped({ { -axis, -front } }, function() drawOver(st.list, st.mat) end)
	drawEdge(st, axis, front, w)
end

-- the engine does not draw it: both parts are drawn here
local function drawWhole(st)
	if st.style == "fade" then
		render.SetBlend(1 - st.a)
		drawOwn(st.list)
		render.SetBlend(st.a)
		drawOver(st.list, st.mat)
		render.SetBlend(1)
		return
	end
	local axis, lo, hi = sweep(st)
	local w = st.edge and st.width or 0
	local front = lo - w + (hi - lo + 2 * w) * st.a
	clipped({ { axis, front } }, function() drawOwn(st.list) end)
	clipped({ { -axis, -front } }, function() drawOver(st.list, st.mat) end)
	drawEdge(st, axis, front, w)
end

local function drawPass(hide)
	local R = SPeditor.Render
	if R and R.DepthPassActive and R.DepthPassActive() then return end
	for _, st in pairs(active) do
		if st.hide == hide then
			local ok, err = pcall(hide and drawWhole or drawOverlay, st)
			if not ok then
				render.MaterialOverride()
				render.SetBlend(1)
				render.SetColorModulation(1, 1, 1)
				ErrorNoHalt("[GM:FM] change of material: " .. tostring(err) .. "\n")
			end
		end
	end
end

SPeditor.Hook("PostDrawOpaqueRenderables", "GMFM.MatFx", function(depth, sky)
	if depth or sky or not next(active) then return end
	drawPass(false)
end)

SPeditor.Hook("PostDrawTranslucentRenderables", "GMFM.MatFx", function(depth, sky)
	if depth or sky then return end
	if next(active) then drawPass(true) end
	-- the selected change shows its object: a line from the effect to it
	local editorView = C.active and not C.hideUI and not C.exporting and C.vpPass ~= "export" and C.vpPass ~= "secondary"
	if editorView and M.IsMatFx(C.selected) and CL then
		local t = CL.Target(C.selected)
		if IsValid(t) then
			local R = SPeditor.Render
			local restore = R and R.HelperLighting and R.HelperLighting() or function() end
			local p = SPeditor.LivePos(C.selected)
			render.DrawLine(p, t:WorldSpaceCenter(), Color(120, 210, 255, 200), false)
			restore()
		end
	end
end)

---------------------------------------------------------------------
-- Editing
---------------------------------------------------------------------
M.lastPath = M.lastPath or "models/shiny"
M.lastCol = M.lastCol or Color(255, 190, 90)

local function look(fx)
	if not IsValid(fx) then return M.lastPath, M.lastCol, true, true end
	local path, col, edge, all = M.Look(fx)
	return path, col, edge, all
end

local function setLook(fx, path, col, edge, all, style)
	C.SendEffectEdit(fx, { src = "matfx", name = style or fx:GetFxName(), file = fileOf(path, col, edge, all) }, true)
end

function M.SetMaterial(fx, path)
	path = SPeditor.CleanDecalPath(path)
	local m = path and Material(path)
	if not m or m:IsError() then SPeditor.Notify(L("mfx_mat_bad"), 1) return end
	M.lastPath = path
	local _, col, edge, all = look(fx)
	setLook(fx, path, col, edge, all)
end

-- the material an object is drawn with: its whole-model material, else its first own one
local function materialOf(e)
	local d = drawableOf(e)
	local m = d:GetMaterial()
	if m and m ~= "" then return m end
	for i, n in ipairs(d:GetMaterials() or {}) do
		local sub = i <= 32 and d:GetSubMaterial(i - 1) or ""
		if sub ~= "" then return sub end
		if n ~= "" then return n end
	end
end

function M.Eyedrop(fx)
	if not (M.IsMatFx(fx) and CL) then return end
	CL.PickTarget(fx, "mfx_eyedrop_hint", function(e)
		local p = materialOf(e)
		if p then M.SetMaterial(fx, p) else SPeditor.Notify(L("mfx_mat_bad"), 1) end
	end)
end

function M.PickTarget(fx)
	if CL then CL.PickTarget(fx, "mfx_pick_hint") end
end

local RUNS = {
	go   = { { 0, 0, "linear" }, { 1, 1, "hold" } },
	back = { { 0, 1, "linear" }, { 1, 0, "hold" } },
}
function M.KeyRun(fx, kind)
	if M.IsMatFx(fx) and CL and RUNS[kind] then CL.KeyRunWith(fx, RUNS[kind], secs(), true) end
end

-- a new change on the selected object (Effects window)
function M.Spawn(style)
	if not SPeditor.MatFxStyles[style] then style = "up" end
	local t = C.selected
	if not IsValid(t) or C.IsAux(t) then t = nil end
	local pos, ang
	if t then
		pos = t:WorldSpaceCenter() + Vector(0, 0, t:BoundingRadius() * 0.6 + 8)
		ang = Angle(90, 0, 0)        -- the arrow points down, along the body
	end
	C.SendEffectSpawn({ src = "matfx", name = style, file = fileOf(M.lastPath, M.lastCol, true, true), time = 0.5, scale = 1, length = 0,
		on = t and t:GetNW2Int("SPeditor_UID", 0) or nil }, pos, ang)
	if not t then SPeditor.Notify(L("mfx_spawn_pick"), 0) end
end

function M.Replace(ent, item)
	local file = ent:GetFxSource() == "matfx" and ent:GetFxFile() or fileOf(M.lastPath, M.lastCol, true, true)
	C.SendEffectEdit(ent, { src = "matfx", name = item.name, file = file }, true)
end

---------------------------------------------------------------------
-- Choosing the material: the materials of the game as pictures, and any by its path
---------------------------------------------------------------------
function M.OpenPicker(cur, onPick)
	local UI = SPeditor.UI
	local COL = UI.PAL
	if IsValid(M.Picker) then M.Picker:Remove() end
	local W, H = UI.S(470), UI.S(430)
	local f = UI.Skin(vgui.Create("DFrame"))
	f:SetTitle(L("mfx_picker_title"))
	f:SetSize(W, H)
	local mx, my = gui.MousePos()
	f:SetPos(math.Clamp(mx - W / 2, 0, ScrW() - W), math.Clamp(my - 20, 0, ScrH() - H))
	f:MakePopup()
	f.Paint = function(s, w, h)
		surface.SetDrawColor(COL.BG)
		surface.DrawRect(0, 0, w, h)
		surface.SetDrawColor(COL.HEADER)
		surface.DrawRect(0, 0, w, 24)
		surface.SetDrawColor(COL.BORDER)
		surface.DrawOutlinedRect(0, 0, w, h, 1)
	end
	M.Picker = f

	local row = vgui.Create("DPanel", f)
	row:Dock(BOTTOM)
	row:DockMargin(4, 4, 4, 4)
	row:SetTall(UI.S(22))
	row.Paint = function() end
	local lbl = vgui.Create("DLabel", row)
	lbl:Dock(LEFT)
	lbl:SetFont("SPeditor.Small")
	lbl:SetTextColor(COL.TEXT)
	lbl:SetText(L("mfx_picker_custom"))
	lbl:SizeToContentsX(8)
	local use = vgui.Create("DButton", row)
	use:Dock(RIGHT)
	use:SetWide(UI.S(90))
	use:SetText(L("mfx_picker_apply"))
	if UI.StyleButton then UI.StyleButton(use) end
	local entry = vgui.Create("DTextEntry", row)
	entry:Dock(FILL)
	entry:DockMargin(4, 0, 4, 0)
	entry:SetText(cur or "")
	local function custom()
		local p = SPeditor.CleanDecalPath(entry:GetValue())
		local m = p and Material(p)
		if not m or m:IsError() then SPeditor.Notify(L("mfx_mat_bad"), 1) return end
		onPick(p)
		f:Close()
	end
	use.DoClick = custom
	entry.OnEnter = custom

	local scroll = vgui.Create("DScrollPanel", f)
	scroll:Dock(FILL)
	scroll:DockMargin(4, 2, 4, 0)
	local grid = vgui.Create("DIconLayout", scroll)
	grid:Dock(FILL)
	grid:SetSpaceX(4)
	grid:SetSpaceY(4)
	local size = UI.S(64)
	for _, p in ipairs(M.Materials()) do
		local b = grid:Add("DImageButton")
		b:SetSize(size, size)
		b:SetMaterial(M.Thumb(p))
		b:SetTooltip(p)
		b.PaintOver = function(s, w, h)
			local on = p == cur
			if on or s:IsHovered() then
				surface.SetDrawColor(on and COL.ORANGE or COL.TEXT)
				surface.DrawOutlinedRect(0, 0, w, h, 2)
			end
		end
		b.DoClick = function()
			onPick(p)
			f:Close()
		end
	end
	return f
end

---------------------------------------------------------------------
-- The presets column of the Animation Set Editor
---------------------------------------------------------------------
function M.Presets(ent, presetHeader, presetRow)
	presetHeader(L("mfx_amount"))
	for _, p in ipairs({ 0, 25, 50, 75, 100 }) do
		presetRow(string.format(L("mfx_pct"), p), function() C.SendEffectEdit(ent, { time = p / 100 }, true) end)
	end
	presetHeader(L("mfx_keys"))
	presetRow(L("mfx_go"), function() M.KeyRun(ent, "go") end)
	presetRow(L("mfx_back"), function() M.KeyRun(ent, "back") end)
	presetHeader(L("sec_actions"))
	presetRow(L("mfx_preview"), function() M.Preview(ent) end)
	presetRow(L("cloak_pick"), function() M.PickTarget(ent) end)
	presetRow(L("mfx_mat_choose"), function()
		M.OpenPicker(look(ent), function(p) if IsValid(ent) then M.SetMaterial(ent, p) end end)
	end)
	presetRow(L("eff_replace"), function() C.Select(ent, -1) SPeditor.UI.ToggleEffects() end)
end

---------------------------------------------------------------------
-- The controls in the Animation Set Editor
---------------------------------------------------------------------
function M.Controls(controls, ent, ctrl)
	local UI = SPeditor.UI
	local COL = UI.PAL
	local function header(text)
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

	local title = UI.LinkRow(controls, "", COL.ORANGE, nil, function() UI.ToggleEffects() end)
	title.Paint = function(s, w, h)
		surface.SetDrawColor(s:IsHovered() and COL.ROW_A or COL.ROW_B)
		surface.DrawRect(0, 0, w, h)
		draw.SimpleText(L("mfx_name"), "SPeditor.Small", w / 2, h / 2, COL.ORANGE, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
	end
	title:SetTooltip(L("eff_replace"))

	-- the object
	header(L("cloak_object"))
	local who = vgui.Create("DPanel", controls)
	who:Dock(TOP)
	who:DockMargin(0, 0, 0, 1)
	who:SetTall(UI.S(18))
	who.Paint = function(_, w, h)
		local t = IsValid(ent) and CL and CL.Target(ent)
		surface.SetDrawColor(COL.ROW_B)
		surface.DrawRect(0, 0, w, h)
		local text = t and string.format(L("cloak_target"), C.DisplayName(t)) or L("cloak_target_none")
		draw.SimpleText(text, "SPeditor.Small", w / 2, h / 2, t and COL.TEXT or COL.ORANGE, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
	end
	UI.LinkRow(controls, L("cloak_pick"), COL.TEXT, function() return CL and CL.Picking(ent, false) end, function() M.PickTarget(ent) end)
	UI.ToggleRow(controls, L("cloak_attached"), function() return select(4, look(ent)) end, function(v)
		local path, col, edge = look(ent)
		setLook(ent, path, col, edge, v)
	end)

	-- the new material
	header(L("mfx_material"))
	local matRow = vgui.Create("DButton", controls)
	matRow:Dock(TOP)
	matRow:DockMargin(0, 0, 0, 1)
	matRow:SetTall(UI.S(56))
	matRow:SetText("")
	local cache, cachePath
	matRow.Paint = function(s, w, h)
		surface.SetDrawColor(s:IsHovered() and COL.ROW_A or COL.ROW_B)
		surface.DrawRect(0, 0, w, h)
		local path = look(ent)
		if path ~= cachePath then cachePath, cache = path, M.Thumb(path) end
		local sz = h - 8
		if cache and not cache:IsError() then
			surface.SetDrawColor(255, 255, 255)
			surface.SetMaterial(cache)
			surface.DrawTexturedRect(8, 4, sz, sz)
		end
		surface.SetDrawColor(COL.BORDER)
		surface.DrawOutlinedRect(8, 4, sz, sz, 1)
		draw.SimpleText(path, "SPeditor.Small", sz + 16, h / 2 - 8, COL.TEXT, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
		draw.SimpleText(L("mfx_mat_choose"), "SPeditor.Small", sz + 16, h / 2 + 8, s:IsHovered() and COL.ORANGE or COL.DIM, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
	end
	matRow.DoClick = function()
		M.OpenPicker(look(ent), function(p) if IsValid(ent) then M.SetMaterial(ent, p) end end)
	end
	UI.LinkRow(controls, L("mfx_mat_eyedrop"), COL.TEXT, function() return CL and CL.Picking(ent, true) end, function() M.Eyedrop(ent) end)

	-- the way it goes
	header(L("mfx_style"))
	for _, s in ipairs(STYLES) do
		UI.LinkRow(controls, L("mfx_style_" .. s), COL.TEXT, function() return IsValid(ent) and ent:GetFxName() == s end, function()
			local path, col, edge, all = look(ent)
			setLook(ent, path, col, edge, all, s)
		end)
	end

	-- the edge
	header(L("mfx_edge"))
	UI.ToggleRow(controls, L("mfx_edge"), function() return select(3, look(ent)) end, function(v)
		local path, col, _, all = look(ent)
		setLook(ent, path, col, v, all)
	end)
	local row = vgui.Create("DPanel", controls)
	row:Dock(TOP)
	row:DockMargin(0, 0, 0, 1)
	row:SetTall(UI.S(22))
	row.Paint = function(_, w, h)
		surface.SetDrawColor(COL.ROW_B)
		surface.DrawRect(0, 0, w, h)
	end
	local function pickColor(c)
		local path, _, edge, all = look(ent)
		M.lastCol = Color(c.r, c.g, c.b)
		setLook(ent, path, c, edge, all)
	end
	for _, sw in ipairs(SWATCHES) do
		local col = Color(sw[1], sw[2], sw[3])
		local b = vgui.Create("DButton", row)
		b:Dock(LEFT)
		b:DockMargin(3, 2, 0, 2)
		b:SetWide(UI.S(22))
		b:SetText("")
		b.Paint = function(s, w, h)
			local _, cur = look(ent)
			local on = cur.r == col.r and cur.g == col.g and cur.b == col.b
			surface.SetDrawColor(col)
			surface.DrawRect(0, 0, w, h)
			surface.SetDrawColor((on or s:IsHovered()) and COL.ORANGE or COL.BORDER)
			surface.DrawOutlinedRect(0, 0, w, h, on and 2 or 1)
		end
		b.DoClick = function() pickColor(col) end
	end
	local other = vgui.Create("DButton", controls)
	other:Dock(TOP)
	other:DockMargin(0, 0, 0, 1)
	other:SetTall(UI.S(18))
	other:SetText("")
	other.Paint = function(s, w, h)
		local _, cur = look(ent)
		surface.SetDrawColor(s:IsHovered() and COL.ROW_A or COL.ROW_B)
		surface.DrawRect(0, 0, w, h)
		surface.SetFont("SPeditor.Small")
		local tw = surface.GetTextSize(L("cloak_color_other"))
		local x = math.max(math.floor((w - tw - h) / 2), 4)
		surface.SetDrawColor(cur)
		surface.DrawRect(x, 3, h - 6, h - 6)
		surface.SetDrawColor(COL.BORDER)
		surface.DrawOutlinedRect(x, 3, h - 6, h - 6, 1)
		draw.SimpleText(L("cloak_color_other"), "SPeditor.Small", x + h, h / 2, s:IsHovered() and COL.ORANGE or COL.TEXT, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
	end
	other.DoClick = function()
		local _, cur = look(ent)
		UI.OpenColorPopup(L("mfx_edge_color"), cur, pickColor)
	end
	local width = ctrl({ label = L("mfx_width"), min = 0.05, max = 10, value = IsValid(ent) and ent:GetFxScale() or 1,
		default = 1, decimals = 2,
		onChange = function(v, final) C.SendEffectEdit(ent, { scale = v }, final) end,
		getter = function() return IsValid(ent) and ent:GetFxScale() end })
	width:SetTooltip(L("mfx_tip_width"))

	-- how far, the transition
	header(L("mfx_amount"))
	local amount = ctrl({ label = L("mfx_amount"), min = 0, max = 1, value = IsValid(ent) and math.Clamp(ent:GetFxTime(), 0, 1) or 0,
		default = 0, decimals = 2,
		onChange = function(v, final) C.SendEffectEdit(ent, { time = v }, final) end,
		getter = function() return IsValid(ent) and math.Clamp(ent:GetFxTime(), 0, 1) end })
	amount:SetTooltip(L("mfx_tip_amount"))
	local dur = ctrl({ label = L("mfx_secs"), min = 0.05, max = 5, value = secs(), default = 1, decimals = 2,
		onChange = function(v) cvSecs:SetFloat(v) end, getter = secs })
	dur:SetTooltip(L("mfx_tip_secs"))

	header(L("mfx_keys"))
	UI.LinkRow(controls, L("mfx_go"), COL.TEXT, nil, function() M.KeyRun(ent, "go") end)
	UI.LinkRow(controls, L("mfx_back"), COL.TEXT, nil, function() M.KeyRun(ent, "back") end)
	UI.LinkRow(controls, L("mfx_preview"), COL.TEXT, nil, function() M.Preview(ent) end)

	local help = vgui.Create("DLabel", controls)
	help:Dock(TOP)
	help:DockMargin(6, 4, 6, 4)
	help:SetFont("SPeditor.Small")
	help:SetTextColor(COL.DIM)
	help:SetWrap(true)
	help:SetAutoStretchVertical(true)
	help:SetText(L("mfx_help"))
end

SPeditor.Effects.RegisterKind("matfx", {
	folder = "mfx_folder", hint = "mfx_hint", icon = "icon16/color_wheel.png",
	List = M.List, Spawn = M.Spawn, Replace = M.Replace, BaseName = M.BaseName, Presets = M.Presets, Controls = M.Controls, Preview = M.Preview,
})
