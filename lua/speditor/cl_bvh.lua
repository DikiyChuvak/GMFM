--[[
GM:FM — BVH motion import (r1.0, Phase 2).

A BVH file (data/speditor/mocap/*.bvh) is read locally, its joint hierarchy and the
motion channels are converted into an SMH save in data/smh/, and then the existing
SMH import writes the keys onto the selected object. GMod Lua has no FBX/BVH API, but
the editor's SMH bridge already knows how to put flexes, bones and places into keys.

Only the rotation and offset channels of the joints are used; a model's bones are
matched by name (with the ValveBiped and Mixamo prefixes removed) and by the part the
name means (thigh/leg, forearm/elbow), or by a map kept for a foreign skeleton
(the Bones… window, data/speditor/bvhmaps/).
]]
SPeditor = SPeditor or {}
SPeditor.UI = SPeditor.UI or {}
local UI, C = SPeditor.UI, SPeditor.Client
local L = SPeditor.L

local function trim(s) return string.match(s or "", "^%s*(.-)%s*$") end

local function parseBVH(text)
	if not isstring(text) then return nil, "no text" end
	local lines, inMotion = {}, false
	for line in text:gmatch("[^\r\n]+") do
		line = trim(line)
		if line ~= "" then
			if line == "MOTION" then inMotion = true end
			lines[#lines + 1] = { text = line, motion = inMotion }
		end
	end
	local joints, stack = {}, {}
	local cur
	for _, ln in ipairs(lines) do
		if ln.motion then break end
		local w = {}
		for word in ln.text:gmatch("%S+") do w[#w + 1] = word end
		if w[1] == "ROOT" or w[1] == "JOINT" then
			-- a joint name may contain spaces ("Bip01 Pelvis"), and the opening brace follows it
			local name = trim((ln.text:match("^%S+%s+(.-)%s*{%s*$") or ln.text:match("^%S+%s+(.+)$") or w[2] or ""))
			cur = { name = name, parent = #stack > 0 and stack[#stack] or nil, offset = Vector(0, 0, 0), channels = {} }
			joints[#joints + 1] = cur
			stack[#stack + 1] = cur
		elseif w[1] == "End" then
			-- the end site has no keys of its own, and its OFFSET must not be taken for the
			-- joint it hangs from; the sentinel is popped by its closing brace
			stack[#stack + 1] = false
			cur = nil
		elseif w[1] == "{" then
			-- opened
		elseif w[1] == "}" then
			-- close a joint -> its parent; close an End Site -> the joint it belonged to
			table.remove(stack)
			cur = stack[#stack]
		elseif w[1] == "OFFSET" and cur then
			cur.offset = Vector(tonumber(w[2]) or 0, tonumber(w[3]) or 0, tonumber(w[4]) or 0)
		elseif w[1] == "CHANNELS" and cur then
			for i = 3, #w do cur.channels[#cur.channels + 1] = w[i] end
		end
	end
	local frames, frameTime = {}, 1 / 24
	for _, ln in ipairs(lines) do
		local w = {}
		for word in ln.text:gmatch("%S+") do w[#w + 1] = word end
		if w[1] == "Frame" and w[2] == "Time:" then
			frameTime = tonumber(w[3]) or frameTime
		elseif ln.motion and w[1] ~= "MOTION" and w[1] ~= "Frames:" then
			local vals = {}
			for v in ln.text:gmatch("%S+") do vals[#vals + 1] = tonumber(v) or 0 end
			if #vals > 0 then frames[#frames + 1] = vals end
		end
	end
	if #joints == 0 or #frames == 0 then return nil, "empty BVH" end
	return { joints = joints, frames = frames, frameTime = math.max(frameTime, 1 / 240) }
end

local function norm(name)
	name = string.lower(name or "")
	name = string.gsub(name, "^valvebiped%.bip01_", "")
	name = string.gsub(name, "[%.%s_%-:]", "")
	return name
end

-- The parts of a skeleton, by the words mocap files use for them: Mixamo's LeftUpLeg, a BVH's
-- LeftLeg, ValveBiped's Bip01 L Thigh. The first word found wins, so the longer names come first.
-- A bare "arm" or "leg" is ambiguous (an upper arm and a forearm, a thigh and a calf): both are
-- offered and the free bone decides.
local PARTS = {
	{ "pelvis", "pelvis" }, { "hips", "pelvis" }, { "hip", "pelvis" }, { "root", "pelvis" },
	{ "spine", "spine" }, { "chest", "spine" }, { "torso", "spine" }, { "abdomen", "spine" },
	{ "neck", "neck" }, { "head", "head" },
	{ "clavicle", "clavicle" }, { "shoulder", "clavicle" },
	{ "upperarm", "upperarm" }, { "humerus", "upperarm" },
	{ "forearm", "forearm" }, { "lowerarm", "forearm" }, { "elbow", "forearm" },
	{ "arm", { "upperarm", "forearm" } },
	{ "thumb", "thumb" }, { "finger", "finger" }, { "index", "finger" }, { "middle", "finger" },
	{ "ring", "finger" }, { "pinky", "finger" },
	{ "hand", "hand" }, { "wrist", "hand" },
	{ "thigh", "thigh" }, { "upleg", "thigh" }, { "femur", "thigh" },
	{ "calf", "calf" }, { "shin", "calf" }, { "lowleg", "calf" }, { "lowerleg", "calf" }, { "knee", "calf" },
	{ "leg", { "thigh", "calf" } },
	{ "foot", "foot" }, { "ankle", "foot" },
	{ "toe", "toe" }, { "ball", "toe" },
}

local function partsOf(name)
	local s = string.lower(name or "")
	-- the prefixes mocap files and ValveBiped put in front (Mixamo: "mixamorig:LeftUpLeg")
	s = string.gsub(s, "^mixamorig", "")
	s = string.gsub(s, "^valvebiped%.bip0?1", "")
	s = string.gsub(s, "^valvebiped%.", "")
	s = string.gsub(s, "^bip0?1", "")
	s = string.gsub(s, "^bip", "")
	s = string.gsub(s, "^[%._%-%s:]+", "")
	-- the side is a word (LeftUpLeg, RightArm) or one letter before a separator (L_Thigh, R Calf);
	-- without a separator "leg" and "ring" would lose their first letter to it
	local side, rest = "", s
	if string.sub(s, 1, 4) == "left" then side, rest = "l", string.sub(s, 5)
	elseif string.sub(s, 1, 5) == "right" then side, rest = "r", string.sub(s, 6)
	elseif string.match(string.sub(s, 1, 2), "^[lr][%._%-%s]") then side, rest = string.sub(s, 1, 1), string.sub(s, 3) end
	rest = string.gsub(rest, "[%._%-%s:]", "")
	if rest == "" then return nil end
	for _, p in ipairs(PARTS) do
		if string.find(rest, p[1], 1, true) then
			return type(p[2]) == "table" and p[2] or { p[2] }, side, rest
		end
	end
end

-- how well a BVH joint name fits a bone: the same part (thigh/leg, forearm/elbow), the same
-- side, and the same number (spine 1 — spine 1)
local function boneScore(joint, bone)
	local jn, bn = norm(joint), norm(bone)
	if jn == "" or bn == "" then return 0 end
	if jn == bn then return 10000 end
	local jp, js, jb = partsOf(joint)
	local bp, bs, bb = partsOf(bone)
	if not jp or not bp then return 0 end
	local ji = tonumber(string.match(jb, "(%d+)$")) or 0
	local bi = tonumber(string.match(bb, "(%d+)$")) or 0
	local best = 0
	for _, a in ipairs(jp) do
		for _, b in ipairs(bp) do
			if a == b then
				local score = 100
				if js ~= "" and bs ~= "" then
					if js ~= bs then score = 0
					else score = score + 50 end
				elseif js ~= "" or bs ~= "" then
					score = score + 5       -- only one name says the side: possible, but weaker
				else
					score = score + 20
				end
				if score > 0 then
					if ji == bi then score = score + 10
					else score = score - math.min(math.abs(ji - bi) * 3, 20) end
					if score > best then best = score end
				end
			end
		end
	end
	return best
end

-- [joint name] = bone index, each bone used once
function UI.BVHAutoMap(bvh, ent)
	local out, used = {}, {}
	local bones = ent:GetBoneCount()
	for _, j in ipairs(bvh.joints) do
		local best, bestScore = nil, 0
		for i = 0, bones - 1 do
			if not used[i] then
				local sc = boneScore(j.name, ent:GetBoneName(i))
				if sc > bestScore then best, bestScore = i, sc end
			end
		end
		if best and bestScore >= 100 then out[j.name] = best; used[best] = true end
	end
	return out
end

-- Exact ValveBiped names for the standard BVH/Mixamo joints: the part matcher can pick a
-- helper bone (Elbow, Ulna, Bicep) or the wrong side; the main skeleton is better by name.
-- The ValveBiped bind of the standard player skeleton (world at the origin, angle 0).
-- Reading GetBoneMatrix from a prop_dynamic gives the idle pose, not the bind; the
-- retarget must use this reference. Names, so male_05 and custom ValveBiped models work.
local VB_BIND = {
	["ValveBiped.Bip01_Pelvis"] = { p = { 0.531266, -0.002346, 38.566914 }, a = { 0.000000, 89.999992, 89.999977 } },
	["ValveBiped.Bip01_Spine"] = { p = { -2.450633, -0.002346, 41.912045 }, a = { -85.056213, 179.999588, 90.000229 } },
	["ValveBiped.Bip01_Spine1"] = { p = { -2.796670, -0.002343, 45.912476 }, a = { -83.381142, 179.999680, 90.000175 } },
	["ValveBiped.Bip01_Spine2"] = { p = { -3.202434, -0.002341, 49.409309 }, a = { -89.129463, 179.997818, 90.001343 } },
	["ValveBiped.Bip01_Spine4"] = { p = { -3.338275, -0.002336, 58.349281 }, a = { -79.749695, 0.000157, -90.000107 } },
	["ValveBiped.Bip01_Neck1"] = { p = { -2.749912, -0.002334, 61.602871 }, a = { -56.803417, 0.000027, 89.999817 } },
	["ValveBiped.Bip01_Head1"] = { p = { -0.782049, -0.002333, 64.610474 }, a = { -80.098686, 0.000164, 89.999748 } },
	["ValveBiped.forward"] = { p = { 2.517171, -0.002341, 66.064835 }, a = { -4.098689, -0.000151, -0.000044 } },
	["ValveBiped.Bip01_R_Clavicle"] = { p = { -1.994422, -1.939996, 60.175385 }, a = { 16.284851, -89.669662, 85.581627 } },
	["ValveBiped.Bip01_R_UpperArm"] = { p = { -1.961061, -7.726189, 58.485020 }, a = { 49.712673, -94.167244, 176.818436 } },
	["ValveBiped.Bip01_R_Forearm"] = { p = { -2.510480, -15.266850, 49.565807 }, a = { 49.781456, -88.813942, -179.094650 } },
	["ValveBiped.Bip01_R_Hand"] = { p = { -2.357022, -22.679043, 40.798534 }, a = { 43.650902, -92.426750, 88.472130 } },
	["ValveBiped.Anim_Attachment_RH"] = { p = { -2.434596, -23.431126, 37.712723 }, a = { 46.327789, 89.786140, -178.399017 } },
	["ValveBiped.Bip01_L_Clavicle"] = { p = { -1.994419, 1.935325, 60.175381 }, a = { 16.284901, 89.669785, 90.302895 } },
	["ValveBiped.Bip01_L_UpperArm"] = { p = { -1.961072, 7.721516, 58.485008 }, a = { 49.712646, 94.167694, 3.181997 } },
	["ValveBiped.Bip01_L_Forearm"] = { p = { -2.510549, 15.262175, 49.565800 }, a = { 49.781437, 88.814392, -0.904885 } },
	["ValveBiped.Bip01_L_Hand"] = { p = { -2.357150, 22.674332, 40.798527 }, a = { 43.651066, 92.427147, 92.001015 } },
	["ValveBiped.Anim_Attachment_LH"] = { p = { -2.448863, 23.426104, 37.713028 }, a = { -46.312325, 89.529472, -177.903763 } },
	["ValveBiped.Bip01_R_Thigh"] = { p = { 0.531266, -3.892792, 38.566914 }, a = { 87.174980, -173.925751, 96.081642 } },
	["ValveBiped.Bip01_R_Calf"] = { p = { -0.343459, -3.985875, 20.740440 }, a = { 84.888397, -176.653534, 93.359848 } },
	["ValveBiped.Bip01_R_Foot"] = { p = { -1.813280, -4.071821, 4.280920 }, a = { 33.499229, -3.000673, -89.694641 } },
	["ValveBiped.Bip01_R_Toe0"] = { p = { 3.915578, -4.372125, 0.483976 }, a = { 0.016746, -3.000171, -94.405426 } },
	["ValveBiped.Bip01_L_Thigh"] = { p = { 0.531267, 3.888100, 38.566914 }, a = { 87.174927, 173.925491, 83.918076 } },
	["ValveBiped.Bip01_L_Calf"] = { p = { -0.343472, 3.981190, 20.740433 }, a = { 84.887756, 176.653732, 86.640366 } },
	["ValveBiped.Bip01_L_Foot"] = { p = { -1.813476, 4.067141, 4.280920 }, a = { 33.499954, 3.000678, -89.692581 } },
	["ValveBiped.Bip01_L_Toe0"] = { p = { 3.915334, 4.367443, 0.483904 }, a = { 0.017468, 3.000166, -90.161804 } },
	["ValveBiped.Bip01_L_Finger2"] = { p = { -2.048933, 25.458216, 38.077366 }, a = { 77.066681, 103.030037, 106.928413 } },
	["ValveBiped.Bip01_L_Finger21"] = { p = { -2.135706, 25.833178, 36.401409 }, a = { 80.491402, -118.537598, -115.302483 } },
	["ValveBiped.Bip01_L_Finger22"] = { p = { -2.231134, 25.657696, 35.208851 }, a = { 68.586243, -104.429977, -101.608383 } },
	["ValveBiped.Bip01_L_Finger1"] = { p = { -1.144803, 25.397293, 37.999352 }, a = { 74.111511, 87.184334, 106.989784 } },
	["ValveBiped.Bip01_L_Finger11"] = { p = { -1.121680, 25.867445, 36.345612 }, a = { 82.636917, -149.956146, -130.976364 } },
	["ValveBiped.Bip01_L_Finger12"] = { p = { -1.243675, 25.796885, 35.255020 }, a = { 69.829796, -122.934631, -104.526253 } },
	["ValveBiped.Bip01_L_Finger0"] = { p = { -1.063920, 23.042446, 39.956688 }, a = { 52.502548, 2.461780, -67.327843 } },
	["ValveBiped.Bip01_L_Finger01"] = { p = { 0.024563, 23.089243, 38.536709 }, a = { 64.383713, 13.194300, -58.174446 } },
	["ValveBiped.Bip01_L_Finger02"] = { p = { 0.532625, 23.208355, 37.448345 }, a = { 77.392792, 67.652969, -6.141796 } },
	["ValveBiped.Bip01_R_Finger2"] = { p = { -2.046648, -25.463099, 38.077503 }, a = { 77.066498, -103.029015, 73.466156 } },
	["ValveBiped.Bip01_R_Finger21"] = { p = { -2.133416, -25.838068, 36.401546 }, a = { 80.491684, 118.536438, -64.331367 } },
	["ValveBiped.Bip01_R_Finger22"] = { p = { -2.228837, -25.662588, 35.208984 }, a = { 68.586403, 104.430244, -78.032616 } },
	["ValveBiped.Bip01_R_Finger1"] = { p = { -1.146459, -25.402073, 37.999565 }, a = { 74.110970, -87.182487, 73.421410 } },
	["ValveBiped.Bip01_R_Finger11"] = { p = { -1.123320, -25.872238, 36.345829 }, a = { 82.637123, 149.959671, -48.637875 } },
	["ValveBiped.Bip01_R_Finger12"] = { p = { -1.245315, -25.801689, 35.255234 }, a = { 69.829895, 122.935104, -75.102150 } },
	["ValveBiped.Bip01_R_Finger0"] = { p = { -1.063415, -23.047132, 39.956696 }, a = { 52.502357, -2.461940, -112.398369 } },
	["ValveBiped.Bip01_R_Finger01"] = { p = { 0.025072, -23.093933, 38.536720 }, a = { 64.383034, -13.193994, -121.558388 } },
	["ValveBiped.Bip01_R_Finger02"] = { p = { 0.533147, -23.213045, 37.448360 }, a = { 77.392639, -67.648872, -173.604538 } },
}

local VALVE_BONES = {
	Hips = "ValveBiped.Bip01_Pelvis", Spine = "ValveBiped.Bip01_Spine",
	Spine1 = "ValveBiped.Bip01_Spine1", Spine2 = "ValveBiped.Bip01_Spine2",
	Neck = "ValveBiped.Bip01_Neck1", Head = "ValveBiped.Bip01_Head1",
	LeftShoulder = "ValveBiped.Bip01_L_Clavicle", LeftArm = "ValveBiped.Bip01_L_UpperArm",
	LeftForeArm = "ValveBiped.Bip01_L_Forearm", LeftHand = "ValveBiped.Bip01_L_Hand",
	RightShoulder = "ValveBiped.Bip01_R_Clavicle", RightArm = "ValveBiped.Bip01_R_UpperArm",
	RightForeArm = "ValveBiped.Bip01_R_Forearm", RightHand = "ValveBiped.Bip01_R_Hand",
	LeftUpLeg = "ValveBiped.Bip01_L_Thigh", LeftLeg = "ValveBiped.Bip01_L_Calf",
	LeftFoot = "ValveBiped.Bip01_L_Foot", LeftToeBase = "ValveBiped.Bip01_L_Toe0",
	RightUpLeg = "ValveBiped.Bip01_R_Thigh", RightLeg = "ValveBiped.Bip01_R_Calf",
	RightFoot = "ValveBiped.Bip01_R_Foot", RightToeBase = "ValveBiped.Bip01_R_Toe0",
	LeftHandThumb1 = "ValveBiped.Bip01_L_Finger0", LeftHandThumb2 = "ValveBiped.Bip01_L_Finger01", LeftHandThumb3 = "ValveBiped.Bip01_L_Finger02",
	LeftHandIndex1 = "ValveBiped.Bip01_L_Finger1", LeftHandIndex2 = "ValveBiped.Bip01_L_Finger11", LeftHandIndex3 = "ValveBiped.Bip01_L_Finger12",
	LeftHandMiddle1 = "ValveBiped.Bip01_L_Finger2", LeftHandMiddle2 = "ValveBiped.Bip01_L_Finger21", LeftHandMiddle3 = "ValveBiped.Bip01_L_Finger22",
	LeftHandRing1 = "ValveBiped.Bip01_L_Finger3", LeftHandRing2 = "ValveBiped.Bip01_L_Finger31", LeftHandRing3 = "ValveBiped.Bip01_L_Finger32",
	LeftHandPinky1 = "ValveBiped.Bip01_L_Finger4", LeftHandPinky2 = "ValveBiped.Bip01_L_Finger41", LeftHandPinky3 = "ValveBiped.Bip01_L_Finger42",
	RightHandThumb1 = "ValveBiped.Bip01_R_Finger0", RightHandThumb2 = "ValveBiped.Bip01_R_Finger01", RightHandThumb3 = "ValveBiped.Bip01_R_Finger02",
	RightHandIndex1 = "ValveBiped.Bip01_R_Finger1", RightHandIndex2 = "ValveBiped.Bip01_R_Finger11", RightHandIndex3 = "ValveBiped.Bip01_R_Finger12",
	RightHandMiddle1 = "ValveBiped.Bip01_R_Finger2", RightHandMiddle2 = "ValveBiped.Bip01_R_Finger21", RightHandMiddle3 = "ValveBiped.Bip01_R_Finger22",
	RightHandRing1 = "ValveBiped.Bip01_R_Finger3", RightHandRing2 = "ValveBiped.Bip01_R_Finger31", RightHandRing3 = "ValveBiped.Bip01_R_Finger32",
	RightHandPinky1 = "ValveBiped.Bip01_R_Finger4", RightHandPinky2 = "ValveBiped.Bip01_R_Finger41", RightHandPinky3 = "ValveBiped.Bip01_R_Finger42",
}

local function findBone(ent, name, map)
	if map and map[name] ~= nil then return map[name] end
	local vb = VALVE_BONES[name]
	if vb then
		for i = 0, ent:GetBoneCount() - 1 do
			if ent:GetBoneName(i) == vb then return i end
		end
	end
	local n = norm(name)
	if n == "" then return nil end
	local best, bestScore = nil, 0
	for i = 0, ent:GetBoneCount() - 1 do
		local sc = boneScore(name, ent:GetBoneName(i))
		if sc > bestScore then best, bestScore = i, sc end
	end
	if best and bestScore >= 100 then return best end
	return nil
end

-- A mapping kept per model (bone names, not indices: the model may get another skeleton)
local function mapPath(ent)
	local model = string.lower(ent:GetModel() or "model")
	model = string.gsub(model, "[^%w_%-%.]", "_")
	return "speditor/bvhmaps/" .. model .. ".json"
end

function UI.BVHLoadMap(ent)
	local raw = file.Read(mapPath(ent), "DATA")
	local t = raw and util.JSONToTable(raw)
	return istable(t) and t or {}
end

function UI.BVHSaveMap(ent, map)
	if not file.IsDir("speditor/bvhmaps", "DATA") then file.CreateDir("speditor/bvhmaps") end
	file.Write(mapPath(ent), util.TableToJSON(map))
end

local function resolveMap(ent, map)
	local out = {}
	for jname, v in pairs(map or {}) do
		if isstring(v) then
			for i = 0, ent:GetBoneCount() - 1 do
				if norm(ent:GetBoneName(i)) == norm(v) then out[jname] = i; break end
			end
		elseif isnumber(v) then
			out[jname] = v
		end
	end
	return out
end

-- The rest places of the joints: the offsets alone (the rotation channels are zero at rest).
local function restPositions(bvh)
	local pos = {}
	for _, j in ipairs(bvh.joints) do
		local o = j.offset
		if j.parent and pos[j.parent] then
			local pp = pos[j.parent]
			pos[j] = Vector(pp.x + o.x, pp.y + o.y, pp.z + o.z)
		else
			pos[j] = Vector(o.x, o.y, o.z)
		end
	end
	return pos
end

-- Which axis of the file is up: BVH files are Y-up as a rule (Mixamo, MotionBuilder), while
-- 3ds Max / Biped files and Source are Z-up. The head is on the spine either way, so its rest
-- place (or the first chain of the spine) says the axis; the arms in a T-pose would not.
local function upAxis(bvh)
	local rest = restPositions(bvh)
	local root = bvh.joints[1]
	if not root then return 3 end
	local head
	for _, j in ipairs(bvh.joints) do
		if string.find(string.lower(j.name or ""), "head", 1, true) then head = j break end
	end
	local v
	if head and rest[head] and rest[root] then
		v = rest[head] - rest[root]
	else
		local j, sum, step = root, Vector(0, 0, 0), 0
		while step < 8 do
			step = step + 1
			local nextJ
			for _, k in ipairs(bvh.joints) do if k.parent == j then nextJ = k break end end
			if not nextJ then break end
			local o = nextJ.offset
			sum = sum + Vector(o.x, o.y, o.z)
			j = nextJ
		end
		v = sum
	end
	local ax, ay, az = math.abs(v.x), math.abs(v.y), math.abs(v.z)
	if ax >= ay and ax >= az then return 1 end
	if ay >= az then return 2 end
	return 3
end

-- A cyclic permutation of the axes keeps the right hand: Y-up (x y z -> z x y), X-up
-- (x y z -> y z x), Z-up stays as it is. No mirror, or the model's left and right would swap.
local function axisMap(up)
	if up == 1 then return function(v) return Vector(v.y, v.z, v.x) end end
	if up == 2 then return function(v) return Vector(v.z, v.x, v.y) end end
	return function(v) return v end
end

-- The same permutation for a turn: the basis vectors go through it and the matrix gives the
-- angles back (a plain Angle(rx, ry, rz) would keep the file's axes).
-- The axes of the file to the game's: Y-up (x y z -> z x y), X-up (y z x), Z-up as is.
local AXIS_INDEX = { { 2, 3, 1 }, { 3, 1, 2 }, { 1, 2, 3 } }
-- A turn in the file's axes seen in the game's axes is P * R * P^-1 (both sides), not P * R:
-- mapping only the columns left a constant quarter-turn and laid the model on its side.
local function mapRot(m, up)
	local p = AXIS_INDEX[up]
	if not p then return m end
	local out = {}
	for i = 1, 3 do
		out[i] = {}
		for j = 1, 3 do out[i][j] = m[p[i]][p[j]] end
	end
	return out
end
local function matMul(a, b)
	local r = { {}, {}, {} }
	for i = 1, 3 do
		for j = 1, 3 do
			r[i][j] = a[i][1] * b[1][j] + a[i][2] * b[2][j] + a[i][3] * b[3][j]
		end
	end
	return r
end
local function matVec(m, v)
	return Vector(
		m[1][1] * v.x + m[1][2] * v.y + m[1][3] * v.z,
		m[2][1] * v.x + m[2][2] * v.y + m[2][3] * v.z,
		m[3][1] * v.x + m[3][2] * v.y + m[3][3] * v.z)
end
local function rotMatrix(axis, deg)
	local a = math.rad(deg)
	local c, s = math.cos(a), math.sin(a)
	if axis == "X" then return { { 1, 0, 0 }, { 0, c, -s }, { 0, s, c } } end
	if axis == "Y" then return { { c, 0, s }, { 0, 1, 0 }, { -s, 0, c } } end
	return { { c, -s, 0 }, { s, c, 0 }, { 0, 0, 1 } }
end
local function matColumn(m, c)
	return Vector(m[1][c], m[2][c], m[3][c])
end
local function matAngle(m)
	-- GMod's right is the negated second column of the right-handed basis
	local f, u = matColumn(m, 1), matColumn(m, 3)
	local r = matColumn(m, 2)
	r = Vector(-r.x, -r.y, -r.z)
	local gm = Matrix()
	gm:SetForward(f)
	gm:SetRight(r)
	gm:SetUp(u)
	return gm:GetAngles()
end

-- shortest-arc turn from a to b (proper rotation; the second column is negated for GMod)
local function rotFromTo(a, b)
	local an, bn = a:GetNormalized(), b:GetNormalized()
	local d = math.Clamp(an:Dot(bn), -1, 1)
	if d > 0.999999 then return Angle(0, 0, 0) end
	local axis = an:Cross(bn)
	if axis:LengthSqr() < 1e-12 then
		axis = an:Cross(Vector(0, 0, 1))
		if axis:LengthSqr() < 1e-12 then axis = an:Cross(Vector(1, 0, 0)) end
	end
	axis:Normalize()
	local ang = math.acos(d)
	local c, s = math.cos(ang), math.sin(ang)
	local x, y, z = axis.x, axis.y, axis.z
	local m = {
		{ c + x * x * (1 - c), x * y * (1 - c) - z * s, x * z * (1 - c) + y * s },
		{ y * x * (1 - c) + z * s, c + y * y * (1 - c), y * z * (1 - c) - x * s },
		{ z * x * (1 - c) - y * s, z * y * (1 - c) + x * s, c + z * z * (1 - c) },
	}
	local gm = Matrix()
	gm:SetForward(Vector(m[1][1], m[2][1], m[3][1]))
	gm:SetRight(Vector(-m[1][2], -m[2][2], -m[3][2]))
	gm:SetUp(Vector(m[1][3], m[2][3], m[3][3]))
	return gm:GetAngles()
end
local function axisAngleMatrix(axis, deg)
	local a = math.rad(deg)
	local c, s = math.cos(a), math.sin(a)
	local x, y, z = axis.x, axis.y, axis.z
	local m = {
		{ c + x * x * (1 - c), x * y * (1 - c) - z * s, x * z * (1 - c) + y * s },
		{ y * x * (1 - c) + z * s, c + y * y * (1 - c), y * z * (1 - c) - x * s },
		{ z * x * (1 - c) - y * s, z * y * (1 - c) + x * s, c + z * z * (1 - c) },
	}
	local gm = Matrix()
	gm:SetForward(Vector(m[1][1], m[2][1], m[3][1]))
	gm:SetRight(Vector(-m[1][2], -m[2][2], -m[3][2]))
	gm:SetUp(Vector(m[1][3], m[2][3], m[3][3]))
	return gm
end

-- world transforms of the joints at one frame. Positions are built in file axes and mapped
-- once; turns are conjugated P * R * P^-1.
local function frameTransforms(bvh, vals, map, up)
	local pos, rot = {}, {}
	local vi = 1
	for _, j in ipairs(bvh.joints) do
		local px, py, pz = 0, 0, 0
		local R = { { 1, 0, 0 }, { 0, 1, 0 }, { 0, 0, 1 } }
		for _, ch in ipairs(j.channels) do
			local v = tonumber(vals[vi]) or 0; vi = vi + 1
			if ch == "Xposition" then px = v elseif ch == "Yposition" then py = v elseif ch == "Zposition" then pz = v
			elseif ch == "Xrotation" then R = matMul(R, rotMatrix("X", v))
			elseif ch == "Yrotation" then R = matMul(R, rotMatrix("Y", v))
			elseif ch == "Zrotation" then R = matMul(R, rotMatrix("Z", v))
			end
		end
		local hasPos = false
		for _, ch in ipairs(j.channels) do
			if ch == "Xposition" or ch == "Yposition" or ch == "Zposition" then hasPos = true break end
		end
		local localPos
		if not j.parent and hasPos then
			localPos = Vector(px, py, pz)
		else
			localPos = Vector(j.offset.x + px, j.offset.y + py, j.offset.z + pz)
		end
		if j.parent and pos[j.parent] then
			pos[j] = pos[j.parent] + matVec(rot[j.parent], localPos)
			rot[j] = matMul(rot[j.parent], R)
		else
			pos[j] = localPos
			rot[j] = R
		end
	end
	local ang = {}
	for j in pairs(pos) do
		if map then pos[j] = map(pos[j]) end
		ang[j] = matAngle(mapRot(rot[j], up))
	end
	return pos, ang
end

-- A BVH is made for a skeleton of its own size: a file in centimetres on a model in Source
-- units (inches) stretches the limbs 2.5 times. The ratio of the model's own body places to
-- the file's rest skeleton gives the scale; the middle value keeps a bent limb or a T-pose
-- from moving it far. 1 — no usable pairs.
local function autoScale(ent, bvh, mapping)
	local rest = restPositions(bvh)
	local root = bvh.joints[1]
	if not root then return 1 end
	local rag = C.IsRagdoll(ent)
	local rootBody = rag and ent:GetPhysicsObjectNum(0)
	local rootPos = rag and rootBody and rootBody:GetPos() or ent:GetPos()
	local ratios, used = {}, {}
	for _, j in ipairs(bvh.joints) do
		local bi = findBone(ent, j.name, mapping)
		if bi then
			local key, mp
			if rag then
				local pi = SPeditor.PhysOfBoneUp(ent, bi)
				local p = pi and ent:GetPhysicsObjectNum(pi)
				if p then key, mp = pi, p:GetPos() end
			else
				key, mp = bi, ent:GetBonePosition(bi)
			end
			if key and mp and not used[key] then
				used[key] = true
				local d = (rest[j] - rest[root]):Length()
				local dm = rootPos:Distance(mp)
				if d > 1 and dm > 1 then ratios[#ratios + 1] = dm / d end
			end
		end
	end
	if #ratios < 3 then return nil end
	table.sort(ratios)
	local s = ratios[math.floor((#ratios + 1) / 2)]
	if not s or s ~= s or s < 0.005 or s > 500 then return nil end
	return s
end

-- no usable limb pairs: the rest height tells the units (metres, inches, centimetres)
local function unitScale(bvh)
	local rest = restPositions(bvh)
	local root = bvh.joints[1]
	if not root then return 1 end
	local head
	for _, j in ipairs(bvh.joints) do
		if string.find(string.lower(j.name or ""), "head", 1, true) then head = j break end
	end
	if not head or not rest[head] or not rest[root] then return 1 end
	local h = (rest[head] - rest[root]):Length()
	if h <= 0 then return 1 end
	if h < 3 then return 39.3701 end
	if h < 40 then return 1 end
	return 1 / 2.54
end

local function vecOut(v) return { v.x, v.y, v.z } end
local function angOut(a) return { a.p, a.y, a.r } end

function UI.ImportBVH(path, ent, start, mapping)
	start = math.floor(tonumber(start) or 0)
	local raw = file.Read(path, "DATA")
	local bvh, err = parseBVH(raw)
	if not bvh then SPeditor.Notify("#bvh_bad|" .. tostring(err), 1) return nil end
	if not IsValid(ent) then SPeditor.Notify("#sa_smh_no_target", 1) return nil end
	local map = mapping and resolveMap(ent, mapping) or nil
	-- the file may be Y-up and in centimetres (a Mixamo or MotionBuilder BVH); the model is
	-- Z-up and in Source units. The rest skeleton says the up axis, the model's own limbs — the
	-- scale.
	local up = upAxis(bvh)
	local axisFn = up ~= 3 and axisMap(up) or nil
	local scale = autoScale(ent, bvh, map) or unitScale(bvh)

	local model = string.GetFileFromFilename(ent:GetModel() or "")
	local out = { Map = game.GetMap(), Entities = { { Model = model, Frames = {} } } }
	-- A ragdoll is moved by its physics bodies: the BVH joints become physbones (world places of
	-- the bodies), not bone manipulations — manipulations do not move the bodies and the model
	-- stayed in its T-pose. A model with a skeleton but no physics uses the bone offsets.
	local rag = C.IsRagdoll(ent)
	local rootJ = bvh.joints[1]
	local baseBone, baseRot, Lbind, boneJoint, boneChild, baseRootB, rootBi, basePhysAng, baseEntP, baseEntA
	-- unique joint -> bone map: two joints must not take the same model bone
	local jointBone, usedBones = {}, {}
	for _, jd in ipairs(bvh.joints) do
		local bi = findBone(ent, jd.name, map)
		if bi and not usedBones[bi] then jointBone[jd] = bi; usedBones[bi] = true end
	end
	boneJoint = {}
	for jd, bi in pairs(jointBone) do boneJoint[bi] = boneJoint[bi] or jd end
	boneChild = {}
	for jd, bi in pairs(jointBone) do
		local pb = ent:GetBoneParent(bi)
		if pb and pb >= 0 and not boneChild[pb] then boneChild[pb] = bi end
	end
	rootBi = rootJ and jointBone[rootJ]
	if not rag then
		baseEntP, baseEntA = ent:GetPos(), ent:GetAngles()
		-- a clean bind: reset manipulations, stop the sequence, rebuild the bone cache
		if ent.SetPlaybackRate then pcall(ent.SetPlaybackRate, ent, 0) end
		if ent.SetCycle then pcall(ent.SetCycle, ent, 0) end
		for b = 0, ent:GetBoneCount() - 1 do
			ent:ManipulateBonePosition(b, vector_origin)
			ent:ManipulateBoneAngles(b, angle_zero)
			ent:ManipulateBoneScale(b, Vector(1, 1, 1))
		end
		if ent.InvalidateBoneCache then pcall(ent.InvalidateBoneCache, ent) end
		if ent.SetupBones then pcall(ent.SetupBones, ent) end
		baseBone = {}
		for b = 0, ent:GetBoneCount() - 1 do
			local nm = ent:GetBoneName(b)
			local vb = VB_BIND[nm]
			if vb then
				local rot = Matrix(); rot:SetAngles(Angle(vb.a[1], vb.a[2], vb.a[3]))
				local world = Matrix(); world:SetAngles(baseEntA)
				local p = Vector(vb.p); p:Rotate(baseEntA); p = p + baseEntP
				baseBone[b] = { p = p, a = (world * rot):GetAngles() }
			else
				local m = ent.GetBoneMatrix and ent:GetBoneMatrix(b)
				if m then
					baseBone[b] = { p = m:GetTranslation(), a = m:GetAngles() }
				else
					local p, a = ent:GetBonePosition(b)
					if p then baseBone[b] = { p = p, a = a } end
				end
			end
		end
		baseRootB = rootBi and baseBone[rootBi]
		baseRot = {}
		for b, v in pairs(baseBone) do
			local m = Matrix(); m:SetAngles(v.a)
			baseRot[b] = m
		end
		Lbind = {}
		for b, br in pairs(baseRot) do
			local pb = ent:GetBoneParent(b)
			Lbind[b] = (pb and pb >= 0 and baseRot[pb]) and (baseRot[pb]:GetInverseTR() * br) or br
		end
	else
		basePhysAng = {}
		for pi = 0, ent:GetPhysicsObjectCount() - 1 do
			local p = ent:GetPhysicsObjectNum(pi)
			if IsValid(p) then basePhysAng[pi] = p:GetAngles() end
		end
	end
	local restAll = restPositions(bvh)
	local rootRest = rootJ and restAll[rootJ]
	if rootRest and axisFn then rootRest = axisFn(rootRest) end
	local firstRoot = frameTransforms(bvh, bvh.frames[1], axisFn, up)[rootJ]
	local used = 0
	for i, vals in ipairs(bvh.frames) do
		local pos, ang = frameTransforms(bvh, vals, axisFn, up)
		if scale ~= 1 and bvh.joints[1] then
			local rp = pos[bvh.joints[1]]
			for j in pairs(pos) do pos[j] = rp + (pos[j] - rp) * scale end
		end
		local ed
		if rag then
			local pb = {}
			for j, jd in ipairs(bvh.joints) do
				local bi = jointBone[jd]
				if bi then
					local pi = SPeditor.PhysOfBoneUp(ent, bi)
					if pi and not pb[pi] then
						local Rj = Matrix(); Rj:SetAngles(ang[jd])
						local Bp = basePhysAng and basePhysAng[pi] and Matrix() or nil
						if Bp then Bp:SetAngles(basePhysAng[pi]) end
						local wa = Bp and (Rj * Bp):GetAngles() or ang[jd]
						pb[pi] = { Pos = vecOut(pos[jd]), Ang = angOut(wa) }
						used = used + 1
					end
				end
			end
			-- the root body (the pelvis) is what the whole ragdoll is placed by: if no joint
			-- landed on it, the BVH root is the body 0
			if not pb[0] and bvh.joints[1] then
				local root = bvh.joints[1]
				pb[0] = { Pos = vecOut(pos[root]), Ang = angOut(ang[root]) }
				used = used + 1
			end
			ed = { physbones = pb }
		else
			-- A joint's world turn is its own world orientation (the file's rest turns are
			-- zero); the target bone's world turn is that turn applied to its bind. The local
			-- turn is solved in the bind, which keeps the twist and works for wrists too.
			local bones, Drel = {}, {}
			local finite = {}
			local function getDrel(b)
				if Drel[b] ~= nil then return Drel[b] end
				if finite[b] then return nil end
				finite[b] = true
				local pb = ent:GetBoneParent(b)
				local jd = boneJoint[b]
				local d
				if b == rootBi and baseRootB then
					local Rroot = Matrix(); Rroot:SetAngles(ang[rootJ])
					local Broot = Matrix(); Broot:SetAngles(baseRootB.a)
					d = Rroot * Broot
				elseif jd and baseBone[b] then
					local Rj = Matrix(); Rj:SetAngles(ang[jd])
					local Bb = Matrix(); Bb:SetAngles(baseBone[b].a)
					local cb = boneChild[b]
					local cjd = cb and boneJoint[cb]
					if cjd and pos[jd] and pos[cjd] then
						local sdir = pos[cjd] - pos[jd]
						if sdir:LengthSqr() > 1e-8 then
							sdir:Normalize()
							local tdir = Bb:GetForward()
							local q = rotFromTo(tdir, sdir)
							local qm = Matrix(); qm:SetAngles(q)
							local tup = Bb:GetUp(); tup:Rotate(q)
							local sup = Rj:GetUp()
							if math.abs(sup:Dot(sdir)) > 0.95 then sup = Rj:GetRight() end
							local function plane(v)
								local k = v:Dot(sdir)
								return (v - sdir * k):GetNormalized()
							end
							local tu, su = plane(tup), plane(sup)
							local tw = math.deg(math.atan2(tu:Cross(su):Dot(sdir), tu:Dot(su)))
							d = axisAngleMatrix(sdir, tw) * qm * Bb
						else
							d = Rj * Bb
						end
					else
						d = Rj * Bb
					end
				elseif pb and pb >= 0 and Lbind[b] then
					local pd = getDrel(pb)
					if pd then d = pd * Lbind[b] end
				end
				Drel[b] = d
				return d
			end
			if rootBi and baseRootB and getDrel(rootBi) then
				local Broot = Matrix(); Broot:SetAngles(baseRootB.a)
				local M = Broot:GetInverseTR() * Drel[rootBi]
				bones[rootBi] = { Pos = { 0, 0, 0 }, Ang = angOut(M:GetAngles()), Scale = { 1, 1, 1 } }
			end
			for b = 0, ent:GetBoneCount() - 1 do
				if b ~= rootBi and boneJoint[b] and Lbind[b] then
					local d = getDrel(b)
					local pb = ent:GetBoneParent(b)
					local pd = pb and pb >= 0 and getDrel(pb) or nil
					if d and pd then
						local M = Lbind[b]:GetInverseTR() * (pd:GetInverseTR() * d)
						bones[b] = { Pos = { 0, 0, 0 }, Ang = angOut(M:GetAngles()), Scale = { 1, 1, 1 } }
						used = used + 1
					end
				end
			end
			-- root travel on the floor plane: the model walks, but its feet stay at the placed
			-- height. Vertical Hips motion would lift it off the floor.
			local entP, entA = baseEntP, baseEntA
			if rootJ and rootRest then
				local delta = (pos[rootJ] - firstRoot) * scale
				entP = baseEntP + Vector(delta.x, delta.y, 0)
			end
			ed = { position = { Pos = vecOut(entP), Ang = angOut(entA) }, bones = bones }
		end
		out.Entities[1].Frames[#out.Entities[1].Frames + 1] = {
			Position = i, EntityData = ed,
			EaseIn = 0, EaseOut = 0,
		}
	end
	if used == 0 then SPeditor.Notify("#bvh_nobones", 1) return nil end
	if not file.IsDir("smh", "DATA") then file.CreateDir("smh") end
	local smhName = "bvh_" .. os.date("%Y%m%d_%H%M%S")
	file.Write("smh/" .. smhName .. ".txt", util.TableToJSON(out))

	local SA = SPeditor.Component("saeditor").SA
	SPeditor.Component("saeditor"):NetStart("SMH")
	net.WriteUInt(1, 2)
	SPeditor.WriteTable({ op = SA.NextOp(), file = smhName, ent = model, uid = SA.UID(ent),
		start = start, fps = math.floor(1 / bvh.frameTime + 0.5), world = false })
	net.SendToServer()
	return smhName, used, #bvh.frames
end

function UI.OpenBVH()
	local f = vgui.Create("DFrame")
	f:SetTitle(L("bvh_import"))
	f:SetSize(480, 440)
	f:Center()
	f:SetPos(math.max(8, f:GetX() + 80), math.max(8, f:GetY() + 60))
	f:MakePopup()
	-- a normal window: resized by its edges / the grip, not by a double-click
	f:SetSizable(true)
	if f.GetTitleLabel and IsValid(f:GetTitleLabel()) then f:GetTitleLabel():SetFont("SPeditor.Bold") end
	local experimental = vgui.Create("DLabel", f)
	experimental:Dock(TOP)
	experimental:DockMargin(10, 6, 10, 2)
	experimental:SetFont("SPeditor.Small")
	experimental:SetText(L("bvh_experimental"))
	experimental:SetTextColor(Color(255, 190, 80))
	experimental:SetWrap(true)
	experimental:SetAutoStretchVertical(true)
	local list = vgui.Create("DListView", f)
	list:Dock(FILL)
	list:DockMargin(8, 8, 8, 8)
	list:AddColumn(L("sa_smh_file"))
	if list.SetFont then list:SetFont("SPeditor.Small") end
	local files = file.Find("speditor/mocap/*.bvh", "DATA") or {}
	for _, name in ipairs(files) do list:AddLine(name) end
	if #files == 0 then
		local l = vgui.Create("DLabel", f)
		l:Dock(TOP)
		l:SetText(L("bvh_none"))
		l:SetTextColor(UI.PAL and UI.PAL.DIM or color_white)
		l:SetFont("SPeditor.Small")
		l:SetSize(400, 24)
		l:SizeToContents()
		l:DockMargin(10, 4, 10, 0)
	end
	local bottom = vgui.Create("DPanel", f)
	bottom:Dock(BOTTOM)
	bottom:SetTall(110)
	bottom.Paint = function() end
	local slider = UI.Slider(bottom, L("bvh_start"), 0, 200, 0, 0)
	slider:DockMargin(8, 4, 8, 2)
	local row = vgui.Create("DPanel", bottom)
	row:Dock(BOTTOM)
	row:SetTall(38)
	row:DockMargin(8, 2, 8, 4)
	row.Paint = function() end
	local function picked()
		local _, line = list:GetSelectedLine()
		return line and ("speditor/mocap/" .. (line:GetValue(1) or "")) or nil
	end
	local mapBtn = vgui.Create("DButton", row)
	mapBtn:Dock(LEFT)
	mapBtn:SetWide(150)
	mapBtn:SetText(L("bvh_map"))
	mapBtn:SetFont("SPeditor.Bold")
	mapBtn.DoClick = function()
		local path = picked()
		local ent = C.selected
		if not path or not IsValid(ent) then SPeditor.Notify("#sa_smh_no_target", 1) return end
		UI.OpenBVHMap(path, ent, math.floor(slider:GetValue()))
	end
	local btn = vgui.Create("DButton", row)
	btn:Dock(FILL)
	btn:DockMargin(6, 0, 0, 0)
	btn:SetText(L("bvh_do"))
	btn:SetFont("SPeditor.Bold")
	btn.DoClick = function()
		local path = picked()
		local ent = C.selected
		if not path or not IsValid(ent) then return end
		UI.ImportBVH(path, ent, math.floor(slider:GetValue()), UI.BVHLoadMap(ent))
		f:Close()
	end
end

-- Bones of another skeleton: a BVH made for Mixamo or a rig of another game does not share the
-- names of the model. Two lists — the joints and the model's bones — with a search; the map is
-- kept per model in data/speditor/bvhmaps/ and is used by Import onto the selected object.
function UI.OpenBVHMap(path, ent, start)
	local raw = file.Read(path, "DATA")
	local bvh, err = parseBVH(raw)
	if not bvh then SPeditor.Notify("#bvh_bad|" .. tostring(err), 1) return end
	if not IsValid(ent) then SPeditor.Notify("#sa_smh_no_target", 1) return end

	local f = vgui.Create("DFrame")
	f:SetTitle(L("bvh_map_title"))
	f:SetSize(760, 580)
	f:Center()
	f:MakePopup()
	-- a normal window: resized by its edges / the grip, not by a double-click
	f:SetSizable(true)
	if f.GetTitleLabel and IsValid(f:GetTitleLabel()) then f:GetTitleLabel():SetFont("SPeditor.Bold") end

	local hint = vgui.Create("DLabel", f)
	hint:Dock(TOP)
	hint:DockMargin(8, 6, 8, 2)
	hint:SetFont("SPeditor.Small")
	hint:SetTextColor(UI.PAL and UI.PAL.DIM or color_white)
	hint:SetWrap(true)
	hint:SetAutoStretchVertical(true)
	hint:SetText(string.format(L("bvh_map_hint"), ent:GetModel() or ""))

	local foot = vgui.Create("DPanel", f)
	foot:Dock(BOTTOM)
	foot:SetTall(38)
	foot:DockMargin(8, 2, 8, 6)
	foot.Paint = function() end
	local body = vgui.Create("DPanel", f)
	body:Dock(FILL)
	body:DockMargin(8, 4, 8, 4)
	body.Paint = function() end

	local left = vgui.Create("DListView", body)
	left:Dock(LEFT)
	left:SetWide(360)
	left:AddColumn(L("bvh_map_joint"))
	left:AddColumn(L("bvh_map_bone")):SetFixedWidth(170)
	if left.SetFont then left:SetFont("SPeditor.Small") end

	local right = vgui.Create("DPanel", body)
	right:Dock(FILL)
	right:DockMargin(6, 0, 0, 0)
	right.Paint = function() end
	local search = vgui.Create("DTextEntry", right)
	search:Dock(TOP)
	search:DockMargin(0, 0, 0, 4)
	search:SetFont("SPeditor.Small")
	search:SetPlaceholderText(L("bvh_map_search"))
	local bones = vgui.Create("DListView", right)
	bones:Dock(FILL)
	bones:AddColumn(L("bvh_map_bone"))
	if bones.SetFont then bones:SetFont("SPeditor.Small") end

	local map = UI.BVHLoadMap(ent)
	local function boneIndex(name)
		for i = 0, ent:GetBoneCount() - 1 do
			if norm(ent:GetBoneName(i)) == norm(name) then return i end
		end
	end
	local function mappedName(jname)
		local v = map[jname]
		if isnumber(v) then v = ent:GetBoneName(v) end
		if isstring(v) and v ~= "" and boneIndex(v) then return v end
	end
	local function fillJoints(sel)
		left:Clear()
		for _, j in ipairs(bvh.joints) do
			local line = left:AddLine(j.name, mappedName(j.name) or L("bvh_map_none"))
			line.SPJoint = j.name
			if j.name == sel then line:SetSelected(true) end
		end
	end
	local function fillBones(filter)
		bones:Clear()
		filter = string.lower(filter or "")
		for i = 0, ent:GetBoneCount() - 1 do
			local name = ent:GetBoneName(i)
			if filter == "" or string.find(string.lower(name), filter, 1, true) then
				local line = bones:AddLine(name)
				line.SPBone = name
			end
		end
	end
	fillJoints()
	fillBones("")
	search.OnValueChanged = function(_, text) fillBones(text) end

	bones.DoDoubleClick = function(_, _, line)
		local _, jl = left:GetSelectedLine()
		if not jl or not line or not line.SPBone then return end
		map[jl.SPJoint] = line.SPBone
		fillJoints(jl.SPJoint)
	end

	local auto = vgui.Create("DButton", foot)
	auto:Dock(LEFT)
	auto:SetWide(140)
	auto:SetText(L("bvh_map_auto"))
	auto:SetFont("SPeditor.Bold")
	auto.DoClick = function()
		local a = UI.BVHAutoMap(bvh, ent)
		map = {}
		for jname, bi in pairs(a) do map[jname] = ent:GetBoneName(bi) end
		fillJoints()
	end

	local save = vgui.Create("DButton", foot)
	save:Dock(LEFT)
	save:SetWide(200)
	save:DockMargin(6, 0, 0, 0)
	save:SetText(L("bvh_map_save"))
	save:SetFont("SPeditor.Bold")
	save.DoClick = function()
		UI.BVHSaveMap(ent, map)
		SPeditor.Notify(L("bvh_map_saved"), 0)
		f:Close()
	end

	local go = vgui.Create("DButton", foot)
	go:Dock(FILL)
	go:DockMargin(6, 0, 0, 0)
	go:SetText(L("bvh_map_import"))
	go:SetFont("SPeditor.Bold")
	go.DoClick = function()
		UI.BVHSaveMap(ent, map)
		UI.ImportBVH(path, ent, start, map)
		f:Close()
	end
end
