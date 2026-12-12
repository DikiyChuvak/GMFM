--[[
Transparent still renders for the Picture tab: the map (world and brush entities) is drawn
black in one picture and white in the other; the difference is how much of the map shows, so the
model keeps its real alpha and edges, with no background colour around it. The method and the
PNG writer are adapted from the AlphaShot addon by StrawWagen (Workshop item 3848815960).

  SPeditor.AlphaShot.Render({ camera = Entity|nil, name = "…", onDone = fn(ok, path) })
      takes the shot in the next PostDrawEffects (before the interface), combines the pictures
      into a PNG in data/speditor/renders/ and reports it. One shot at a time.
]]
SPeditor = SPeditor or {}
SPeditor.AlphaShot = SPeditor.AlphaShot or {}
local A  = SPeditor.AlphaShot
local C  = SPeditor.Client
local L  = SPeditor.L

-- png stores its numbers as 4 bytes, biggest first
local function fourBytes( number )
    local firstByte = bit.band( bit.rshift( number, 24 ), 255 )
    local secondByte = bit.band( bit.rshift( number, 16 ), 255 )
    local thirdByte = bit.band( bit.rshift( number, 8 ), 255 )
    local fourthByte = bit.band( number, 255 )

    return string.char( firstByte, secondByte, thirdByte, fourthByte )

end

-- every png chunk ends in a crc32 of itself, the standard one, built from this table
local crcLookup = {}
for tableIndex = 0, 255 do
    local value = tableIndex
    for _ = 1, 8 do
        local lowestBitSet = bit.band( value, 1 ) == 1
        if lowestBitSet then
            value = bit.bxor( 0xEDB88320, bit.rshift( value, 1 ) )

        else
            value = bit.rshift( value, 1 )

        end
    end
    crcLookup[tableIndex] = value

end

local function crc32( data )
    local crc = 0xFFFFFFFF
    for position = 1, #data do
        local lookupIndex = bit.band( bit.bxor( crc, string.byte( data, position ) ), 255 )
        crc = bit.bxor( crcLookup[lookupIndex], bit.rshift( crc, 8 ) )

    end
    return bit.bnot( crc )

end

-- zlib's own checksum, it goes on the end of the compressed data
local function adler32( data )
    local sumOfBytes = 1
    local sumOfSums = 0
    local dataLength = #data

    -- take the modulo every 4096 bytes instead of every byte
    -- often enough that sumOfSums never outgrows a double's exact range
    for chunkStart = 1, dataLength, 4096 do
        local chunkEnd = math.min( chunkStart + 4095, dataLength )
        for position = chunkStart, chunkEnd do
            sumOfBytes = sumOfBytes + string.byte( data, position )
            sumOfSums = sumOfSums + sumOfBytes

        end
        sumOfBytes = sumOfBytes % 65521
        sumOfSums = sumOfSums % 65521

    end

    return sumOfSums * 65536 + sumOfBytes

end

-- png wants its pixels zlib compressed
-- deflate has an "uncompressed" block type, so we wrap the data in those instead of compressing it
local function wrapInZlibWithoutCompressing( data )
    local zlibHeader = "\120\1"
    local pieces = { zlibHeader }

    local dataLength = #data
    local blockStart = 1
    repeat
        -- an uncompressed block holds at most 65535 bytes
        local blockLength = math.min( 65535, dataLength - blockStart + 1 )
        local isLastBlock = blockStart + blockLength > dataLength

        -- block header: is it the last block, then its length, then its length with every bit flipped
        local flippedLength = bit.bnot( blockLength )
        pieces[#pieces + 1] = string.char(
            isLastBlock and 1 or 0,
            bit.band( blockLength, 255 ),
            bit.rshift( blockLength, 8 ),
            bit.band( flippedLength, 255 ),
            bit.band( bit.rshift( flippedLength, 8 ), 255 )
        )
        pieces[#pieces + 1] = string.sub( data, blockStart, blockStart + blockLength - 1 )

        blockStart = blockStart + blockLength

    until blockStart > dataLength

    pieces[#pieces + 1] = fourBytes( adler32( data ) )

    return table.concat( pieces )

end

-- a png is a list of chunks: length, 4 letter name, data, crc
local function pngChunk( chunkName, chunkData )
    local crc = crc32( chunkName .. chunkData )

    return fourBytes( #chunkData ) .. chunkName .. chunkData .. fourBytes( crc )

end

local function encodePng( width, height, pixelRows )
    local pngSignature = "\137PNG\r\n\26\n"

    local bitDepth = 8
    local colorTypeRgba = 6
    local imageHeader = fourBytes( width ) .. fourBytes( height ) .. string.char( bitDepth, colorTypeRgba, 0, 0, 0 )

    return pngSignature
        .. pngChunk( "IHDR", imageHeader )
        .. pngChunk( "IDAT", wrapInZlibWithoutCompressing( pixelRows ) )
        .. pngChunk( "IEND", "" )

end


-- ---------------------------------------------------------------------------
-- COMBINING THE TWO PICTURES
-- how much each pixel changed between the black and white map is how see-through it is
-- ---------------------------------------------------------------------------

local BYTES_PER_INPUT_PIXEL = 3 -- the captures are rgb
local BYTES_PER_OUTPUT_PIXEL = 4 -- the png is rgba

-- How much a pixel brightened from the black picture to the white one.
-- All three channels added up, so 0 to 765.
local function brightnessChange( blackPicture, whitePicture, byteIndex )
    local blackRed, blackGreen, blackBlue = string.byte( blackPicture, byteIndex, byteIndex + 2 )
    local whiteRed, whiteGreen, whiteBlue = string.byte( whitePicture, byteIndex, byteIndex + 2 )

    return ( whiteRed - blackRed ) + ( whiteGreen - blackGreen ) + ( whiteBlue - blackBlue )

end

-- The map doesn't come out at exactly 0 and 255 on every map, HDR tonemapping shifts it.
-- So whichever pixel brightened the most is taken as bare map, fully see-through.
local function findBareMapChange( blackPicture, whitePicture )
    local biggestChange = 0

    for byteIndex = 1, #blackPicture, BYTES_PER_INPUT_PIXEL do
        local change = brightnessChange( blackPicture, whitePicture, byteIndex )
        if change > biggestChange then
            biggestChange = change

        end
    end

    return biggestChange

end

-- Writes one rgba pixel into the row, at outputIndex
-- shot is takeAlphashot's, the two pictures and what's known about them
local function writePixel( row, outputIndex, inputIndex, shot )
    -- bare map brightens fully, the item doesn't brighten at all, edges land in between
    local change = brightnessChange( shot.blackPicture, shot.whitePicture, inputIndex )
    local raw = math.Clamp( 1 - change / shot.bareMapChange, 0, 1 )
    local opts = shot.opts or {}
    local cutoff, soft = opts.cutoff or 0, opts.soft or 0
    local opacity
    if cutoff <= 0 and soft <= 0 then
        opacity = raw
    else
        -- the cutoff drops faint map pixels, the softness widens the edge ramp between the
        -- cutoff and the fully opaque item; the defaults (0 and 0) are the old linear result
        local a = math.Clamp( cutoff, 0, 0.999 )
        local b = math.Clamp( a + math.max( soft, 0.0001 ), a + 0.0001, 1 )
        local x = math.Clamp( ( raw - a ) / ( b - a ), 0, 1 )
        opacity = x * x * ( 3 - 2 * x )
    end

    if opacity <= 0 then
        row[outputIndex] = 0
        row[outputIndex + 1] = 0
        row[outputIndex + 2] = 0
        row[outputIndex + 3] = 0
        return

    end

    -- against black, a half see-through pixel shows only half its color
    -- so divide by the opacity to get the item's real color back
    local blackRed, blackGreen, blackBlue = string.byte( shot.blackPicture, inputIndex, inputIndex + 2 )
    if opts.spill == false then
        row[outputIndex] = blackRed
        row[outputIndex + 1] = blackGreen
        row[outputIndex + 2] = blackBlue
    else
        row[outputIndex] = math.min( 255, math.Round( blackRed / opacity ) )
        row[outputIndex + 1] = math.min( 255, math.Round( blackGreen / opacity ) )
        row[outputIndex + 2] = math.min( 255, math.Round( blackBlue / opacity ) )
    end
    row[outputIndex + 3] = math.Round( opacity * 255 )

end

-- The cut-out can be filled with one colour or with a palette blended along the chosen
-- direction. The values returned here are 0..255.
local function mixChannel(a, b, t) return math.floor(a + (b - a) * t + 0.5) end
local function backgroundColor(bg, x, y, width, height)
    if not bg then return 0, 0, 0 end
    if bg.mode == "color" then
        local c = bg.color
        return c and c.r or 0, c and c.g or 0, c and c.b or 0
    end
    local colors = bg.colors or {}
    local n = #colors
    if n == 0 then return 0, 0, 0 end
    if n == 1 then
        local c = colors[1]
        return c.r, c.g, c.b
    end
    local dx = width > 1 and (x / (width - 1)) or 0
    local dy = height > 1 and (y / (height - 1)) or 0
    local t
    if bg.dir == "h" then t = dx
    elseif bg.dir == "d" then t = (dx + dy) * 0.5
    else t = dy end
    local pos = t * (n - 1)
    local i = math.min(math.floor(pos) + 1, n - 1)
    local u = pos - (i - 1)
    local a, b = colors[i], colors[i + 1]
    return mixChannel(a.r, b.r, u), mixChannel(a.g, b.g, u), mixChannel(a.b, b.b, u)
end

-- Builds the png's pixel data, every row starts with a filter byte, then its pixels
local function buildPixelRows( shot )
    local width = shot.width
    local rowStrings = {}
    local row = {} -- reused for every row, every slot is overwritten each time
    local bg = shot.opts and shot.opts.background or nil

    for rowNumber = 0, shot.height - 1 do
        local noFilter = 0
        row[1] = noFilter

        for columnNumber = 0, width - 1 do
            local pixelNumber = rowNumber * width + columnNumber
            local inputIndex = pixelNumber * BYTES_PER_INPUT_PIXEL + 1
            local outputIndex = columnNumber * BYTES_PER_OUTPUT_PIXEL + 2 -- + 2 skips the filter byte

            writePixel( row, outputIndex, inputIndex, shot )

            if shot.fromTemu then
                paintOnFakeTransparency( row, outputIndex, columnNumber, rowNumber )

            end
            -- fill the transparent (or half-transparent) pixel with the chosen background.
            -- With spill=false the colour is already premultiplied by alpha.
            if bg then
                local alpha = ( row[outputIndex + 3] or 0 ) / 255
                local straight = not ( shot.opts and shot.opts.spill == false )
                local f = straight and alpha or 1
                local bgRed, bgGreen, bgBlue = backgroundColor( bg, columnNumber, rowNumber, width, shot.height )
                row[outputIndex] = math.floor( ( row[outputIndex] or 0 ) * f + bgRed * ( 1 - alpha ) + 0.5 )
                row[outputIndex + 1] = math.floor( ( row[outputIndex + 1] or 0 ) * f + bgGreen * ( 1 - alpha ) + 0.5 )
                row[outputIndex + 2] = math.floor( ( row[outputIndex + 2] or 0 ) * f + bgBlue * ( 1 - alpha ) + 0.5 )
                row[outputIndex + 3] = 255
            end
        end

        -- turn the row's numbers into a string
        -- string.char can't take a whole row as arguments at once, so in pieces
        local rowLength = 1 + width * BYTES_PER_OUTPUT_PIXEL
        for pieceStart = 1, rowLength, 4096 do
            local pieceEnd = math.min( pieceStart + 4095, rowLength )
            rowStrings[#rowStrings + 1] = string.char( unpack( row, pieceStart, pieceEnd ) )

        end
    end

    return table.concat( rowStrings )

end


-- ---------------------------------------------------------------------------
-- COMPRESSING
-- the engine can write compressed pngs, but only of what's drawn, so the uncompressed one is drawn and captured
-- ---------------------------------------------------------------------------

-- Render targets can't be resized or freed, so there's one per screen size, made the first time it's needed
local function getCompressTarget( width, height )
    return GetRenderTargetEx( "gmfm_alphashot_compress_" .. width .. "x" .. height, width, height,
        RT_SIZE_LITERAL, MATERIAL_RT_DEPTH_NONE, 0, 0, IMAGE_FORMAT_RGBA8888 )

end

local MAX_CHANNEL_DIFFERENCE = 8 -- out of 255, how far any channel of the copy can drift and still count
local COLOR_IGNORED_BELOW_ALPHA = 16 -- nearly invisible pixels, their color can be anything

-- Whether two rows of rgba pixels are close enough, see the two numbers above
local function rowsRoughlyMatch( copiedRow, expectedRow )
    for byteIndex = 1, #expectedRow, BYTES_PER_OUTPUT_PIXEL do
        local copiedRed, copiedGreen, copiedBlue, copiedAlpha = string.byte( copiedRow, byteIndex, byteIndex + 3 )
        local expectedRed, expectedGreen, expectedBlue, expectedAlpha = string.byte( expectedRow, byteIndex, byteIndex + 3 )

        if math.abs( copiedAlpha - expectedAlpha ) > MAX_CHANNEL_DIFFERENCE then return false end

        if expectedAlpha >= COLOR_IGNORED_BELOW_ALPHA then
            if math.abs( copiedRed - expectedRed ) > MAX_CHANNEL_DIFFERENCE then return false end
            if math.abs( copiedGreen - expectedGreen ) > MAX_CHANNEL_DIFFERENCE then return false end
            if math.abs( copiedBlue - expectedBlue ) > MAX_CHANNEL_DIFFERENCE then return false end

        end
    end

    return true

end

-- Whether the engine's copy is close enough to the pixels we worked out
-- pixelRows has a filter byte at the start of every row, the copy doesn't
local function copyMatches( copiedRgba, pixelRows, width, height )
    local rowBytes = width * BYTES_PER_OUTPUT_PIXEL

    for rowNumber = 0, height - 1 do
        local copiedStart = rowNumber * rowBytes + 1
        local copiedRow = string.sub( copiedRgba, copiedStart, copiedStart + rowBytes - 1 )

        local expectedStart = rowNumber * ( rowBytes + 1 ) + 2 -- + 2 skips the filter byte
        local expectedRow = string.sub( pixelRows, expectedStart, expectedStart + rowBytes - 1 )

        -- comparing whole rows is fast, only rows that differ get checked pixel by pixel
        if copiedRow ~= expectedRow and not rowsRoughlyMatch( copiedRow, expectedRow ) then return false end

    end

    return true

end

-- Materials are never freed, so a new path every shot leaks a full screen texture every shot.
-- Instead it's one path per screen size, like the render targets, reloaded from disk each time.
-- Loads pngPath as a material, flags as Material takes them, made fresh from the file on disk
local function loadReusedMaterial( pngPath, flags )
    local material = Material( "data/" .. pngPath, flags )
    if material:IsError() then return material end

    -- Material hands back the cached one, still holding the last shot, until it's reloaded
    material:GetTexture( "$basetexture" ):Download()
    return material

end

-- Returns the compressed png, or nil if the engine's copy came out too different
local function compressPng( uncompressedPng, pixelRows, width, height )
    -- the engine only loads pictures from files, so the uncompressed one goes in a temp file
    local tempPath = "speditor/renders/gmfm_alphashot_tmp_" .. width .. "x" .. height .. ".png"
    file.Write( tempPath, uncompressedPng )

    -- no "smooth", so every pixel is copied as is, not blended with its neighbours
    local material = loadReusedMaterial( tempPath )
    if material:IsError() then
        file.Delete( tempPath )
        return nil

    end

    render.PushRenderTarget( getCompressTarget( width, height ) )
    render.Clear( 0, 0, 0, 0 )

    -- the wiki warns depth leaks into the alpha of png captures with this on
    render.SetWriteDepthToDestAlpha( false )

    -- copy the pixels straight in, alpha included, instead of blending them onto the cleared target
    render.OverrideBlend( true, BLEND_ONE, BLEND_ZERO, BLENDFUNC_ADD, BLEND_ONE, BLEND_ZERO, BLENDFUNC_ADD )

    cam.Start2D()
        surface.SetDrawColor( 255, 255, 255, 255 )
        surface.SetMaterial( material )
        surface.DrawTexturedRect( 0, 0, width, height )
    cam.End2D()

    render.OverrideBlend( false )
    render.SetWriteDepthToDestAlpha( true )

    local compressed = render.Capture( { format = "png", x = 0, y = 0, w = width, h = height, alpha = true } )
    local copiedRgba = render.Capture( { format = "rgba", x = 0, y = 0, w = width, h = height } )

    render.PopRenderTarget()
    file.Delete( tempPath ) -- not before, the texture may only load on its first draw

    if not compressed or not copiedRgba then return nil end

    -- a copy that's off by a little would never error, it'd just be quietly wrong
    if not copyMatches( copiedRgba, pixelRows, width, height ) then return nil end

    return compressed

end



-- The composited picture is already a PNG; JPEG is made by drawing that PNG over a black
-- render target and letting the engine encode the frame. Without a background the transparent
-- pixels blend with black, as a JPEG has no alpha channel.
local function encodeJpeg(uncompressedPng, width, height, quality)
	local tempPath = "speditor/renders/gmfm_alphashot_jpeg_" .. width .. "x" .. height .. ".png"
	file.Write(tempPath, uncompressedPng)
	local material = loadReusedMaterial(tempPath)
	if material:IsError() then
		file.Delete(tempPath)
		return nil
	end
	material:SetInt("$translucent", 1)
	material:SetInt("$vertexalpha", 1)
	material:SetInt("$alphatest", 0)
	render.PushRenderTarget(getCompressTarget(width, height))
	render.Clear(0, 0, 0, 255, true, true)
	render.SetWriteDepthToDestAlpha(false)
	-- normal source-alpha blending, so the soft cut-out edges go into the black background
	render.OverrideBlend(true, BLEND_SRC_ALPHA, BLEND_ONE_MINUS_SRC_ALPHA, BLENDFUNC_ADD,
		BLEND_ONE, BLEND_ONE_MINUS_SRC_ALPHA, BLENDFUNC_ADD)
	cam.Start2D()
	surface.SetDrawColor(255, 255, 255, 255)
	surface.SetMaterial(material)
	surface.DrawTexturedRect(0, 0, width, height)
	cam.End2D()
	render.OverrideBlend(false)
	render.SetWriteDepthToDestAlpha(true)
	local data = render.Capture({ format = "jpeg", quality = math.Clamp(math.floor(quality or 90), 1, 100),
		x = 0, y = 0, w = width, h = height })
	render.PopRenderTarget()
	file.Delete(tempPath)
	return data
end

---------------------------------------------------------------------
-- Taking the picture (in a render target, not on the screen)
---------------------------------------------------------------------
local blackMaterial = CreateMaterial("gmfm_alphashot_black", "UnlitGeneric", {
	["$basetexture"] = "vgui/white", ["$color"] = "[0 0 0]", ["$nofog"] = 1,
})
local whiteMaterial = CreateMaterial("gmfm_alphashot_white", "UnlitGeneric", {
	["$basetexture"] = "vgui/white", ["$nofog"] = 1,
})

local function captureWithMapAs(mat, src, W, H)
	local rt = GetRenderTarget("gmfm_alphashot_shot_" .. W .. "x" .. H, W, H)
	render.PushRenderTarget(rt)
	render.Clear(0, 0, 0, 255, true, true)
	render.WorldMaterialOverride(mat)
	render.BrushMaterialOverride(mat)
	local ok, err = pcall(function()
		render.RenderView({
			x = 0, y = 0, w = W, h = H,
			origin = src.origin, angles = src.angles, fov = src.fov,
			drawhud = false, drawviewmodel = false, drawmonitors = false,
		})
	end)
	render.WorldMaterialOverride()
	render.BrushMaterialOverride()
	local data = ok and render.Capture({ format = "rgb", x = 0, y = 0, w = W, h = H }) or nil
	render.PopRenderTarget()
	return data, err
end

local function freePath(base, ext)
	ext = ext or ".png"
	local path = "speditor/renders/" .. base .. ext
	local n = 1
	while file.Exists(path, "DATA") do
		n = n + 1
		path = "speditor/renders/" .. base .. "_" .. n .. ext
	end
	return path
end

function A.Busy() return A.pending ~= nil end

function A.Render(opts)
	if A.pending or SPeditor.Export.Busy() or (SPeditor.Poster and SPeditor.Poster.Busy()) then
		SPeditor.Notify("#render_busy", 1)
		return false
	end
	opts = opts or {}
	if SPeditor.UI and SPeditor.UI.ForceNotifyPlace then SPeditor.UI.ForceNotifyPlace("br", 10) end
	local camera = SPeditor.Export.SceneCamera(opts.camera) or SPeditor.Export.SceneCamera(nil)
	local src = SPeditor.Export.Source(camera)
	local W, H = C.GetRenderSize()
	local name = isstring(opts.name) and SPeditor.SafeName(opts.name) or ""
	if name == "" then
		name = SPeditor.SafeName(C.sceneName or "")
		if name == "" then name = "alphashot" end
		name = string.gsub(name, " ", "_") .. "_" .. os.date("%Y%m%d_%H%M%S")
	end
	local fmt = opts.format
	if fmt ~= "png" and fmt ~= "jpeg" and fmt ~= "steam" then fmt = opts.steam and "steam" or "png" end
	A.pending = { src = src, W = W, H = H, name = name, format = fmt, steam = (fmt == "steam") or nil,
		quality = math.Clamp(math.floor(tonumber(opts.quality) or GetConVar("gmfm_render_quality"):GetInt()), 1, 100),
		background = SPeditor.Render.Background(),
		onDone = isfunction(opts.onDone) and opts.onDone or nil }
	return true
end

-- The same picture at preview size, without a file the user sees: the Render window draws it
-- over a checkerboard, so the background can be judged before a full render. Returns the
-- material, width and height, or nil when the map is not in view or a render is running.
function A.Preview(camera, width, height)
	if A.pending or A.previewBusy or SPeditor.Export.Busy()
		or (SPeditor.Poster and SPeditor.Poster.Busy()) then return nil end
	if not width or not height or width < 8 or height < 8 then return nil end
	local src = SPeditor.Export.Source(camera)
	if not src then return nil end
	A.previewBusy = true
	local prevHide, prevExp = C.hideUI, C.exporting
	C.hideUI, C.exporting = true, true
	local ok, black, white = pcall(function()
		local b = captureWithMapAs(blackMaterial, src, width, height)
		local w = captureWithMapAs(whiteMaterial, src, width, height)
		return b, w
	end)
	C.hideUI, C.exporting = prevHide, prevExp
	A.previewBusy = false
	if not ok or not black or not white then return nil end
	local bare = findBareMapChange(black, white)
	if bare <= 0 then return nil end
	local shot = { blackPicture = black, whitePicture = white, width = width, height = height,
		bareMapChange = bare, opts = SPeditor.Render.AlphaOptions() }
	local png = encodePng(width, height, buildPixelRows(shot))
	local path = "speditor/cache/alpha_preview_" .. width .. "x" .. height .. ".png"
	file.CreateDir("speditor/cache")
	file.Write(path, png)
	local mat = loadReusedMaterial(path, "smooth mips")
	if mat:IsError() then return nil end
	-- the texture has real alpha: show it as a normal translucent material
	mat:SetInt("$translucent", 1)
	mat:SetInt("$vertexalpha", 1)
	mat:SetInt("$alphatest", 0)
	return mat, width, height
end

local function take(job)
	local W, H = job.W, job.H
	local prevHide, prevExp = C.hideUI, C.exporting
	C.hideUI, C.exporting = true, true
	local ok, black, white, err = pcall(function()
		local b = captureWithMapAs(blackMaterial, job.src, W, H)
		local w = captureWithMapAs(whiteMaterial, job.src, W, H)
		return b, w
	end)
	C.hideUI, C.exporting = prevHide, prevExp
	if not ok or not black or not white then
		SPeditor.Notify(L("render_alpha_fail"), 1)
		if job.onDone then pcall(job.onDone, false) end
		return false
	end
	local bare = findBareMapChange(black, white)
	if bare <= 0 then
		SPeditor.Notify(L("render_alpha_fail"), 1)
		if job.onDone then pcall(job.onDone, false) end
		return false
	end
	local opts = SPeditor.Render.AlphaOptions()
	-- the settings of the moment Render was pressed, not a change made while the shot waited
	opts.background = job.background
	local shot = { blackPicture = black, whitePicture = white, width = W, height = H, bareMapChange = bare,
		opts = opts }
	local rows = buildPixelRows(shot)
	local png = encodePng(W, H, rows)
	file.CreateDir("speditor/renders")
	local jpeg = job.format == "jpeg"
	local path = freePath(job.name, jpeg and ".jpg" or ".png")
	local raw = false
	if jpeg then
		local data = encodeJpeg(png, W, H, job.quality)
		if not data then
			SPeditor.Notify(L("render_alpha_fail"), 1)
			if job.onDone then pcall(job.onDone, false) end
			return false
		end
		file.Write(path, data)
	else
		local compressed = compressPng(png, rows, W, H)
		if compressed then png = compressed else raw = true end
		file.Write(path, png)
	end
	SPeditor.Notify(string.format(L("render_saved"), path, W, H), 2)
	if raw then SPeditor.Notify(L("render_alpha_raw"), 1) end
	-- the Steam format: the finished picture is shown and the engine adds that screen to the
	-- Steam screenshot library (the local file is kept)
	if job.steam and SPeditor.Export and SPeditor.Export.ToSteam then
		SPeditor.Export.ToSteam(path)
	end
	local UI = SPeditor.UI
	if UI and UI.ShowRenderDone then
		local notes = { string.format(L("rdone_picture"), W, H) }
		if job.background then
			if job.background.mode == "palette" then
				notes[#notes + 1] = string.format(L("render_bg_done_palette"), #job.background.colors)
			else
				notes[#notes + 1] = L("render_bg_done_color")
			end
		elseif jpeg then
			notes[#notes + 1] = L("render_jpeg_black")
		else
			notes[#notes + 1] = L("render_alpha_done")
		end
		UI.ShowRenderDone({ path = "garrysmod/data/" .. path, notes = notes })
	end
	if job.onDone then pcall(job.onDone, true, path) end
	return true
end

SPeditor.Hook("PostDrawEffects", "SPeditor.AlphaShot", function()
	local job = A.pending
	if not job then return end
	A.pending = nil
	take(job)
end)

concommand.Add("gmfm_alphashot", function()
	if not SPeditor.AlphaShot.Render({}) then return end
end)
