local addon = WMacroCompiler

--[[-----------------------------------------------------------------------------
Theme: the steampunk art kit (Media/*.tga, laid out by Media/ThemeData.lua,
which tools/build_theme.py generates from the source sheets).

Everything here is plain 3.3.5a texture work -- SetTexture + SetTexCoord on
our own frames -- so the look does not depend on any other addon. Two kinds
of art:

  * Pieces: widget parts (buttons, fields, tabs, panels, scrollbar...). A
    piece may carry slice margins; a Slice draws it as 1, 3 (horizontal or
    vertical) or 9 textures so it stretches to any size without distorting
    its caps and corners. Its run between them is stretched, or carried on by
    whole copies of it, every other one mirrored or all alike ("mirror",
    "repeat"). A piece may reach past the box it is drawn for on every side
    (its shadow, its glow). Margins and sizes are UI units, whatever the
    art's texels.
  * Frames: the frame of a fixed-size window, composed offline into
    tiles placed at fixed offsets from the window's top-left corner, plus
    the close-button opening and the title plaque's face.
-------------------------------------------------------------------------------]]
local Theme = {}
addon.Theme = Theme

local data = addon.ThemeData
local PATH = data.path

Theme.colors = {
    gold = { 1, 0.82, 0 },
    title = { 1, 0.86, 0.45 },
    label = { 0.725, 0.678, 0.588 },
    -- The headings' gold, and the words on a brown plate.
    heading = { 0.929, 0.769, 0.482 },
    ink = { 0.953, 0.933, 0.886 },
    -- What is chosen or set: a slider's track up to its thumb.
    accent = { 0.914, 0.714, 0.353 },
    -- What deletes, in a menu; and what has just been done, in a popup.
    danger = { 1, 0.416, 0.361 },
    done = { 0.357, 0.890, 0.420 },
    -- Letters cut into gold or bone.
    carved = { 0.114, 0.051, 0.012 },
    -- A list's category, its rows' count, and the rows of none.
    category = { 0.796, 0.639, 0.455 },
    categoryNone = { 0.52, 0.49, 0.43 },
    count = { 0.725, 0.678, 0.588 },
    -- The grey note after a heading.
    faint = { 0.486, 0.482, 0.416 },
    -- The labels' text; its greys are shades of it (Theme.Shade).
    text = { 0.914, 0.902, 0.875 },
    caption = { 0.6, 0.8, 1 },
}

-- The text color at `amount` (0 to 1) of its brightness, as r, g, b: a
-- dimmed label keeps the text's tint.
function Theme.Shade(amount)
    local text = Theme.colors.text
    return text[1] * amount, text[2] * amount, text[3] * amount
end

-- { r, g, b } as a |cff color code.
function Theme.ColorCode(color)
    local function byte(value)
        return math.floor(value * 255 + 0.5)
    end
    return string.format("|cff%02x%02x%02x", byte(color[1]), byte(color[2]), byte(color[3]))
end

-- Theme.Shade as one.
function Theme.ShadeCode(amount)
    return Theme.ColorCode({ Theme.Shade(amount) })
end

Theme.colors.dim = { 0.592, 0.584, 0.502 }
Theme.DIM_CODE = "|cff979580" -- the same, as a color code
Theme.COUNT_CODE = "|cff7c7b6a" -- a category's count
-- Disabled controls: a plain grey, untinted.
Theme.colors.disabled = { 0.5, 0.5, 0.5 }

-- The size of one screen pixel in `frame`'s units, or nil when it can't be
-- known (no scale yet, no resolution). Depends on the UI scale and the
-- resolution, so it is read when needed, never cached.
function Theme.PixelSize(frame)
    local scale = frame and frame.GetEffectiveScale and frame:GetEffectiveScale()
    local _, height = Theme.ScreenPixels()
    if not scale or scale <= 0 or not height then
        return nil
    end
    return 768 / height / scale
end

local function parseResolution(resolution)
    local width, height = (type(resolution) == "string" and resolution or ""):match("^(%d+)x(%d+)")
    width, height = tonumber(width), tonumber(height)
    if width and width >= 1 and height and height >= 1 then
        return width, height
    end
end

-- The screen (or the game window, when windowed) in pixels: width, height;
-- nil when unknown. 3.3.5a has no gxWindowedResolution (later clients
-- do): gxResolution is the window's size there too. Last resort: the
-- resolution list's current entry.
function Theme.ScreenPixels()
    local width, height
    if GetCVar then
        if GetCVar("gxWindow") == "1" then
            width, height = parseResolution(GetCVar("gxWindowedResolution"))
        end
        if not width then
            width, height = parseResolution(GetCVar("gxResolution"))
        end
    end
    if not width and GetCurrentResolution and GetScreenResolutions then
        local index = GetCurrentResolution()
        width, height = parseResolution(index and index > 0 and (select(index, GetScreenResolutions())))
    end
    return width, height
end

--[[ Window scale ]]

-- The addon's windows (main, text, guide) and their popups share a scale
-- of their own, apart from the UI scale. The art is composed at one texel
-- per unit: drawn at a whole number of screen pixels per unit it is exact
-- (crisp), stretched in between it blurs. So the windows are drawn at the
-- largest whole number of pixels per unit at which the main window's art
-- (its column and plaque included) fits WINDOW_FIT of the screen -- 1 on
-- 1080p and 1440p, 2 on 4K -- or below 1 where even 1:1 does not fit.
-- The size setting (/qmc size, settings.windowSize) scales that by
-- WINDOW_SIZES, never past the fit. Unknown resolution: scale 1.
Theme.WINDOW_SIZES = { smaller = 0.8, normal = 1, larger = 1.25 }
Theme.WINDOW_FIT = 0.92

-- Screen pixels per unit for the windows at `size`, or nil.
function Theme.WindowPixels(size)
    local width, height = Theme.ScreenPixels()
    if not height then
        return nil
    end
    local frameData = data.frames.main
    local fit = Theme.WINDOW_FIT * math.min(width / frameData.reach,
        height / (frameData.height + Theme.ArtAbove("main")))
    local pixels = fit >= 1 and math.floor(fit) or fit
    return math.min(pixels * (Theme.WINDOW_SIZES[size] or 1), fit)
end

-- The SetScale value that draws a window (a child of UIParent) at `size`.
function Theme.WindowScale(size)
    local pixels = Theme.WindowPixels(size)
    local _, height = Theme.ScreenPixels()
    local ui = UIParent and UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()
    if not pixels or not ui or ui <= 0 then
        return 1
    end
    return pixels / (height / 768 * ui)
end

-- The scale for the size the player chose.
function Theme.AddonScale()
    local settings = addon.db and addon.db.settings
    return Theme.WindowScale(settings and settings.windowSize)
end

-- Sets a popup (a child of UIParent) to the windows' scale.
function Theme.ScalePopup(frame)
    if frame and frame.SetScale then
        frame:SetScale(Theme.AddonScale())
    end
end

-- UIParent's width in `frame`'s units (a frame at another scale).
function Theme.RoomFor(frame)
    local width = UIParent:GetWidth() or 0
    local ui = UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()
    local own = frame and frame.GetEffectiveScale and frame:GetEffectiveScale()
    if ui and own and own > 0 then
        return width * ui / own
    end
    return width
end

-- `value` (frame units) on the nearest whole screen pixel.
function Theme.SnapToPixel(frame, value)
    local pixel = Theme.PixelSize(frame)
    if not pixel then
        return value
    end
    return math.floor(value / pixel + 0.5) * pixel
end

-- A height above the screen's bottom (frame units), at the nearest one where
-- the client draws a line of one unit on one row of pixels. On a screen of an
-- odd number of rows, as a game window can have, that is half a pixel up:
-- at a whole number of pixels every line there falls on two rows.
function Theme.SnapTop(frame, value)
    local pixel = Theme.PixelSize(frame)
    if not pixel then
        return value
    end
    local _, rows = Theme.ScreenPixels()
    local rest = rows % 2 == 1 and pixel / 2 or 0
    return Theme.SnapToPixel(frame, value - rest) + rest
end

-- The text boxes' font (the editors, the fields, the guide's examples),
-- at a size of its own. They used to be drawn in ChatFontNormal, which
-- takes the chat window's font size (the chat menu's, or ElvUI's), so they
-- came out big on one character and small on another. The face is
-- Quintessence Adventor Medium (Media/Fonts), an Avant Garde Medium; it
-- has Latin letters only, so the other clients keep the chat font's face
-- (read on each call: ElvUI sets it after login).
Theme.TEXT_FONT_SIZE = 12
Theme.TEXT_FONT_FILE = "Fonts\\QuintessenceAdventor.ttf" -- under Media
local LATIN_LOCALES = { enUS = true, enGB = true, deDE = true, frFR = true, esES = true, esMX = true }

-- Whether this client's letters are all in Quintessence Adventor.
local function ownFace()
    return addon.ThemeData and LATIN_LOCALES[GetLocale and GetLocale() or "enUS"] and true or false
end

function Theme.TextFont()
    if not (CreateFont and ChatFontNormal and ChatFontNormal.GetFont) then
        return ChatFontNormal
    end
    local font = Theme.textFont
    if not font then
        font = CreateFont("QuintessenceTextFont")
        Theme.textFont = font
    end
    local data = addon.ThemeData
    if ownFace() then
        font:SetFont(data.path .. Theme.TEXT_FONT_FILE, Theme.TEXT_FONT_SIZE, "")
    else
        local file = ChatFontNormal:GetFont()
        font:SetFont(file, Theme.TEXT_FONT_SIZE, "")
    end
    font:SetShadowOffset(1, -1)
    font:SetShadowColor(0, 0, 0, 1)
    return font
end

-- The labels' fonts (buttons, tabs, field labels, list rows, popups, the
-- guide's text): QuintessenceFont<role>, one for each GameFont<role> they
-- replace, at its size and colour. The game's own are re-faced by UI addons
-- (ElvUI), and a face of another height sits off-centre on the button art.
-- On the other clients each one inherits its GameFont (`base`'s, for a
-- role of Quintessence's own), and so still follows those addons there.
-- Global names, so code can pass either the object or its name as a
-- CreateFontString template.
Theme.UI_FONTS = {
    -- The push buttons' labels.
    Button = { size = 12, color = Theme.colors.ink, base = "Highlight" },
    ButtonDark = { size = 12, color = Theme.colors.carved, base = "Highlight", flat = true },
    -- What is at rest on a dark plate: a flag that is off, a tab not chosen.
    ButtonQuiet = { size = 12, color = Theme.colors.label, base = "Highlight" },
    Normal = { size = 12, color = Theme.colors.label },
    Highlight = { size = 12, color = Theme.colors.text },
    Disable = { size = 12, color = Theme.colors.disabled },
    NormalSmall = { size = 10, color = Theme.colors.label },
    HighlightSmall = { size = 10, color = Theme.colors.text },
    NormalLarge = { size = 16, color = Theme.colors.label },
    -- The name of what a page has open, on its header.
    Header = { size = 17, color = Theme.colors.ink, base = "NormalLarge" },
    -- A block's heading, the grey note after it, the flyout's small headings.
    Heading = { size = 15, color = Theme.colors.heading, base = "NormalLarge" },
    Note = { size = 12, color = Theme.colors.faint, base = "Highlight" },
    Caption = { size = 12, color = Theme.colors.category, base = "Highlight" },
    -- The guide: its page's number, and what is written on its sheet.
    Chapter = { size = 23, color = Theme.colors.carved, base = "NormalLarge", flat = true },
    Sheet = { size = 12, color = Theme.colors.text, base = "Highlight" },
    SheetHeading = { size = 15, color = Theme.colors.heading, base = "NormalLarge" },
    -- A name over an icon, outlined to read on any art; fixed: the icon has
    -- no room for the face's step.
    HighlightSmallOutline = { size = 11, color = Theme.colors.text, flags = "OUTLINE", fixed = true },
}

-- The faces the labels can take (/qmc font, settings.uiFont), under Media.
-- lift: units a label is raised on a plate (buttons, tabs, the dropdowns'
-- fields), since a face sits higher or lower in its line than the plate's
-- middle; settings.uiFontLift overrides it. step: points added to every
-- UI_FONTS size, as a narrow face looks smaller at the same size;
-- settings.uiFontStep overrides it, within UI_FONT_STEP_MAX either way
-- (fixed-width labels have little room to grow).
Theme.UI_FACES = {
    plex = { name = "IBM Plex Sans Condensed SemiBold", file = "Fonts\\IBMPlexSansCondensed-SemiBold.ttf", lift = 0, step = 1 },
    adventor = { name = "Quintessence Adventor", file = Theme.TEXT_FONT_FILE, lift = 0, step = 0 },
}
Theme.UI_FONT_STEP_MAX = 2
Theme.UI_FACE_ORDER = { "plex", "adventor" }
Theme.DEFAULT_UI_FACE = "plex"

-- The chosen face's key ("plex"...), and nil on a client that keeps the
-- game's fonts.
function Theme.UIFace()
    if not ownFace() then
        return nil
    end
    local settings = addon.db and addon.db.settings
    local key = settings and settings.uiFont
    return Theme.UI_FACES[key] and key or Theme.DEFAULT_UI_FACE
end

-- Units to raise a label on a plate.
function Theme.LabelLift()
    local key = Theme.UIFace()
    if not key then
        return 0
    end
    local settings = addon.db and addon.db.settings
    return settings and tonumber(settings.uiFontLift) or Theme.UI_FACES[key].lift
end

-- Points added to the labels' sizes.
function Theme.FontStep()
    local key = Theme.UIFace()
    if not key then
        return 0
    end
    local settings = addon.db and addon.db.settings
    local step = settings and tonumber(settings.uiFontStep) or Theme.UI_FACES[key].step
    return math.max(-Theme.UI_FONT_STEP_MAX, math.min(Theme.UI_FONT_STEP_MAX, step))
end

-- The y offset of a one-line label anchored by its top to the top of a
-- plate `height` units tall: centred on the plate (the letters stand a little
-- high in their line, so it goes a unit lower), rounded to whole units, then
-- raised by the lift. Centring an odd-height line on an even-height
-- plate puts its top on half a pixel, where rounding sends it a pixel one
-- way or the other as the window moves or scrolls; a whole unit holds.
function Theme.LabelY(text, height)
    local size = text.GetFont and select(2, text:GetFont())
    size = math.floor((size or Theme.TEXT_FONT_SIZE) + 0.5)
    return Theme.LabelLift() - math.floor((height - size) / 2) - 1
end

-- Puts the chosen face on the labels' fonts: at load, and again once the
-- settings are read. Labels already placed keep their lift until a reload.
function Theme.ApplyUIFonts()
    if not CreateFont then
        return
    end
    local key = Theme.UIFace()
    local step = Theme.FontStep()
    for role, spec in pairs(Theme.UI_FONTS) do
        local name = "QuintessenceFont" .. role
        local font = _G[name] or CreateFont(name)
        local game = _G["GameFont" .. (spec.base or role)]
        if key or not game then
            local face = Theme.UI_FACES[key or Theme.DEFAULT_UI_FACE]
            font:SetFont(addon.ThemeData.path .. face.file, spec.size + (spec.fixed and 0 or step), spec.flags or "")
            font:SetTextColor(unpack(spec.color))
            font:SetShadowOffset(spec.flat and 0 or 1, spec.flat and 0 or -1)
            font:SetShadowColor(0, 0, 0, 1)
        else
            font:SetFontObject(game)
            if spec.base then
                font:SetTextColor(unpack(spec.color))
            end
            if spec.flat then
                font:SetShadowOffset(0, 0)
            end
        end
    end
end

Theme.ApplyUIFonts()

function Theme.Piece(name)
    local piece = data.pieces[name]
    if not piece then
        error("WMC theme: unknown piece " .. tostring(name), 2)
    end
    return piece
end

-- The box a piece is drawn for, without what reaches past it.
function Theme.PieceSize(name)
    local piece = Theme.Piece(name)
    local out = 2 * (piece[12] or 0)
    return piece[6] - out, piece[7] - out
end

-- Puts a whole piece on a texture.
function Theme.SetPiece(texture, name)
    local piece = Theme.Piece(name)
    texture:SetTexture(PATH .. piece[1])
    texture:SetTexCoord(piece[2], piece[3], piece[4], piece[5])
end

-- Puts a whole piece on a texture at its own size, its box `x`, `y` from
-- `point` of `frame` by the box's same point (default: the middle).
function Theme.PlacePiece(texture, name, frame, point, x, y)
    local piece = Theme.Piece(name)
    local out = piece[12] or 0
    point, x, y = point or "CENTER", x or 0, y or 0
    Theme.SetPiece(texture, name)
    texture:SetWidth(piece[6])
    texture:SetHeight(piece[7])
    texture:ClearAllPoints()
    if point:find("LEFT") then x = x - out elseif point:find("RIGHT") then x = x + out end
    if point:find("TOP") then y = y + out elseif point:find("BOTTOM") then y = y - out end
    texture:SetPoint(point, frame, point, x, y)
end

-- Runs fn(width, height) when `frame` gets its size and whenever that
-- changes, through a frame of its own, so the frame's scripts stay free.
function Theme.WatchSize(frame, fn)
    local watcher = CreateFrame("Frame", nil, frame)
    watcher:SetAllPoints(frame)
    local function report()
        fn(frame:GetWidth() or 0, frame:GetHeight() or 0)
    end
    watcher:SetScript("OnSizeChanged", report)
    watcher:SetScript("OnShow", report)
    return watcher
end

-- Sets one of a Button's state textures to a whole piece. `kind` is
-- "Normal", "Pushed", "Disabled" or "Highlight" (drawn with BLEND, so the
-- hover art replaces the normal art instead of brightening it).
function Theme.SetButtonPiece(button, kind, name)
    local piece = Theme.Piece(name)
    local path = PATH .. piece[1]
    local texture
    if kind == "Highlight" then
        button:SetHighlightTexture(path, "BLEND")
        texture = button:GetHighlightTexture()
    else
        button["Set" .. kind .. "Texture"](button, path)
        texture = button["Get" .. kind .. "Texture"](button)
    end
    if texture and texture.SetTexCoord then
        texture:SetTexCoord(piece[2], piece[3], piece[4], piece[5])
        local out = piece[12] or 0
        texture:ClearAllPoints()
        if out > 0 then
            texture:SetPoint("TOPLEFT", button, "TOPLEFT", -out, out)
            texture:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", out, -out)
        else
            texture:SetAllPoints(button)
        end
    end
    return texture
end

-- A button's hover art is drawn over its pressed art: it hides while the
-- button is held, or "pressed" only shows once the cursor leaves (the close
-- buttons; the icon buttons, whose hover is opaque; the rail's, whose
-- additive glow undid the pressed darkening). The
-- hover's own alpha comes back on release.
local function HoverOff_OnMouseDown(button)
    local hover = button:GetHighlightTexture()
    if hover then
        local alpha = hover:GetAlpha()
        if alpha > 0 then
            button.wmcHoverAlpha = alpha
        end
        hover:SetAlpha(0)
    end
end

local function HoverOff_OnMouseUp(button)
    local hover = button:GetHighlightTexture()
    if hover then
        hover:SetAlpha(button.wmcHoverAlpha or 1)
    end
end

function Theme.HideHoverWhileHeld(button)
    button:SetScript("OnMouseDown", HoverOff_OnMouseDown)
    button:SetScript("OnMouseUp", HoverOff_OnMouseUp)
end

-- A square button drawn by a piece and its "-hover" / "-pressed" pieces
-- (the flyout's padlock). button:SetIcon(name) swaps all three.
function Theme.CreateIconButton(parent)
    local button = CreateFrame("Button", nil, parent)
    Theme.HideHoverWhileHeld(button)
    function button:SetIcon(name)
        if name == self.icon then
            return
        end
        self.icon = name
        local width, height = Theme.PieceSize(name)
        self:SetWidth(width)
        self:SetHeight(height)
        Theme.SetButtonPiece(self, "Normal", name)
        Theme.SetButtonPiece(self, "Highlight", name .. "-hover")
        Theme.SetButtonPiece(self, "Pushed", name .. "-pressed")
    end
    return button
end

-- A rail button's art from one piece (the Compiler's rail, the bank
-- editor's icons): the piece; hovered, itself added over at half strength;
-- pressed, darker; disabled, grey and faint. Pair with Theme.HideHoverWhileHeld.
local RAIL_GREY = 0.8
local RAIL_DISABLED_ALPHA = 0.38 -- as a button out of use
function Theme.SetRailPiece(button, piece)
    Theme.SetButtonPiece(button, "Normal", piece)
    local glow = Theme.SetButtonPiece(button, "Highlight", piece)
    if glow and glow.SetBlendMode then
        glow:SetBlendMode("ADD")
        glow:SetAlpha(0.5)
    end
    button.wmcHoverAlpha = 0.5
    local pushed = Theme.SetButtonPiece(button, "Pushed", piece)
    if pushed and pushed.SetVertexColor then
        pushed:SetVertexColor(0.75, 0.75, 0.75)
    end
    local disabled = Theme.SetButtonPiece(button, "Disabled", piece)
    if disabled then
        if disabled.SetDesaturated then
            disabled:SetDesaturated(true)
        end
        if disabled.SetVertexColor then
            disabled:SetVertexColor(RAIL_GREY, RAIL_GREY, RAIL_GREY)
        end
        disabled:SetAlpha(RAIL_DISABLED_ALPHA)
    end
end

--[[ Slices ]]
local Slice = {}
Slice.__index = Slice

-- A Slice draws a piece over `frame` (optionally outset by
-- left/right/top/bottom units). Changing the piece keeps the geometry.
function Theme.CreateSlice(frame, layer, subLevel)
    local slice = setmetatable({ frame = frame, layer = layer or "BACKGROUND", subLevel = subLevel or 0,
        textures = {}, outset = { 0, 0, 0, 0 }, shown = true, scale = 1, hollow = false }, Slice)
    return slice
end

function Slice:Texture(index)
    local texture = self.textures[index]
    if not texture then
        texture = self.frame:CreateTexture(nil, self.layer)
        if texture.SetDrawLayer and self.subLevel ~= 0 then
            texture:SetDrawLayer(self.layer, self.subLevel)
        end
        self.textures[index] = texture
    end
    return texture
end

-- Draws the caps and corners `scale` times their texel size (the middle
-- still stretches), so a piece can frame something smaller than its art.
function Slice:SetScale(scale)
    self.scale = scale or 1
    if self.piece then
        self:Layout()
    end
end

-- A hollow 9-slice leaves out its middle cell: only the border is drawn.
function Slice:SetHollow(hollow)
    self.hollow = hollow and true or false
    if self.piece then
        self:Layout()
    end
end

function Slice:SetOutset(left, right, top, bottom)
    self.outset = { left or 0, right or 0, top or 0, bottom or 0 }
    if self.piece then
        self:Layout()
    end
end

-- Texture coordinate `fraction` of the way across [a, b].
local function lerp(a, b, fraction)
    return a + (b - a) * fraction
end

-- The cells along one axis: { from, to, texel start, texel end, fixed } with
-- each edge { side, offset } from the frame's own two sides. t0 and t1 are
-- the piece's texture coordinates, `size` its length, `first` and `last` its
-- ends, `before` and `after` what it reaches past the frame, `length` the
-- frame's, which only a carried run needs.
local MAX_COPIES = 25
local function cells(near, far, t0, t1, size, first, last, before, after, scale, run, length)
    if first == 0 and last == 0 then
        return { { { near, -before }, { far, after }, t0, t1 } }
    end
    local a, b = lerp(t0, t1, first / size), lerp(t0, t1, 1 - last / size)
    local start, stop = first * scale - before, after - last * scale
    local result = { { { near, -before }, { near, start }, t0, a, true } }
    local copies = 1
    if run == "repeat" and length then
        -- at its own size, however short the frame: the last copy is cut where the far end begins
        local step, room = (size - first - last) * scale, length + stop - start
        copies = math.max(1, math.min(MAX_COPIES, math.ceil(room / step)))
        for copy = 1, copies do
            local from = { near, start + (copy - 1) * step }
            if copy < copies then
                table.insert(result, { from, { near, start + copy * step }, a, b })
            else
                local part = math.max(0, math.min(1, room / step - (copy - 1)))
                table.insert(result, { from, { far, stop }, a, lerp(a, b, part) })
            end
        end
        table.insert(result, { { far, stop }, { far, after }, b, t1, true })
        return result
    end
    if run and length then
        copies = (length + stop - start) / ((size - first - last) * scale)
        -- an odd number, so both of the run's ends meet the cap they were painted beside
        copies = 2 * math.floor(copies / 2) + 1
        copies = math.max(1, math.min(MAX_COPIES, copies))
    end
    local step = copies > 1 and (length + stop - start) / copies
    for copy = 1, copies do
        local from = copy == 1 and { near, start } or { near, start + (copy - 1) * step }
        local to = copy == copies and { far, stop } or { near, start + copy * step }
        local turned = run == "mirror" and copy % 2 == 0
        table.insert(result, { from, to, turned and b or a, turned and a or b })
    end
    table.insert(result, { { far, stop }, { far, after }, b, t1, true })
    return result
end

function Slice:Layout()
    local file, l, r, t, b, w, h, sl, sr, st, sb, out, run = unpack(self.piece)
    local frame = self.frame
    local ol, orr, ot, ob = unpack(self.outset)
    local path = PATH .. file
    local scale = self.scale
    out = (out or 0) * scale
    local width, height
    if run then
        width, height = frame:GetWidth() or 0, frame:GetHeight() or 0
        self.width, self.height = width, height
        if not self.watcher then
            self.watcher = Theme.WatchSize(frame, function(newWidth, newHeight)
                if self.piece[13] and (newWidth ~= self.width or newHeight ~= self.height) then
                    self:Layout()
                end
            end)
        end
    end
    -- Down from the top is a negative offset: rows are laid as columns are,
    -- and turned over when they are anchored.
    local columns = cells("LEFT", "RIGHT", l, r, w, sl, sr, ol + out, orr + out, scale, run, width)
    local rows = cells("TOP", "BOTTOM", t, b, h, st, sb, ot + out, ob + out, scale, run, height)
    local hollow = self.hollow and #columns > 1 and #rows > 1
    local used = 0
    for _, row in ipairs(rows) do
        for _, column in ipairs(columns) do
            if not hollow or row[5] or column[5] then
                used = used + 1
                local texture = self:Texture(used)
                texture:SetTexture(path)
                texture:SetTexCoord(column[3], column[4], row[3], row[4])
                texture:ClearAllPoints()
                texture:SetPoint("TOPLEFT", frame, row[1][1] .. column[1][1], column[1][2], -row[1][2])
                texture:SetPoint("BOTTOMRIGHT", frame, row[2][1] .. column[2][1], column[2][2], -row[2][2])
                if self.color then
                    texture:SetVertexColor(unpack(self.color))
                end
                if self.shown then
                    texture:Show()
                else
                    texture:Hide()
                end
            end
        end
    end
    for index = used + 1, #self.textures do
        self.textures[index]:Hide()
    end
    self.used = used
end

function Slice:SetPiece(name)
    local piece = Theme.Piece(name)
    if self.piece == piece then
        return
    end
    self.piece = piece
    self.pieceName = name
    self:Layout()
end

function Slice:SetVertexColor(r, g, b, a)
    self.color = { r, g, b, a or 1 }
    for index = 1, self.used or 0 do
        self.textures[index]:SetVertexColor(r, g, b, a or 1)
    end
end

function Slice:Show()
    self.shown = true
    for index = 1, self.used or 0 do
        self.textures[index]:Show()
    end
end

function Slice:Hide()
    self.shown = false
    for _, texture in ipairs(self.textures) do
        texture:Hide()
    end
end

--[[ Panels and headings ]]

local Panel = {}
Panel.__index = Panel

-- The box behind every block (list, source, preview, the sections, the
-- export text): sunk into the page, as big as `frame`.
function Theme.CreatePanel(frame, layer)
    local panel = setmetatable({ frame = frame, shown = true }, Panel)
    panel.rim = Theme.CreateSlice(frame, layer or "BACKGROUND")
    panel.rim:SetPiece("panel-rim")
    return panel
end

function Panel:SetAlpha(alpha)
    self.rim:SetVertexColor(1, 1, 1, alpha)
end

function Panel:Show()
    self.shown = true
    self.rim:Show()
end

function Panel:Hide()
    self.shown = false
    self.rim:Hide()
end

Theme.HEADING_HEIGHT = 22
Theme.HEADING_RISE = 24 -- a heading starts this far above the box it names
local HEADING_NOTE_GAP = 8
local HEADING_RULE_GAP = 10

-- A block's heading: gold words on the page, and a grey note after them.
-- Returns a frame with :SetText(text, note), as wide as its words, measured
-- again on every show: text measured before the heading joined a window at
-- another scale has another width. `ruled`: a quiet line runs on from the
-- words to the frame's right edge, which its owner places. `small`: the
-- flyout's, in small capitals.
function Theme.CreateHeading(parent, ruled, small)
    local heading = CreateFrame("Frame", nil, parent)
    local height = small and 18 or Theme.HEADING_HEIGHT
    heading:SetHeight(height)
    local text = heading:CreateFontString(nil, "OVERLAY", small and "QuintessenceFontCaption" or "QuintessenceFontHeading")
    text:SetPoint("TOPLEFT", heading, "TOPLEFT", 0, Theme.LabelY(text, height))
    text:SetJustifyH("LEFT")
    heading.text = text
    local note = heading:CreateFontString(nil, "OVERLAY", "QuintessenceFontNote")
    heading.note = note
    if ruled then
        heading.rule = Theme.CreateRule(heading)
    end
    -- A heading whose page is not the one in use: pale words.
    function heading:SetDull(dull)
        self.dull = dull
        self.text:SetTextColor(unpack(dull and Theme.colors.label or Theme.colors.heading))
    end
    function heading:SetText(value, noteText)
        self.label, self.noteLabel = value or "", noteText or ""
        self.text:SetText(small and string.upper(self.label) or self.label)
        self.note:SetText(self.noteLabel)
        local width = math.ceil(self.text:GetStringWidth() or 0)
        if self.noteLabel ~= "" then
            self.note:ClearAllPoints()
            self.note:SetPoint("TOPLEFT", self, "TOPLEFT", width + HEADING_NOTE_GAP, Theme.LabelY(self.note, height))
            width = width + HEADING_NOTE_GAP + math.ceil(self.note:GetStringWidth() or 0)
        end
        if self.rule then
            self.rule:ClearAllPoints()
            self.rule:SetPoint("LEFT", self, "LEFT", width + HEADING_RULE_GAP, 0)
            self.rule:SetPoint("RIGHT", self, "RIGHT", 0, 0)
        else
            self:SetWidth(width)
        end
    end
    function heading:GetText()
        return self.label
    end
    heading:HookScript("OnShow", function(self)
        self:SetText(self.label, self.noteLabel)
    end)
    return heading
end

-- A slider's thumb from a piece, at the piece's size: the file through
-- SetThumbTexture, the coordinates on the texture it makes. Returns that
-- texture. Called again, swaps the piece (a hover look).
function Theme.SetThumbPiece(slider, name)
    local piece = Theme.Piece(name)
    slider:SetThumbTexture(PATH .. piece[1])
    local thumb = slider.GetThumbTexture and slider:GetThumbTexture()
    if thumb and thumb.SetTexCoord then
        thumb:SetTexCoord(piece[2], piece[3], piece[4], piece[5])
        thumb:SetWidth(piece[6])
        thumb:SetHeight(piece[7])
    end
    return thumb
end

--[[ Scrollbars ]]

-- Re-arts a UIPanelScrollBarTemplate slider (track, thumb, arrows). The
-- slider must be ours (created by a WMC widget), never a pooled one.
-- The slider's own thumb is one stretched texture, so it stays invisible and
-- carries a frame with the drawn one, whose length shows how much of the
-- content is in view (Theme.SetThumbShare).
Theme.SCROLLBAR_WIDTH = 17
Theme.SCROLL_ARROW_HEIGHT = 15
local THUMB_MIN, THUMB_DEFAULT = 34, 66

local function layoutThumb(slider)
    local track = slider:GetHeight() or 0
    local length = THUMB_DEFAULT
    if slider.wmcShare then
        length = math.floor(track * math.min(1, slider.wmcShare) + 0.5)
    end
    length = math.max(THUMB_MIN, length)
    if track > 0 then
        length = math.min(length, track)
    end
    slider.wmcThumb:SetHeight(length)
    slider.wmcGrip:SetHeight(length)
    -- The client places a thumb only when the value changes: one that grew
    -- or whose track shrank would reach past the track. The value goes away
    -- and back, unheard.
    if slider.wmcLength == length and slider.wmcTrackHeight == track then
        return
    end
    slider.wmcLength, slider.wmcTrackHeight = length, track
    local low, high = slider:GetMinMaxValues()
    local value = slider:GetValue()
    if low and high and high > low and value then
        local handler = slider:GetScript("OnValueChanged")
        slider:SetScript("OnValueChanged", nil)
        slider:SetValue(value > low and low or high)
        slider:SetValue(value)
        slider:SetScript("OnValueChanged", handler)
    end
end

-- share: the part of the content in view, 0 to 1.
function Theme.SetThumbShare(slider, share)
    slider.wmcShare = share
    if slider.wmcThumb then
        layoutThumb(slider)
    end
end

-- The drawn thumb follows the cursor from wherever it is taken hold of: a
-- slider of its own moves its thumb's middle to the cursor, so a long thumb
-- held by its upper half at the top would not move.
local function Grip_OnUpdate(grip)
    local slider = grip.slider
    local low, high = slider:GetMinMaxValues()
    local travel = (slider:GetHeight() or 0) - (grip:GetHeight() or 0)
    if travel <= 0 or not high or high <= low then
        return
    end
    local _, y = GetCursorPosition()
    local moved = (grip.dragY - y) / slider:GetEffectiveScale()
    slider:SetValue(math.max(low, math.min(high, grip.dragValue + moved / travel * (high - low))))
end

local function Grip_Look(grip)
    grip.slice:SetPiece((grip.hovered or grip.dragY) and "scroll-thumb-hover" or "scroll-thumb")
end

local function Grip_Release(grip)
    grip.dragY, grip.dragValue = nil, nil
    grip:SetScript("OnUpdate", nil)
    Grip_Look(grip)
end

local function Grip_OnMouseDown(grip, button)
    if button ~= "LeftButton" then
        return
    end
    local _, y = GetCursorPosition()
    grip.dragY, grip.dragValue = y, grip.slider:GetValue()
    grip:SetScript("OnUpdate", Grip_OnUpdate)
    Grip_Look(grip)
end

function Theme.SkinScrollBar(slider, upButton, downButton)
    if not slider then
        return
    end
    local arrow = Theme.SCROLL_ARROW_HEIGHT
    slider:SetWidth(Theme.SCROLLBAR_WIDTH)
    if not slider.wmcTrack then
        -- One well for the track and the arrows at its ends.
        local track = Theme.CreateSlice(slider, "BORDER")
        track:SetOutset(0, 0, arrow, arrow)
        track:SetPiece("scroll-track")
        slider.wmcTrack = track
        slider:SetThumbTexture(PATH .. Theme.Piece("scroll-thumb")[1])
        local thumb = slider:GetThumbTexture()
        thumb:SetWidth(Theme.SCROLLBAR_WIDTH)
        thumb:SetAlpha(0)
        slider.wmcThumb = thumb
        local grip = CreateFrame("Frame", nil, slider)
        grip:SetWidth(Theme.SCROLLBAR_WIDTH)
        grip:SetPoint("CENTER", thumb, "CENTER", 0, 0)
        grip.slice = Theme.CreateSlice(grip, "ARTWORK")
        local ridges = grip:CreateTexture(nil, "OVERLAY")
        Theme.PlacePiece(ridges, "scroll-grip", grip)
        slider.wmcGrip = grip
        local setLevel = slider.SetFrameLevel
        function slider:SetFrameLevel(level)
            setLevel(self, level)
            grip:SetFrameLevel(level + 1)
        end
        layoutThumb(slider)
        grip.slice:SetPiece("scroll-thumb")
        Theme.WatchSize(slider, function() layoutThumb(slider) end)
        grip.slider = slider
        grip:EnableMouse(true)
        grip:SetScript("OnMouseDown", Grip_OnMouseDown)
        grip:SetScript("OnMouseUp", Grip_Release)
        grip:SetScript("OnHide", Grip_Release)
        for _, frame in ipairs({ slider, grip }) do
            frame:HookScript("OnEnter", function() grip.hovered = true Grip_Look(grip) end)
            frame:HookScript("OnLeave", function() grip.hovered = nil Grip_Look(grip) end)
        end
        slider:EnableMouse(true)
    end
    for _, entry in ipairs({ { upButton, "scroll-up" }, { downButton, "scroll-down" } }) do
        local button, prefix = entry[1], entry[2]
        if button then
            button:SetWidth(Theme.SCROLLBAR_WIDTH)
            button:SetHeight(arrow)
            Theme.SetButtonPiece(button, "Normal", prefix .. "-normal")
            Theme.SetButtonPiece(button, "Pushed", prefix .. "-pressed")
            Theme.SetButtonPiece(button, "Disabled", prefix .. "-disabled")
            Theme.SetButtonPiece(button, "Highlight", prefix .. "-hover")
        end
    end
end

-- A text area (TextArea.lua) keeps its scrollbar OUTSIDE its box, in a
-- column at its right: gap + bar + a small margin. Every other full-width
-- block of the editor (the Button / Forms / State sections) stops the same
-- distance short of the right edge, so all boxes share one left and one
-- right edge whether or not a text area's bar is showing.
Theme.TEXTAREA_BAR_GAP = 4
Theme.TEXTAREA_BAR_MARGIN = 2
Theme.BOX_RIGHT_INSET = Theme.TEXTAREA_BAR_GAP + Theme.SCROLLBAR_WIDTH + Theme.TEXTAREA_BAR_MARGIN

-- The two global-name lookups a UIPanelScrollBarTemplate slider needs.
function Theme.ScrollBarButtons(slider)
    local name = slider and slider.GetName and slider:GetName()
    if not name then
        return nil, nil
    end
    return _G[name .. "ScrollUpButton"], _G[name .. "ScrollDownButton"]
end

--[[ Window frames ]]

-- Content insets inside each window frame (units from the window's edge):
-- the main window's page, right of the tabs and under the title band.
Theme.CONTENT_INSETS = {
    main = { left = 75, right = 5, top = 51, bottom = 5 },
}

function Theme.FrameData(style)
    return data.frames[style]
end

-- Units the frame art rises above the window's top edge, which the window's
-- screen clamp has to include.
function Theme.ArtAbove(style)
    return math.max(0, -data.frames[style].plaque[2])
end

-- Builds the static art of a window frame: a non-interactive layer over the
-- window, under its content and its close button. Its shade, over them all, is
-- a modal veil's darkening (Theme.DimFrame). Returns the art frame.
Theme.FRAME_ART_LEVEL = 1 -- over the window; its content is one above
Theme.FRAME_SHADE_LEVEL = 23
function Theme.BuildFrameArt(frame, style)
    local art = CreateFrame("Frame", nil, frame)
    art:SetAllPoints(frame)
    art:SetFrameLevel(frame:GetFrameLevel() + Theme.FRAME_ART_LEVEL)
    art.frameTiles = {}
    for index, tile in ipairs(data.frames[style].tiles) do
        local file, l, r, t, b, x, y, w, h = unpack(tile)
        local texture = art:CreateTexture(nil, "ARTWORK")
        texture:SetTexture(PATH .. file)
        texture:SetTexCoord(l, r, t, b)
        texture:SetWidth(w)
        texture:SetHeight(h)
        texture:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -y)
        art.frameTiles[index] = texture
    end
    frame.wmcArts = frame.wmcArts or {}
    table.insert(frame.wmcArts, art)
    local dim = CreateFrame("Frame", nil, art)
    dim:SetAllPoints(frame)
    dim:SetFrameLevel(frame:GetFrameLevel() + Theme.FRAME_SHADE_LEVEL)
    local shade = dim:CreateTexture(nil, "OVERLAY")
    shade:SetAllPoints(frame)
    shade:SetTexture(0, 0, 0, 1)
    shade:SetVertexColor(0, 0, 0, Theme.VEIL_ALPHA)
    shade:Hide()
    art.shades = { shade }
    return art
end

-- Darkens a themed window (its frame art's shade) while a modal popup's veil
-- is over it. Calls nest: the window stays dark until every `true` has had
-- its `false`.
function Theme.DimFrame(frame, dimmed)
    frame.wmcDimCount = math.max(0, (frame.wmcDimCount or 0) + (dimmed and 1 or -1))
    local on = frame.wmcDimCount > 0
    for _, art in ipairs(frame.wmcArts or {}) do
        for _, shade in ipairs(art.shades) do
            if on then shade:Show() else shade:Hide() end
        end
    end
end

--[[ Background ]]

-- The dark-iron texture, laid as a grid of BACKGROUND_TILE-unit textures
-- from a rectangle's top-left corner. Not a tiled backdrop: a backdrop
-- tiles by texture coordinates above 1, and the 3.3.5 client clamps those
-- vertically instead of wrapping (the last texel row is smeared down into
-- vertical bars). Each texture here shows at most one whole copy, every other
-- one mirrored, so the copies meet without seams; the last column and row are
-- cropped with coordinates <= 1.
Theme.BACKGROUND_TILE = 256

local Background = {}
Background.__index = Background

function Theme.CreateBackground(frame, layer, subLevel)
    return setmetatable({ frame = frame, layer = layer or "BACKGROUND", subLevel = subLevel or -8,
        textures = {}, used = 0 }, Background)
end

-- Fills the rectangle `width` x `height` whose top-left corner is `left`,
-- `top` units right of and below the frame's top-left corner.
function Background:Layout(left, top, width, height)
    local size = Theme.BACKGROUND_TILE
    local path = PATH .. data.background
    width, height = math.max(0, math.floor(width)), math.max(0, math.floor(height))
    local used = 0
    for y = 0, height - 1, size do
        local h = math.min(size, height - y)
        for x = 0, width - 1, size do
            local w = math.min(size, width - x)
            used = used + 1
            local texture = self.textures[used]
            if not texture then
                texture = self.frame:CreateTexture(nil, self.layer)
                if texture.SetDrawLayer then
                    texture:SetDrawLayer(self.layer, self.subLevel)
                end
                self.textures[used] = texture
            end
            texture:SetTexture(path)
            local left0, right0, top0, bottom0 = 0, w / size, 0, h / size
            if x / size % 2 == 1 then
                left0, right0 = 1, 1 - right0
            end
            if y / size % 2 == 1 then
                top0, bottom0 = 1, 1 - bottom0
            end
            texture:SetTexCoord(left0, right0, top0, bottom0)
            texture:ClearAllPoints()
            texture:SetPoint("TOPLEFT", self.frame, "TOPLEFT", left + x, -(top + y))
            texture:SetWidth(w)
            texture:SetHeight(h)
            texture:Show()
        end
    end
    for index = used + 1, #self.textures do
        self.textures[index]:Hide()
    end
    self.used = used
    self.rect = { left, top, width, height }
end

function Background:SetVertexColor(r, g, b, a)
    for index = 1, self.used do
        self.textures[index]:SetVertexColor(r, g, b, a or 1)
    end
end

function Background:Show()
    for index = 1, self.used do
        self.textures[index]:Show()
    end
end

function Background:Hide()
    for _, texture in ipairs(self.textures) do
        texture:Hide()
    end
end

-- The tiled dark-iron interior of a window, inset to the rails' centre
-- lines (the window has a fixed size per style).
function Theme.ApplyBackground(frame, style)
    local frameData = data.frames[style]
    local inset = frameData.inset
    if frame.SetBackdrop then
        frame:SetBackdrop(nil) -- an older build's tiled backdrop
    end
    frame.wmcBackground = frame.wmcBackground or Theme.CreateBackground(frame)
    frame.wmcBackground:Layout(inset, inset, frameData.width - 2 * inset, frameData.height - 2 * inset)
    return frame.wmcBackground
end

--[[ Popup look ]]

-- A popup's page on `body`: the windows' stone and a thin frame, its shadow
-- part of it. kind: "popup" (the small windows': bright brass and a wide
-- shadow, to stand off from the window under it), "slim" (grey: tooltips,
-- menus) or "flat" (the flyout's). Its parts lie below
-- ARTWORK's text and OVERLAY.
-- The stone ends under the frame's lines, not beside them: a size a hair
-- under a whole number loses a unit.
local POPUP_STONE = 1
function Theme.CreatePopupPage(body, kind)
    local page = {}
    page.iron = Theme.CreateBackground(body, "BORDER", 0)
    page.frame = Theme.CreateSlice(body, "ARTWORK")
    page.frame:SetHollow(true)
    page.frame:SetPiece((kind or "popup") .. "-frame")
    local function layout(width, height)
        page.iron:Layout(POPUP_STONE, POPUP_STONE, width - 2 * POPUP_STONE, height - 2 * POPUP_STONE)
    end
    Theme.WatchSize(body, layout)
    layout(body:GetWidth() or 0, body:GetHeight() or 0)
    return page
end

-- The small windows' geometry, in units: what is in one keeps POPUP_PAD from
-- its sides and POPUP_BOTTOM from its foot, starts POPUP_CONTENT_TOP down,
-- under the title, and leaves POPUP_BUTTON_GAP over its row of buttons.
Theme.POPUP_PAD = 16
Theme.POPUP_CONTENT_TOP = 44
Theme.POPUP_BUTTON_GAP = 16
Theme.POPUP_BOTTOM = 16
Theme.POPUP_TITLE_HEIGHT = 36 -- the room the title and its line take

-- Windows in the popups' look instead of a frame (WMC-Window's popup look:
-- the small windows' page, its title the drag handle, a plain X at its end):
-- their size and content insets.
Theme.POPUP_FRAMES = {
    text = { width = 524, height = 380,
        insets = { left = Theme.POPUP_PAD, right = Theme.POPUP_PAD, top = Theme.POPUP_CONTENT_TOP,
            bottom = Theme.POPUP_BOTTOM } },
}

-- A small window's title on `body`: gold words and a thin line to the right
-- side, `room` units short of it. Returns the words' font string.
-- The middle is at half a unit: the line, the second of its piece's three
-- units, then lies on a whole one.
local TITLE_MIDDLE = 20.5
local TITLE_GAP = 10
function Theme.CreatePopupTitle(body, room)
    local title = body:CreateFontString(nil, "OVERLAY", "QuintessenceFontHeading")
    title:SetPoint("LEFT", body, "TOPLEFT", Theme.POPUP_PAD, -TITLE_MIDDLE)
    title:SetJustifyH("LEFT")
    title.line = Theme.CreateRule(body)
    title.line:SetPoint("LEFT", title, "RIGHT", TITLE_GAP, 0)
    title.line:SetPoint("RIGHT", body, "TOPRIGHT", -Theme.POPUP_PAD - (room or 0), -TITLE_MIDDLE)
    return title
end

-- A small window's look on `popup` (the table its parts are kept in): the
-- page on popup.body, a child of `frame` under everything else, and
-- popup.title with its name.
function Theme.CreatePopupLook(popup, frame, name)
    local body = CreateFrame("Frame", nil, frame)
    body:SetAllPoints(frame)
    popup.body = body
    popup.look = Theme.CreatePopupPage(body)
    popup.title = Theme.CreatePopupTitle(body)
    popup.title:SetText(name or "")
end

-- The letters on a keycap: dark, as cut into its face, which lies above the
-- cap's skirt.
Theme.CAP_FACE = 1.5
function Theme.CreateCapText(cap)
    local text = cap:CreateFontString(nil, "OVERLAY", "QuintessenceFontHighlight")
    text:SetPoint("LEFT", cap, "LEFT", 4, Theme.CAP_FACE)
    text:SetPoint("RIGHT", cap, "RIGHT", -4, Theme.CAP_FACE)
    text:SetJustifyH("CENTER")
    text:SetTextColor(unpack(Theme.colors.carved))
    text:SetShadowOffset(0, 0)
    return text
end

-- A square icon's slot: its brass ring over `frame`, an icon's button, and
-- the lit one while it is selected. The icon goes SLOT_RIM inside it.
-- :SetEmpty() is for a slot with no icon: a shaded well.
Theme.SLOT_SIZE = Theme.PieceSize("slot")
Theme.SLOT_RIM = 3
function Theme.CreateSlotRing(frame)
    local ring = frame:CreateTexture(nil, "OVERLAY")
    Theme.PlacePiece(ring, "slot", frame)
    function ring:SetSelected(selected)
        Theme.PlacePiece(self, selected and "slot-selected" or "slot", frame)
    end
    function ring:SetEmpty()
        Theme.PlacePiece(self, "slot-empty", frame)
    end
    return ring
end

-- The quiet rule between a page's groups, on `parent` between `left` and
-- `right` units from its sides; anchor its top with SetPoint.
function Theme.CreateRule(parent)
    local rule = CreateFrame("Frame", nil, parent)
    rule:SetHeight(select(2, Theme.PieceSize("divider")))
    rule.slice = Theme.CreateSlice(rule, "ARTWORK")
    rule.slice:SetPiece("divider")
    return rule
end

-- The darker column at the left of a page, `width` units wide, and the line
-- where it ends. :SetWidth(units) moves its end.
local COLUMN_SHADE = 0.28
function Theme.CreateColumn(page, width)
    local column = { shade = page:CreateTexture(nil, "BACKGROUND"), edge = page:CreateTexture(nil, "BORDER") }
    column.shade:SetTexture(0, 0, 0, 1)
    column.shade:SetVertexColor(0, 0, 0, COLUMN_SHADE)
    Theme.SetPiece(column.edge, "column-edge")
    column.edge:SetWidth((Theme.PieceSize("column-edge")))
    function column:SetWidth(units)
        self.shade:ClearAllPoints()
        self.shade:SetPoint("TOPLEFT", page, "TOPLEFT", 2, 0)
        self.shade:SetPoint("BOTTOMRIGHT", page, "BOTTOMLEFT", units, 0)
        self.edge:ClearAllPoints()
        self.edge:SetPoint("TOPLEFT", page, "TOPLEFT", units - 5, 0)
        self.edge:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", units - 5, 0)
    end
    column:SetWidth(width)
    return column
end

-- The dark veil over a window while a modal popup is open.
Theme.VEIL_ALPHA = 0.55

-- Rectangle helpers: data rects are { x0, y0, x1, y1 } in units from the
-- window's top-left, y down.
function Theme.Rect(style, field)
    return unpack(data.frames[style][field])
end
