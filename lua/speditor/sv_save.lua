-- Saving GM:FM scenes inside Garry's Mod save games (the singleplayer Save / Load system).
-- The engine restores the entities but their Link/owner tables, NW2 state and the animation
-- (SAeditor tracks, sounds, cuts, tracks) live in Lua tables that are not part of a map save.
-- A save hook writes the scene data of every owned entity (S.BuildSceneData, the same data a
-- scene file keeps) and the restore hook loads it back once the player is ready. Entities the
-- engine restored are recognised by their marker (S.OwnerKey) and replaced by the saved scene,
-- so the objects come back in the Animation Set Editor, with their keys and without duplicates.
local S = SPeditor.Server
local pending, restoreAt = nil, nil
local KEY = "GM:FM_SceneSave"

local function writeSave(save)
	local players = {}
	for ply, list in pairs(S.Owned) do
		if IsValid(ply) and istable(list) then
			local data = S.BuildSceneData(ply, "")
			if istable(data) and istable(data.items) and #data.items > 0 then
				players[S.OwnerKey(ply)] = { active = S.Active[ply] and true or false, data = data }
			end
		end
	end
	saverestore.WriteTable({ version = 1, players = players }, save)
end

local function readRestore(restore)
	local ok, t = pcall(saverestore.ReadTable, restore)
	pending = (ok and istable(t)) and t or nil
	restoreAt = nil
end

if saverestore and saverestore.AddSaveHook then
	saverestore.AddSaveHook(KEY, writeSave)
	saverestore.AddRestoreHook(KEY, readRestore)
end

local function removeRestoredCopies(ply, key)
	local owner = ply
	for _, e in ipairs(ents.GetAll()) do
		if IsValid(e) then
			local mine = e.SPeditor_SaveOwner == key
			if not mine and e.SPeditor_UID ~= nil and e.SPeditor_SaveOwner == nil and e.SPeditor_Owner == owner then mine = true end
			if mine then
				if S.RemoveExtras then S.RemoveExtras(e) end
				e:Remove()
			end
		end
	end
end

local function applyPending(ply, t)
	local key = S.OwnerKey(ply)
	local players = istable(t) and t.players
	local entry = istable(players) and (players[key] or players["local"]) or nil
	if not istable(entry) or not istable(entry.data) then return end
	removeRestoredCopies(ply, key)
	S.Owned[ply] = {}
	S.Graveyard[ply] = nil
	S.NextUID[ply] = nil
	S.Active[ply] = nil
	local ok, count = S.LoadSceneData(ply, entry.data, false, { silent = true, fromSave = true })
	if ok then
		S.SetActive(ply, entry.active and true or false)
		S.Notice(ply, "#save_restored|" .. (#entry.data.items or 0), 2)
	end
end

-- The engine calls the restore hook while loading; wait until the player exists and the
-- entities have settled, then put the saved scene back.
SPeditor.Hook("Think", "SPeditor.SaveRestore", function()
	if not pending then return end
	local ply = IsValid(Entity(1)) and Entity(1) or (player.GetHumans and player.GetHumans()[1])
	if not IsValid(ply) then return end
	if not restoreAt then
		restoreAt = RealTime() + 0.25
		return
	end
	if RealTime() < restoreAt then return end
	local t = pending
	pending, restoreAt = nil, nil
	local ok, err = pcall(applyPending, ply, t)
	if not ok then SPeditor.LogError("save restore: " .. tostring(err)) end
end)

SPeditor.Hook("ShutDown", "SPeditor.SaveRestore", function()
	pending, restoreAt = nil, nil
end)
