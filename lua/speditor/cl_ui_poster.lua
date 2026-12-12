--[[
Poster (b0.2.6, after SFM's File → Export → Poster). A still is not shot in one go: it is refined
pass by pass in front of you, as SFM's progressive renderer does — every pass moves the lens over
its aperture (depth of field), the lights with a size over their discs (soft shadows) and the view
by a part of a pixel (smoothing), and the window shows the mean of the passes so far. The game
keeps running meanwhile (a few passes a frame), the render can be stopped at any pass and saved
as it is, and it is saved by itself when all the passes are in.

  UI.OpenPoster()                   the window
  SPeditor.Poster.Busy()            a poster is being refined (the render guard keeps Esc and the
                                    console closed meanwhile, cl_export.lua)
]]
SPeditor.Poster = SPeditor.Poster or {}
local P  = SPeditor.Poster
local C  = SPeditor.Client
local UI = SPeditor.UI
local R  = SPeditor.Render
local L  = SPeditor.L

local cvSamples = CreateClientConVar("gmfm_poster_samples", "64", true, false, "Poster: passes of the progressive render", 4, 512)
local cvAuto    = CreateClientConVar("gmfm_poster_autosave", "1", true, false, "Poster: save by itself when all passes are in", 0, 1)
-- (r1.0) render elements: save the depth, the ambient occlusion and an edge map beside the beauty
local cvElems   = CreateClientConVar("gmfm_render_elements", "0", true, false,
	"GM:FM renders: save depth / AO / edge passes as PNG files", 0, 1)
-- (r1.0) motion blur by accumulating shifted copies of the finished picture
local cvMblur   = CreateClientConVar("gmfm_render_mblur", "0", true, true,
	"GM:FM posters: accumulated motion blur (samples)", 0, 16)
local matBlur   = CreateMaterial("gmfm_poster_mblur", "UnlitGeneric", {
	["$nolod"] = "1", ["$ignorez"] = "1" })

P.SAMPLES = { 16, 32, 64, 128, 256, 512 }

function P.Busy() return P.job ~= nil and not P.job.done end

-- the size of the poster is the render size of the scene (Render window: aspect and long side)
function P.Size()
	return C.GetRenderSize()
end

local function stop()
	if P.job and not P.job.done then P.job.stopped = true end
end

function P.Start(camera, name, forceAuto)
	if P.Busy() or SPeditor.Export.Busy() then
		SPeditor.Notify("#render_busy", 1)
		return
	end
	local SA = SPeditor.Component("saeditor").SA
	if SA and SA.playing then SA.Play(false) end
	camera = SPeditor.Export.SceneCamera(camera) or SPeditor.Export.SceneCamera(nil)
	if not camera then SPeditor.Notify("#sa_rnd_workcam", 0) end
	-- the view is taken now: moving the work camera while the poster refines changes nothing
	local src = SPeditor.Export.Source(camera)
	local W, H = P.Size()
	local n = math.Clamp(cvSamples:GetInt(), 4, 512)
	local FX = SPeditor.FX
	local fx = FX and FX.For(src.ent) or nil
	local dof = FX and FX.DOF(fx)
	if not dof and GetConVar("gmfm_dof"):GetBool() then
		dof = { aperture = math.Clamp(GetConVar("gmfm_dof_aperture"):GetFloat(), 0.05, 20), focus = SPeditor.Export.FocusDistance(src) }
	end
	-- one budget of passes for everything, as SFM: the lens, the smoothing and the shadows share it
	if dof then dof = { aperture = dof.aperture, focus = dof.focus, samples = n } end
	local fmt = GetConVar("gmfm_render_format"):GetString()
	P.job = {
		src = { origin = Vector(src.origin), angles = Angle(src.angles), fov = src.fov, ent = src.ent },
		W = W, H = H, n = n, fx = fx, started = RealTime(), camera = camera,
		-- the Render window's filename, format and quality; no name — the scene date as before
		name = (isstring(name) and name ~= "") and SPeditor.SafeName(name) or nil,
		format = (fmt == "jpeg") and "jpeg" or "png",
		steam = fmt == "steam" and true or nil,
		auto = forceAuto and true or nil,   -- nil: the Save when done box decides at the last pass
		opts = { fullbright = GetConVar("gmfm_render_fullbright"):GetBool(), aspect = W / H, dof = dof, dofFull = true,
			-- the smoothing passes are the same budget; without Smoothing only the lens and the
			-- soft shadows make the picture progressive
			aaSamples = GetConVar("gmfm_render_ss"):GetBool() and n or 1,
			progress = { key = "poster", step = 1 } },
	}
end

-- (r1.0, Phase 3) Save the auxiliary passes next to the picture. Called inside PostRender,
-- so render.Capture is legal. A true normal buffer would need a new compiled shader; the third
-- element is an edge map of the beauty pass (pp/sobel), which is what the game can produce.
local function saveElements(job, base)
	if not cvElems:GetBool() then return {} end
	local R, out = SPeditor.Render, {}
	local W, H = job.W, job.H
	local aspect = job.opts and job.opts.aspect or (W / H)
	local function grab(rt, name)
		if not rt then return end
		local ok, data = pcall(function()
			render.PushRenderTarget(rt)
			local d = render.Capture({ format = "png", x = 0, y = 0, w = W, h = H, alpha = false })
			render.PopRenderTarget()
			return d
		end)
		if ok and data and #data > 0 then
			local p = "speditor/renders/" .. base .. "_" .. name .. ".png"
			file.Write(p, data)
			out[#out + 1] = name
		end
	end
	local okD, depth = pcall(R.RenderDepth, job.src, W, H, aspect)
	if okD then grab(depth, "depth") end
	local okA, ao = pcall(R.SSAOMask, job.src, W, H, aspect, 16, os.time())
	if okA then grab(ao, "ao") end
	local okE = pcall(function()
		local edge = GetRenderTarget("gmfm_element_edge_" .. W .. "x" .. H, W, H)
		if not edge then return end
		local mat = Material("pp/sobel")
		if not mat then return end
		mat:SetTexture("$basetexture", job.rt)
		render.PushRenderTarget(edge)
		render.Clear(0, 0, 0, 255, true, true)
		render.SetMaterial(mat)
		render.DrawScreenQuad()
		render.PopRenderTarget()
		grab(edge, "edge")
	end)
	return out
end

local function save(job)
	if not job.rt then return end
	if SPeditor.UI and SPeditor.UI.ForceNotifyPlace then SPeditor.UI.ForceNotifyPlace("br", 10) end
	local alpha = SPeditor.Render and SPeditor.Render.Transparent and SPeditor.Render.Transparent() or false
	local fmt = alpha and "png" or (job.format == "jpeg" and "jpeg" or "png")
	if alpha then job.steam = nil end
	local src = job.rt
	local n = math.Clamp(cvMblur:GetInt(), 0, 16)
	if n > 1 then
		-- Accumulating shifted opaque copies through render.SetBlend gave a black frame in this
		-- build; the game's own separable blur shaders work reliably in a render target.
		local bx, by = Material("pp/blurx"), Material("pp/blury")
		local a = GetRenderTarget("gmfm_poster_bx_" .. job.W .. "x" .. job.H, job.W, job.H)
		local b = GetRenderTarget("gmfm_poster_by_" .. job.W .. "x" .. job.H, job.W, job.H)
		if bx and by and a and b then
			local cur = job.rt
			for _ = 1, math.ceil(n / 2) do
				bx:SetTexture("$basetexture", cur)
				render.PushRenderTarget(a)
				render.Clear(0, 0, 0, 255, true, true)
				render.SetMaterial(bx)
				render.DrawScreenQuad()
				render.PopRenderTarget()
				by:SetTexture("$basetexture", a)
				render.PushRenderTarget(b)
				render.Clear(0, 0, 0, 255, true, true)
				render.SetMaterial(by)
				render.DrawScreenQuad()
				render.PopRenderTarget()
				cur = b
			end
			src = b
		end
	end
	render.PushRenderTarget(src)
	local data = render.Capture({ format = fmt, quality = math.Clamp(GetConVar("gmfm_render_quality"):GetInt(), 1, 100),
		x = 0, y = 0, w = job.W, h = job.H, alpha = alpha })
	render.PopRenderTarget()
	if not data or #data == 0 then
		SPeditor.Notify(L("render_failed"), 1)
		return
	end
	file.CreateDir("speditor/renders")
	local pathBase = job.name
	if not pathBase or pathBase == "" then
		pathBase = SPeditor.SafeName(C.sceneName or "")
		if pathBase == "" then pathBase = "poster" end
		pathBase = string.gsub(pathBase, " ", "_") .. "_poster_" .. os.date("%Y%m%d_%H%M%S")
	end
	local path = "speditor/renders/" .. pathBase .. (fmt == "jpeg" and ".jpg" or ".png")
	file.Write(path, data)
	job.saved = path
	local elems = saveElements(job, pathBase)
	SPeditor.Notify(string.format(L("render_saved"), path, job.W, job.H), 2)
	if job.steam and not job.steamed then
		job.steamed = true
		if SPeditor.Export.ToSteam then pcall(SPeditor.Export.ToSteam, path) end
	end
	if UI.ShowRenderDone then
		local notes = { string.format(L("poster_done_note"), job.W, job.H, job.passes or job.n) }
		if #elems > 0 then notes[#notes + 1] = L("poster_elements") .. ": " .. table.concat(elems, ", ") end
		UI.ShowRenderDone({ path = "garrysmod/data/" .. path, notes = notes })
	end
end

function P.Stop()
	stop()
end

-- save the passes done so far (in a render hook: the picture is read from its texture)
function P.Save()
	if not P.job or not P.job.rt then return end
	SPeditor.Hook("PostRender", "SPeditor.PosterSave", function()
		hook.Remove("PostRender", "SPeditor.PosterSave")
		save(P.job)
	end)
end

-- a few passes every frame, as many as fit in about 40 ms
SPeditor.Hook("PostRender", "SPeditor.Poster", function()
	local job = P.job
	if not job or job.done then return end
	if job.stopped then
		job.done = true
		return
	end
	local pr = job.opts.progress
	local used = pr.step or 1
	local t0 = SysTime()
	local prevHide, prevExp = C.hideUI, C.exporting
	C.hideUI, C.exporting = true, true
	local ok, rt = pcall(function()
		local base = R.RenderBase(R.FXSource(job.src, job.fx), job.W, job.H, job.opts)
		return R.ApplyFX(base, job.fx, job.W, job.H, job.opts.aspect)
	end)
	C.hideUI, C.exporting = prevHide, prevExp
	if not ok or not rt then
		ErrorNoHalt("[GM:FM] poster: " .. tostring(rt) .. "\n")
		SPeditor.Notify(L("render_failed"), 1)
		job.done = true
		return
	end
	-- its own copy: the renders reuse the textures it was made in
	job.rt = R.GetRT("poster_" .. job.W .. "x" .. job.H, job.W, job.H)
	R.Copy(rt, job.rt)
	job.passes = pr.i or job.n
	-- the pace: one pass took dt — as many as fit in ~40 ms next time
	local dt = math.max(SysTime() - t0, 0.001)
	pr.step = math.Clamp(math.floor(0.04 / (dt / used)), 1, 16)
	if pr.done or not pr.i then
		job.done, job.passes = true, pr.i or job.n
		job.took = RealTime() - job.started
		if job.auto or (job.auto == nil and cvAuto:GetBool()) then save(job) end
	end
end)

---------------------------------------------------------------------
-- The shortcut (the combined Render window, Picture tab)
---------------------------------------------------------------------
-- The poster is the Picture tab of the Render window now. Kept for the menu links, the render
-- queue and the gmfm_poster command: open it there, with the progressive render on.
function UI.OpenPoster()
	UI.OpenRenderDialog(nil)
	local win = UI.RenderWin
	if IsValid(win) then
		if win.SPSetTab then win.SPSetTab("still") end
		if win.SPSetProgressive then win.SPSetProgressive(true) end
	end
end

concommand.Add("gmfm_poster", function() if UI.OpenPoster then UI.OpenPoster() end end)
