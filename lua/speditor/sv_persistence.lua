-- Saving and loading scenes: data/speditor/scenes/<steamid64>/<name>.json
local S   = SPeditor.Server
local Net = SPeditor.Net
local Cfg = SPeditor.Config

local function sceneDir(ply)
	return Cfg.SaveDir .. "/scenes/" .. (ply:SteamID64() or "local")
end

local function ensureDir(path)
	local acc = ""
	for part in string.gmatch(path, "[^/]+") do
		acc = (acc == "") and part or (acc .. "/" .. part)
		if not file.IsDir(acc, "DATA") then file.CreateDir(acc) end
	end
end

local function scenePath(ply, name)
	return sceneDir(ply) .. "/" .. name .. ".json"
end

---------------------------------------------------------------------
-- Serialization
---------------------------------------------------------------------
local function withMeta(ent, d)
	-- attachment: UID of the parent (for undo of deletion) and the bone name
	local a = ent.SPeditor_Attach
	if a and IsValid(a.parent) then
		d.attachUID  = a.parent.SPeditor_UID
		d.attachBone = (a.bone >= 0) and a.parent:GetBoneName(a.bone) or ""
		d.attachWear = a.wear or nil
		d.attachMode = a.mode                -- b0.2: "point" / "orient" constraints
		-- (b0.2.6) a bone the client draws (a model's bone, a finger): the offset from it, six numbers
		if a.drawn and a.lpos then d.attachOff = { a.lpos.x, a.lpos.y, a.lpos.z, a.lang.p, a.lang.y, a.lang.r } end
	end
	-- a child whose parent was deleted: remember the lost attachment for undo/restore
	local lost = ent.SPeditor_AttachLost
	if not (a and IsValid(a.parent)) and lost then
		d.attachLost = {
			parentUID = lost.parentUID, code = lost.code,
			lpos = lost.lpos and { lost.lpos.x, lost.lpos.y, lost.lpos.z } or nil,
			lang = lost.lang and { lost.lang.p, lost.lang.y, lost.lang.r } or nil,
			woff = lost.woff and { lost.woff.x, lost.woff.y, lost.woff.z } or nil,
		}
	end
	-- look-at (a0.7): UID of the target and the bone name
	local aim = ent.SPeditor_Aim
	if aim and IsValid(aim.target) then
		d.aimUID  = aim.target.SPeditor_UID
		d.aimBone = (aim.bone >= 0) and aim.target:GetBoneName(aim.bone) or ""
		d.aimWeight = aim.weight                  -- influence, 0..1 (b0.2.6); 1 when it was not set
	end
	if IsValid(ent.SPeditor_FocusOn) then d.focusUID = ent.SPeditor_FocusOn.SPeditor_UID end
	-- a bone that aims at the target (P1): its name, and the target bone stays in aimBone
	local aim = ent.SPeditor_Aim
	if aim and IsValid(aim.target) and aim.srcBone then d.aimSrc = ent:GetBoneName(aim.srcBone) end
	-- persistent IK target (P1): the object a hand/foot follows, by UID and the end bone's name
	local ik = ent.SPeditor_IK
	if ik and IsValid(ik.target) then
		d.ikUID = ik.target.SPeditor_UID
		d.ikBone = ent:GetBoneName(ik.bone)
	end
	d.name   = ent.SPeditor_Name
	d.pac    = S.PACSave and S.PACSave(ent) or nil      -- PAC3 outfits (sv_pac.lua)
	d.hidden = ent:GetNW2Bool("SPeditor_Hidden", false)
	d.locked = ent:GetNW2Bool("SPeditor_Locked", false)
	return d
end

-- Duplicator modifiers of other tools (TF2 paint and crit glow, proxy colours…): saved with
-- the object and applied again when it is restored. The ones the editor keeps itself
-- (colour, material, bones) are left out, the editor's look would be overwritten by them.
local OWN_MODIFIERS = { colour = true, material = true, mass = true, physprops = true, gravity = true,
	bonemanipulate = true, submaterials = true }

local function plainData(v, depth)
	local t = type(v)
	if t == "number" or t == "string" or t == "boolean" or isvector(v) or isangle(v) then return true end
	if t ~= "table" or depth > 4 then return false end
	local n = 0
	for k, x in pairs(v) do
		n = n + 1
		if n > 64 or (type(k) ~= "string" and type(k) ~= "number") or not plainData(x, depth + 1) then return false end
	end
	return true
end

local function captureModifiers(ent)
	local out
	for k, v in pairs(istable(ent.EntityMods) and ent.EntityMods or {}) do
		if isstring(k) and not OWN_MODIFIERS[string.lower(k)] and plainData(v, 0) then
			out = out or {}
			out[k] = table.Copy(v)
		end
	end
	return out
end

function S.RestoreModifiers(ply, ent, mods)
	if not istable(mods) or not IsValid(ent) then return end
	for k, v in pairs(mods) do
		local fn = isstring(k) and not OWN_MODIFIERS[string.lower(k)] and duplicator.EntityModifiers[k]
		if fn and istable(v) then
			ent.EntityMods = ent.EntityMods or {}
			ent.EntityMods[k] = v
			ProtectedCall(function() fn(ply, ent, v) end)
		end
	end
end

local function serializeBase(ent)
	if S.IsLight(ent) then
		local d = S.LightData(ent)
		d.kind = "light"
		d.pos  = SPeditor.VecToTable(d.pos)
		d.ang  = SPeditor.AngToTable(d.ang)
		return withMeta(ent, d)
	end
	if S.IsCamera(ent) then
		local d = S.CameraData(ent)
		d.kind = "camera"
		d.pos  = SPeditor.VecToTable(d.pos)
		d.ang  = SPeditor.AngToTable(d.ang)
		return withMeta(ent, d)
	end
	if S.IsEffect(ent) then
		local d = S.EffectData(ent)
		d.kind = "effect"
		d.fxname = d.name          -- "name" is the object's name in the list (withMeta)
		d.pos  = SPeditor.VecToTable(d.pos)
		d.ang  = SPeditor.AngToTable(d.ang)
		return withMeta(ent, d)
	end
	local pos, ang = S.GetTransform(ent)
	local skin, groups = S.CaptureAppearance(ent)
	return withMeta(ent, {
			kind       = "prop",
			model      = ent:GetModel(),
			pos        = SPeditor.VecToTable(pos),
			ang        = SPeditor.AngToTable(ang),
			skin       = skin,
			bodygroups = groups,
			scale      = ent.SPeditor_Scale,
			look       = S.CaptureLook(ent),
			pose       = S.CapturePose(ent),
			dupemods   = captureModifiers(ent),
	})
end

-- An object as a scene item. Objects of other addons taken from the map (sv_adopt.lua)
-- keep their own data through the duplicator; models put on with bonemerge tools
-- come as "extras" of the object they are parented to.
function S.Serialize(ent)
	local it
	if S.IsForeign and S.IsForeign(ent) then
		local pos, ang = S.GetTransform(ent)
		it = withMeta(ent, S.SerializeForeign(ent))
		it.pos = SPeditor.VecToTable(pos)
		it.ang = SPeditor.AngToTable(ang)
	else
		it = serializeBase(ent)
	end
	if it and S.CaptureExtras and not S.IsAux(ent) then it.extras = S.CaptureExtras(ent) end
	return it
end

-- A ragdoll is spawned without rotation, then the appearance and the local
-- pose are applied, and only then the whole ragdoll is moved to the saved root transform
-- (see S.SpawnWithState in sv_speditor.lua).
function S.RestoreItem(ply, it)
	if type(it) ~= "table" then return nil end
	local pos = SPeditor.TableToVec(it.pos)
	local ang = SPeditor.TableToAng(it.ang)
	if not pos or not ang or not SPeditor.ValidVec(pos) or not SPeditor.ValidAng(ang) then
		return nil
	end

	local ent
	if it.kind == "light" then
		local d = {
			ltype = it.ltype, pos = pos, ang = ang, col = it.col,
			radius = it.radius, brightness = it.brightness,
			fov = it.fov, enabled = it.enabled,
			shadows = it.shadows, ortho = it.ortho, tex = it.tex,
		}
		-- extended settings (scenes of old versions lack them — the defaults stay)
		for _, f in ipairs(SPeditor.LightFields) do d[f.key] = it[f.key] end
		ent = S.SpawnLight(ply, d)
	elseif it.kind == "camera" then
		local d = { pos = pos, ang = ang, fov = it.fov, fx = it.fx, nomodel = it.nomodel }
		-- shake and smoothness (scenes of old versions lack them — the defaults stay)
		for _, f in ipairs(SPeditor.CameraFields) do d[f.key] = it[f.key] end
		ent = S.SpawnCamera(ply, d)
	elseif it.kind == "effect" then
		local d = { pos = pos, ang = ang, src = it.src, name = it.fxname, file = it.file, att = it.att, on = it.on }
		for _, f in ipairs(SPeditor.EffectFields) do d[f.key] = it[f.key] end
		ent = S.SpawnEffect(ply, d)
	elseif it.kind == "foreign" then
		ent = S.RestoreForeign and S.RestoreForeign(ply, it, pos, ang)
	elseif type(it.model) == "string" then
		ent = S.SpawnWithState(ply, it.model, pos, ang, it.skin, it.bodygroups, it.pose, tonumber(it.scale), it.look)
	end

	if ent then
		if type(it.name) == "string" and it.name ~= "" then
			ent.SPeditor_Name = it.name
			ent:SetNW2String("SPeditor_Name", it.name)
		end
		S.SetFlags(ent, it.hidden, it.locked)
		if it.pac and S.PACRestore then S.PACRestore(ent, it.pac) end
		if it.kind == "prop" then S.RestoreModifiers(ply, ent, it.dupemods) end
		-- bonemerged models of other tools come back onto their object
		if type(it.extras) == "table" and S.RestoreExtras then S.RestoreExtras(ply, ent, it.extras, it.extrasOff) end
	end

	-- a restored object keeps its former UID (the undo/redo history needs it)
	local uid = tonumber(it.uid)
	if ent and uid then
		S.SetUID(ent, uid)
		S.NextUID[ply] = math.max(S.NextUID[ply] or 0, uid)
		-- undo of deletion: bring the attachment back if the parent is still there
		local parent = tonumber(it.attachUID) and S.FindUID(ply, tonumber(it.attachUID))
		if parent then S.AttachByName(ent, parent, it.attachBone, it.attachWear, it.attachMode, it.attachOff) end
		local target = tonumber(it.aimUID) and S.FindUID(ply, tonumber(it.aimUID))
		if target then S.AimByName(ent, target, it.aimBone, it.aimSrc, it.aimWeight) end
		local focus = tonumber(it.focusUID) and S.FindUID(ply, tonumber(it.focusUID))
		if focus then S.SetFocusOn(ent, focus) end
		local ikTarget = tonumber(it.ikUID) and S.FindUID(ply, tonumber(it.ikUID))
		if ikTarget and isstring(it.ikBone) then
			local bone = ent:LookupBone(it.ikBone) or -1
			if bone >= 0 then S.SetIKTarget(ent, bone, ikTarget) end
		end
		-- an object deleted after its parent was deleted: keep the lost parent link for later
		if type(it.attachLost) == "table" and tonumber(it.attachLost.parentUID) then
			local l = it.attachLost
			ent.SPeditor_AttachLost = {
				parentUID = tonumber(l.parentUID), code = l.code,
				lpos = SPeditor.TableToVec(l.lpos), lang = SPeditor.TableToAng(l.lang),
				woff = SPeditor.TableToVec(l.woff),
			}
		end
		-- undo of deleting a parent: put its waiting children back
		if S.ReattachLost then
			S.ReattachLost(ply, ent)
			local lostNow = ent.SPeditor_AttachLost
			if lostNow then
				local p = S.FindUID(ply, lostNow.parentUID)
				if p then S.ReattachLost(ply, p) end
			end
		end
	end
	return ent
end

function S.AimByName(ent, target, boneName, srcName, weight)
	local bone = -1
	if type(boneName) == "string" and boneName ~= "" then bone = target:LookupBone(boneName) or -1 end
	local src = -1
	if type(srcName) == "string" and srcName ~= "" then src = ent:LookupBone(srcName) or -1 end
	return S.SetAim(ent, target, bone, weight, src)
end

-- off: six numbers, the offset from a bone the client draws (withMeta; b0.2.6)
function S.AttachByName(ent, parent, boneName, wear, mode, off)
	if wear == true then return S.Attach(ent, parent, S.WEAR) end
	local bone = -1
	if type(boneName) == "string" and boneName ~= "" then bone = parent:LookupBone(boneName) or -1 end
	if mode ~= "point" and mode ~= "orient" and mode ~= "rot" then mode = nil end
	local o = nil
	if istable(off) and #off == 6 then o = { p = Vector(off[1], off[2], off[3]), a = Angle(off[4], off[5], off[6]) } end
	return S.Attach(ent, parent, S.AttachCode(bone, mode), o)
end

---------------------------------------------------------------------
-- Autosaves: autosave is the newest, autosave_2 … autosave_N — the earlier ones.
-- There used to be one file, and a broken scene overwrote the good one within minutes.
---------------------------------------------------------------------
local AUTOSAVE = "autosave"

local function rotateAutosaves(ply)
	local keep = math.max(Cfg.AutosaveKeep or 5, 1)
	local function path(i) return scenePath(ply, i == 1 and AUTOSAVE or (AUTOSAVE .. "_" .. i)) end
	if file.Exists(path(keep), "DATA") then file.Delete(path(keep)) end
	for i = keep - 1, 1, -1 do
		if file.Exists(path(i), "DATA") then file.Rename(path(i), path(i + 1)) end
	end
end

---------------------------------------------------------------------
-- Example scenes that come with the addon (data_static/speditor/examples/<name>.json).
-- They are listed after the player's own scenes and loaded by the same name; a scene the
-- player saved under that name takes its place, and the example itself cannot be changed
-- or deleted.
---------------------------------------------------------------------
local EXAMPLE_DIR = "data_static/speditor/examples"

local function examplePath(name)
	local path = EXAMPLE_DIR .. "/" .. name .. ".json"
	return file.Exists(path, "GAME") and path or nil
end

---------------------------------------------------------------------
-- Scene list
---------------------------------------------------------------------
function S.SendSceneList(ply)
	local names, seen = {}, {}
	for _, f in ipairs(file.Find(sceneDir(ply) .. "/*.json", "DATA", "datedesc") or {}) do
		local name = string.StripExtension(f)
		names[#names + 1] = name
		seen[name] = true
	end
	for _, f in ipairs(file.Find(EXAMPLE_DIR .. "/*.json", "GAME") or {}) do
		local name = string.StripExtension(f)
		if not seen[name] and SPeditor.SafeName(name) == name then names[#names + 1] = name end
	end
	local count = math.min(#names, 200)
	net.Start(Net.SceneListData)
	net.WriteUInt(count, 8)
	for i = 1, count do
		net.WriteString(names[i])
	end
	net.Send(ply)
end

---------------------------------------------------------------------
-- Receivers
---------------------------------------------------------------------
S.Receive("SceneList", function(ply)
	S.SendSceneList(ply)
end)

-- Build the scene data (a table like a scene file) for a player: the objects and the data of
-- the components (SAeditor: keys, sounds, cuts, tracks, ...). Used by the scene file writer and
-- by the save-game hook (sv_save.lua), so both save the same thing.
function S.BuildSceneData(ply, meta)
	local items, indexOf = {}, {}
	local list = S.List(ply)
	for i, ent in ipairs(list) do indexOf[ent] = i end
	for i, ent in ipairs(list) do
		local it = S.Serialize(ent)
		-- in a scene file the parent is given by the object's number in the list (a UID does not live between sessions)
		local a = ent.SPeditor_Attach
		it.attachUID = nil
		it.attachTo = a and IsValid(a.parent) and indexOf[a.parent] or nil
		local aim = ent.SPeditor_Aim
		it.aimUID = nil
		it.aimTo = aim and IsValid(aim.target) and indexOf[aim.target] or nil
		local ik = ent.SPeditor_IK
		it.ikUID = nil
		it.ikTo = ik and IsValid(ik.target) and indexOf[ik.target] or nil
		it.focusUID = nil
		it.focusTo = IsValid(ent.SPeditor_FocusOn) and indexOf[ent.SPeditor_FocusOn] or nil
		-- the skeleton the scene was made with (a0.9): an addon that replaces the model (character
		-- packs, other ragdoll physics) gives it another number of bodies or bones, and the saved
		-- pose then tears the ragdoll apart — the load says which models are not the ones
		if not S.IsAux(ent) and ent:GetBoneCount() > 1 then
			it.boneN, it.physN = ent:GetBoneCount(), ent:GetPhysicsObjectCount()
		end
		-- an effect fired from another object's attachment (a0.9): that object by its number too
		if it.kind == "effect" and it.on then
			local on = S.FindUID(ply, it.on)
			it.on, it.fxOnTo = nil, on and indexOf[on] or nil
		end
		items[i] = it
	end
	-- the map is recorded so that loading on another map can warn:
	-- object coordinates would end up in random places there
	local data = { version = 2, name = "", map = game.GetMap(), meta = meta or "", items = items }
	-- component data (COMP:SceneData): it refers to objects by their number in the items list
	-- (the field is still called "mods": a0.6 and older read their SAeditor data from it)
	data.mods = SPeditor.Components.SaveScene(ply, { ents = list, indexOf = indexOf })
	return data
end

S.Receive("SceneSave", function(ply)
	local name = SPeditor.SafeName(net.ReadString())
	local meta = net.ReadString()
	if name == "" then
		S.Notice(ply, "#err_scene_name", 1)
		return
	end
	if #meta > Cfg.MaxMetaLen then meta = "" end
	local data = S.BuildSceneData(ply, meta)
	data.name = name
	ensureDir(sceneDir(ply))
	local auto = (name == AUTOSAVE)
	if auto then rotateAutosaves(ply) end
	file.Write(scenePath(ply, name), util.TableToJSON(data))
	if auto then
		S.Notice(ply, "#scene_autosaved|" .. #data.items, 3)
	else
		-- the folder is in the message: people kept asking where the scenes are on the disk
		S.Notice(ply, "#scene_saved|" .. name .. "|" .. #data.items .. "|garrysmod/data/" .. scenePath(ply, name), 2)
	end
	S.SendSceneList(ply)
end)

-- Spawn the objects of scene data (a scene file or the save-game snapshot) for the player and
-- load the components (SAeditor keys, sounds, ...). merge = true adds them to the current scene.
function S.LoadSceneData(ply, data, merge, opts)
	if type(data) ~= "table" or type(data.items) ~= "table" then
		S.Notice(ply, "#err_scene_damaged", 1)
		return false
	end
	opts = istable(opts) and opts or {}
	if not merge then S.CleanupPlayer(ply) end
	local ok, bad = 0, 0
	local spawned = {}
	for i, it in ipairs(data.items) do
		local success, res = pcall(S.RestoreItem, ply, it)
		if success and res then
			ok = ok + 1
			spawned[i] = res
		else
			bad = bad + 1
		end
	end
	-- attachments are restored once all objects have been created
	for i, it in ipairs(data.items) do
		local parent = type(it) == "table" and tonumber(it.attachTo) and spawned[tonumber(it.attachTo)]
		if spawned[i] and parent then S.AttachByName(spawned[i], parent, it.attachBone, it.attachWear, it.attachMode, it.attachOff) end
		local target = type(it) == "table" and tonumber(it.aimTo) and spawned[tonumber(it.aimTo)]
		if spawned[i] and target then S.AimByName(spawned[i], target, it.aimBone, it.aimSrc, it.aimWeight) end
		local focus = type(it) == "table" and tonumber(it.focusTo) and spawned[tonumber(it.focusTo)]
		if spawned[i] and focus then S.SetFocusOn(spawned[i], focus) end
		local ikTarget = type(it) == "table" and tonumber(it.ikTo) and spawned[tonumber(it.ikTo)]
		if spawned[i] and ikTarget and isstring(it.ikBone) then
			local bone = spawned[i]:LookupBone(it.ikBone) or -1
			if bone >= 0 then S.SetIKTarget(spawned[i], bone, ikTarget) end
		end
		local on = type(it) == "table" and tonumber(it.fxOnTo) and spawned[tonumber(it.fxOnTo)]
		if spawned[i] and on and on.SPeditor_UID and S.IsEffect(spawned[i]) then spawned[i]:SetNW2Int("SPeditor_FxOn", on.SPeditor_UID) end
	end
	-- models that are not the ones the scene was made with (replaced by an addon)
	local changed = {}
	for i, it in ipairs(data.items) do
		local e = spawned[i]
		if IsValid(e) and type(it) == "table" and tonumber(it.boneN) then
			if e:GetBoneCount() ~= tonumber(it.boneN) or (tonumber(it.physN) and e:GetPhysicsObjectCount() ~= tonumber(it.physN)) then
				local n = string.GetFileFromFilename(string.lower(e:GetModel() or "?"))
				if not table.HasValue(changed, n) then changed[#changed + 1] = n end
			end
		end
	end
	local indexOf = {}
	for i, ent in pairs(spawned) do indexOf[ent] = i end
	local ctx = { ents = spawned, indexOf = indexOf, merge = merge or nil }
	SPeditor.Components.LoadScene(ply, data.mods, ctx)
	if merge then
		-- the new objects, for the client's undo step and selection; ctx.mergeId — the animation's
		-- record of what it had before the merge (sv_saeditor.lua)
		local name = data.name or ""
		local list = {}
		for i = 1, #data.items do
			local e = spawned[i]
			if IsValid(e) and e.SPeditor_UID then list[#list + 1] = e end
		end
		net.Start(Net.SceneMerged)
		net.WriteString(name)
		net.WriteUInt(ctx.mergeId or 0, 16)
		net.WriteUInt(#list, 16)
		for _, e in ipairs(list) do
			net.WriteUInt(e:EntIndex(), 16)
			net.WriteUInt(e.SPeditor_UID, 32)
		end
		net.Send(ply)
		if bad > 0 then
			S.Notice(ply, "#scene_merged_skip|" .. name .. "|" .. ok .. "|" .. bad, 0)
		else
			S.Notice(ply, "#scene_merged|" .. name .. "|" .. ok, 2)
		end
	else
		net.Start(Net.SceneLoaded)
		net.WriteString(type(data.meta) == "string" and data.meta or "")
		net.Send(ply)
		if not opts.silent then
			if bad > 0 then
				S.Notice(ply, "#scene_loaded_skip|" .. ok .. "|" .. bad, 0)
			else
				S.Notice(ply, "#scene_loaded|" .. ok, 2)
			end
		end
	end
	if type(data.map) == "string" and data.map ~= "" and data.map ~= game.GetMap() then
		S.Notice(ply, "#scene_other_map|" .. data.map, 1)
	end
	if #changed > 0 then
		local list = table.concat(changed, ", ", 1, math.min(#changed, 4)) .. (#changed > 4 and ", …" or "")
		S.Notice(ply, "#scene_model_changed|" .. #changed .. "|" .. list, 1)
	end
	return true, ok, bad, spawned
end

-- Load a saved scene. merge = true: its objects are added to the current ones instead of
-- replacing them, and its animation joins the current one (SAeditor's merge, sv_saeditor.lua)
local function loadScene(ply, name, merge)
	local path = scenePath(ply, name)
	local raw
	if name ~= "" and file.Exists(path, "DATA") then
		raw = file.Read(path, "DATA")
	elseif name ~= "" and examplePath(name) then
		raw = file.Read(examplePath(name), "GAME")
	else
		S.Notice(ply, "#err_scene_missing", 1)
		return
	end
	local data = util.JSONToTable(raw or "")
	if type(data) ~= "table" or type(data.items) ~= "table" then
		S.Notice(ply, "#err_scene_damaged", 1)
		return
	end
	if data.name == nil or data.name == "" then data.name = name end
	S.LoadSceneData(ply, data, merge)
end

S.Receive("SceneLoad", function(ply)
	loadScene(ply, SPeditor.SafeName(net.ReadString()), false)
end)

-- Scene page → "Add to current scene"
S.Receive("SceneMerge", function(ply)
	loadScene(ply, SPeditor.SafeName(net.ReadString()), true)
end)

S.Receive("SceneDelete", function(ply)
	local name = SPeditor.SafeName(net.ReadString())
	local path = scenePath(ply, name)
	if name ~= "" and file.Exists(path, "DATA") then
		file.Delete(path)
		S.SendSceneList(ply)
		S.Notice(ply, "#scene_deleted|" .. name, 0)
	elseif name ~= "" and examplePath(name) then
		S.Notice(ply, "#scene_example", 0)
	end
end)
