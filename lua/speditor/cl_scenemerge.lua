--[[
 Add a saved scene to the current one: Scene page → "Add to current scene" (or the right
click on a scene in the list). Loading replaces the scene; this keeps it and adds the objects of
the other one, where they were saved, with their attachments and their animation (keys, sounds,
bookmarks, tracks). The camera cuts and the FX clips of the timeline, the frame rate, the work
camera and the environment stay the current scene's (sv_persistence.lua, sv_saeditor.lua).

The added objects come selected, to be moved together where they should stand. The whole merge
is one undo step: Ctrl+Z removes them and puts the sounds, bookmarks and the rest back as they were.

  C.SceneMerge(name)        ask the server to add the scene
  C.AskSceneMerge(name)     the same after a question
  hook SPeditor_SceneMerged(name, uids)
]]
local C   = SPeditor.Client
local L   = SPeditor.L
local Net = SPeditor.Net

local function addStrings(code, t)
	SPeditor.Lang[code] = SPeditor.Lang[code] or {}
	for k, v in pairs(t) do SPeditor.Lang[code][k] = v end
end
addStrings("en", {
	merge_scene = "Add to current",
	merge_scene_tip = "Add the objects and the animation of the selected scene to the current one",
	merge_confirm = "Add scene '%s' to the current scene?\n\nIts objects come where they were saved, with their animation. The camera cuts, the FX clips of the timeline and the frame rate stay the current scene's.",
	scene_merged = "Scene %s added: %s objects",
	scene_merged_skip = "Scene %s added: %s objects, skipped %s",
	hist_merge_scene = "add scene",
})
addStrings("ru", {
	merge_scene = "Добавить к текущей",
	merge_scene_tip = "Добавить объекты и анимацию выбранной сцены к текущей сцене",
	merge_confirm = "Добавить сцену '%s' к текущей?\n\nЕё объекты встанут туда, где были сохранены, вместе с анимацией. Склейки камер, FX-клипы таймлайна и частота кадров останутся от текущей сцены.",
	scene_merged = "Сцена %s добавлена, объектов: %s",
	scene_merged_skip = "Сцена %s добавлена, объектов: %s, пропущено: %s",
	hist_merge_scene = "добавление сцены",
})

function C.SceneMerge(name)
	-- the last slider or bone edit is still in the throttle queue: the server takes it first
	C.FlushQueue()
	net.Start(Net.SceneMerge)
	net.WriteString(name)
	net.SendToServer()
end

function C.AskSceneMerge(name)
	Derma_Query(string.format(L("merge_confirm"), name), "GM:FM",
		L("merge_scene"), function() C.SceneMerge(name) end, L("cancel"), function() end)
end

net.Receive(Net.SceneMerged, function()
	local name = net.ReadString()
	local id = net.ReadUInt(16)
	local n = net.ReadUInt(16)
	local idx, uids = {}, {}
	for i = 1, n do
		idx[i] = net.ReadUInt(16)
		uids[i] = net.ReadUInt(32)
	end
	-- the animation's own part of the step: its sounds, bookmarks, tracks… as before / after
	local function step(redo)
		local comp = id ~= 0 and SPeditor.Component and SPeditor.Component("saeditor")
		if not comp then return end
		comp:NetStart("MergeStep")
		net.WriteUInt(id, 16)
		net.WriteBool(redo)
		net.SendToServer()
	end
	if n > 0 or id ~= 0 then
		C.PushHistory("merge scene",
			function()
				for _, uid in ipairs(uids) do C.SendObjRemove(uid) end
				step(false)
			end,
			function()
				for _, uid in ipairs(uids) do C.SendObjRestore(uid) end
				step(true)
			end)
	end
	-- selected once the client has them all (cl_scene.lua), to be moved together
	if n > 0 then C.pendingMulti = { idx = idx, untilT = RealTime() + 3 } end
	hook.Run("SPeditor_SceneMerged", name, uids)
end)
