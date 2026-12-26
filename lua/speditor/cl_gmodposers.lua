--[[
Garry's Mod's own Poser tools in the Animation Set Editor.

Instead of the SFM-style sliders the control column shows the control panels of GMod's Poser tools,
built the way the Sandbox tool gun builds them (gamemodes/sandbox/entities/weapons/gmod_tool/stools/
faceposer.lua, eyeposer.lua, finger.lua, inflator.lua): GMod's own Derma controls, its default skin,
its icons and its texts (#tool.faceposer.* … — translated by the game into the player's language).

  Face Poser    presets (the same files as Sandbox: settings/presets/face), the quick faces, Flex Scale,
                Randomize, Quick filter and one slider per flex controller, grouped by the model's own
                flex types, with Randomize / Clear for each group
  Eye Poser     the two-axis eye pad, Strabismus, Size of all eyes; the tool's clicks as buttons: look at a
                point (a click in the viewport, with GMod's green lines), look at you (the camera), reset
  Finger Poser  the hand with a dot per joint, Restrict Axis, presets (settings/presets/finger)
  Inflator      a body part under the cursor gets fatter (LMB) or thinner (Shift+LMB) while the button
                is held, as the tool gun's automatic fire; Reset all body parts

GM:FM has no tool gun: what the tool did to the entity it picked, these panels do to the object
selected in the editor, through the editor's own edits — undo / redo and auto key work as with the
sliders. gmfm_gmod_posers 0 (or the gear menu of the Animation Set Editor) brings the sliders back.
]]
SPeditor = SPeditor or {}
SPeditor.GModPosers = SPeditor.GModPosers or {}
local P  = SPeditor.GModPosers
local C  = SPeditor.Client
local L  = SPeditor.L
local UI = SPeditor.UI
local COL = UI.PAL

---------------------------------------------------------------------
-- Texts of the panels (GMod's own phrases are used wherever the tool has one)
---------------------------------------------------------------------
local function addStrings(code, t)
	SPeditor.Lang[code] = SPeditor.Lang[code] or {}
	for k, v in pairs(t) do SPeditor.Lang[code][k] = v end
end
addStrings("en", {
	gp_mode = "GMod tools instead of sliders (Face / Eye / Finger Poser, Inflator)",
	gp_eye_pick_hint = "Eye Poser: click the point the eyes should look at   (Esc — cancel)",
	gp_no_eyes = "This model has no \"eyes\" attachment: the Eye Poser cannot aim its eyes.",
	gp_infl_keys = "Left mouse button on a body part: %s. Shift + left button: %s. Hold the button to keep going.",
	gp_infl_use = "Use in the viewport",
	gp_infl_stop = "Stop (Esc)",
	gp_infl_hint = "Inflator: LMB on a body part — fatter, Shift+LMB — thinner (hold)   (Esc — stop)",
	gp_preset_del = "Delete the preset \"%s\"?",
	gp_preset_none = "Choose a saved preset in the list first.",
})
addStrings("ru", {
	gp_mode = "Инструменты GMod вместо ползунков (позер лица / глаз / пальцев, насос)",
	gp_eye_pick_hint = "Позер глаз: щёлкните по точке, куда смотреть глазам   (Esc — отмена)",
	gp_no_eyes = "У этой модели нет точки \"eyes\": позер глаз не может направить её взгляд.",
	gp_infl_keys = "Левая кнопка мыши на части тела: %s. Shift + левая кнопка: %s. Держите кнопку, чтобы продолжать.",
	gp_infl_use = "Включить во вьюпорте",
	gp_infl_stop = "Выключить (Esc)",
	gp_infl_hint = "Насос: ЛКМ по части тела — толще, Shift+ЛКМ — тоньше (держать)   (Esc — выключить)",
	gp_preset_del = "Удалить предустановку \"%s\"?",
	gp_preset_none = "Сначала выберите сохранённую предустановку в списке.",
})

local cvOn = CreateClientConVar("gmfm_gmod_posers", "1", true, false,
	"Animation Set Editor: GMod's Poser tool panels (1) or the SFM sliders (0)", 0, 1)
function P.Enabled() return cvOn:GetBool() end
function P.SetEnabled(on) RunConsoleCommand("gmfm_gmod_posers", on and "1" or "0") end

local MAXSTUDIOFLEXCTRL = 96

---------------------------------------------------------------------
-- Building blocks
---------------------------------------------------------------------
-- The panels are GMod's own controls, but drawn in the editor's theme, as GM:FM's own sections
-- (UI.Section / UI.Slider / UI.StyleButton): the theme's skin, palette and fonts. The colours are
-- the palette's own Color objects, so a theme change repaints them.
local function paintSection(self, w, h)
	local hh = self:GetHeaderHeight()
	surface.SetDrawColor(COL.ROW_B)
	surface.DrawRect(0, 0, w, h)
	surface.SetDrawColor(COL.HEADER)
	surface.DrawRect(0, 0, w, hh)
end

-- a group inside a tool (the flex groups of the Face Poser): a thinner bar, no ground of its own
local function paintGroup(self, w, h)
	local hh = self:GetHeaderHeight()
	surface.SetDrawColor(COL.ROW_A)
	surface.DrawRect(0, 0, w, hh)
	surface.SetDrawColor(COL.BORDER)
	surface.DrawRect(0, hh - 1, w, 1)
end

local function themeHeader(form, font)
	local hd = form.Header
	if not IsValid(hd) then return end
	hd:SetFont(font)
	hd:SetTextColor(COL.TEXT)
end

-- Every label, button and field of a panel in the theme. Labels from :Help / :ControlHelp
-- (gpHelp) are the dim text of hints.
local function theme(p)
	if not IsValid(p) then return end
	local cls = p.ClassName
	if cls == "DLabel" then
		p:SetFont("SPeditor.Small")
		p:SetTextColor(p.gpHelp and COL.DIM or COL.TEXT)
	elseif cls == "DButton" and not p.gpOwnPaint and (p:GetText() or "") ~= "" then
		-- the buttons with a text (not a slider's knob or a scroll bar's arrows, which have none)
		UI.StyleButton(p)
	elseif cls == "DComboBox" then
		UI.StyleCombo(p)
	elseif cls == "DTextEntry" then
		-- a slider's number field has no ground of its own (as UI.Slider)
		local parent = p:GetParent()
		if IsValid(parent) and parent.ClassName == "DNumSlider" then p:SetTextColor(COL.TEXT) end
	end
	for _, c in ipairs(p:GetChildren()) do theme(c) end
end
P.Theme = theme

-- The control panel of one tool: a DForm as in the spawn menu, in the editor's theme
local function toolForm(parent, name)
	local form = vgui.Create("DForm", parent)
	form:Dock(TOP)
	form:DockMargin(0, 0, 0, 2)
	form:SetName(name)
	form.Paint = paintSection
	themeHeader(form, "SPeditor.Bold")
	-- the hints of the tool: dim, as the editor's own
	local help, controlHelp = form.Help, form.ControlHelp
	form.Help = function(self, ...)
		local l = help(self, ...)
		if IsValid(l) then l.gpHelp = true end
		return l
	end
	form.ControlHelp = function(self, ...)
		local l = controlHelp(self, ...)
		if IsValid(l) then l.gpHelp = true end
		return l
	end
	return form
end

-- A slider whose value lives on the entity: an edit is sent, and the slider follows the entity
-- (playback, undo, presets) while it is not being dragged or typed in
local function liveSlider(s, getter, setter)
	s.OnValueChanged = function(self, v)
		if self.gpSync then return end
		self.gpEdit = RealTime()
		setter(v)
	end
	local baseThink = s.Think
	s.Think = function(self)
		if baseThink then baseThink(self) end
		if self:IsEditing() or RealTime() - (self.gpEdit or 0) < 0.8 then return end
		if (self.gpPoll or 0) > RealTime() then return end
		self.gpPoll = RealTime() + 0.25
		local v = getter()
		if v and math.abs(v - self:GetValue()) > 1e-3 then
			self.gpSync = true
			self:SetValue(v)
			self.gpSync = false
		end
	end
	local v = getter()
	if v then
		s.gpSync = true
		s:SetValue(v)
		s.gpSync = false
	end
	return s
end

-- GMod's ControlPresets row: the saved presets of a tool (the same files the Sandbox tool uses),
-- add the current values as a preset, delete one. defaults: the tool's default values;
-- apply(values) puts a preset on the object, capture() -> the values of the object now.
local function presetRow(form, kind, defaults, apply, capture)
	local row = vgui.Create("DPanel", form)
	row:SetPaintBackground(false)
	row:SetTall(22)

	local del = vgui.Create("DImageButton", row)
	del:Dock(RIGHT)
	del:DockMargin(4, 3, 0, 3)
	del:SetWide(16)
	del:SetImage("icon16/delete.png")
	del:SetTooltip("#preset.delete")

	local add = vgui.Create("DImageButton", row)
	add:Dock(RIGHT)
	add:DockMargin(4, 3, 0, 3)
	add:SetWide(16)
	add:SetImage("icon16/add.png")
	add:SetTooltip("#preset.add")

	local combo = vgui.Create("DComboBox", row)
	combo:Dock(FILL)

	local chosen
	local function fill()
		combo:Clear()
		combo:SetValue(language.GetPhrase("tool.presets"))
		combo:AddChoice("#preset.default", { default = true })
		for name in SortedPairs(presets.GetTable(kind) or {}) do combo:AddChoice(name, { name = name }) end
		chosen = nil
	end
	fill()

	combo.OnSelect = function(_, _, _, data)
		if not data then return end
		if data.default then
			chosen = nil
			apply(defaults)
			return
		end
		chosen = data.name
		local values = (presets.GetTable(kind) or {})[data.name]
		if istable(values) then apply(values) end
	end

	add.DoClick = function()
		Derma_StringRequest("#preset.saveas_title", "#preset.saveas_desc", "", function(name)
			name = string.Trim(name or "")
			if name == "" or string.find(name, "[\\/:%*%?\"<>|]") then presets.BadNameAlert() return end
			local function save()
				presets.Add(kind, name, capture())
				fill()
			end
			if presets.Exists(kind, name) then presets.OverwritePresetPrompt(save) else save() end
		end, nil, "#preset.addnew", "#preset.cancel")
	end

	del.DoClick = function()
		if not chosen then SPeditor.Notify(L("gp_preset_none"), 0) return end
		local name = chosen
		Derma_Query(string.format(L("gp_preset_del"), name), "#preset.delete", "#preset.delete", function()
			presets.Remove(kind, name)
			fill()
		end, "#preset.cancel")
	end

	form:AddItem(row)
	return row
end

---------------------------------------------------------------------
-- Face Poser
---------------------------------------------------------------------
-- faceposer.lua: flexes the engine drives by itself (gestures, the head, the eyes)
local USELESS = {
	gesture_rightleft = true, gesture_updown = true, head_forwardback = true, chest_rightleft = true,
	body_rightleft = true, eyes_rightleft = true, eyes_updown = true, head_tilt = true,
	head_updown = true, head_rightleft = true,
}

-- the values of a quick face from the index of its first flex
local function from(first, list)
	local t = {}
	for i, v in ipairs(list) do t[first + i - 1] = v end
	return t
end
local CLEAR = {}
for i = 0, MAXSTUDIOFLEXCTRL - 1 do CLEAR[i] = 0 end

-- faceposer.lua's quick faces (they are written for the flex order of HL2's faces, as in GMod)
local QUICK_FACES = {
	{ "#faceposer.clear",          "vgui/face/clear",           CLEAR },
	{ "#faceposer.openeyes",       "vgui/face/open_eyes",       from(0, { 1, 1, 0, 0, 0, 0, 0, 0, 0, 0 }) },
	{ "#faceposer.closeeyes",      "vgui/face/close_eyes",      from(0, { 0, 0, 1, 1, 1, 1, 1, 1, 1, 1 }) },
	{ "#faceposer.angryeyebrows",  "vgui/face/angry_eyebrows",  from(10, { 0, 0, 1, 1, 0.5, 0.5 }) },
	{ "#faceposer.normaleyebrows", "vgui/face/normal_eyebrows", from(10, { 0, 0, 0, 0, 0, 0 }) },
	{ "#faceposer.sorryeyebrows",  "vgui/face/sorry_eyebrows",  from(10, { 1, 1, 0, 0, 0, 0 }) },
	{ "#faceposer.grin",           "vgui/face/grin",            from(20, { 1, 1, 1, 1, 0, 0, 0, 1, 1, 0, 0, 0, 0, 1, 1, 0, 0, 0, 0, 1, 0, 0, 1, 1 }) },
	{ "#faceposer.sad",            "vgui/face/sad",             from(20, { 0, 0, 0, 0, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0.5, 0, 0, 0, 0, 0 }) },
	{ "#faceposer.smile",          "vgui/face/smile",           from(20, { 1, 1, 1, 1, 0, 0, 0, 0.6, 0.4, 0, 0, 0, 0, 1, 1, 0, 0, 0, 0, 0, 1, 1, 0, 0, 0 }) },
}

-- several sliders at once (a quick face, a preset, Randomize, Clear): one undo step, one face key.
-- values: [flex id] = slider value (between the flex's min and max, as the tool's convars)
local function applyFace(ent, values, scale)
	if not IsValid(ent) then return end
	local n = math.min(ent:GetFlexNum() or 0, MAXSTUDIOFLEXCTRL)
	C.SnapshotThen(ent, "face preset", function()
		for id, v in pairs(values) do
			v = tonumber(v)
			if v and id >= 0 and id < n then C.SendFlex(ent, id, v, true) end
		end
	end)
	if scale and math.abs(scale - (C.GetLook(ent).flexscale or 1)) > 1e-4 then
		C.EditLook(ent, { flexscale = scale }, true)
	end
end

local FACE_DEFAULTS = { faceposer_scale = "1" }
for i = 0, MAXSTUDIOFLEXCTRL - 1 do FACE_DEFAULTS["faceposer_flex" .. i] = "0" end

-- filterGroup: GM:FM's group of the tree (Brows / Eyes / Nose / Mouth / Other) or nil for the whole face
function P.FacePanel(parent, ent, filterGroup)
	if not IsValid(ent) or (ent:GetFlexNum() or 0) == 0 then return end
	local CPanel = toolForm(parent, "#tool.faceposer.name")
	CPanel:Help("#tool.faceposer.desc")

	-- presets: the files of Sandbox's Face Poser ("faceposer_flexN" = slider value, "faceposer_scale")
	presetRow(CPanel, "face", FACE_DEFAULTS, function(values)
		local vals = {}
		for i = 0, MAXSTUDIOFLEXCTRL - 1 do
			local v = values["faceposer_flex" .. i]
			if v ~= nil then vals[i] = tonumber(v) end
		end
		applyFace(ent, vals, tonumber(values.faceposer_scale))
	end, function()
		local out = {}
		for i = 0, MAXSTUDIOFLEXCTRL - 1 do
			local v = (IsValid(ent) and i < ent:GetFlexNum()) and SPeditor.FlexGet(ent, i) or 0
			out["faceposer_flex" .. i] = string.format("%f", v)
		end
		out.faceposer_scale = string.format("%f", IsValid(ent) and (C.GetLook(ent).flexscale or 1) or 1)
		return out
	end)

	-- the quick faces
	local QuickFace = vgui.Create("MatSelect", CPanel)
	QuickFace:SetItemWidth(64)
	QuickFace:SetItemHeight(32)
	QuickFace.List:SetSpacing(1)
	QuickFace.List:SetPadding(0)
	QuickFace:SetAutoHeight(true)
	for _, q in ipairs(QUICK_FACES) do
		local values = q[3]
		local btn = QuickFace:AddMaterialEx(q[1], q[2], nil, {})
		btn.DoClick = function() applyFace(ent, values) end
	end
	CPanel:AddItem(QuickFace)

	local scale = CPanel:NumSlider("#tool.faceposer.scale", nil, -5, 5)
	scale:SetHeight(16)
	scale:SetDefaultValue(1)
	liveSlider(scale, function() return IsValid(ent) and (C.GetLook(ent).flexscale or 1) or nil end,
		function(v) if IsValid(ent) then C.EditLook(ent, { flexscale = v }) end end)
	CPanel:ControlHelp("#tool.faceposer.scale.help")

	-- the flex controllers of the panel (filtered by the tree's group, without the engine's own)
	local flexGroups = {}
	local all = {}
	for i = 0, ent:GetFlexNum() - 1 do
		local name = ent:GetFlexName(i)
		if name and not USELESS[name] and (not filterGroup or C.FlexGroupOf(name) == filterGroup) then
			local group = ent:GetFlexType(i)
			if not group or group == name or group == "" then group = language.GetPhrase("#spawnmenu.category.other") end
			local min, max = ent:GetFlexBounds(i)
			min, max = min or 0, max or 1
			local item = { name = name, id = i, min = min, max = max, default = math.Clamp(0, min, max) }
			flexGroups[group] = flexGroups[group] or { sortId = table.Count(flexGroups), items = {} }
			table.insert(flexGroups[group].items, item)
			all[#all + 1] = item
		end
	end

	local rnd = CPanel:Button("#tool.faceposer.randomize")
	rnd.DoClick = function()
		-- as faceposer_randomize: every slider gets a random value from 0 to 1
		local vals = {}
		for _, item in ipairs(all) do
			if item.id < MAXSTUDIOFLEXCTRL then vals[item.id] = math.Clamp(math.Rand(0, 1), item.min, item.max) end
		end
		applyFace(ent, vals)
	end

	local filter = CPanel:TextEntry("#spawnmenu.quick_filter_tool")
	filter:SetUpdateOnType(true)

	local flexControllers = {}
	local moreThanOneGroup = table.Count(flexGroups) > 1
	for group, groupData in SortedPairsByMemberValue(flexGroups, "sortId") do
		local items = groupData.items

		local groupForm = vgui.Create("DForm", CPanel)
		groupForm:SetLabel(string.NiceName(group))
		groupForm.Paint = paintGroup
		themeHeader(groupForm, "SPeditor.Small")
		CPanel:AddItem(groupForm)

		for _, item in SortedPairsByMemberValue(items, "id") do
			local ctrl = groupForm:NumSlider(string.NiceName(item.name), nil, item.min, item.max)
			ctrl:SetDefaultValue(item.default)
			ctrl:SetHeight(11)
			ctrl:DockPadding(0, -6, 0, -4)
			ctrl.originalName = item.name
			table.insert(flexControllers, ctrl)

			if item.id >= MAXSTUDIOFLEXCTRL then
				ctrl:SetEnabled(false)
				ctrl:SetTooltip("#tool.faceposer.too_many_flexes")
			else
				local id = item.id
				liveSlider(ctrl, function() return IsValid(ent) and SPeditor.FlexGet(ent, id) or nil end,
					function(v) if IsValid(ent) then C.EditFlex(ent, id, v) end end)
			end
		end

		-- Randomize / Clear for this group
		if moreThanOneGroup then
			local btnContainer = vgui.Create("Panel", groupForm)
			btnContainer:SetHeight(22)

			local btnRnd = vgui.Create("DButton", btnContainer)
			btnRnd:SetText("#tool.faceposer.randomize")
			btnRnd:Dock(FILL)
			btnRnd.DoClick = function()
				local vals = {}
				for _, item in pairs(items) do
					if item.id < MAXSTUDIOFLEXCTRL then vals[item.id] = math.Rand(item.min, item.max) end
				end
				applyFace(ent, vals)
			end

			local btnClear = vgui.Create("DButton", btnContainer)
			btnClear:SetText("#faceposer.clear")
			btnClear:DockMargin(8, 0, 0, 0)
			btnClear:Dock(RIGHT)
			btnClear.DoClick = function()
				local vals = {}
				for _, item in pairs(items) do
					if item.id < MAXSTUDIOFLEXCTRL then vals[item.id] = item.default end
				end
				applyFace(ent, vals)
			end

			groupForm:AddItem(btnContainer)
		end

		-- as GMod: some padding at the bottom of the list, because Dock won't
		local padding = vgui.Create("Panel", groupForm)
		padding:SetHeight(0)
		groupForm:AddItem(padding)
	end

	filter.OnValueChange = function(_, txt)
		txt = string.lower(txt or "")
		for _, flxpnl in ipairs(flexControllers) do
			local show = txt == "" or string.find(string.lower(flxpnl:GetText()), txt, nil, true)
				or string.find(string.lower(flxpnl.originalName), txt, nil, true)
			flxpnl:SetVisible(show and true or false)
			flxpnl:InvalidateParent()
		end
		CPanel:InvalidateChildren()
	end

	theme(CPanel)
	return CPanel
end

---------------------------------------------------------------------
-- Eye Poser
---------------------------------------------------------------------
-- eyeposer.lua, CalculateEyeTarget: the pad turns the eyes up to 45° each way; Strabismus moves the
-- point they look at from 1000 units ahead to 0.1 (cross-eyed, -1) or behind the eyes (wall-eyed, +1)
local function distOf(s)
	s = math.Clamp(s or 0, -1, 1)
	local d = 1000
	if s < 0 then
		d = d * math.pow(10000, math.Remap(s, -1, 0, 0, 1) - 1)
	elseif s > 0 then
		d = d * -math.pow(10000, -s)
	end
	return d
end
local function strabismusOf(d)
	if not d or d == 0 then return 0 end
	if d > 0 then return math.Clamp(math.log(d / 1000) / math.log(10000), -1, 0) end
	return math.Clamp(-math.log(-d / 1000) / math.log(10000), 0, 1)
end

local function hasEyesAttachment(ent)
	local a = IsValid(ent) and ent:LookupAttachment("eyes")
	return a and a > 0
end

-- the point under the cursor in the viewport (what the tool gun's trace would hit)
local function cursorPoint()
	local origin, dir = C.MouseRay()
	local lp = LocalPlayer()
	local tr = util.TraceLine({ start = origin, endpos = origin + dir * 32768,
		filter = function(e) return e ~= lp end })
	if tr.Hit and not tr.HitSky then return tr.HitPos end
	return origin + dir * 1000
end

local eyePick          -- { ent, tool }: "Make eyes look at a specific point" waiting for its click
local inflator         -- { tool, hold }: the Inflator working in the viewport

function P.PickEyePoint(ent)
	if not hasEyesAttachment(ent) then SPeditor.Notify(L("gp_no_eyes"), 1) return end
	local tool
	tool = {
		click = function()
			C.placeTool = nil
			eyePick = nil
			if not IsValid(ent) then return end
			local st = C.EyeStateTowards(ent, cursorPoint())
			if st then
				C.EditEye(ent, st)
				surface.PlaySound("garrysmod/ui_click.wav")
			else
				SPeditor.Notify(L("gp_no_eyes"), 1)
			end
		end,
	}
	inflator = nil
	C.placeTool = tool
	eyePick = { ent = ent, tool = tool }
end

function P.EyePanel(parent, ent)
	if not IsValid(ent) then return end
	local CPanel = toolForm(parent, "#tool.eyeposer.name")
	CPanel:Help("#tool.eyeposer.desc")

	if not hasEyesAttachment(ent) then
		CPanel:Help(L("gp_no_eyes"))
		theme(CPanel)
		return CPanel
	end

	local strab = 0
	local pad, strabSlider

	local function send()
		if not IsValid(ent) or not IsValid(pad) then return end
		local x = math.Remap(pad:GetSlideX(), 0, 1, -1, 1)
		local y = math.Remap(pad:GetSlideY(), 0, 1, -1, 1)
		pad.gpEdit = RealTime()
		C.EditEye(ent, { on = true, yaw = x * 45, pitch = y * 45, dist = distOf(strab) })
	end

	-- Panel for Slider ( limiting edge )
	local SliderBackground = vgui.Create("DPanel", CPanel)
	SliderBackground:Dock(TOP)
	SliderBackground:SetTall(225)
	SliderBackground.Paint = function(_, w, h)
		surface.SetDrawColor(COL.LIST_BG)
		surface.DrawRect(0, 0, w, h)
		-- the middle cross: where the eyes look straight ahead
		surface.SetDrawColor(COL.ROW_A)
		surface.DrawRect(math.floor(w / 2), 0, 1, h)
		surface.DrawRect(0, math.floor(h / 2), w, 1)
		surface.SetDrawColor(COL.BORDER)
		surface.DrawOutlinedRect(0, 0, w, h, 1)
	end
	CPanel:AddItem(SliderBackground)

	-- 2 axis slider for the eye position
	pad = vgui.Create("DSlider", SliderBackground)
	pad:Dock(FILL)
	pad:SetLockY()
	pad.gpSync = true
	pad:SetSlideX(0.5)
	pad:SetSlideY(0.5)
	pad.gpSync = false
	pad:SetTrapInside(true)
	-- Draw the 'button' different from the slider
	pad.Knob.gpOwnPaint = true
	pad.Knob.Paint = function(panel, w, h)
		surface.SetDrawColor((panel:IsHovered() or pad:IsEditing()) and COL.ORANGE or COL.FILL_HOT)
		surface.DrawRect(0, 0, w, h)
		surface.SetDrawColor(COL.BORDER)
		surface.DrawOutlinedRect(0, 0, w, h, 1)
	end
	function pad:Paint(w, h)
		local knobX, knobY = self.Knob:GetPos()
		local knobW, knobH = self.Knob:GetSize()
		surface.SetDrawColor(COL.ORANGE)
		surface.DrawLine(knobX + knobW / 2, knobY + knobH / 2, w / 2, h / 2)
		surface.SetDrawColor(COL.TEXT)
		surface.DrawRect(w / 2 - 2, h / 2 - 2, 5, 5)
	end
	-- a drag of the knob, or its middle click (back to the centre), aims the eyes
	pad.OnValueChanged = function(s)
		if s.gpSync then return end
		send()
	end
	-- the pad follows the eyes (keys, undo, a click in the viewport)
	pad.Think = function(s)
		if s:IsEditing() or RealTime() - (s.gpEdit or 0) < 0.8 then return end
		if (s.gpPoll or 0) > RealTime() then return end
		s.gpPoll = RealTime() + 0.25
		if not IsValid(ent) then return end
		local st = C.GetEyeState(ent)
		local x, y = 0.5, 0.5
		if st.on then
			x = math.Clamp((st.yaw or 0) / 45, -1, 1) / 2 + 0.5
			y = math.Clamp((st.pitch or 0) / 45, -1, 1) / 2 + 0.5
		end
		if math.abs(x - s:GetSlideX()) > 1e-3 or math.abs(y - s:GetSlideY()) > 1e-3 then
			s.gpSync = true
			s:SetSlideX(x)
			s:SetSlideY(y)
			s.gpSync = false
		end
	end

	strabSlider = CPanel:NumSlider("#tool.eyeposer.strabismus", nil, -1, 1)
	liveSlider(strabSlider, function()
		if not IsValid(ent) then return nil end
		local st = C.GetEyeState(ent)
		if st.on then strab = strabismusOf(st.dist) end
		return strab
	end, function(v)
		strab = v
		send()
	end)

	if GetConVar("r_eyesize") then
		CPanel:NumSlider("#tool.eyeposer.size_eyes", "r_eyesize", -0.5, 2)
		CPanel:ControlHelp("#tool.eyeposer.size_eyes.help")
	end

	-- the tool gun's clicks
	CPanel:Button("#tool.eyeposer.left").DoClick = function() P.PickEyePoint(ent) end
	CPanel:Button("#tool.eyeposer.left_use").DoClick = function()
		if not IsValid(ent) then return end
		local st = C.EyeStateTowards(ent, (C.GetView()))
		if st then C.EditEye(ent, st) else SPeditor.Notify(L("gp_no_eyes"), 1) end
	end
	CPanel:Button("#tool.eyeposer.reload").DoClick = function()
		if not IsValid(ent) then return end
		local st = C.GetEyeState(ent)
		st.on = false
		C.EditEye(ent, st)
	end

	theme(CPanel)
	return CPanel
end

---------------------------------------------------------------------
-- Finger Poser
---------------------------------------------------------------------
local FINGER_DEFAULTS = {}
for i = 0, 15 do FINGER_DEFAULTS["finger_" .. i] = "0 0" end

-- The hand the panel shows when the whole model is selected (a hand of its own when a hand is)
P.fingerSide = P.fingerSide or "R"

-- Which hand: two buttons, as the hand the tool gun's click picks in GMod (right red, left green,
-- as in the editor)
local SIDE_COL = { R = COL.RED, L = COL.GREEN }
local function handSwitch(form, hands, side, choose)
	local row = vgui.Create("DPanel", form)
	row:SetPaintBackground(false)
	row:SetTall(UI.S(20))
	for _, s in ipairs({ "R", "L" }) do
		local b = vgui.Create("DButton", row)
		b.gpOwnPaint = true
		b:Dock(s == "R" and LEFT or FILL)
		if s == "R" then b:DockMargin(0, 0, 2, 0) end
		b:SetText("")
		b:SetEnabled(hands[s] ~= nil)
		b.PerformLayout = function(bb) if s == "R" then bb:SetWide(math.floor((row:GetWide() - 2) / 2)) end end
		b.Paint = function(bb, w, h)
			local on = side == s
			surface.SetDrawColor(on and COL.SEL or (bb:IsHovered() and COL.HOVER or COL.CTRL))
			surface.DrawRect(0, 0, w, h)
			surface.SetDrawColor(on and SIDE_COL[s] or COL.BORDER)
			surface.DrawOutlinedRect(0, 0, w, h, 1)
			if on then surface.DrawRect(0, h - 2, w, 2) end
			local col = hands[s] and COL.TEXT or COL.DIM
			draw.SimpleText(L("fp_hand_" .. s), "SPeditor.Small", w / 2, h / 2, col, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
		end
		b.DoClick = function() if hands[s] and side ~= s then choose(s) end end
	end
	row.PerformLayout = function(r) for _, c in ipairs(r:GetChildren()) do c:InvalidateLayout() end end
	form:AddItem(row)
end

-- side: the hand of a selected hand bone; nil — the whole model (the hand chosen in the panel)
function P.FingerPanel(parent, ent, side)
	local F = SPeditor.Fingers
	local hands = F and IsValid(ent) and F.Hands(ent) or {}
	if not (hands.R or hands.L) then return end
	local fixed = side and hands[side] and side or nil

	-- a box that keeps its place in the column while the panel is rebuilt for the other hand
	local box = vgui.Create("Panel", parent)
	box:Dock(TOP)
	box:DockMargin(0, 0, 0, 2)
	box.Think = function(bx)
		local f = bx.form
		local h = IsValid(f) and f:GetTall() or 0
		if bx:GetTall() ~= h then
			bx:SetTall(h)
			bx:InvalidateParent()
		end
	end

	local build
	build = function(s)
		if IsValid(box.form) then box.form:Remove() end
		local hand = hands[s]
		local CPanel = toolForm(box, "#tool.finger.name")
		CPanel:DockMargin(0, 0, 0, 0)
		box.form = CPanel
		CPanel:Help("#tool.finger.desc")

		-- which hand (only the whole model: a selected hand bone is its hand)
		if not fixed then
			handSwitch(CPanel, hands, s, function(ns)
				P.fingerSide = ns
				build(ns)
			end)
		end

		-- presets: the files of Sandbox's Finger Poser ("finger_N" = "x y", the 15 joints of one hand)
		presetRow(CPanel, "finger", FINGER_DEFAULTS, function(values)
			if not IsValid(ent) then return end
			local list = {}
			for _, jt in ipairs(F.Joints(hand)) do
				local v = values["finger_" .. ((jt.i - 1) * 3 + jt.j - 1)]
				local x, y = 0, 0
				if isstring(v) then
					local a, b = string.match(v, "^%s*(%S+)%s+(%S+)")
					x, y = tonumber(a) or 0, tonumber(b) or 0
				end
				list[#list + 1] = { jt.b, jt.map, x, y, true }
			end
			F.Set(ent, list, true)
		end, function()
			local out = table.Copy(FINGER_DEFAULTS)
			if IsValid(ent) then
				for _, jt in ipairs(F.Joints(hand)) do
					local x, y = F.Get(ent, jt.b, jt.map)
					out["finger_" .. ((jt.i - 1) * 3 + jt.j - 1)] = string.format("%.1f %.1f", x or 0, y or 0)
				end
			end
			return out
		end)

		CPanel:Help(s == "R" and "#tool.finger.righthand" or "#tool.finger.lefthand")

		local fp = vgui.Create("SPeditorFingerPoser", CPanel)
		fp:Setup(ent, hand, UI.S(300))
		CPanel:AddItem(fp)

		CPanel:CheckBox("#tool.finger.restrict_axis", "gmfm_finger_restrict")

		-- GM:FM's curl of the whole hand (not in GMod's tool, kept: one slider bends the four fingers)
		local curl = CPanel:NumSlider(L("fp_curl"), nil, -0.5, 1, 2)
		curl:SetDefaultValue(0)
		liveSlider(curl, function() return IsValid(ent) and F.Curl(ent, hand) or nil end,
			function(v) if IsValid(ent) then F.SetCurl(ent, hand, v, false) end end)

		theme(CPanel)
		return CPanel
	end

	local s = fixed or (hands[P.fingerSide] and P.fingerSide) or (hands.R and "R" or "L")
	return build(s)
end

---------------------------------------------------------------------
-- Inflator
---------------------------------------------------------------------
-- inflator.lua: legs, arms and the spine get thicker, not longer
local SCALE_YZ = {
	["ValveBiped.Bip01_L_UpperArm"] = true, ["ValveBiped.Bip01_L_Forearm"] = true,
	["ValveBiped.Bip01_L_Thigh"] = true, ["ValveBiped.Bip01_L_Calf"] = true,
	["ValveBiped.Bip01_R_UpperArm"] = true, ["ValveBiped.Bip01_R_Forearm"] = true,
	["ValveBiped.Bip01_R_Thigh"] = true, ["ValveBiped.Bip01_R_Calf"] = true,
	["ValveBiped.Bip01_Spine2"] = true, ["ValveBiped.Bip01_Spine1"] = true,
	["ValveBiped.Bip01_Spine"] = true, ["ValveBiped.Bip01_Spinebut"] = true,
	-- Vortigaunt
	["ValveBiped.spine4"] = true, ["ValveBiped.spine3"] = true, ["ValveBiped.spine2"] = true, ["ValveBiped.spine1"] = true,
	["ValveBiped.hlp_ulna_R"] = true, ["ValveBiped.hlp_ulna_L"] = true,
	["ValveBiped.arm1_L"] = true, ["ValveBiped.arm1_R"] = true, ["ValveBiped.arm2_L"] = true, ["ValveBiped.arm2_R"] = true,
	["ValveBiped.leg_bone1_L"] = true, ["ValveBiped.leg_bone1_R"] = true, ["ValveBiped.leg_bone2_L"] = true,
	["ValveBiped.leg_bone2_R"] = true, ["ValveBiped.leg_bone3_L"] = true, ["ValveBiped.leg_bone3_R"] = true,
	-- Team Fortress 2
	["bip_knee_L"] = true, ["bip_knee_R"] = true, ["bip_hip_R"] = true, ["bip_hip_L"] = true,
}
local SCALE_XZ = {
	["ValveBiped.Bip01_pelvis"] = true,
	-- Team Fortress 2
	["bip_upperArm_L"] = true, ["bip_upperArm_R"] = true, ["bip_lowerArm_L"] = true, ["bip_lowerArm_R"] = true,
	["bip_forearm_L"] = true, ["bip_forearm_R"] = true,
}
local function niceScale(name, scale)
	name = name or ""
	local low = string.lower(name)
	if SCALE_YZ[name] or string.find(low, "leg", 1, true) or string.find(low, "arm", 1, true) then
		return Vector(0, scale, scale)
	end
	if SCALE_XZ[name] then return Vector(scale, 0, scale) end
	return Vector(scale, scale, scale)
end

-- the bones a click inflates: as TranslateBoneToPhysBone, every bone moved by the same physics
-- body (the hand with its fingers); a model without physics — the bone itself
local function inflBones(ent, bone)
	if C.IsRagdoll(ent) then
		local phys = SPeditor.PhysOfBoneUp(ent, bone)
		if phys then
			local out = {}
			for b = 0, ent:GetBoneCount() - 1 do
				if SPeditor.PhysOfBoneUp(ent, b) == phys then out[#out + 1] = b end
			end
			if #out > 0 then return out end
		end
	end
	return { bone }
end

-- one series of inflating (from the press to the release): one undo step, a key of these bones
local openInfl = {}
local function inflate(ent, bones, amount, final)
	if not IsValid(ent) then return end
	local o = openInfl[ent]
	if not o then
		local before = {}
		for b = 0, ent:GetBoneCount() - 1 do
			local p, a, s = C.GetManip(ent, b)
			before[b] = { p = p, a = a, s = s }
		end
		o = { before = before, after = table.Copy(before), touched = {} }
		openInfl[ent] = o
	end
	for _, b in ipairs(bones) do
		local cur = o.after[b]
		if cur then
			local s = cur.s + niceScale(ent:GetBoneName(b), amount)
			s = Vector(math.max(s.x, 0.01), math.max(s.y, 0.01), math.max(s.z, 0.01))
			o.after[b] = { p = cur.p, a = cur.a, s = s }
			o.touched[b] = true
			C.SendBoneManip(ent, b, cur.p, cur.a, s, final)
		end
	end
	local ref = C.Ref(ent)
	C.BurstEdit("inflate" .. ent:EntIndex(), "inflate", function() return o.before end, table.Copy(o.after),
		function(st)
			local e = C.Deref(ref)
			if not e then return end
			for b in pairs(o.touched) do
				local v = st[b]
				if v then C.SendBoneManip(e, b, v.p, v.a, v.s, true) end
			end
		end,
		function()
			if openInfl[ent] == o then openInfl[ent] = nil end
			local parts = {}
			for b in pairs(o.touched) do parts[#parts + 1] = "b" .. b end
			table.sort(parts)
			-- auto key: only these bones (cl_saeditor.lua reads it as for a gizmo drag)
			if #parts > 0 and IsValid(ent) then C.lastEditParts = { ent = ent, parts = table.concat(parts, ","), t = RealTime() } end
		end)
end

-- GMod fires the tool every tick while the button is held: +0.01 a shot, about 0.66 a second
local INFLATE_STEP, INFLATE_RATE = 0.01, 0.66

function P.InflatorActive() return inflator ~= nil and C.placeTool == inflator.tool end

function P.StopInflator()
	if inflator and C.placeTool == inflator.tool then C.placeTool = nil end
	inflator = nil
end

function P.StartInflator()
	local tool
	tool = {
		click = function()
			if not inflator or inflator.tool ~= tool then return end
			local ent = C.PickEntity()
			if not IsValid(ent) or C.IsAux(ent) or (ent:GetBoneCount() or 0) < 1 then return end
			local bone = C.IsRagdoll(ent) and C.PickBodyBone(ent) or C.PickBone(ent, 40)
			if not bone then return end
			local sign = input.IsShiftDown() and -1 or 1
			inflator.hold = { ent = ent, bones = inflBones(ent, bone), sign = sign, last = RealTime() }
			inflate(ent, inflator.hold.bones, sign * INFLATE_STEP, false)
		end,
	}
	eyePick = nil
	inflator = { tool = tool }
	C.placeTool = tool
end

function P.ToggleInflator()
	if P.InflatorActive() then P.StopInflator() else P.StartInflator() end
end

-- Reset all body parts to original scale (the position and turn of the bones stay)
local function resetScales(ent)
	if not IsValid(ent) then return end
	C.SnapshotThen(ent, "reset scale", function()
		for b = 0, ent:GetBoneCount() - 1 do
			local p, a, s = C.GetManip(ent, b)
			if s ~= Vector(1, 1, 1) then C.SendBoneManip(ent, b, p, a, Vector(1, 1, 1), true) end
		end
	end)
end

function P.InflatorPanel(parent, ent)
	if not IsValid(ent) or C.IsAux(ent) or (ent:GetBoneCount() or 0) < 2 then return end
	local CPanel = toolForm(parent, "#tool.inflator.name")
	CPanel:Help("#tool.inflator.desc")
	CPanel:Help(string.format(L("gp_infl_keys"), language.GetPhrase("tool.inflator.left"),
		language.GetPhrase("tool.inflator.right")))
	local use = CPanel:Button(L("gp_infl_use"))
	use.Think = function(s)
		local on = P.InflatorActive()
		if s.gpOn ~= on then
			s.gpOn = on
			s:SetText(on and L("gp_infl_stop") or L("gp_infl_use"))
		end
	end
	use.DoClick = function() P.ToggleInflator() end
	CPanel:Button("#tool.inflator.reload").DoClick = function() resetScales(ent) end
	theme(CPanel)
	return CPanel
end

---------------------------------------------------------------------
-- The viewport: the tools at work
---------------------------------------------------------------------
SPeditor.Hook("Think", "GMFM.GModPosers", function()
	if eyePick and (C.placeTool ~= eyePick.tool or not C.active or not IsValid(eyePick.ent)) then
		if C.placeTool == eyePick.tool then C.placeTool = nil end
		eyePick = nil
	end
	if inflator then
		if C.placeTool ~= inflator.tool or not C.active then
			local h = inflator.hold
			if h and IsValid(h.ent) then inflate(h.ent, h.bones, 0, true) end
			if C.placeTool == inflator.tool then C.placeTool = nil end
			inflator = nil
			return
		end
		local h = inflator.hold
		if h then
			if not IsValid(h.ent) then
				inflator.hold = nil
			elseif not input.IsMouseDown(MOUSE_LEFT) then
				inflate(h.ent, h.bones, 0, true)
				inflator.hold = nil
			else
				local now = RealTime()
				local dt = math.min(now - h.last, 0.1)
				h.last = now
				if dt > 0 then inflate(h.ent, h.bones, h.sign * INFLATE_RATE * dt, false) end
			end
		end
	end
end)

-- Esc ends the tool instead of opening the game menu
SPeditor.Hook("OnPauseMenuShow", "GMFM.GModPosers", function()
	if eyePick or inflator then
		if eyePick and C.placeTool == eyePick.tool then C.placeTool = nil end
		eyePick = nil
		P.StopInflator()
		return false
	end
end)

local GREEN, SHADOW, HINT_BG = Color(0, 255, 0), Color(0, 0, 0, 100), Color(0, 0, 0, 190)

local function hint(text, ix, iy, iw)
	surface.SetFont("SPeditor.Bold")
	local tw = surface.GetTextSize(text)
	local w = math.min(tw + 30, iw - 20)
	draw.RoundedBox(4, ix + iw / 2 - w / 2, iy + 10, w, 26, HINT_BG)
	draw.SimpleText(text, "SPeditor.Bold", ix + iw / 2, iy + 23, GREEN, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
end

-- eyeposer.lua's DrawHUD: a green line from each eye to the point under the cursor
local function eyeLine(x0, y0, x, y)
	surface.SetDrawColor(SHADOW)
	surface.DrawLine(x0 - 1, y0 + 1, x - 1, y + 1)
	surface.DrawLine(x0 - 1, y0 - 1, x - 1, y - 1)
	surface.DrawLine(x0 + 1, y0 + 1, x + 1, y + 1)
	surface.DrawLine(x0 + 1, y0 - 1, x + 1, y - 1)
	surface.SetDrawColor(GREEN)
	surface.DrawLine(x0, y0, x, y)
	surface.DrawLine(x0, y0 - 1, x, y - 1)
end

SPeditor.Hook("GMFM_ViewportOverlay", "GMFM.GModPosers", function(view, ix, iy, iw, ih)
	if eyePick and C.placeTool == eyePick.tool and IsValid(eyePick.ent) then
		local ent = eyePick.ent
		local idx = ent:LookupAttachment("eyes")
		local att = idx and idx > 0 and ent:GetAttachment(idx)
		if att and C.MouseInViewport() then
			local ox, oy = view:LocalToScreen(0, 0)
			local tx, ty = gui.MousePos()
			local lx, ly, lv = C.ProjectToViewport(att.Pos + att.Ang:Right() * 1.5)
			local rx, ry, rv = C.ProjectToViewport(att.Pos - att.Ang:Right() * 1.5)
			if lv then eyeLine(lx - ox, ly - oy, tx - ox, ty - oy) end
			if rv then eyeLine(rx - ox, ry - oy, tx - ox, ty - oy) end
		end
		hint(L("gp_eye_pick_hint"), ix, iy, iw)
	elseif P.InflatorActive() then
		hint(L("gp_infl_hint"), ix, iy, iw)
	end
end)
