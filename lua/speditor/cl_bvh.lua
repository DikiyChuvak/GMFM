--[[
Derived from GM:FM cl_bvh.lua (Copyright (c) 2026 DikiyChuvak; MIT License).
RGB MoCap importer/refactor changes: user customization, 2026-12-13.

GM:FM — RGB MoCap BVH importer (V42 upper-arm + forearm bind calibration build).

Supported RGB MoCap exports (SMPL 52-joint BVH):
  * Generic / Blender (recommended): original source joint names and per-joint
    CHANNELS order are retained.
  * 3ds Max Biped: Character Studio names are mapped explicitly; declared ZXY
    rotation channels are consumed in exactly that order.

Implementation notes:
  * Strict parser: malformed hierarchy, OFFSET, CHANNELS, frame count, or motion
    values cause a clear import rejection instead of silent zero substitutions.
  * Profile detection uses complete, side-specific arm chains plus torso structure.
  * Known profile names map to explicit ValveBiped roles; stale saved maps cannot
    override those semantics.
  * Left and right arm segments use the same geometric retargeting algorithm.
  * The hand is not aligned to an arbitrary finger; arm child relationships are
    explicit and deterministic.
  * No first-frame arm-roll calibration, fixed abduction blend, roll damping,
    wrist position offsets, hand-pair IK, or per-side angle adjustments are used.

This is a replacement for lua/speditor/cl_bvh.lua, not a separate addon.
]]
SPeditor = SPeditor or {}
SPeditor.UI = SPeditor.UI or {}
local UI, C = SPeditor.UI, SPeditor.Client
local L = SPeditor.L

local function trim(s) return string.match(s or "", "^%s*(.-)%s*$") end

local function parseBVH(text)
	if not isstring(text) or text == "" then return nil, "no text" end
	if #text > 64 * 1024 * 1024 then return nil, "BVH file exceeds the 64 MiB safety limit" end
	text = string.gsub(text, "^\239\187\191", "")
	local lines = {}
	for line in text:gmatch("[^\r\n]+") do
		line = trim(line)
		if line ~= "" then lines[#lines + 1] = line end
	end
	local motionLine
	for i, line in ipairs(lines) do
		if string.upper(line) == "MOTION" then motionLine = i break end
	end
	if not motionLine then return nil, "missing MOTION section" end

	local joints, stack, names = {}, {}, {}
	local rootCount, totalChannels = 0, 0
	local current
	local endSiteHasOffset
	local MAX_JOINTS, MAX_CHANNELS = 256, 768
	local function numberAt(words, index, label)
		local value = tonumber(words[index])
		if not value or value ~= value or value == math.huge or value == -math.huge then
			return nil, "invalid " .. label
		end
		return value
	end
	for i = 1, motionLine - 1 do
		local line = lines[i]
		local words = {}
		for word in line:gmatch("%S+") do words[#words + 1] = word end
		local command = string.upper(words[1] or "")
		if command == "ROOT" or command == "JOINT" then
			local name = trim((line:match("^%S+%s+(.-)%s*{%s*$") or line:match("^%S+%s+(.+)$") or ""))
			name = trim(name:gsub("%s*{%s*$", ""))
			if name == "" then return nil, "joint without a name at hierarchy line " .. i end
			if stack[#stack] == false then return nil, "joint declared inside End Site" end
			if command == "JOINT" and not stack[#stack] then return nil, "JOINT without a parent: " .. name end
			if command == "ROOT" then
				rootCount = rootCount + 1
				if rootCount > 1 or #stack > 0 then return nil, "BVH must contain exactly one root" end
			end
			if #joints >= MAX_JOINTS then return nil, "BVH exceeds the 256-joint safety limit" end
			local key = string.lower(name)
			if names[key] then return nil, "duplicate joint name: " .. name end
			local joint = {
				name = name,
				parent = stack[#stack],
				offset = Vector(0, 0, 0),
				channels = {},
				hasOffset = false,
				hasChannels = false,
			}
			if joint.parent == false then return nil, "invalid parent for " .. name end
			joints[#joints + 1] = joint
			names[key] = joint
			stack[#stack + 1] = joint
			current = joint
		elseif command == "END" and string.lower(words[2] or "") == "site" then
			if #words ~= 2 then return nil, "invalid End Site declaration at hierarchy line " .. i end
			if not stack[#stack] or stack[#stack] == false then return nil, "End Site without a parent" end
			stack[#stack + 1] = false
			endSiteHasOffset = false
			current = nil
		elseif command == "HIERARCHY" then
			if i ~= 1 or #words ~= 1 then return nil, "invalid HIERARCHY declaration" end
		elseif command == "{" then
			-- Braces may be on their own line; ROOT/JOINT already pushed the node.
		elseif command == "}" then
			if #stack == 0 then return nil, "unexpected closing brace" end
			if stack[#stack] == false and not endSiteHasOffset then
				return nil, "End Site without OFFSET at hierarchy line " .. i
			end
			local wasEndSite = stack[#stack] == false
			table.remove(stack)
			if wasEndSite then endSiteHasOffset = nil end
			current = stack[#stack]
			if current == false then current = nil end
		elseif command == "OFFSET" then
			-- End Site has an OFFSET but is not a named joint and has no channels.
			-- Validate it, then ignore it for skeletal motion mapping.
			if #words ~= 4 then return nil, "OFFSET must contain exactly three values at hierarchy line " .. i end
			local x, ex = numberAt(words, 2, "OFFSET X")
			local y, ey = numberAt(words, 3, "OFFSET Y")
			local z, ez = numberAt(words, 4, "OFFSET Z")
			if not x then return nil, ex end
			if not y then return nil, ey end
			if not z then return nil, ez end
			if math.abs(x) > 1000000 or math.abs(y) > 1000000 or math.abs(z) > 1000000 then
				return nil, "unreasonable OFFSET at hierarchy line " .. i
			end
			if current then
				if current.hasOffset then return nil, "duplicate OFFSET on " .. current.name end
				current.offset = Vector(x, y, z)
				current.hasOffset = true
			elseif stack[#stack] == false then
				if endSiteHasOffset then return nil, "duplicate End Site OFFSET at hierarchy line " .. i end
				endSiteHasOffset = true
			else
				return nil, "OFFSET outside a joint at hierarchy line " .. i
			end
		elseif command == "CHANNELS" then
			if not current then return nil, "CHANNELS outside a joint at hierarchy line " .. i end
			if current.hasChannels then return nil, "duplicate CHANNELS on " .. current.name end
			local declared = tonumber(words[2] or "")
			if not declared or declared ~= declared or declared == math.huge or declared < 0
				or declared ~= math.floor(declared) then
				return nil, "invalid CHANNELS count on " .. current.name
			end
			if totalChannels + declared > MAX_CHANNELS then return nil, "BVH exceeds the 768-channel safety limit" end
			if #words - 2 ~= declared then
				return nil, "CHANNELS count mismatch on " .. current.name
			end
			local seen = {}
			for ci = 3, #words do
				local raw = words[ci]
				local axis = string.upper(string.sub(raw, 1, 1))
				local kind = string.lower(string.sub(raw, 2))
				if (axis ~= "X" and axis ~= "Y" and axis ~= "Z") or (kind ~= "position" and kind ~= "rotation") then
					return nil, "unsupported channel " .. raw .. " on " .. current.name
				end
				local channel = axis .. kind
				if seen[channel] then return nil, "duplicate channel " .. channel .. " on " .. current.name end
				seen[channel] = true
				current.channels[#current.channels + 1] = channel
			end
			current.hasChannels = true
			totalChannels = totalChannels + declared
		else
			return nil, "unsupported hierarchy statement at line " .. i .. ": " .. line
		end
	end
	if rootCount ~= 1 or #joints == 0 then return nil, "missing or invalid ROOT joint" end
	if #stack ~= 0 then return nil, "unclosed hierarchy braces" end
	for _, joint in ipairs(joints) do
		if not joint.hasOffset then return nil, "missing OFFSET on " .. joint.name end
		if not joint.hasChannels then return nil, "missing CHANNELS on " .. joint.name end
	end
	if totalChannels <= 0 then return nil, "BVH contains no motion channels" end

	local declaredFrames, frameTime
	local values = {}
	for i = motionLine + 1, #lines do
		local line = lines[i]
		local lowerLine = string.lower(line)
		local frameCountText = lowerLine:match("^frames:%s*(%S+)")
		local frameTimeText = lowerLine:match("^frame%s+time:%s*(%S+)")
		if frameCountText then
			if declaredFrames then return nil, "duplicate Frames declaration" end
			declaredFrames = tonumber(frameCountText)
			if not declaredFrames or declaredFrames ~= declaredFrames or declaredFrames == math.huge
				or declaredFrames < 1 or declaredFrames ~= math.floor(declaredFrames) then
				return nil, "invalid Frames declaration"
			end
			if declaredFrames > 30000 then return nil, "BVH exceeds the 30000-frame safety limit" end
		elseif frameTimeText then
			if frameTime then return nil, "duplicate Frame Time declaration" end
			frameTime = tonumber(frameTimeText)
			if not frameTime or frameTime <= 0 or frameTime ~= frameTime or frameTime == math.huge then
				return nil, "invalid Frame Time declaration"
			end
			local fps = 1 / frameTime
			if fps < 1 or fps > 1000 then return nil, "Frame Time is outside the supported 1-1000 FPS range" end
		else
			if not declaredFrames or not frameTime then
				return nil, "motion data appeared before Frames and Frame Time declarations"
			end
			if declaredFrames * totalChannels > 2500000 then
				return nil, "BVH exceeds the 2500000-motion-value safety limit"
			end
			for token in line:gmatch("%S+") do
				local value = tonumber(token)
				if not value or value ~= value or value == math.huge or value == -math.huge then
					return nil, "non-numeric motion value near line " .. i
				end
				values[#values + 1] = value
			end
		end
	end
	if not declaredFrames then return nil, "missing Frames declaration" end
	if not frameTime then return nil, "missing Frame Time declaration" end
	local expectedValues = declaredFrames * totalChannels
	if expectedValues > 2500000 then return nil, "BVH exceeds the 2500000-motion-value safety limit" end
	if #values ~= expectedValues then
		return nil, string.format("motion value count mismatch: expected %d (%d frames x %d channels), got %d",
			expectedValues, declaredFrames, totalChannels, #values)
	end

	local frames, cursor = {}, 1
	for fi = 1, declaredFrames do
		local frame = {}
		for ci = 1, totalChannels do
			frame[ci] = values[cursor]
			cursor = cursor + 1
		end
		frames[fi] = frame
	end
	return {
		joints = joints,
		frames = frames,
		frameTime = frameTime,
		declaredFrames = declaredFrames,
		totalChannels = totalChannels,
		jointByName = names,
	}
end

local function norm(name)
	name = string.lower(name or "")
	name = string.gsub(name, "^valvebiped%.bip01_", "")
	name = string.gsub(name, "[%._%s_%-:]", "")
	return name
end

local PARTS = {
	{ "pelvis", "pelvis" }, { "hips", "pelvis" }, { "hip", "pelvis" }, { "root", "pelvis" },
	{ "spine", "spine" }, { "chest", "spine" }, { "torso", "spine" }, { "abdomen", "spine" },
	{ "neck", "neck" }, { "head", "head" },
	{ "collar", "clavicle" }, { "clavicle", "clavicle" },
	{ "upperarm", "upperarm" }, { "humerus", "upperarm" },
	{ "shoulder", "clavicle" },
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
	local value = string.lower(name or "")
	value = string.gsub(value, "^mixamorig", "")
	value = string.gsub(value, "^valvebiped%.bip0?1", "")
	value = string.gsub(value, "^valvebiped%.", "")
	value = string.gsub(value, "^bip0?1", "")
	value = string.gsub(value, "^bip", "")
	value = string.gsub(value, "^[%._%-%s:]+", "")
	local side, rest = "", value
	if string.sub(value, 1, 4) == "left" then side, rest = "l", string.sub(value, 5)
	elseif string.sub(value, 1, 5) == "right" then side, rest = "r", string.sub(value, 6)
	elseif string.match(string.sub(value, 1, 2), "^[lr][%._%-%s]") then side, rest = string.sub(value, 1, 1), string.sub(value, 3) end
	rest = string.gsub(rest, "[%._%-%s:]", "")
	if rest == "" then return nil end
	for _, part in ipairs(PARTS) do
		if string.find(rest, part[1], 1, true) then
			return type(part[2]) == "table" and part[2] or { part[2] }, side, rest
		end
	end
end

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
					if js ~= bs then score = 0 else score = score + 50 end
				elseif js ~= "" or bs ~= "" then score = score + 5
				else score = score + 20 end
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

local function buildJointIndex(bvh)
	local index = {}
	for _, joint in ipairs(bvh.joints) do index[norm(joint.name)] = joint end
	return index
end

local function isDirectChild(index, childName, parentName)
	local child = index[norm(childName)]
	local parent = index[norm(parentName)]
	return child ~= nil and parent ~= nil and child.parent == parent
end

local function detectRGBMoCapProfile(bvh)
	local index = bvh.jointByName or buildJointIndex(bvh)
	local root = bvh.joints and bvh.joints[1]
	-- RGB MoCap's documented SMPL source exports have exactly 52 joints with Hips root.
	-- Treat partial/name-similar rigs as foreign instead of guessing their semantics.
	if not root or norm(root.name) ~= "hips" or root.parent ~= nil or #bvh.joints ~= 52 then
		return "foreign", index
	end
	local bipedTorso = isDirectChild(index, "Chest", "Hips")
		and isDirectChild(index, "Chest2", "Chest")
		and isDirectChild(index, "Chest3", "Chest2")
	local bipedLeft = isDirectChild(index, "LeftCollar", "Chest3")
		and isDirectChild(index, "LeftShoulder", "LeftCollar")
		and isDirectChild(index, "LeftElbow", "LeftShoulder")
		and isDirectChild(index, "LeftWrist", "LeftElbow")
	local bipedRight = isDirectChild(index, "RightCollar", "Chest3")
		and isDirectChild(index, "RightShoulder", "RightCollar")
		and isDirectChild(index, "RightElbow", "RightShoulder")
		and isDirectChild(index, "RightWrist", "RightElbow")
	if bipedTorso and bipedLeft and bipedRight then return "biped", index end

	local genericTorso = isDirectChild(index, "Spine", "Hips")
		and isDirectChild(index, "Spine1", "Spine")
		and isDirectChild(index, "Spine2", "Spine1")
	local genericLeft = isDirectChild(index, "LeftShoulder", "Spine2")
		and isDirectChild(index, "LeftArm", "LeftShoulder")
		and isDirectChild(index, "LeftForeArm", "LeftArm")
		and isDirectChild(index, "LeftHand", "LeftForeArm")
	local genericRight = isDirectChild(index, "RightShoulder", "Spine2")
		and isDirectChild(index, "RightArm", "RightShoulder")
		and isDirectChild(index, "RightForeArm", "RightArm")
		and isDirectChild(index, "RightHand", "RightForeArm")
	if genericTorso and genericLeft and genericRight then return "generic", index end
	return "foreign", index
end

local function buildRGBMoCapBoneAliases(profile)
	local aliases = {}
	local function add(source, target)
		aliases[norm(source)] = target
	end
	add("Hips", "ValveBiped.Bip01_Pelvis")
	add("Neck", "ValveBiped.Bip01_Neck1")
	add("Head", "ValveBiped.Bip01_Head1")
	if profile == "biped" then
		add("Chest", "ValveBiped.Bip01_Spine")
		add("Chest2", "ValveBiped.Bip01_Spine1")
		add("Chest3", "ValveBiped.Bip01_Spine2")
		for _, side in ipairs({ "Left", "Right" }) do
			local prefix = side == "Left" and "L" or "R"
			add(side .. "Collar", "ValveBiped.Bip01_" .. prefix .. "_Clavicle")
			add(side .. "Shoulder", "ValveBiped.Bip01_" .. prefix .. "_UpperArm")
			add(side .. "Elbow", "ValveBiped.Bip01_" .. prefix .. "_Forearm")
			add(side .. "Wrist", "ValveBiped.Bip01_" .. prefix .. "_Hand")
			add(side .. "Hip", "ValveBiped.Bip01_" .. prefix .. "_Thigh")
			add(side .. "Knee", "ValveBiped.Bip01_" .. prefix .. "_Calf")
			add(side .. "Ankle", "ValveBiped.Bip01_" .. prefix .. "_Foot")
			add(side .. "Toe", "ValveBiped.Bip01_" .. prefix .. "_Toe0")
			for finger = 0, 4 do
				add(side .. "Finger" .. finger, "ValveBiped.Bip01_" .. prefix .. "_Finger" .. finger)
				add(side .. "Finger" .. finger .. "1", "ValveBiped.Bip01_" .. prefix .. "_Finger" .. finger .. "1")
				add(side .. "Finger" .. finger .. "2", "ValveBiped.Bip01_" .. prefix .. "_Finger" .. finger .. "2")
			end
		end
	else
		add("Spine", "ValveBiped.Bip01_Spine")
		add("Spine1", "ValveBiped.Bip01_Spine1")
		add("Spine2", "ValveBiped.Bip01_Spine2")
		for _, side in ipairs({ "Left", "Right" }) do
			local prefix = side == "Left" and "L" or "R"
			add(side .. "Shoulder", "ValveBiped.Bip01_" .. prefix .. "_Clavicle")
			add(side .. "Arm", "ValveBiped.Bip01_" .. prefix .. "_UpperArm")
			add(side .. "ForeArm", "ValveBiped.Bip01_" .. prefix .. "_Forearm")
			add(side .. "Hand", "ValveBiped.Bip01_" .. prefix .. "_Hand")
			add(side .. "UpLeg", "ValveBiped.Bip01_" .. prefix .. "_Thigh")
			add(side .. "Leg", "ValveBiped.Bip01_" .. prefix .. "_Calf")
			add(side .. "Foot", "ValveBiped.Bip01_" .. prefix .. "_Foot")
			add(side .. "ToeBase", "ValveBiped.Bip01_" .. prefix .. "_Toe0")
			local fingerTypes = { "Thumb", "Index", "Middle", "Ring", "Pinky" }
			for fi, fingerType in ipairs(fingerTypes) do
				local targetFinger = fi - 1
				add(side .. "Hand" .. fingerType .. "1", "ValveBiped.Bip01_" .. prefix .. "_Finger" .. targetFinger)
				add(side .. "Hand" .. fingerType .. "2", "ValveBiped.Bip01_" .. prefix .. "_Finger" .. targetFinger .. "1")
				add(side .. "Hand" .. fingerType .. "3", "ValveBiped.Bip01_" .. prefix .. "_Finger" .. targetFinger .. "2")
			end
		end
	end
	return aliases
end

local RGBMOCAP_ARM_CHILDREN = {
	generic = {
		LeftArm = "LeftForeArm", LeftForeArm = "LeftHand",
		RightArm = "RightForeArm", RightForeArm = "RightHand",
	},
	biped = {
		LeftShoulder = "LeftElbow", LeftElbow = "LeftWrist",
		RightShoulder = "RightElbow", RightElbow = "RightWrist",
	},
}

local function findTargetBoneByName(ent, targetName)
	if not targetName then return nil end
	for i = 0, ent:GetBoneCount() - 1 do
		if ent:GetBoneName(i) == targetName then return i end
	end
	return nil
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
	if map and map[name] ~= nil then
		local mapped = map[name]
		if isnumber(mapped) and mapped >= 0 and mapped < ent:GetBoneCount() then return math.floor(mapped) end
	end
	local vb = VALVE_BONES[name]
	if vb then
		local exact = findTargetBoneByName(ent, vb)
		if exact ~= nil then return exact end
	end
	local best, bestScore = nil, 0
	for i = 0, ent:GetBoneCount() - 1 do
		local score = boneScore(name, ent:GetBoneName(i))
		if score > bestScore then best, bestScore = i, score end
	end
	if best and bestScore >= 100 then return best end
	return nil
end

function UI.BVHGetSourceProfile(bvh)
	local profile = detectRGBMoCapProfile(bvh)
	return profile
end

function UI.BVHAutoMap(bvh, ent)
	local out, used = {}, {}
	local profile = detectRGBMoCapProfile(bvh)
	local aliases = profile ~= "foreign" and buildRGBMoCapBoneAliases(profile) or nil
	for _, joint in ipairs(bvh.joints) do
		local exactName = aliases and aliases[norm(joint.name)]
		local best = exactName and findTargetBoneByName(ent, exactName) or nil
		-- For known RGB MoCap profiles, never let fuzzy matching reinterpret a semantic
		-- role (e.g. Biped Shoulder) when the expected target bone is absent. Custom
		-- targets can still be mapped explicitly in the bone-map editor.
		if best == nil and profile == "foreign" then best = findBone(ent, joint.name, nil) end
		if best ~= nil and not used[best] then
			out[joint.name] = best
			used[best] = true
		end
	end
	return out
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
	for jointName, value in pairs(map or {}) do
		if isstring(value) then
			local wanted = norm(value)
			for i = 0, ent:GetBoneCount() - 1 do
				if norm(ent:GetBoneName(i)) == wanted then out[jointName] = i break end
			end
		elseif isnumber(value) then
			local index = math.floor(value)
			if index >= 0 and index < ent:GetBoneCount() then out[jointName] = index end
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

-- Infer up-axis for foreign BVH files. RGB MoCap profiles are explicitly Y-up per
-- their exporter contract and bypass this heuristic during import.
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

-- World transforms of the joints at one frame. Motion values are consumed in the exact
-- HIERARCHY/CHANNELS order (including per-joint Euler order); positions are built in file
-- axes and mapped once, while turns are conjugated P * R * P^-1.
local function frameTransforms(bvh, vals, map, up)
	local pos, rot = {}, {}
	local vi = 1
	for _, j in ipairs(bvh.joints) do
		local px, py, pz = 0, 0, 0
		local R = { { 1, 0, 0 }, { 0, 1, 0 }, { 0, 0, 1 } }
		for _, ch in ipairs(j.channels) do
			local v = vals[vi]
			vi = vi + 1
			if not isnumber(v) then error("validated BVH frame is missing channel value " .. tostring(vi - 1)) end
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
	if not root or not rest[root] then return nil end
	local rootIndex = mapping and mapping[root.name]
	local rootName = rootIndex and ent:GetBoneName(rootIndex) or nil
	local rootBind = rootName and VB_BIND[rootName]
	if rootBind then
		local rootPoint = Vector(rootBind.p[1], rootBind.p[2], rootBind.p[3])
		local ratios = {}
		for _, joint in ipairs(bvh.joints) do
			local bi = mapping and mapping[joint.name]
			local bind = bi and VB_BIND[ent:GetBoneName(bi)]
			local targetName = bi and ent:GetBoneName(bi) or ""
			local isFinger = string.find(targetName, "Finger", 1, true) ~= nil
			if bind and not isFinger then
				local sourceDistance = (rest[joint] - rest[root]):Length()
				local targetPoint = Vector(bind.p[1], bind.p[2], bind.p[3])
				local targetDistance = targetPoint:Distance(rootPoint)
				if sourceDistance > 0.05 and targetDistance > 1 then
					local ratio = targetDistance / sourceDistance
					if ratio >= 5 and ratio <= 100 then ratios[#ratios + 1] = ratio end
				end
			end
		end
		if #ratios >= 3 then
			table.sort(ratios)
			return ratios[math.floor((#ratios + 1) / 2)]
		end
	end
	-- Foreign/custom skeleton fallback: keep the addon's original body-position estimate.
	local rag = C.IsRagdoll(ent)
	local rootBody = rag and ent:GetPhysicsObjectNum(0)
	local rootPos = rag and rootBody and rootBody:GetPos() or ent:GetPos()
	local ratios, used = {}, {}
	for _, joint in ipairs(bvh.joints) do
		local bi = findBone(ent, joint.name, mapping)
		if bi then
			local key, modelPos
			if rag then
				local physIndex = SPeditor.PhysOfBoneUp(ent, bi)
				local phys = physIndex and ent:GetPhysicsObjectNum(physIndex)
				if phys then key, modelPos = physIndex, phys:GetPos() end
			else
				key, modelPos = bi, ent:GetBonePosition(bi)
			end
			if key and modelPos and not used[key] then
				used[key] = true
				local sourceDistance = (rest[joint] - rest[root]):Length()
				local targetDistance = rootPos:Distance(modelPos)
				if sourceDistance > 1 and targetDistance > 1 then ratios[#ratios + 1] = targetDistance / sourceDistance end
			end
		end
	end
	if #ratios < 3 then return nil end
	table.sort(ratios)
	local scale = ratios[math.floor((#ratios + 1) / 2)]
	if not scale or scale ~= scale or scale < 0.005 or scale > 500 then return nil end
	return scale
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
	if not bvh then SPeditor.Notify("#bvh_bad|" .. tostring(err), 1) print("[GMFM-RGBMOCAP-V42] import rejected:", err) return nil end
	if not IsValid(ent) then SPeditor.Notify("#sa_smh_no_target", 1) return nil end

	local profile, jointIndex = detectRGBMoCapProfile(bvh)
	local profileAliases = profile ~= "foreign" and buildRGBMoCapBoneAliases(profile) or nil
	local savedMap = mapping and resolveMap(ent, mapping) or {}
	local jointBone, usedBones = {}, {}
	local mappedCount, unmapped = 0, {}
	-- Exact profile aliases override saved per-model mappings. Those maps can contain
	-- old Shoulder -> Clavicle decisions from before profile-aware import existed.
	for _, joint in ipairs(bvh.joints) do
		local targetName = profileAliases and profileAliases[norm(joint.name)] or nil
		local boneIndex = targetName and findTargetBoneByName(ent, targetName) or nil
		if boneIndex == nil and profileAliases then
			-- Exact RGB aliases are authoritative. If the selected model lacks that
			-- target, only an explicit user map may provide a substitute.
			boneIndex = savedMap[joint.name]
		elseif boneIndex == nil then
			boneIndex = findBone(ent, joint.name, savedMap)
		end
		if boneIndex ~= nil and not usedBones[boneIndex] then
			jointBone[joint] = boneIndex
			usedBones[boneIndex] = true
			mappedCount = mappedCount + 1
		else
			unmapped[#unmapped + 1] = joint.name
		end
	end
	local map = {}
	for joint, bi in pairs(jointBone) do map[joint.name] = bi end
	local scale = autoScale(ent, bvh, map) or unitScale(bvh)
	local sourceFPS = 1 / bvh.frameTime
	local gmfmFPS = math.floor(sourceFPS + 0.5)
	if math.abs(sourceFPS - gmfmFPS) > 0.005 then
		print("[GMFM-RGBMOCAP-V42] WARNING: GM:FM SMH uses integer FPS; source rate", sourceFPS,
			"will be represented as", gmfmFPS, "FPS. For exact timing, export RGB MoCap at 30 FPS.")
	end
	-- RGB MoCap documents both BVH profiles as metre, Y-up exports. Other BVH sources
	-- retain the addon's structural up-axis detection.
	local up = profile ~= "foreign" and 2 or upAxis(bvh)
	local axisFn = up ~= 3 and axisMap(up) or nil
	local model = string.GetFileFromFilename(ent:GetModel() or "")
	local out = { Map = game.GetMap(), Entities = { { Model = model, Frames = {} } } }
	local rag = C.IsRagdoll(ent)
	local rootJ = bvh.joints[1]
	local baseBone, baseRot, Lbind, boneJoint, baseRootB, rootBi, basePhysAng, baseEntP, baseEntA
	local entityRot, entityRotInv
	boneJoint = {}
	for _, joint in ipairs(bvh.joints) do
		local bi = jointBone[joint]
		if bi ~= nil then boneJoint[bi] = joint end
	end
	rootBi = rootJ and jointBone[rootJ]
	local armChildNames = RGBMOCAP_ARM_CHILDREN[profile]
	local armChildJoint = {}
	if armChildNames then
		for parentName, childName in pairs(armChildNames) do
			local parentJoint = jointIndex[norm(parentName)]
			local childJoint = jointIndex[norm(childName)]
			if parentJoint and childJoint and childJoint.parent == parentJoint then
				armChildJoint[parentJoint] = childJoint
			end
		end
	end
	print("[GMFM-RGBMOCAP-V42] profile:", profile == "biped" and "RGB MoCap 3ds Max Biped" or profile == "generic" and "RGB MoCap Generic/Blender" or "foreign BVH")
	print("[GMFM-RGBMOCAP-V42] joints:", #bvh.joints, "frames:", #bvh.frames, "channels/frame:", bvh.totalChannels,
		"frame time:", bvh.frameTime, "fps:", 1 / bvh.frameTime, "up axis:", up == 2 and "Y" or up == 1 and "X" or "Z",
		"scale:", scale, "mapped:", mappedCount, "unmapped:", #unmapped)
	for _, sourceName in ipairs(profile == "biped"
		and { "LeftCollar", "LeftShoulder", "LeftElbow", "LeftWrist", "RightCollar", "RightShoulder", "RightElbow", "RightWrist" }
		or { "LeftShoulder", "LeftArm", "LeftForeArm", "LeftHand", "RightShoulder", "RightArm", "RightForeArm", "RightHand" }) do
		local joint = jointIndex[norm(sourceName)]
		local bi = joint and jointBone[joint]
		if joint then print("[GMFM-RGBMOCAP-V42]", joint.name, "->", bi and ent:GetBoneName(bi) or "UNMAPPED") end
	end
	if #unmapped > 0 then
		local preview = {}
		for i = 1, math.min(#unmapped, 12) do preview[#preview + 1] = unmapped[i] end
		print("[GMFM-RGBMOCAP-V42] unmapped joints:", table.concat(preview, ", "), #unmapped > 12 and "..." or "")
	end

	if not rag then
		baseEntP, baseEntA = ent:GetPos(), ent:GetAngles()
		-- BVH rotations/directions are local to the capture character. Conjugate each
		-- source world rotation by the selected entity's base rotation before combining
		-- it with ValveBiped's world-space bind; rotate segment directions by the same
		-- entity angle. This keeps a take correct when the target entity is not yaw=0.
		entityRot = Matrix(); entityRot:SetAngles(baseEntA)
		entityRotInv = entityRot:GetInverseTR()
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
				local p = Vector(vb.p[1] or 0, vb.p[2] or 0, vb.p[3] or 0); p:Rotate(baseEntA); p = p + baseEntP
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
	local firstPos = frameTransforms(bvh, bvh.frames[1], axisFn, up)
	local firstRoot = firstPos[rootJ]

	-- V42: source/target bind-frame calibration for both upper arms and forearms.
	-- V42 confirmed that a static OFFSET-based reference fixes the right upper arm,
	-- while leaving forearm roll uncalibrated can transfer the source/target rest-axis
	-- mismatch into the elbow. Calibrate every geometric arm segment from the BVH's
	-- zero-channel rest direction, never from frame 1 (which may already be animated).
	local segmentRestDirections, sourceRestUp = {}, nil
	if not rag and (profile == "generic" or profile == "biped") then
		local rest = restPositions(bvh)
		sourceRestUp = Vector(0, 0, 1)
		sourceRestUp:Rotate(baseEntA)
		for sourceJoint, childJoint in pairs(armChildJoint) do
			local bi = jointBone[sourceJoint]
			local boneName = bi and ent:GetBoneName(bi) or ""
			local isGeometricArmSegment = string.find(boneName, "UpperArm", 1, true) ~= nil
				or string.find(boneName, "Forearm", 1, true) ~= nil
			if isGeometricArmSegment and rest[sourceJoint] and rest[childJoint] then
				local direction = rest[childJoint] - rest[sourceJoint]
				if axisFn then direction = axisFn(direction) end
				direction:Rotate(baseEntA)
				if direction:LengthSqr() > 1e-8 then
					segmentRestDirections[sourceJoint] = direction:GetNormalized()
				end
			end
		end
	end

	local function projectPerpendicular(vector, axis, fallback)
		local projected = vector - axis * vector:Dot(axis)
		if projected:LengthSqr() < 1e-8 and fallback then
			projected = fallback - axis * fallback:Dot(axis)
		end
		if projected:LengthSqr() < 1e-8 then return nil end
		return projected:GetNormalized()
	end

	-- The same geometric solver and static neutral-pose calibration are used on all
	-- four upper-arm/forearm segments. This keeps the left/right and upper/lower
	-- segments on one rule instead of accumulating side-specific angle exceptions.
	local function solveSegmentWorldRotation(sourceWorld, targetBind, sourceDirection, referenceDirection, referenceUp)
		if not sourceDirection or sourceDirection:LengthSqr() < 1e-8 then return nil end
		local direction = sourceDirection:GetNormalized()
		local targetForward = targetBind:GetForward()
		if targetForward:LengthSqr() < 1e-8 then return nil end
		local alignAngle = rotFromTo(targetForward, direction)
		local alignMatrix = Matrix()
		alignMatrix:SetAngles(alignAngle)
		local targetUp = targetBind:GetUp()
		targetUp:Rotate(alignAngle)
		local sourceUp = sourceWorld:GetUp()
		local targetProjected = projectPerpendicular(targetUp, direction, targetBind:GetRight())
		local sourceProjected = projectPerpendicular(sourceUp, direction, sourceWorld:GetRight())
		if not targetProjected or not sourceProjected then return nil end
		local rawRoll = math.deg(math.atan2(targetProjected:Cross(sourceProjected):Dot(direction),
			targetProjected:Dot(sourceProjected)))
		local roll, referenceRoll = rawRoll, nil
		-- Subtracting the static rest-frame offset makes zero source rotation produce
		-- zero additional twist on the target, including mirrored left/right segment bases.
		-- V42 supplies rest references for upper arms and forearms; hands remain untouched.
		if referenceDirection and referenceUp and referenceDirection:LengthSqr() > 1e-8 then
			local referenceDir = referenceDirection:GetNormalized()
			local referenceAlignAngle = rotFromTo(targetForward, referenceDir)
			local referenceTargetUp = targetBind:GetUp()
			referenceTargetUp:Rotate(referenceAlignAngle)
			local referenceTargetProjected = projectPerpendicular(referenceTargetUp, referenceDir, targetBind:GetRight())
			local referenceSourceProjected = projectPerpendicular(referenceUp, referenceDir, targetBind:GetRight())
			if referenceTargetProjected and referenceSourceProjected then
				referenceRoll = math.deg(math.atan2(referenceTargetProjected:Cross(referenceSourceProjected):Dot(referenceDir),
					referenceTargetProjected:Dot(referenceSourceProjected)))
				roll = roll - referenceRoll
				while roll > 180 do roll = roll - 360 end
				while roll < -180 do roll = roll + 360 end
			end
		end
		return axisAngleMatrix(direction, roll) * alignMatrix * targetBind,
			{ rawRoll = rawRoll, referenceRoll = referenceRoll, appliedRoll = roll }
	end

	local geometricTargetBones = {
		["ValveBiped.Bip01_L_UpperArm"] = true,
		["ValveBiped.Bip01_L_Forearm"] = true,
		["ValveBiped.Bip01_R_UpperArm"] = true,
		["ValveBiped.Bip01_R_Forearm"] = true,
	}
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
					d = entityRot * Rroot * entityRotInv * Broot
				elseif jd and baseBone[b] then
					local sourceLocal = Matrix(); sourceLocal:SetAngles(ang[jd])
					local sourceWorld = entityRot * sourceLocal * entityRotInv
					local targetBind = Matrix(); targetBind:SetAngles(baseBone[b].a)
					local boneName = ent:GetBoneName(b)
					local desired, solveInfo
					local childJoint = armChildJoint[jd]
					if geometricTargetBones[boneName] and childJoint and pos[jd] and pos[childJoint] then
						local sourceDirection = pos[childJoint] - pos[jd]
						sourceDirection:Rotate(baseEntA)
						local restDirection = segmentRestDirections[jd]
						desired, solveInfo = solveSegmentWorldRotation(sourceWorld, targetBind, sourceDirection,
							restDirection, sourceRestUp)
						if solveInfo and i == 90 then
							print("[GMFM-RGBMOCAP-V42] segment bind calibration:", boneName,
								"source joint:", jd.name, "raw roll:", solveInfo.rawRoll,
								"static rest offset:", solveInfo.referenceRoll, "applied roll:", solveInfo.appliedRoll,
								"rest direction:", restDirection or "unavailable", "frame direction:", sourceDirection:GetNormalized())
						end
					end
					-- Clavicles, hands, fingers, torso and legs use their source joint's
					-- world rotation applied to the target bind. A hand is deliberately
					-- not aimed at an arbitrary first finger child.
					d = desired or (sourceWorld * targetBind)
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
			-- Preserve all three root-translation axes. Subtracting frame 1 keeps the
			-- original take placement on the selected entity while retaining jumps, crouches,
			-- and any vertical root motion from RGB MoCap.
			local entP, entA = baseEntP, baseEntA
			if rootJ and firstRoot then
				local delta = (pos[rootJ] - firstRoot) * scale
				local travel = Vector(delta.x, delta.y, delta.z)
				travel:Rotate(baseEntA)
				entP = baseEntP + travel
			end
			ed = { position = { Pos = vecOut(entP), Ang = angOut(entA) }, bones = bones }
		end
		out.Entities[1].Frames[#out.Entities[1].Frames + 1] = {
			Position = i, EntityData = ed,
			EaseIn = 0, EaseOut = 0,
		}
	end
	print("[GMFM-RGBMOCAP-V42] generated bone tracks:", used, "of", mappedCount)
	if used == 0 then SPeditor.Notify("#bvh_nobones", 1) return nil end
	if not file.IsDir("smh", "DATA") then file.CreateDir("smh") end
	local smhName = "bvh_" .. os.date("%Y%m%d_%H%M%S")
	-- the save remembers where it came from: a BVH take is placed by the object's own yaw, not
	-- by a ragdoll root body's bind angle (see smhImport), and that must hold when the same
	-- save is loaded again from the SMH list
	out.Entities[1].BVH = true
	-- the root body's bind yaw of the model as the client sees it (90 for ValveBiped ragdolls,
	-- which face +X): smhImport subtracts it from the object's root body yaw to get the turn
	-- the object was given, so a take lands on a rotated ragdoll as it does on a straight one
	if rag and basePhysAng and basePhysAng[0] then
		out.Entities[1].BindRootYaw = basePhysAng[0].y
	end
	file.Write("smh/" .. smhName .. ".txt", util.TableToJSON(out))

	local SA = SPeditor.Component("saeditor").SA
	SPeditor.Component("saeditor"):NetStart("SMH")
	net.WriteUInt(1, 2)
	SPeditor.WriteTable({ op = SA.NextOp(), file = smhName, ent = model, uid = SA.UID(ent),
		start = start, fps = gmfmFPS, world = false, bvh = true })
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
