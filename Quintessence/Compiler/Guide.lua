local addon = WMacroCompiler
local AceGUI = LibStub("AceGUI-3.0")
local Theme = addon.Theme

--[[-----------------------------------------------------------------------------
Guide: the in-game guide ("Arcanum"). Its pages are GuideData.lua, which
tools/build_guide.py generates from guide-draft.md (the master copy).

It is the window's Guide page (addon.UI's), or, with "Open beside", a window
of its own next to that one, to read while working in it; one or the other:
the Guide tab brings it back into the window. Both show the same page, each
through a view (View): the topics at the left, and the open page: its
number and title on a plate, its blocks on a dark sheet, scrolled,
and under it previous / next and where the page stands among them all.

The guide has four parts: the Compiler's pages, the Macros page's, the
loadouts', and what all share (page.part). The topics have a header per part; a
click on it opens the part's first page.

The window beside: a frame like the main window's (ThemeData's "guide",
drawn at its full width; a narrower one draws each half from its own side,
see LayoutFrame), its name on the title band (the drag handle when the
window is free). Below COMPACT_WIDTH its topics are their numbers alone.

Its placement: docked to the right of the main window, clear
of its art, their tops level, anchored to it so it follows when that is
dragged. If the pair would run off the right edge, the main
window slides left (back when the guide closes); if there is still no room,
the guide narrows to MIN_WIDTH; below that it opens free, overlapping the
main window's right side, draggable, its position remembered. When the main
window closes, it stays, on its own. Escape closes the guide first, then the
main window.

"Try it" opens a page's example as a new, unsaved GENERAL template on the
Compiler page and sets its Preview-as line (UI:OpenExample).

  Guide:Open(page), :OpenBeside(page), :Toggle(page), :Hide() (the window
  beside), :IsShown() (either), :ShowPage(index), :Try(page, block, state)
  .page; .pageView, .besideView (each .rows, .parts, .pool ...); .frame,
  .mode ("docked", "free", "alone"): the window beside
-------------------------------------------------------------------------------]]
local Guide = { page = 1 }
addon.Guide = Guide

local PAGES = addon.GuideData

-- The guide's parts, in their pages' order (page.part).
local PARTS = {
    compiler = { label = "Compiler", icon = "guide-part-compiler" },
    macros = { label = "Macros", icon = "guide-part-macros" },
    loadouts = { label = "Loadouts", icon = "guide-part-loadouts" },
    quintessence = { label = "Quintessence", icon = "guide-part-quintessence" },
}

local WIDTH = 720
local MIN_WIDTH = 560
-- Below this width the topic list is a column of page numbers.
local COMPACT_WIDTH = 640
-- What lies under the title band and inside the frame, in units from the
-- window's edges.
local INSIDE = { left = 5, right = 5, top = 51, bottom = 5 }
-- On it, the topics' column, and the open page's margins.
local LIST_LEFT, LIST_FOOT = 13, 12
local COMPACT_LEFT = 9
local BOX_LEFT, BOX_RIGHT, BOX_TOP = 11, 9, 9
-- On the title band: the name's top, the lines beside it, the room they keep
-- from the name, from the window's left side and from its right one.
local NAME_TOP, NAME_LINE_TOP = 7, 24
local NAME_ROOM, NAME_LINE_LEFT, NAME_LINE_RIGHT = 10, 21, 49
local LIST_WIDTH = 186
local COMPACT_LIST = 26
-- The window's page: the darker column and the topics on it, and the open
-- page beside them.
local COLUMN_WIDTH = 258
local PAGE_LIST = { 13, 0, 232, 630 }
local PAGE_BOX = { 269, 9, 628, 621 }
-- The topics: a part's header, then its rows.
local PART_TOP, PART_HEIGHT, PART_ROOM = 2, 20, 26
local PART_GAP = 2              -- above every header but the first
local PART_LABEL_X = 24
local ROW_STEP = 26
-- The open page: its plate, the sheet, the foot.
local CHAPTER_HEIGHT = 42
local SHEET_GAP = 10
local FOOTER_HEIGHT = 26
local DASH_WIDTH, DASH_STEP = 9, 12
local DASH_HERE, DASH_READ, DASH_AHEAD = { 0.906, 0.667, 0.290 }, { 0.725, 0.494, 0.235 }, { 0.2, 0.192, 0.18 }
-- The sheet: its text's margins (the scrollbar's column in the right one),
-- and how far in the scroll area starts.
local SHEET_LEFT, SHEET_RIGHT, SHEET_TOP = 18, 38, 8
local SHEET_EDGE, SHEET_BLEED = 4, 4
local SCROLL_STEP = 40
local SHEET_RULE = { 0.29, 0.26, 0.22 }
local SHEET_BAND = { 0.145, 0.135, 0.122 }
local SHEET_BULLET = { 0.725, 0.494, 0.235 }
local DOCK_GAP = 4
-- The page's blocks.
local BLOCK_GAP = 10
local LINE_GAP = 4
local HEADING_GAP, HEADING_RULE_GAP = 6, 10
local LIST_INDENT, LIST_ITEM_GAP = 18, 5
local BADGE, BADGE_INDENT = 19, 28
local CELL_PAD_X, CELL_PAD_Y = 12, 5
local CODE_PAD_X, CODE_PAD_Y, CODE_GAP = 16, 9, 2
local CODE_STRIP = { 0.725, 0.494, 0.235 }
local TRY_HEIGHT, TRY_LEFT = 34, 50
local STATE_HEIGHT, STATE_PAD, STATE_GAP = 22, 8, 8

local NAME = "WMCGuideWindow"
-- The main window's UISpecialFrames entry, and what it points at while the
-- guide is beside it: nothing (no such global), so one Escape closes only
-- the guide.
local MAIN_ESCAPE, MAIN_ESCAPE_BLOCKED = "WMCMainWindow", "WMCMainWindowAfterGuide"

local function settings()
    local db = addon.db and addon.db.settings
    if not db then
        return nil
    end
    db.guide = db.guide or {}
    return db.guide
end

local function pieceHeight(name)
    return select(2, Theme.PieceSize(name))
end

local function textHeight(fontString, fallback)
    local value = fontString.GetStringHeight and fontString:GetStringHeight()
    return (type(value) == "number" and value > 0) and math.ceil(value) or (fallback or 14)
end

-- How far the main window's art reaches past its right edge: the art's own
-- edge (reach), else its tiles' edge.
local function mainOverhang()
    local frameData = Theme.FrameData("main")
    if frameData.reach then
        return math.max(0, frameData.reach - frameData.width)
    end
    local right = frameData.width
    for _, list in ipairs({ frameData.tiles, frameData.side or {}, frameData.housing or {} }) do
        for _, tile in ipairs(list) do
            right = math.max(right, tile[6] + tile[8])
        end
    end
    return right - frameData.width
end

Guide.MainOverhang, Guide.DOCK_GAP = mainOverhang, DOCK_GAP

local function mainWindow()
    return addon.UI and addon.UI.window
end

local function mainFrame()
    local window = mainWindow()
    return window and window.frame or nil
end

local function mainShown()
    local frame = mainFrame()
    return frame ~= nil and frame:IsShown()
end

--[[ Escape order ]]

-- Blocks the main window's Escape entry while the guide is shown.
-- Restoring waits a frame: CloseSpecialWindows is still walking the list
-- when the guide hides, and must not reach the main window on the same key
-- press.
local escapeFrame = CreateFrame("Frame")
escapeFrame:Hide()
local function setMainEscape(blocked)
    if not UISpecialFrames then
        return
    end
    local from, to = MAIN_ESCAPE_BLOCKED, MAIN_ESCAPE
    if blocked then
        from, to = to, from
    end
    for index, entry in ipairs(UISpecialFrames) do
        if entry == from then
            UISpecialFrames[index] = to
        end
    end
end
escapeFrame:SetScript("OnUpdate", function(frame)
    frame:Hide()
    if not (Guide.frame and Guide.frame:IsShown()) then
        setMainEscape(false)
    end
end)
Guide.escapeFrame = escapeFrame

--[[ Small parts ]]

local function pieceTexture(parent, piece, layer)
    local texture = parent:CreateTexture(nil, layer or "ARTWORK")
    Theme.SetPiece(texture, piece)
    local width, height = Theme.PieceSize(piece)
    texture:SetWidth(width)
    texture:SetHeight(height)
    return texture
end

--[[ The view: the topics, the open page and its foot. The window's page has
one and the guide's own window another; both show Guide.page. ]]

local View = {}
View.__index = View

local function createView(frame, barName, beside)
    local view = setmetatable({ frame = frame, rows = {}, parts = {}, dashes = {} }, View)
    for index, page in ipairs(PAGES) do
        view.rows[index] = view:CreateRow(index, page)
        local last = view.parts[#view.parts]
        if last and last.key == page.part then
            last.last = index
        else
            local part = { key = page.part, first = index, last = index }
            part.header = view:CreatePartHeader(part)
            view.parts[#view.parts + 1] = part
        end
    end

    -- The page's plate: its number on the bone end, its title.
    local header = CreateFrame("Frame", nil, frame)
    header:SetHeight(CHAPTER_HEIGHT)
    Theme.CreateSlice(header, "BACKGROUND"):SetPiece("guide-chapter")
    local number = header:CreateFontString(nil, "OVERLAY", "QuintessenceFontChapter")
    number:SetPoint("CENTER", header, "LEFT", 28, 0)
    local title = header:CreateFontString(nil, "OVERLAY", "QuintessenceFontHeader")
    title:SetPoint("LEFT", header, "LEFT", 78, 0)
    title:SetHeight(24)
    title:SetJustifyH("LEFT")
    if beside then
        title:SetPoint("RIGHT", header, "RIGHT", -8, 0)
    else
        local button = Theme.CreateIconButton(header)
        button:SetIcon("guide-beside")
        button:SetPoint("RIGHT", header, "RIGHT", -9, 0)
        button:SetScript("OnClick", function() Guide:OpenBeside() end)
        button:SetScript("OnEnter", function()
            addon.Tooltip:SetOwner(button, "ANCHOR_LEFT")
            addon.Tooltip:SetText("Open beside")
            addon.Tooltip:AddLine("The guide in a window of its own, beside this one.", nil, nil, nil, true)
            addon.Tooltip:Show()
        end)
        button:SetScript("OnLeave", function() addon.Tooltip:Hide() end)
        local label = header:CreateFontString(nil, "OVERLAY", "QuintessenceFontNormal")
        label:SetPoint("RIGHT", button, "LEFT", -10, 0)
        label:SetText("Open beside")
        title:SetPoint("RIGHT", label, "LEFT", -8, 0)
        view.besideButton = button
    end
    view.header, view.headerNumber, view.headerTitle = header, number, title

    -- The sheet, and the page's blocks in a scroll area on it.
    local sheet = CreateFrame("Frame", nil, frame)
    Theme.CreateSlice(sheet, "BACKGROUND"):SetPiece("guide-sheet")
    sheet:EnableMouseWheel(true)
    sheet:SetScript("OnMouseWheel", function(_, delta)
        view:Scroll(-delta * SCROLL_STEP)
    end)
    view.sheet = sheet
    local scroll = CreateFrame("ScrollFrame", nil, sheet)
    local holder = CreateFrame("Frame", nil, scroll)
    holder:SetWidth(1)
    holder:SetHeight(1)
    scroll:SetScrollChild(holder)
    -- In from the scroll area's edges, which would cut the plates' shadows.
    local content = CreateFrame("Frame", nil, holder)
    content:SetPoint("TOPLEFT", holder, "TOPLEFT", SHEET_BLEED, 0)
    content:SetWidth(1)
    content:SetHeight(1)
    -- The page's text and icons, on their own frame. Text on a plate or in
    -- a box is made on that one's own frame instead (View:Plate): frame
    -- levels set at creation do not reliably keep one frame above another
    -- later, but within one frame OVERLAY text always draws over the
    -- BACKGROUND art.
    local textLayer = CreateFrame("Frame", nil, content)
    textLayer:SetAllPoints(content)
    textLayer:SetFrameLevel(content:GetFrameLevel() + 3)
    view.textLayer = textLayer
    local bar = CreateFrame("Slider", barName, sheet, "UIPanelScrollBarTemplate")
    bar:SetScript("OnValueChanged", nil)
    bar:SetMinMaxValues(0, 0)
    bar:SetValueStep(1)
    bar:SetValue(0)
    bar:Hide()
    local up, down = Theme.ScrollBarButtons(bar)
    Theme.SkinScrollBar(bar, up, down)
    bar:SetPoint("TOPRIGHT", sheet, "TOPRIGHT", -4, -(6 + Theme.SCROLL_ARROW_HEIGHT))
    bar:SetPoint("BOTTOMRIGHT", sheet, "BOTTOMRIGHT", -4, 6 + Theme.SCROLL_ARROW_HEIGHT)
    if up then
        up:SetScript("OnClick", function() view:Scroll(-SCROLL_STEP) end)
    end
    if down then
        down:SetScript("OnClick", function() view:Scroll(SCROLL_STEP) end)
    end
    bar:SetScript("OnValueChanged", function(_, value)
        view:SetScroll(value)
    end)
    view.scroll, view.holder, view.content = scroll, holder, content
    view.bar, view.upButton, view.downButton = bar, up, down

    -- The foot: previous, where this page stands among them all, next.
    local footer = CreateFrame("Frame", nil, frame)
    footer:SetHeight(FOOTER_HEIGHT)
    local function arrow(piece, side, step)
        local button = Theme.CreateIconButton(footer)
        button:SetIcon(piece)
        Theme.SetButtonPiece(button, "Disabled", piece .. "-disabled")
        button:SetPoint(side, footer, side, 0, 0)
        button:SetScript("OnClick", function()
            Guide:ShowPage(Guide.page + step)
        end)
        return button
    end
    view.prevButton = arrow("guide-prev", "LEFT", -1)
    view.nextButton = arrow("guide-next", "RIGHT", 1)
    local count = footer:CreateFontString(nil, "OVERLAY", "QuintessenceFontNormal")
    count:SetPoint("CENTER", footer, "TOP", 0, -8)
    for index = 1, #PAGES do
        local dash = footer:CreateTexture(nil, "ARTWORK")
        dash:SetTexture(1, 1, 1, 1)
        dash:SetWidth(DASH_WIDTH)
        dash:SetHeight(3)
        dash:SetPoint("TOP", footer, "TOP", (index - (#PAGES + 1) / 2) * DASH_STEP, -21)
        view.dashes[index] = dash
    end
    view.footer, view.pageCount = footer, count

    -- Pools for the page's parts (reused page to page).
    view.pool = { fonts = {}, textures = {}, plates = {}, buttons = {} }
    view.probe = frame:CreateFontString(nil, "OVERLAY")
    view.probe:Hide()
    return view
end

-- A page's row in the topics: its number and its short title; the open
-- one's on a plate with a bone end. Compact: the number alone, the title in
-- a tooltip.
function View:CreateRow(index, page)
    local row = CreateFrame("Button", nil, self.frame)
    row.plate = Theme.CreateSlice(row, "BACKGROUND")
    row.plate:SetPiece("guide-topic-on")
    local number = row:CreateFontString(nil, "OVERLAY", "QuintessenceFontNote")
    number:SetText(tostring(index))
    row.number = number
    local text = row:CreateFontString(nil, "OVERLAY", "QuintessenceFontHighlight")
    text:SetPoint("LEFT", row, "LEFT", 38, 0)
    text:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    -- One line: a label too long for the row is cut short, not wrapped.
    text:SetHeight(16)
    text:SetJustifyH("LEFT")
    text:SetText(page.short)
    row.text = text
    row:SetScript("OnEnter", function()
        self:UpdateRow(index, true)
        if self.compact then
            addon.Tooltip:SetOwner(row, "ANCHOR_RIGHT")
            addon.Tooltip:SetText(index .. ". " .. page.title)
            addon.Tooltip:Show()
        end
    end)
    row:SetScript("OnLeave", function()
        self:UpdateRow(index)
        addon.Tooltip:Hide()
    end)
    row:SetScript("OnClick", function()
        Guide:ShowPage(index)
    end)
    return row
end

-- A part's header: its symbol, its name and a rule (compact: the symbol
-- alone, its name in a tooltip). Opens the part's first page.
function View:CreatePartHeader(part)
    local meta = PARTS[part.key] or { label = part.key, icon = "guide-part-compiler" }
    local header = CreateFrame("Button", nil, self.frame)
    header:SetHeight(PART_HEIGHT)
    local icon = pieceTexture(header, meta.icon)
    icon:SetPoint("LEFT", header, "LEFT", 0, 0)
    local label = Theme.CreateHeading(header, true, true)
    label:SetPoint("LEFT", header, "LEFT", PART_LABEL_X, 0)
    label:SetPoint("RIGHT", header, "RIGHT", 0, 0)
    label:SetText(meta.label)
    header.label = label
    header:SetScript("OnEnter", function()
        if self.compact then
            addon.Tooltip:SetOwner(header, "ANCHOR_RIGHT")
            addon.Tooltip:SetText(meta.label)
            addon.Tooltip:Show()
        end
    end)
    header:SetScript("OnLeave", function()
        addon.Tooltip:Hide()
    end)
    header:SetScript("OnClick", function()
        Guide:ShowPage(part.first)
    end)
    return header
end

function View:UpdateRow(index, hovered)
    local row = self.rows[index]
    local selected = index == Guide.page
    if selected or hovered then
        row.plate:SetPiece(not selected and "key-row-hover" or self.compact and "guide-mark-on" or "guide-topic-on")
        row.plate:Show()
    else
        row.plate:Hide()
    end
    row.number:SetFontObject(selected and "QuintessenceFontButtonDark" or "QuintessenceFontNote")
    row.number:ClearAllPoints()
    if selected or self.compact then
        row.number:SetPoint("CENTER", row, "LEFT", self.compact and COMPACT_LIST / 2 or 15, 0)
    else
        row.number:SetPoint("RIGHT", row, "LEFT", 22, 0)
    end
    row.text:SetTextColor(unpack(selected and Theme.colors.ink or Theme.colors.text))
end

-- Lays out the topics and the page in their boxes ({ x, y, width, height }
-- from the frame's top left). `compact`: the topics by their numbers.
function View:Layout(list, page, compact)
    self.compact = compact
    local frame = self.frame
    -- The rows close up when the list would run past its box.
    local x, y, width, height = unpack(list)
    local headers = #self.parts * PART_ROOM + (#self.parts - 1) * PART_GAP
    local step = math.min(ROW_STEP, math.floor((height - headers) / #PAGES))
    for partIndex, part in ipairs(self.parts) do
        if partIndex > 1 then
            y = y + PART_GAP
        end
        local header = part.header
        header:ClearAllPoints()
        header:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -(y + PART_TOP))
        header:SetWidth(width)
        if compact then header.label:Hide() else header.label:Show() end
        y = y + PART_ROOM
        for index = part.first, part.last do
            local row = self.rows[index]
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -y)
            row:SetWidth(width)
            row:SetHeight(step - 1)
            if compact then row.text:Hide() else row.text:Show() end
            y = y + step
        end
    end
    self.listBottom = y
    if self.shownPage then
        for index in ipairs(self.rows) do
            self:UpdateRow(index)
        end
    end

    x, y, width, height = unpack(page)
    self.header:ClearAllPoints()
    self.header:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -y)
    self.header:SetWidth(width)
    local sheetTop = CHAPTER_HEIGHT + SHEET_GAP
    local sheetHeight = height - sheetTop - SHEET_GAP - FOOTER_HEIGHT
    self.sheet:ClearAllPoints()
    self.sheet:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -(y + sheetTop))
    self.sheet:SetWidth(width)
    self.sheet:SetHeight(sheetHeight)
    self.footer:ClearAllPoints()
    self.footer:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -(y + height - FOOTER_HEIGHT))
    self.footer:SetWidth(width)

    -- The text keeps clear of the scrollbar whether or not it shows, so it
    -- wraps the same either way.
    self.textWidth = width - SHEET_LEFT - SHEET_RIGHT
    self.viewHeight = sheetHeight - 2 * SHEET_EDGE
    self.scroll:ClearAllPoints()
    self.scroll:SetPoint("TOPLEFT", self.sheet, "TOPLEFT", SHEET_LEFT - SHEET_BLEED, -SHEET_EDGE)
    self.scroll:SetWidth(self.textWidth + 2 * SHEET_BLEED)
    self.scroll:SetHeight(self.viewHeight)
    self.holder:SetWidth(self.textWidth + 2 * SHEET_BLEED)
    self.content:SetWidth(self.textWidth)
    if self.shownPage and self.renderedWidth ~= self.textWidth then
        self:Render()
    end
end

-- Shows Guide.page, from its top; nothing when it is shown already.
function View:Refresh()
    local index = Guide.page
    if self.shownPage == index then
        return
    end
    self.shownPage = index
    self.headerNumber:SetText(tostring(index))
    self.headerTitle:SetText(PAGES[index].title)
    self.pageCount:SetText("Page " .. index .. " of " .. #PAGES)
    if index > 1 then self.prevButton:Enable() else self.prevButton:Disable() end
    if index < #PAGES then self.nextButton:Enable() else self.nextButton:Disable() end
    for row = 1, #PAGES do
        self:UpdateRow(row)
        self.dashes[row]:SetVertexColor(unpack(row == index and DASH_HERE or row < index and DASH_READ or DASH_AHEAD))
    end
    self.scrollValue = 0
    self:Render()
end

function View:Scroll(delta)
    local value = (self.scrollValue or 0) + delta
    self.bar:SetValue(math.max(0, math.min(self.scrollMax or 0, value)))
end

-- Scrolls by moving the content (as WMC-ScrollFrame does): the client
-- updates a scroll frame's own range only lazily.
function View:SetScroll(value)
    value = math.max(0, math.min(self.scrollMax or 0, value or 0))
    self.scrollValue = value
    self.holder:ClearAllPoints()
    self.holder:SetPoint("TOPLEFT", self.scroll, "TOPLEFT", 0, value)
    local up, down = self.upButton, self.downButton
    if up and down then
        if value > 0 then up:Enable() else up:Disable() end
        if value < (self.scrollMax or 0) then down:Enable() else down:Disable() end
    end
end

--[[ Rendering ]]

local function take(list, create)
    list.used = (list.used or 0) + 1
    local item = list[list.used]
    if not item then
        item = create()
        list[list.used] = item
    end
    return item
end

local function releaseRegions(owner)
    for _, kind in ipairs({ "fonts", "textures" }) do
        for index = 1, #owner[kind] do
            owner[kind][index]:Hide()
            owner[kind][index]:ClearAllPoints()
        end
        owner[kind].used = 0
    end
end

function View:ReleaseParts()
    local pool = self.pool
    self.owner = nil
    releaseRegions(pool)
    for _, plate in ipairs(pool.plates) do
        plate.frame:Hide()
        releaseRegions(plate)
    end
    pool.plates.used = 0
    for _, button in ipairs(pool.buttons) do
        button:Hide()
    end
    pool.buttons.used = 0
end

-- Where new text and textures are made: the plate being filled (self.owner,
-- a View:Plate record), else the page's text layer.
function View:Owner()
    return self.owner or self.pool, self.owner and self.owner.frame or self.textLayer
end

-- A name in the windows: the game's yellow in the text, the headings' gold
-- on the page.
local function toned(text)
    return (text:gsub("|cffffd100", "|cffedc47b"))
end

-- A font string on the page: `text` wrapped to `width`, its top-left at
-- (x, y) units from the page's top-left. Returns it and its height.
function View:Text(fontObject, text, x, y, width, spacing)
    local owner, frame = self:Owner()
    local fontString = take(owner.fonts, function()
        return frame:CreateFontString(nil, "OVERLAY")
    end)
    fontString:SetFontObject(fontObject)
    fontString:SetJustifyH("LEFT")
    if fontString.SetJustifyV then
        fontString:SetJustifyV("TOP")
    end
    if fontString.SetNonSpaceWrap then
        fontString:SetNonSpaceWrap(fontObject == Theme.textFont)
    end
    if fontString.SetSpacing then
        fontString:SetSpacing(spacing or 0)
    end
    fontString:SetWidth(width)
    fontString:SetText(text)
    fontString:ClearAllPoints()
    fontString:SetPoint("TOPLEFT", self.content, "TOPLEFT", x, -y)
    fontString:Show()
    return fontString, textHeight(fontString)
end

-- Words on the sheet.
function View:Words(text, x, y, width)
    return self:Text(QuintessenceFontSheet, toned(text), x, y, width, LINE_GAP)
end

-- A plain rectangle of `color`.
function View:Fill(x, y, width, height, color)
    local owner, frame = self:Owner()
    local texture = take(owner.textures, function()
        return frame:CreateTexture(nil, "ARTWORK")
    end)
    texture:SetTexture(1, 1, 1, 1)
    texture:ClearAllPoints()
    texture:SetPoint("TOPLEFT", self.content, "TOPLEFT", x, -y)
    texture:SetWidth(width)
    texture:SetHeight(height)
    texture:SetVertexColor(unpack(color))
    texture:Show()
    return texture
end

-- A plate or a box drawn from `piece`; what it holds is made on its own
-- frame (`fonts`, `textures`: see Owner).
function View:Plate(piece, x, y, width, height)
    local content = self.content
    local plate = take(self.pool.plates, function()
        local frame = CreateFrame("Frame", nil, content)
        return { frame = frame, slice = Theme.CreateSlice(frame, "BACKGROUND"), fonts = {}, textures = {} }
    end)
    plate.slice:SetPiece(piece)
    plate.frame:ClearAllPoints()
    plate.frame:SetPoint("TOPLEFT", content, "TOPLEFT", x, -y)
    plate.frame:SetWidth(width)
    plate.frame:SetHeight(height)
    plate.frame:Show()
    return plate
end

-- A state to try an example in: a small brown plate with pale letters.
-- `cut`: the text is wider than the plate. It is a child of `under`, the Try
-- it's plate, and its level is set at each use: one set when it was made can
-- end up below the plate's, which then hides it.
function View:StateButton(under, text, x, y, width, cut, onClick)
    local button = take(self.pool.buttons, function()
        local button = CreateFrame("Button", nil, self.content)
        button:SetHeight(STATE_HEIGHT)
        button.plate = Theme.CreateSlice(button, "BACKGROUND")
        button.plate:SetPiece("guide-state")
        local label = button:CreateFontString(nil, "OVERLAY", "QuintessenceFontHighlight")
        -- in the middle: the client can draw it wider than it measures it
        label:SetPoint("TOP", button, "TOP", 0, Theme.LabelY(label, STATE_HEIGHT))
        label:SetHeight(16)
        label:SetJustifyV("TOP")
        label:SetTextColor(unpack(Theme.colors.ink))
        button.label = label
        local function look(piece)
            return function() button.plate:SetPiece(piece) end
        end
        button:SetScript("OnEnter", look("guide-state-hover"))
        button:SetScript("OnLeave", look("guide-state"))
        button:SetScript("OnMouseDown", look("guide-state-pressed"))
        button:SetScript("OnMouseUp", look("guide-state"))
        return button
    end)
    -- held to the plate's width only where it is too long for it: a width
    -- that just fits can still end the text in dots
    button.label:SetWidth(cut and width - 2 * STATE_PAD or 0)
    button.label:SetText(text)
    button:SetParent(under)
    button:SetFrameLevel(under:GetFrameLevel() + 2)
    button:SetWidth(width)
    button:SetScript("OnClick", onClick)
    button:ClearAllPoints()
    button:SetPoint("TOPLEFT", self.content, "TOPLEFT", x, -y)
    button.plate:SetPiece("guide-state")
    button:Show()
    return button
end

-- The unwrapped width of `text` in `fontObject`.
function View:Measure(fontObject, text)
    local probe = self.probe
    probe:SetFontObject(fontObject)
    probe:SetText(text)
    local width = probe.GetStringWidth and probe:GetStringWidth()
    if type(width) ~= "number" then
        width = #text * 6
    end
    return math.ceil(width)
end

-- Column widths for a table `total` units wide: a column whose text fits in
-- an equal share of what is left keeps its natural width; the others share
-- the rest and wrap, none narrower than its longest word (`least`): the
-- client cuts a word its column is too narrow for. Spare room goes to the
-- last column.
local function columnWidths(natural, total, least)
    local count = #natural
    local widths, fixed = {}, {}
    local remaining, open = total, count
    local changed = true
    while changed and open > 0 do
        changed = false
        local share = remaining / open
        for column = 1, count do
            if not fixed[column] and natural[column] <= share then
                fixed[column] = true
                widths[column] = natural[column]
                remaining = remaining - natural[column]
                open = open - 1
                changed = true
            end
        end
        for column = 1, least and not changed and open > 1 and count or 0 do
            if not fixed[column] and least[column] > share and least[column] < remaining then
                fixed[column] = true
                widths[column] = least[column]
                remaining = remaining - least[column]
                open = open - 1
                changed = true
                break
            end
        end
    end
    for column = 1, count do
        if not fixed[column] then
            widths[column] = math.floor(remaining / open)
        end
    end
    if open == 0 then
        widths[count] = widths[count] + remaining
    end
    return widths
end
Guide.ColumnWidths = columnWidths

local renderers = {}

-- Gold words, and a rule on to the page's edge.
function renderers.heading(self, block, y, width)
    local font = QuintessenceFontSheetHeading
    y = y + HEADING_GAP
    local _, height = self:Text(font, block.text, 0, y, width)
    local words = self:Measure(font, block.text) + HEADING_RULE_GAP
    if words < width then
        self:Fill(words, y + math.floor(height / 2), width - words, 1, SHEET_RULE)
    end
    return HEADING_GAP + height
end

function renderers.para(self, block, y, width)
    local _, height = self:Words(block.text, 0, y, width)
    return height
end

-- A paragraph beside a small brown badge with `mark` on it.
local function badged(self, mark, text, y, width)
    self.owner = self:Plate("guide-number", 0, y, BADGE, BADGE)
    local letter, letterHeight = self:Text(QuintessenceFontButton, mark, 0, y, BADGE)
    letter:SetJustifyH("CENTER")
    letter:ClearAllPoints()
    letter:SetPoint("CENTER", self.owner.frame, "CENTER", 0, 0)
    self.owner = nil
    local drop = math.max(0, math.floor((BADGE - letterHeight) / 2))
    local _, height = self:Words(text, BADGE_INDENT, y + drop, width - BADGE_INDENT)
    return math.max(BADGE, height + drop)
end

function renderers.tip(self, block, y, width)
    return badged(self, "i", block.text, y, width)
end

function renderers.list(self, block, y, width)
    local top = y
    for index, item in ipairs(block.items) do
        if block.ordered then
            y = y + badged(self, tostring(index), item, y, width)
        else
            self:Fill(4, y + 5, 4, 4, SHEET_BULLET)
            local _, height = self:Words(item, LIST_INDENT, y, width - LIST_INDENT)
            y = y + height
        end
        y = y + LIST_ITEM_GAP
    end
    return y - top - LIST_ITEM_GAP
end

function renderers.code(self, block, y, width)
    local highlight = addon.UI and addon.UI.HighlightSource
    local text = highlight and highlight(block.source) or block.source
    local box = self:Plate("panel-rim", 0, y, width, 1)
    self.owner = box
    local _, height = self:Text(Theme.TextFont(), text, CODE_PAD_X, y + CODE_PAD_Y, width - 2 * CODE_PAD_X, CODE_GAP)
    height = height + 2 * CODE_PAD_Y
    self:Fill(2, y + 3, 3, height - 6, CODE_STRIP)
    self.owner = nil
    box.frame:SetHeight(height)
    return height
end

-- The width a table's cell needs for `text` on one line, with some to spare:
-- the client can draw it wider than it measures it, and would cut it short.
function View:CellWidth(fontObject, text)
    local width = self:Measure(fontObject, text)
    return width + math.ceil(width * 0.04) + 4 + 2 * CELL_PAD_X
end

-- The columns' names in copper over a rule, every other row on a paler band.
function renderers.table(self, block, y, width)
    local columns = #block.header
    local natural, least = {}, {}
    local function longestWord(column, fontObject, text)
        for word in text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gmatch("%S+") do
            least[column] = math.max(least[column] or 0, self:CellWidth(fontObject, word))
        end
        least[column] = least[column] or 0
    end
    for column = 1, columns do
        longestWord(column, QuintessenceFontCaption, block.header[column] or "")
        natural[column] = self:CellWidth(QuintessenceFontCaption, block.header[column] or "")
        for _, row in ipairs(block.rows) do
            natural[column] = math.max(natural[column], self:CellWidth(QuintessenceFontSheet, row[column] or ""))
            longestWord(column, QuintessenceFontSheet, row[column] or "")
        end
    end
    local widths = columnWidths(natural, width, least)
    local top = y
    local function cells(row, write)
        local x, tallest = 0, 0
        for column = 1, columns do
            local _, height = write(row[column] or "", x + CELL_PAD_X, y + CELL_PAD_Y, widths[column] - 2 * CELL_PAD_X)
            tallest = math.max(tallest, height)
            x = x + widths[column]
        end
        return tallest + 2 * CELL_PAD_Y
    end
    local height = cells(block.header, function(...) return self:Text(QuintessenceFontCaption, ...) end)
    y = y + height
    self:Fill(0, y, width, 1, SHEET_RULE)
    y = y + 1
    for index, row in ipairs(block.rows) do
        local band = index % 2 == 1 and self:Fill(0, y, width, 1, SHEET_BAND)
        height = cells(row, function(...) return self:Words(...) end)
        if band then
            band:SetHeight(height)
        end
        y = y + height
    end
    return y - top
end

-- What a Try it says besides "Try it" and the states, which its plate shows.
local function tryNote(block)
    local text = block.text:gsub("^|c%x%x%x%x%x%x%x%xTry it|r — ", "")
    local last = block.states[#block.states]
    if last then
        local _, stop = text:find(last .. "|r", 1, true)
        text = stop and text:sub(stop + 1):gsub("^%.%s*", "") or ""
    end
    return (text:gsub("^%l", string.upper))
end
Guide.TryNote = tryNote

-- An example to open in the Compiler: a plate with a button for each state,
-- or, when they don't fit side by side, a plate for each. Without states,
-- one button that opens it as it is.
function renderers.try(self, block, y, width)
    if not block.example then
        return badged(self, "!", block.text, y, width)
    end
    local top, page = y, self.shownPage
    local states = block.states
    local labels = #states > 0 and states or { "Open the example" }
    local tryWidth = self:Measure(QuintessenceFontButton, "Try it")
    local asX = TRY_LEFT + tryWidth + 8
    local left = #states > 0 and asX + self:Measure(QuintessenceFontNormal, "Preview as") + 12 or asX + 4
    local room = width - left - 8
    local widths, cut, total = {}, {}, -STATE_GAP
    for index, label in ipairs(labels) do
        local natural = self:Measure(QuintessenceFontHighlight, label) + 2 * STATE_PAD
        widths[index], cut[index] = math.min(room, natural), natural > room
        total = total + widths[index] + STATE_GAP
    end
    local together = total <= room
    local x, plate = left, nil
    for index, label in ipairs(labels) do
        if index == 1 or not together then
            if index > 1 then
                x, y = left, y + TRY_HEIGHT + 4
            end
            plate = self:Plate("guide-try-plate", 0, y, width, TRY_HEIGHT)
            self.owner = plate
            local function word(font, text, at)
                local words = self:Text(font, text, at, y, width)
                words:ClearAllPoints()
                words:SetPoint("TOPLEFT", self.owner.frame, "TOPLEFT", at, Theme.LabelY(words, TRY_HEIGHT))
            end
            word(QuintessenceFontButton, "Try it", TRY_LEFT)
            if #states > 0 then
                word(QuintessenceFontNormal, "Preview as", asX)
            end
            self.owner = nil
        end
        self:StateButton(plate.frame, label, x, y + (TRY_HEIGHT - STATE_HEIGHT) / 2, widths[index], cut[index], function()
            Guide:Try(page, block, states[index])
        end)
        x = x + widths[index] + STATE_GAP
    end
    y = y + TRY_HEIGHT
    local note = tryNote(block)
    if note ~= "" then
        local _, height = self:Words(note, 0, y + BLOCK_GAP, width)
        y = y + BLOCK_GAP + height
    end
    return y - top
end

-- Lays out the shown page's blocks at the current width.
function View:Render()
    self:ReleaseParts()
    local width = self.textWidth
    local y = SHEET_TOP
    for index, block in ipairs(PAGES[self.shownPage].blocks) do
        if index > 1 then
            y = y + BLOCK_GAP
        end
        y = y + renderers[block.kind](self, block, y, width)
    end
    y = y + SHEET_TOP
    self.content:SetHeight(y)
    self.holder:SetHeight(y)
    self.contentHeight = y
    self.renderedWidth = width
    self.scrollMax = math.max(0, math.ceil(y - self.viewHeight))
    self.bar:SetMinMaxValues(0, self.scrollMax)
    if self.scrollMax > 0 then
        Theme.SetThumbShare(self.bar, self.viewHeight / y)
        self.bar:Show()
    else
        self.bar:Hide()
    end
    local value = math.min(self.scrollValue or 0, self.scrollMax)
    self.bar:SetValue(value)
    self:SetScroll(value)
end

--[[ The window beside ]]

-- With its corner at `top`, `left` (its own units), on whole pixels.
local function placeAt(frame, top, left)
    frame:ClearAllPoints()
    frame:SetPoint("TOP", UIParent, "BOTTOM", 0, Theme.SnapTop(frame, top))
    frame:SetPoint("LEFT", UIParent, "LEFT", Theme.SnapToPixel(frame, left), 0)
end

local function Title_OnMouseDown(frame)
    local guide = frame.guide
    if not guide.docked then
        guide.frame:StartMoving()
    end
end

local function Title_OnMouseUp(frame)
    local guide = frame.guide
    guide.frame:StopMovingOrSizing()
    if guide.docked then
        return
    end
    local top, left = guide.frame:GetTop(), guide.frame:GetLeft()
    if top and left then
        placeAt(guide.frame, top, left)
    end
    -- Only a free window next to the main one remembers where it was put;
    -- alone it always opens centred.
    if guide.mode == "free" then
        local saved = settings()
        if saved then
            saved.top, saved.left = top, left
            saved.scale = guide.frame:GetScale() -- the units top / left are in
        end
    end
end

function Guide:Create()
    if self.frame then
        return self.frame
    end
    local frame = CreateFrame("Frame", NAME, UIParent)
    frame:Hide()
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:SetFrameStrata("FULLSCREEN_DIALOG")
    frame:SetToplevel(true)
    frame:SetScript("OnMouseDown", function()
        AceGUI:ClearFocus()
    end)
    frame:SetScript("OnShow", function()
        setMainEscape(true)
    end)
    frame:SetScript("OnHide", function()
        self:OnHide()
    end)
    self.frame = frame
    if UISpecialFrames then
        table.insert(UISpecialFrames, NAME)
    end

    self.background = Theme.CreateBackground(frame)
    self:CreateFrameArt()

    -- The page lies over the frame's art.
    local page = CreateFrame("Frame", nil, frame)
    page:SetPoint("TOPLEFT", frame, "TOPLEFT", INSIDE.left, -INSIDE.top)
    page:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -INSIDE.right, INSIDE.bottom)
    page:SetFrameLevel(frame:GetFrameLevel() + Theme.FRAME_ART_LEVEL + 1)
    self.column = Theme.CreateColumn(page, LIST_LEFT + LIST_WIDTH + LIST_LEFT)
    self.besideView = createView(page, "WMCGuideScrollBar", true)
    return frame
end

-- The frame's art, under the page, its title and its close button; placed by
-- LayoutFrame.
function Guide:CreateFrameArt()
    local frame = self.frame
    local frameData = Theme.FrameData("guide")
    local art = CreateFrame("Frame", nil, frame)
    art:SetAllPoints(frame)
    art:SetFrameLevel(frame:GetFrameLevel() + Theme.FRAME_ART_LEVEL)
    self.art = art
    self.tiles = {}
    for index, tile in ipairs(frameData.tiles) do
        self.tiles[index] = art:CreateTexture(nil, "ARTWORK")
        self.tiles[index]:SetTexture(addon.ThemeData.path .. tile[1])
    end

    -- The title band: the drag handle, with the name and a pair of lines at
    -- each side of it.
    local title = CreateFrame("Frame", nil, frame)
    title:SetFrameLevel(art:GetFrameLevel() + 1)
    title:EnableMouse(true)
    title.guide = self
    title:SetScript("OnMouseDown", Title_OnMouseDown)
    title:SetScript("OnMouseUp", Title_OnMouseUp)
    self.title = title
    self.titleArt = pieceTexture(title, "guide-name")
    self.titleLines = { pieceTexture(title, "guide-name-line"), pieceTexture(title, "guide-name-line") }

    local prefix, width, height = unpack(frameData.close)
    local close = CreateFrame("Button", nil, frame)
    close:SetWidth(width)
    close:SetHeight(height)
    close:SetFrameLevel(frame:GetFrameLevel() + 5)
    Theme.SetButtonPiece(close, "Normal", prefix .. "-normal")
    Theme.SetButtonPiece(close, "Pushed", prefix .. "-pressed")
    Theme.SetButtonPiece(close, "Highlight", prefix .. "-hover")
    Theme.HideHoverWhileHeld(close)
    close:SetScript("OnClick", function()
        if PlaySound then
            PlaySound("gsTitleOptionExit")
        end
        self:Hide()
    end)
    self.closeButton = close
end

-- The frame at `width`: its left half from the left edge, its right half from
-- the right one, both cut at the middle, where the name stands.
function Guide:LayoutFrame(width)
    local frame, frameData = self.frame, Theme.FrameData("guide")
    local full = frameData.width
    local middle = math.floor(width / 2)
    local shift = width - full -- a right-hand tile's
    for index, tile in ipairs(frameData.tiles) do
        local texture = self.tiles[index]
        local _, l, r, t, b, x, y, w, h = unpack(tile)
        local right = x >= full / 2
        local x0 = right and x + shift or x
        local from, to = x0, x0 + w
        if right then from = math.max(from, middle) else to = math.min(to, middle) end
        if to > from then
            local texel = (r - l) / w
            texture:SetTexCoord(l + (from - x0) * texel, l + (to - x0) * texel, t, b)
            texture:SetWidth(to - from)
            texture:SetHeight(h)
            texture:ClearAllPoints()
            texture:SetPoint("TOPLEFT", frame, "TOPLEFT", from, -y)
            texture:Show()
        else
            texture:Hide()
        end
    end

    local fx0, fy0, fx1, fy1 = unpack(frameData.face)
    self.title:ClearAllPoints()
    self.title:SetPoint("TOPLEFT", frame, "TOPLEFT", fx0, -fy0)
    self.title:SetPoint("BOTTOMRIGHT", frame, "TOPLEFT", fx1 + shift, -fy1)
    local nameWidth = Theme.PieceSize("guide-name")
    local nameLeft = math.floor((width - nameWidth) / 2)
    self.titleArt:ClearAllPoints()
    self.titleArt:SetPoint("TOPLEFT", frame, "TOPLEFT", nameLeft, -NAME_TOP)
    local nameRight = nameLeft + nameWidth
    for index, ends in ipairs({ { NAME_LINE_LEFT, nameLeft - NAME_ROOM }, { nameRight + NAME_ROOM, width - NAME_LINE_RIGHT } }) do
        local line = self.titleLines[index]
        line:ClearAllPoints()
        line:SetPoint("TOPLEFT", frame, "TOPLEFT", ends[1], -NAME_LINE_TOP)
        line:SetWidth(ends[2] - ends[1])
    end

    -- (at whole units: at a half unit the client snaps it a pixel aside)
    local hx0, hy0, hx1, hy1 = unpack(frameData.hole)
    local _, closeWidth, closeHeight = unpack(frameData.close)
    self.closeButton:ClearAllPoints()
    self.closeButton:SetPoint("TOPLEFT", frame, "TOPLEFT",
        math.floor((hx0 + hx1 - closeWidth) / 2 + 0.5) + shift, -math.floor((hy0 + hy1 - closeHeight) / 2 + 0.5))
end

-- Sizes the window and lays out its parts for `width` x `height`.
function Guide:SetSize(width, height)
    local frame = self.frame
    width, height = math.floor(width), math.floor(height)
    frame:SetWidth(width)
    frame:SetHeight(height)
    self.width, self.height = width, height
    local inset = Theme.FrameData("guide").inset
    self.background:Layout(inset, inset, width - 2 * inset, height - 2 * inset)
    self:LayoutFrame(width)

    local compact = width < COMPACT_WIDTH
    local listLeft = compact and COMPACT_LEFT or LIST_LEFT
    local listWidth = compact and COMPACT_LIST or LIST_WIDTH
    local column = listLeft + listWidth + listLeft
    self.column:SetWidth(column)
    local foot = height - INSIDE.top - INSIDE.bottom - LIST_FOOT
    local left = column + BOX_LEFT
    self.besideView:Layout({ listLeft, 0, listWidth, foot },
        { left, BOX_TOP, width - INSIDE.left - INSIDE.right - left - BOX_RIGHT, foot - BOX_TOP }, compact)
end

--[[ Placement ]]

-- Slides the main window so its left edge is at `left` (not saved: the
-- guide puts it back when it closes).
function Guide:SlideMain(left)
    local main = mainFrame()
    local top = main:GetTop()
    if not top then
        return
    end
    main:ClearAllPoints()
    main:SetPoint("TOP", UIParent, "BOTTOM", 0, top)
    main:SetPoint("LEFT", UIParent, "LEFT", left, 0)
    self.slid = true
end

-- Puts the main window back where it was before the guide slid it.
function Guide:RestoreMain()
    local window = self.slid and mainWindow()
    self.slid = false
    if window then
        window:ApplyStatus()
    end
end

-- Chooses the guide's place and size (see the header).
function Guide:Place()
    local frame = self.frame
    local height = Theme.FrameData("guide").height
    local room = Theme.RoomFor(frame) -- in the guide's units (its own scale)
    frame:ClearAllPoints()
    self.docked = false
    if not mainShown() then
        self.mode = "alone"
        self:SetSize(math.min(WIDTH, room), height)
        if Theme.PixelSize(frame) then
            local tall = UIParent:GetHeight() * UIParent:GetEffectiveScale() / frame:GetEffectiveScale()
            placeAt(frame, (tall + height) / 2, (room - self.width) / 2)
        else
            frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
        end
        return
    end
    local main = mainFrame()
    setMainEscape(true)
    local offset = main:GetWidth() + mainOverhang() + DOCK_GAP
    local width = math.min(WIDTH, room - offset)
    if width >= MIN_WIDTH then
        local left = main:GetLeft() or 0
        if left + offset + width > room then
            self:SlideMain(math.max(0, room - offset - width))
        end
        self.mode = "docked"
        self.docked = true
        self:SetSize(width, height)
        frame:SetPoint("TOPLEFT", main, "TOPRIGHT", offset - main:GetWidth(), 0)
        return
    end
    -- No room beside it: a free window over the main window's right side.
    self.mode = "free"
    self:RestoreMain()
    self:SetSize(math.min(WIDTH, room), height)
    local saved = settings()
    if saved and saved.top and saved.left then
        -- saved at another scale (or before the guide had one): the same spot
        local ratio = (saved.scale or 1) / frame:GetScale()
        placeAt(frame, saved.top * ratio, saved.left * ratio)
    else
        frame:SetPoint("TOPRIGHT", main, "TOPRIGHT", mainOverhang(), 0)
    end
end

-- The main window was dragged: the pair may need to slide again.
function Guide:MainMoved()
    if self:BesideShown() and self.docked then
        self.slid = false
        self:Place()
    end
end

-- Hooks the main window's show and hide (UI:Initialize calls this).
function Guide:AttachMain(main)
    if not main or main.wmcGuideHooked then
        return
    end
    main.wmcGuideHooked = true
    main:HookScript("OnShow", function()
        if self:BesideShown() then
            self:Place()
        end
    end)
    main:HookScript("OnHide", function()
        if not self:BesideShown() then
            return
        end
        -- Stay where it is, now on its own.
        local left, top = self.frame:GetLeft(), self.frame:GetTop()
        self.slid = false
        self.docked = false
        self.mode = "alone"
        if left and top then
            self.frame:ClearAllPoints()
            self.frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
        end
    end)
end

--[[ The window's page ]]

function Guide:BuildPage()
    if not self.windowPage then
        local page = addon.UI:CreatePage()
        Theme.CreateColumn(page, COLUMN_WIDTH)
        self.windowPage = page
        self.pageView = createView(page, "WMCGuidePageScrollBar")
        self.pageView:Layout(PAGE_LIST, PAGE_BOX, false)
    end
    return self.windowPage
end

-- In the window: no longer beside it.
function Guide:PageShown()
    self:Hide()
    self:Restore()
    self.pageView:Refresh()
end

function Guide:PageHidden()
    addon.Tooltip:Hide()
end

function Guide:WindowClosed()
end

--[[ Show / hide ]]

-- The page last read, at the first opening.
function Guide:Restore()
    if not self.restored then
        self.restored = true
        local saved = settings()
        self.page = math.max(1, math.min(#PAGES, saved and tonumber(saved.page) or 1))
    end
end

function Guide:BesideShown()
    return self.frame ~= nil and self.frame:IsShown()
end

function Guide:IsShown()
    return self:BesideShown() or addon.UI:IsPageShown("guide")
end

-- The guide at `page` (nil: the one last read), where it is, else in the
-- window.
function Guide:Open(page)
    self:Restore()
    if page then
        self:ShowPage(page)
    end
    if not self:BesideShown() then
        addon.UI:OpenPage("guide")
    end
end

-- In a window of its own; the main window goes back to the page before.
function Guide:OpenBeside(page)
    self:Restore()
    addon.GamePanel:Close()
    local UI = addon.UI
    if UI:IsPageShown("guide") then
        UI:ShowPage(UI.pageBefore or "compiler")
    end
    self:Create()
    Theme.ScalePopup(self.frame) -- the windows' scale (Theme.lua)
    self:Place()
    self.frame:Show()
    if self.frame.Raise then
        self.frame:Raise()
    end
    self:ShowPage(page or self.page)
end

-- Closes the window beside.
function Guide:Hide()
    if self.frame then
        self.frame:Hide()
    end
end

-- /qmc guide: opens it, or closes it where it is; with a page, goes there.
function Guide:Toggle(page)
    if page or not self:IsShown() then
        self:Open(page)
    elseif self:BesideShown() then
        self:Hide()
    else
        addon.UI:Toggle()
    end
end

-- The part's first page.
function Guide:FirstPage(part)
    for index, page in ipairs(PAGES) do
        if page.part == part then
            return index
        end
    end
    return 1
end

function Guide:OnHide()
    addon.Tooltip:Hide()
    self:RestoreMain()
    self.docked = false
    escapeFrame:Show()
end

-- Goes to a page, in the view that is shown (the other one catches up when
-- it is).
function Guide:ShowPage(index)
    self.restored = true
    self.page = math.max(1, math.min(#PAGES, tonumber(index) or 1))
    local saved = settings()
    if saved then
        saved.page = self.page
    end
    if self:BesideShown() then
        self.besideView:Refresh()
    elseif addon.UI:IsPageShown("guide") then
        self.pageView:Refresh()
    end
end

-- The source of the page's `n`th code block.
function Guide:Example(pageIndex, n)
    local count = 0
    for _, block in ipairs(PAGES[pageIndex].blocks) do
        if block.kind == "code" then
            count = count + 1
            if count == n then
                return block.source
            end
        end
    end
end

-- Try it: the example as a new GENERAL template, previewed as `state`.
function Guide:Try(pageIndex, block, state)
    local source = self:Example(pageIndex, block.example)
    if source and addon.UI then
        local kind
        -- An example with #NOTIFY or #CASTBAR lines opens as a notification
        -- template, any other as a macro template.
        if source:find("\n#NOTIFY") or source:find("\n#CASTBAR") then
            kind = "notify"
        end
        addon.UI:OpenExample(source, state, "guide" .. pageIndex, kind)
    end
end
