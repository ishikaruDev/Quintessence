local addon = WMacroCompiler
local AceGUI = LibStub("AceGUI-3.0")
local Theme = addon.Theme
-- kind: the kind of template the list and the editor show, as
-- addon:TemplateStore's (nil: macro templates).
local UI = { selectedScope = nil, selectedName = nil, editing = false, filter = "", kind = nil }
addon.UI = UI

local CLASS_ORDER = {
    "GENERAL",
    "DEATHKNIGHT", "DRUID", "HUNTER", "MAGE", "PALADIN",
    "PRIEST", "ROGUE", "SHAMAN", "WARLOCK", "WARRIOR",
}

local BLACK_SQUARE = "Interface\\Buttons\\WHITE8X8"
local NO_CATEGORY = "__NONE__"
local DRAFT_NAME = "new_macro"
local DRAFT_SOURCE = "#DEFAULT\n"
-- A new notification template (§5.20): no #DEFAULT, nothing fires yet.
local DRAFT_NOTIFY_NAME = "new_alert"
local DRAFT_NOTIFY_SOURCE = ""
-- The page, from the content area's top left: the darker column with the
-- sidebar's controls and the template list's well, and the editor.
local COLUMN_WIDTH = 258
local SIDEBAR_INSET, SIDEBAR_WIDTH, SIDEBAR_TOP = 14, 232, 4
local LIST_TOP, PAGE_BOTTOM = 166, 10
local EDITOR_LEFT, EDITOR_TOP, EDITOR_RIGHT = 270, 10, 4
-- A row of buttons in the sidebar: the row's height, which spaces the rows
-- (Flow adds 3 between two); the last one's, before the search.
local SIDEBAR_ROW, SIDEBAR_LAST_ROW = 27, 27
-- The page's scrollbar column: the bar ends at the editor's right edge.
local EDITOR_BAR_SPACE = 24
local EDITOR_LEFT_REACH = 8 -- room for the shadows of what stands at its left edge
-- The editor's blocks: the gaps under the header, between two rows of
-- fields, over the source's tabs, over the Preview-as row and over the
-- preview's heading (the note line stands in it).
local HEADER_GAP = 12
local ROW_STEP = 30
local EDITOR_SECTION_GAP = 12
local PREVIEW_AS_GAP = 12
-- The fields' places on their rows, and the buttons' at its end.
local FIELD_X, FIELD2_LABEL_X, FIELD2_X = 60, 252, 306
local FIELD_WIDTH, NAME_WIDTH = 176, 262
local SAVE_X, DUPLICATE_X, EXPORT_X = 334, 428, 522
local BUTTON_WIDTH, LAST_BUTTON_WIDTH = 86, 90
local PREVIEW_AS_X, PREVIEW_AS_WIDTH, PREVIEW_MODE_X, PREVIEW_LIVE_X = 70, 354, 436, 534
local HEADER_ICON, HEADER_ICON_X, HEADER_ICON_Y = 36, 5, 4
local ENABLED_X, ENABLED_Y, ENABLED_WIDTH = 520, 10, 88
-- Horizontal gap between buttons sharing a row.
local BUTTON_GAP = 6
-- Every flag toggle has the same width: flag names are at most
-- Compiler.FLAG_NAME_MAX (5) characters.
local FLAG_BUTTON_WIDTH = 116 -- a name of five letters, clear of the plate's iris
-- Added to the button gap after the RIVAL plate, ahead of the flags.
local RIVAL_GAP = 6
-- Editor redraws triggered by game-state changes are coalesced to at most
-- one per REFRESH_INTERVAL seconds (auras and the combat log fire often).
local REFRESH_INTERVAL = 0.1
-- Evaluation panel: how many flattened forms to list before summarizing.
local EXPLAIN_MAX_FORMS = 25
local EXPLAIN_MAX_EXPRESSION = 70

local TEXT_COLOR = Theme.ShadeCode(1)
local DIM_COLOR = Theme.DIM_CODE
local COUNT_COLOR = Theme.COUNT_CODE

-- An AceGUI Label (or `kind`, an InteractiveLabel) in the labels' font:
-- AceGUI puts GameFontHighlightSmall back on every label it hands out.
local function CreateLabel(kind)
    local label = AceGUI:Create(kind or "Label")
    label:SetFontObject(QuintessenceFontHighlightSmall)
    label:SetColor(unpack(Theme.colors.text)) -- AceGUI resets it to white
    return label
end

-- Source tabs (§13.2): "All" shows the whole template; once it has modes,
-- "Base" (everything before the first #MODE) and one tab per mode appear.
local TAB_ALL = "ALL"
local TAB_ADD = "ADD"

-- "+ Mode" presets: name, condition, and the #WATCH the condition needs
-- (inserted into the metadata when missing). There is no WORLD preset: the
-- base template already is the open-world case (and the fallback for every
-- state without a mode); a world mode the game cannot detect on its own,
-- such as world PvP, is a flag mode ("Flag..." -- §5.15).
local MODE_PRESETS = {
    { name = "RAID", condition = "INSTANCE=RAID", watch = "INSTANCE" },
    { name = "DUNGEON", condition = "INSTANCE=PARTY", watch = "INSTANCE" },
    { name = "BATTLEGROUND", condition = "INSTANCE=PVP", watch = "INSTANCE" },
    { name = "ARENA", condition = "INSTANCE=ARENA", watch = "INSTANCE" },
    { name = "DUEL", condition = "DUEL=ANY", watch = "DUEL" },
}

-- Syntax highlighting colors (RRGGBB), by token kind (Compiler.TokenizeLine)
-- plus the editor's own line marks: "active" (the #IF / #MODE that is
-- currently selected) and "error" (the line an error points at).
local HIGHLIGHT_COLORS = {
    comment = "857a6c",
    directive = "ffbf3c",
    active = "6dff5c",
    bad = "ff6060",
    number = "ff9a4a",
    name = "ffe690",
    field = "6fe3ea",
    badfield = "ff6060",
    keyword = "ff8fce",
    string = "dde052",
    value = nil, -- plain text color
    operator = "b3a798",
    command = "58d9a8",
    conditional = "e2b56e",
    placeholder = "ff8468",
    macro = "58d9a8",
    error = "ff4b4b",
}

-- Blizzard icon art has small rounded-corner notches baked into the
-- texture (normally hidden under a border/slot frame); cropping a few
-- percent in from every edge trims those notches so icons read as clean
-- squares even with no border drawn over them.
local ICON_ZOOM = 0.08

-- Circular class-icon sprite sheet: the same asset Blizzard's own UI uses
-- for class portraits. CLASS_ICON_TCOORDS (a global from FrameXML) maps a
-- class token to its {left, right, top, bottom} tile slice.
local CLASS_ICON = "Interface\\TargetingFrame\\UI-Classes-Circles"

-- The disc drawn within each tile touches the tile's edge midpoints, so its
-- only transparent area is the four corners outside the inscribed circle.
-- Zooming a square crop in by (0.5 - 0.5/sqrt(2)) ~= 0.1464 of the tile's
-- own width/height is the minimum that keeps every corner of that crop
-- inside the circle; a touch more (0.15) gives a small safety margin for
-- any soft/antialiased pixels right at the true edge. The result is a
-- fully opaque square, same as a cropped custom icon, so no corner ever
-- needs a fill color painted behind it.
local CLASS_ICON_ZOOM = 0.15
local function classIconCoords(scope)
    local tile = CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[scope]
    if not tile then
        return nil
    end
    local left, right, top, bottom = tile[1], tile[2], tile[3], tile[4]
    local width, height = right - left, bottom - top
    return {
        left + CLASS_ICON_ZOOM * width,
        right - CLASS_ICON_ZOOM * width,
        top + CLASS_ICON_ZOOM * height,
        bottom - CLASS_ICON_ZOOM * height,
    }
end

local function currentClass()
    local _, class = UnitClass("player")
    return class or "ROGUE"
end

-- A template's icon, as in its row: its own, else its class's, else none.
-- -> the texture and its coordinates (left, right, top, bottom).
function UI:TemplateIcon(scope, name, kind)
    local record = (addon:TemplateStore(kind)[scope] or {})[name]
    if record and record.icon then
        return record.icon, ICON_ZOOM, 1 - ICON_ZOOM, ICON_ZOOM, 1 - ICON_ZOOM
    end
    local coords = scope ~= "GENERAL" and classIconCoords(scope)
    if coords then
        return CLASS_ICON, unpack(coords)
    end
end

local function className(class)
    if class == "GENERAL" then
        return "General"
    end
    return (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class]) or class
end

local function classLabel(class)
    if class == "GENERAL" then
        return TEXT_COLOR .. "General|r"
    end
    local color = RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    local name = className(class)
    if color then
        return ("|cff%02x%02x%02x%s|r"):format(color.r * 255, color.g * 255, color.b * 255, name)
    end
    return name
end

local function sortedKeys(tbl)
    local keys = {}
    for key in pairs(tbl) do
        table.insert(keys, key)
    end
    table.sort(keys, function(a, b)
        return string.lower(a) < string.lower(b)
    end)
    return keys
end

-- A school value is a set ({ FROST = true, FIRE = true }); show it as
-- "FIRE+FROST".
local function formatSchool(value)
    if type(value) ~= "table" then
        return tostring(value or "-")
    end
    local keys = sortedKeys(value)
    return #keys > 0 and table.concat(keys, "+") or "-"
end

--[[-----------------------------------------------------------------------------
Syntax highlighting (§13.3). Editor-only: runs when the source box is edited
(deferred by the TextArea until typing pauses) or when the error / active
branch marks change, never during compilation.
-------------------------------------------------------------------------------]]


-- One source line with color codes. `number` is the line's number in the
-- WHOLE template (mode tabs pass their offset), so error and active marks
-- line up whatever tab is shown.
local function colorizeLine(line, number, context)
    if line == "" then
        return line
    end
    if context and context.errorLines and context.errorLines[number] then
        return "|cff" .. HIGHLIGHT_COLORS.error .. line .. "|r"
    end
    -- A muted line (§5.16) never reaches the macro, like a comment.
    if context and context.mutedLines and context.mutedLines[number] then
        return "|cff" .. HIGHLIGHT_COLORS.comment .. line .. "|r"
    end
    local spans = addon.Compiler.TokenizeLine(line)
    if #spans == 0 then
        return line
    end
    local kinds = {}
    for _, span in ipairs(spans) do
        local kind = span[3]
        for index = span[1], span[2] do
            kinds[index] = kind
        end
    end
    if context and context.activeLines and context.activeLines[number] then
        for index = 1, #line do
            if kinds[index] == "directive" then
                kinds[index] = "active"
            end
        end
    end
    -- Never split an escaped pipe ("||") across two color runs.
    local index = 1
    while index < #line do
        if line:byte(index) == 124 and line:byte(index + 1) == 124 then
            kinds[index + 1] = kinds[index]
            index = index + 2
        else
            index = index + 1
        end
    end
    local out = {}
    local runStart, runKind = 1, kinds[1]
    for position = 2, #line + 1 do
        local kind = kinds[position]
        if position > #line or kind ~= runKind then
            local text = line:sub(runStart, position - 1)
            local color = runKind and (HIGHLIGHT_COLORS[runKind] or runKind:match("^#(%x+)$"))
            table.insert(out, color and ("|cff" .. color .. text .. "|r") or text)
            runStart, runKind = position, kind
        end
    end
    return table.concat(out)
end

local function highlightSource(plain, context)
    local offset = context and context.lineOffset or 0
    local lineMap = context and context.lineMap
    local out = {}
    local number = 0
    for line in ((plain or "") .. "\n"):gmatch("(.-)\n") do
        number = number + 1
        local templateLine = number + offset
        if lineMap then
            templateLine = lineMap[number] or ((lineMap[#lineMap] or 0) + number - #lineMap)
        end
        out[number] = colorizeLine(line, templateLine, context)
    end
    return table.concat(out, "\n")
end
UI.HighlightSource = highlightSource

local pixelSize = Theme.PixelSize

-- Pixel snapping. A frame that sits on a fraction of a pixel can lose a 1px
-- edge of its art. Dragging leaves the window at an arbitrary fractional
-- position, so it is snapped to whole screen pixels when the drag ends and
-- when the window is shown; everything inside is laid out in whole units
-- from there.
-- Prints where the window stands and the measured geometry of the name row
-- (for /qmc uidebug).
function UI:DebugGeometry()
    local function line(label, region)
        local top, bottom = region and region:GetTop(), region and region:GetBottom()
        local px = region and pixelSize(region)
        if not (top and bottom and px) then
            return label .. ": n/a"
        end
        return string.format("%s: top %.3f bottom %.3f height %.3f = %.2f px (top at %.2f px)",
            label, top, bottom, top - bottom, (top - bottom) / px, top / px)
    end
    local out = {}
    local window = self.window and self.window.frame
    local px = window and pixelSize(window)
    if px and window:GetLeft() and window:GetTop() then
        out[#out + 1] = string.format("window: left at %.3f px, top at %.3f px", window:GetLeft() / px, window:GetTop() / px)
    end
    if self.nameBox then
        out[#out + 1] = line("name box", self.nameBox.editbox)
    end
    if self.saveButton then
        out[#out + 1] = line("save button", self.saveButton.frame)
    end
    if self.previewAsBox then
        out[#out + 1] = line("preview box", self.previewAsBox.editbox)
    end
    if self.previewModeButton then
        out[#out + 1] = line("this-mode button", self.previewModeButton.frame)
    end
    return out
end

function UI:SnapWindow()
    local window = self.window
    local frame = window and window.frame
    if not frame then
        return
    end
    local pixel = pixelSize(frame)
    local left, top = frame:GetLeft(), frame:GetTop()
    if not (pixel and left and top) then
        return
    end
    local newLeft, newTop = Theme.SnapToPixel(frame, left), Theme.SnapTop(frame, top)
    if math.abs(newLeft - left) < 0.0001 and math.abs(newTop - top) < 0.0001 then
        return
    end
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", newLeft, newTop)
    local status = window.status or window.localstatus
    if status then
        status.left, status.top = newLeft, newTop
    end
end

-- An empty full-width row of fixed height, used as vertical spacing.
local function makeSpacer(height)
    local spacer = AceGUI:Create("WMC-Spacer")
    spacer:SetFullWidth(true)
    spacer:SetHeight(height)
    return spacer
end

-- A fixed-width gap between widgets of a Flow row (as tall as a button, so
-- it never changes the row's height or alignment).
local function makeGap(width)
    local gap = AceGUI:Create("WMC-Spacer")
    gap:SetWidth(width)
    gap:SetHeight(26)
    return gap
end

-- The editor is a List layout: each block hangs from the bottom of the one
-- above. A widget of height 0 has no height in WoW (and so no bottom), and
-- every block below it loses its place and falls to the top of the scroll
-- area, drawn over the source box. An empty Label is 0 tall, so texts that
-- can be empty get a single space instead.
local function nonEmpty(text)
    return (text and text ~= "") and text or " "
end

-- A captioned block of the editor (§13.6): a panel under a gold heading
-- ("Button", "Forms", "State"), children laid out inside it.
local SECTION_GAP = 10
local function addSection(parent, title)
    local section = AceGUI:Create("WMC-Section")
    section:SetFullWidth(true)
    section:SetLayout("List")
    section:SetTitle(title)
    parent:AddChild(section)
    return section
end

local function stripGroupSkin(widget)
    local frame = widget and widget.frame
    if frame and frame.SetBackdrop then
        frame:SetBackdrop(nil)
    end
end


-- All buttons are WMC-Button (Widgets.lua): our own pool, identical press
-- feedback everywhere, and no state leaking through AceGUI's shared pool.
local function makeButton(text, width, onClick)
    local button = AceGUI:Create("WMC-Button")
    button:SetText(text)
    if width then
        button:SetWidth(width)
    end
    button:SetCallback("OnClick", onClick)
    return button
end

-- Shows a message in the editor's status line (and chat for failures that
-- happen away from the editor, e.g. a menu action).
function UI:SetStatus(text, color)
    if self.status then
        self.status:SetText(nonEmpty((color or "") .. text .. (color and "|r" or "")))
        self:FitEditor()
    end
end

local ERROR_COLOR = "|cffff4040"
local WARN_COLOR = "|cffffcc00"
local NOTE_COLOR = "|cffffff80"
local OK_COLOR = "|cff80ff80"

--[[-----------------------------------------------------------------------------
Popups (Popups.lua): WMC's own modal dialog and context menu, not
Blizzard's shared StaticPopup / UIDropDownMenu frames. Destructive choices
(Delete, Discard) use the red button.
-------------------------------------------------------------------------------]]
local Dialog, Menu = addon.Dialog, addon.Menu
local ACCEPT_TEXT = ACCEPT or "Accept"
local CANCEL_TEXT = CANCEL or "Cancel"
local DELETE_TEXT = DELETE or "Delete"

-- A Cancel button: same as Escape (runs the dialog's onCancel).
local function cancelButton()
    return { text = CANCEL_TEXT, cancel = true }
end

Dialog:Register("WMC_NEW_CATEGORY", {
    title = "New category",
    text = "New category name:",
    hasEditBox = true,
    maxLetters = 30,
    buttons = {
        {
            text = ACCEPT_TEXT,
            action = function(text)
                local ok, errorMessage = addon:CreateCategory(UI.selectedScope, text, UI.kind)
                if not ok then
                    addon:Print(errorMessage)
                end
                UI:RefreshCategoryDropdown()
            end,
        },
        cancelButton(),
    },
})

-- The rail's send button (UI:SendSelected): the saved template to a player
-- (Send.lua), who is asked first.
Dialog:Register("WMC_SEND_TEMPLATE", {
    title = "Send template",
    text = "Send '%s' to:",
    hint = "The player's name. They need Quintessence, and are asked first.",
    hasEditBox = true,
    maxLetters = 12,
    editText = function(data)
        return data and data.target or ""
    end,
    highlight = true,
    buttons = {
        {
            text = "Send",
            action = function(text, data)
                addon.Send:Offer(data.scope, data.name, text)
            end,
        },
        cancelButton(),
    },
})

Dialog:Register("WMC_RENAME_CATEGORY", {
    title = "Rename category",
    text = "Rename category '%s':",
    hasEditBox = true,
    maxLetters = 30,
    editText = function(data)
        return data and data.name or ""
    end,
    highlight = true,
    buttons = {
        {
            text = ACCEPT_TEXT,
            action = function(text, data)
                local oldName = data and data.name
                local ok, result = addon:RenameCategory(UI.selectedScope, oldName, text, UI.kind)
                if not ok then
                    addon:Print(result)
                    return
                end
                if UI.editingDraft and UI.draftCategory == oldName then
                    UI.draftCategory = result
                end
                UI:RefreshCategoryDropdown()
            end,
        },
        cancelButton(),
    },
})

Dialog:Register("WMC_DELETE_CATEGORY", {
    title = "Delete category",
    text = "Delete category '%s'? Its templates become uncategorized.",
    buttons = {
        {
            text = DELETE_TEXT,
            style = "red",
            action = function(_, data)
                local name = data and data.name
                addon:DeleteCategory(UI.selectedScope, name, UI.kind)
                if UI.editingDraft and UI.draftCategory == name then
                    UI.draftCategory = nil
                end
                UI:RefreshCategoryDropdown()
            end,
        },
        cancelButton(),
    },
    -- Enter never deletes: it presses Cancel.
    default = 2,
})

Dialog:Register("WMC_DELETE_TEMPLATE", {
    title = "Delete template",
    text = "Delete template '%s'? This cannot be undone.",
    buttons = {
        {
            text = DELETE_TEXT,
            style = "red",
            action = function(_, data)
                UI:DeleteTemplateConfirmed(data.scope, data.name, data.kind)
            end,
        },
        cancelButton(),
    },
    default = 2,
})

-- Unsaved-changes guard (UI:Guard): [Save] keeps the edits and goes on,
-- [Discard] drops them and goes on, Escape keeps editing. Enter saves (the
-- non-destructive choice).
Dialog:Register("WMC_DISCARD_CHANGES", {
    title = "Unsaved changes",
    text = "Save changes to '%s' before leaving?",
    hint = "Esc to keep editing",
    buttons = {
        { text = "Save", style = "gold", action = function() UI:GuardSave() end },
        { text = "Discard", style = "red", action = function() UI:GuardDiscard() end },
    },
    default = 1,
    onCancel = function()
        UI:GuardCancel()
    end,
})

-- "+ Mode" > "Custom...": NAME CONDITION.
Dialog:Register("WMC_NEW_MODE", {
    title = "New mode",
    text = "New mode: NAME CONDITION\n(for example: HEALER PLAYER_SPEC=HOLY)",
    hasEditBox = true,
    maxLetters = 200,
    buttons = {
        {
            text = ACCEPT_TEXT,
            action = function(text)
                local name, condition = (text or ""):match("^%s*([%a_][%w_]*)%s+(.-)%s*$")
                if not name or condition == "" then
                    addon:Print("A mode needs a name and a condition, e.g. HEALER PLAYER_SPEC=HOLY")
                    return
                end
                UI:AddMode(name, condition)
            end,
        },
        cancelButton(),
    },
})

-- "+ Mode" > "Flag...": a mode switched by /qmc flag NAME (§5.15). Flag
-- names are at most FLAG_NAME_MAX characters (the State block's toggles all
-- share one width).
local FLAG_NAME_MAX = addon.Compiler.FLAG_NAME_MAX or 5
Dialog:Register("WMC_NEW_FLAG_MODE", {
    title = "New flag mode",
    text = "New flag mode: FLAG NAME, up to " .. FLAG_NAME_MAX
        .. " letters\n(for example: WPVP -- switch it with /qmc flag WPVP)",
    hasEditBox = true,
    maxLetters = FLAG_NAME_MAX,
    buttons = {
        {
            text = ACCEPT_TEXT,
            action = function(text)
                local name, nameError = addon.Compiler.ValidFlagName(text)
                if not name then
                    addon:Print(nameError .. ".")
                    return
                end
                UI:AddMode(name, "FLAG=" .. name, "FLAG")
            end,
        },
        cancelButton(),
    },
})

-- Category header right-click: Rename / Delete.
function UI:OpenCategoryMenu(name, anchor)
    Menu:Open({
        {
            text = "Rename...",
            func = function()
                Dialog:Show("WMC_RENAME_CATEGORY", name, { name = name })
            end,
        },
        {
            text = "Delete",
            danger = true,
            func = function()
                Dialog:Show("WMC_DELETE_CATEGORY", name, { name = name })
            end,
        },
    }, anchor)
end

-- "Make Macro" asks each time where the macro should go.
function UI:OpenMacroMenu(anchor)
    Menu:Open({
        { text = "Character macro", func = function() UI:MakeMacro(true) end },
        { text = "General macro", func = function() UI:MakeMacro(false) end },
    }, anchor)
end

-- "+ Mode": presets, a flag mode and a custom mode.
function UI:OpenModeMenu(anchor)
    local items = {}
    for _, preset in ipairs(MODE_PRESETS) do
        table.insert(items, {
            text = preset.name .. "  " .. DIM_COLOR .. preset.condition .. "|r",
            func = function()
                UI:AddMode(preset.name, preset.condition, preset.watch)
            end,
        })
    end
    table.insert(items, {
        text = "Flag...  " .. DIM_COLOR .. "FLAG=<NAME>, set with /qmc flag|r",
        func = function()
            Dialog:Show("WMC_NEW_FLAG_MODE")
        end,
    })
    table.insert(items, {
        text = "Custom...",
        func = function()
            Dialog:Show("WMC_NEW_MODE")
        end,
    })
    Menu:Open(items, anchor)
end

--[[-----------------------------------------------------------------------------
Coalesced refresh
-------------------------------------------------------------------------------]]
local refreshFrame = CreateFrame("Frame")
refreshFrame:Hide()
UI.refreshFrame = refreshFrame
do
    local elapsed = 0
    refreshFrame:SetScript("OnUpdate", function(frame, delta)
        elapsed = elapsed + delta
        if elapsed < REFRESH_INTERVAL then
            return
        end
        elapsed = 0
        frame:Hide()
        local listToo = UI.refreshList
        UI.refreshList = false
        if listToo then
            UI:RefreshList()
        end
        UI:RefreshSelected()
    end)
end

-- Schedules an editor refresh (and a list rebuild when listChanged) for the
-- next refresh tick. Nothing is drawn while its page is hidden; PageShown
-- catches up when it is shown again.
function UI:RequestRefresh(listChanged)
    if not self:EditorShown() then
        return
    end
    if listChanged then
        self.refreshList = true
    end
    refreshFrame:Show()
end

--[[-----------------------------------------------------------------------------
Window
-------------------------------------------------------------------------------]]
-- An editor laid out while its page is hidden gets no real sizes: on the
-- first open its tab strip and caption are missing and the source box sits
-- far too low. PageShown redraws such an editor one frame after showing the
-- page, when it has its geometry.
local redrawFrame = CreateFrame("Frame")
redrawFrame:Hide()
UI.redrawFrame = redrawFrame
redrawFrame:SetScript("OnUpdate", function(frame)
    frame:Hide()
    if UI.editorDrawnHidden and UI:EditorShown() then
        UI:RedrawEditor()
    end
end)

-- The shown kind's saved templates in `scope` (name -> record).
function UI:Records(scope)
    local store = addon.db and addon:TemplateStore(self.kind)
    return store and store[scope] or {}
end

function UI:Record(scope, name)
    return name and self:Records(scope)[name] or nil
end

-- Parses a source as the shown kind's template.
function UI:Parse(source)
    return addon.Compiler.Parse(source or "", self.kind)
end

-- The editor's input for a saved template.
local function savedTemplate(scope, name, record)
    return {
        name = name,
        scope = scope,
        source = record.source or "",
        enabled = record.enabled ~= false,
        icon = record.icon,
        category = record.category,
        isDraft = false,
    }
end

function UI:Initialize()
    if self.window then
        self:RefreshList()
        return
    end
    self.selectedScope = self.selectedScope or currentClass()

    -- The themed window (Widgets.lua): fixed size, its frame, the title band
    -- (also the drag handle), the close button at its end.
    local window = AceGUI:Create("WMC-Window")
    window:SetFrameStyle("main")
    window:SetTitle(addon.TITLE)
    -- Remember the position across sessions (stored as top/left when the
    -- window is moved).
    local settings = addon.db and addon.db.settings
    if settings then
        settings.window = settings.window or {}
        window:SetStatusTable(settings.window)
    end
    window:SetLayout("Fill")
    window:SetCallback("OnClose", function(widget)
        -- A popup belongs to the window: closing it counts as Escape.
        self:ClosePopups()
        self:SaveOnClose()
        for _, owner in pairs(self.pageOwners) do
            owner:WindowClosed()
        end
        self:ClearPreviewAs()
        addon:SetEditorGroupAuras(false)
        widget:Hide()
    end)
    if window.sizer_se then
        window.sizer_se:Hide()
    end
    self.window = window
    -- Popups veil this window and stack above it (Popups.lua).
    Dialog:SetOwner(window.frame)
    if window.title and window.title.HookScript then
        window.title:HookScript("OnMouseUp", function()
            self:SnapWindow()
            -- the docked guide may have to slide the pair back on screen
            addon.Guide:MainMoved()
            addon.GamePanel:MainMoved()
        end)
    end
    -- The guide docks beside the window while both are shown.
    addon.Guide:AttachMain(window.frame)
    -- ESC closes the window: UISpecialFrames holds global frame names. The
    -- name has no underscore after "WMC" so it can never collide with a
    -- template's WMC_<name> button.
    _G.WMCMainWindow = window.frame
    if UISpecialFrames then
        table.insert(UISpecialFrames, "WMCMainWindow")
    end

    -- The Compiler's page, which its alerts share; the other pages are built
    -- when first opened.
    self.pageOwners = {}
    self.page = self.kind == "notify" and "alerts" or "compiler"
    local page = self:CreatePage()
    page:Show()
    self.editorPage, self.pageFrame = page, page
    -- The two columns are anchored manually inside the page. AceGUI's
    -- Flow layout applies per-row vertical offsets that misalign full-height
    -- siblings, so we only use layout engines *within* each column.
    Theme.CreateColumn(page, COLUMN_WIDTH)
    local sidebar = AceGUI:Create("SimpleGroup")
    sidebar:SetLayout("Flow")
    sidebar.noAutoHeight = true
    local sidebarWidth = SIDEBAR_WIDTH
    sidebar:SetWidth(sidebarWidth)
    sidebar.frame:SetParent(page)
    sidebar.frame:ClearAllPoints()
    sidebar.frame:SetPoint("TOPLEFT", page, "TOPLEFT", SIDEBAR_INSET, -SIDEBAR_TOP)
    sidebar.frame:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", SIDEBAR_INSET, PAGE_BOTTOM)
    sidebar.frame:Show()
    stripGroupSkin(sidebar)
    self.sidebar = sidebar

    local scopeDropdown = AceGUI:Create("WMC-Dropdown")
    scopeDropdown:SetLabel("Class")
    scopeDropdown:SetFullWidth(true)
    local list, order = {}, {}
    for _, class in ipairs(CLASS_ORDER) do
        list[class] = classLabel(class)
        table.insert(order, class)
    end
    scopeDropdown:SetList(list, order)
    scopeDropdown:SetValue(self.selectedScope)
    scopeDropdown:SetCallback("OnValueChanged", function(_, _, value)
        local previousScope = self.selectedScope
        self:Guard(function()
            self.selectedScope = value
            self.selectedName = nil
            self:RefreshList()
            self:NewTemplate()
        end, function()
            scopeDropdown:SetValue(previousScope)
        end)
    end)
    sidebar:AddChild(scopeDropdown)
    self.scopeDropdown = scopeDropdown

    -- Every button row is the same construction (a full-width group), so
    -- the vertical spacing between rows is identical.
    -- buttons: { { button, x } }.
    local function addButtonRow(buttons, height)
        local row = AceGUI:Create("SimpleGroup")
        row:SetLayout("WMC-Fixed")
        row:SetFullWidth(true)
        sidebar:AddChild(row)
        stripGroupSkin(row)
        row.noAutoHeight = true
        row:SetHeight(height or SIDEBAR_ROW)
        for _, entry in ipairs(buttons) do
            entry[1]:SetUserData("x", entry[2])
            row:AddChild(entry[1])
        end
        return row
    end
    local deleteButton = makeButton("Delete", 112, function() self:DeleteSelected() end)
    deleteButton:SetStyle("red")
    addButtonRow({
        { makeButton("New", 112, function()
            self:Guard(function() self:NewTemplate() end)
        end), 0 },
        { deleteButton, 120 },
    })
    addButtonRow({
        { makeButton("New Category", 90, function()
            Dialog:Show("WMC_NEW_CATEGORY")
        end), 0 },
        { makeButton("Import", 58, function()
            self:Guard(function() self:OpenImport() end)
        end), 95 },
        { makeButton("Export All", 74, function() self:ExportScope() end), 158 },
    }, SIDEBAR_LAST_ROW)

    local search = AceGUI:Create("WMC-EditBox")
    search:SetLabel("Search")
    search:SetFullWidth(true)
    search:DisableButton(true)
    search:SetText(self.filter or "")
    search:SetCallback("OnTextChanged", function(_, _, value)
        self.filter = value or ""
        self:RefreshList()
    end)
    -- Names only, or names and the source text (settings.searchInText).
    self.searchModeButton = self.searchModeButton or addon.SearchModeButton(
        function() return addon.db.settings.searchInText == true end,
        function(on)
            addon.db.settings.searchInText = on or nil
            self:RefreshList()
        end)
    search:SetSearch(true)
    search:SetSideButton(self.searchModeButton)
    sidebar:AddChild(search)
    self.searchBox = search
    sidebar:DoLayout()

    -- The list, in a well of its own wider than the controls over it.
    local templateScroll = AceGUI:Create("WMC-ScrollFrame")
    templateScroll:SetFramed(true)
    templateScroll:SetLayout("List")
    templateScroll:SetWidth(SIDEBAR_WIDTH)
    templateScroll.frame:SetParent(page)
    templateScroll.frame:ClearAllPoints()
    templateScroll.frame:SetPoint("TOPLEFT", page, "TOPLEFT", SIDEBAR_INSET, -LIST_TOP)
    templateScroll.frame:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", SIDEBAR_INSET, PAGE_BOTTOM)
    templateScroll.frame:Show()
    self.templateScroll = templateScroll

    -- Right column: editor + preview + status.
    local editor = AceGUI:Create("WMC-ScrollFrame")
    editor:SetLayout("List")
    editor.frame:SetParent(page)
    editor.frame:SetPoint("TOPLEFT", page, "TOPLEFT", EDITOR_LEFT, -EDITOR_TOP)
    editor.frame:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -EDITOR_RIGHT, PAGE_BOTTOM)
    editor:SetBarSpace(EDITOR_BAR_SPACE)
    editor:SetLeftReach(EDITOR_LEFT_REACH)
    editor.frame:Show()
    self.editor = editor
    self:BuildPageTabs(window)
    self:RefreshPageTabs()

    window:Hide()
    self:RefreshList()
    self:NewTemplate()
end

-- Opens the window on the page last shown, or closes it.
function UI:Toggle()
    if not self.window then
        self:Initialize()
    end
    if self.window.frame:IsShown() then
        addon:SetEditorGroupAuras(false)
        self.window:Hide()
    else
        -- Preview-As lasts for one editor session (§13.5).
        self:ClearPreviewAs()
        self.window:Show()
        self:SnapWindow()
        self:PageShown()
    end
end

--[[-----------------------------------------------------------------------------
Pages. The window shows one at a time (self.page). "compiler" and "alerts"
are this file's, one page with another kind of template on it; the others
belong to PAGE_OWNERS, which have:
  :BuildPage()       its frame (UI:CreatePage), made on the first call; nil
                     while it can't be shown
  :PageShown()       it is on screen: catch up with what changed
  :PageHidden()      another page took its place
  :WindowClosed()    the window closed, on whichever page
  :IsDirty(), :Guard(continue), :Revert()
                     its unsaved edits, as the Compiler's (none: no edits)
-------------------------------------------------------------------------------]]
local PAGE_OWNERS = {
    macros = function() return addon.BankUI end,
    keys = function() return addon.KeyList end,
    loadouts = function() return addon.LoadoutsPage end,
    guide = function() return addon.Guide end,
    settings = function() return addon.Settings end,
}
local EDITOR_PAGES = { compiler = true, alerts = true }

-- An empty page, over the window's content; hidden.
function UI:CreatePage()
    local content = self.window.content
    local page = CreateFrame("Frame", nil, content)
    page:SetAllPoints(content)
    page:Hide()
    return page
end

function UI:IsPageShown(page)
    return self.window ~= nil and self.window.frame:IsShown() and self.page == page
end

-- The Compiler's or the alerts' page is on screen.
function UI:EditorShown()
    return self.window ~= nil and self.window.frame:IsShown() and EDITOR_PAGES[self.page] == true
end

function UI:ClosePopups()
    Menu:Close()
    Dialog:Cancel()
    addon.IconPicker:Cancel()
    addon.MuteDialog:Cancel()
    addon.KeyPrompt:Cancel()
end

-- The shown page's unsaved edits: whether it has any, the question before
-- leaving them, and dropping them.
function UI:PageDirty()
    if EDITOR_PAGES[self.page] then
        return self:IsEditorDirty()
    end
    local owner = self.pageOwners[self.page]
    return owner.IsDirty ~= nil and owner:IsDirty()
end

local function leavePage(self, continue)
    local editor = EDITOR_PAGES[self.page]
    local owner = not editor and self.pageOwners[self.page]
    local function left()
        -- still there: Discard was the answer
        if self:PageDirty() then
            if editor then
                self:RedrawEditor()
            else
                owner:Revert()
            end
        end
        continue()
    end
    if editor then
        self:Guard(left)
    elseif owner.Guard then
        owner:Guard(left)
    else
        left()
    end
end

-- Puts `page` in the window. Its owner is told once it is on screen: now,
-- or when the window opens.
local function setPage(self, page)
    local frame = self.editorPage
    local owner
    if not EDITOR_PAGES[page] then
        owner = PAGE_OWNERS[page]()
        frame = owner:BuildPage()
        self.pageOwners[page] = owner
    end
    self:ClosePopups()
    local before = self.pageOwners[self.page]
    if before then
        before:PageHidden()
    elseif owner then
        addon:SetEditorGroupAuras(false)
    end
    if self.pageFrame then
        self.pageFrame:Hide()
    end
    self.pageBefore = self.page ~= page and self.page or self.pageBefore
    self.page, self.pageFrame = page, frame
    frame:Show()
    if not owner then
        local kind = page == "alerts" and "notify" or nil
        if kind ~= self.kind then
            self.kind = kind
            self.selectedName = nil
            self:NewTemplate()
        end
    end
    self:RefreshPageTabs()
    if self.window.frame:IsShown() then
        self:PageShown()
    end
end

-- The shown page catches up with what changed while it was hidden.
function UI:PageShown()
    local owner = self.pageOwners[self.page]
    if owner then
        owner:PageShown()
        return
    end
    self:RefreshList()
    self:RefreshSelected()
    if self.editorDrawnHidden then
        redrawFrame:Show()
    end
end

-- Goes to `page` in the open window, after the unsaved-changes guard, then
-- runs continue (nil: nothing).
function UI:ShowPage(page, continue)
    if page == self.page then
        self:RefreshPageTabs()
        if continue then
            continue()
        end
        return
    end
    if PAGE_OWNERS[page] and not PAGE_OWNERS[page]():BuildPage() then
        return
    end
    leavePage(self, function()
        setPage(self, page)
        if continue then
            continue()
        end
    end)
end

-- As ShowPage, opening the window first. Edits left in a closed window
-- are asked about where they are.
function UI:OpenPage(page, continue)
    if not self.window then
        self:Initialize()
    end
    if PAGE_OWNERS[page] and not PAGE_OWNERS[page]():BuildPage() then
        return
    end
    if not self.window.frame:IsShown() then
        if page ~= self.page and not self:PageDirty() then
            setPage(self, page)
        end
        self:Toggle()
    end
    self:ShowPage(page, continue)
end

-- Opens the window on `page`, or closes it when that page is on screen.
function UI:TogglePage(page)
    if self:IsPageShown(page) then
        self:Toggle()
    else
        self:OpenPage(page)
    end
end

-- Redraws the editor from what it was last drawn for (the selected saved
-- template, or a fresh draft). Only for an editor nobody could have typed
-- into: anything unsaved is lost.
function UI:RedrawEditor()
    local record = self:Record(self.selectedScope, self.selectedName)
    if self.editingDraft or not record then
        self:NewTemplate()
    else
        self:DrawEditor(savedTemplate(self.selectedScope, self.selectedName, record))
    end
end

--[[-----------------------------------------------------------------------------
Unsaved-changes guard
-------------------------------------------------------------------------------]]

-- True when the editor's name or source differs from what was loaded into
-- it (the saved record, or the defaults of a fresh draft).
function UI:IsEditorDirty()
    if not self.source or not self.nameBox then
        return false
    end
    return self:GetEditorSource() ~= (self.cleanSource or "")
        or (self.nameBox:GetText() or "") ~= (self.cleanName or "")
end

--[[-----------------------------------------------------------------------------
Source tabs (§13.2). The template is ONE source text (self.fullSource); a
mode tab shows and edits only that mode's slice of it (Compiler.SplitModes /
JoinModes), so nothing is stored twice and the All tab is the whole text --
except parked modes (`#MODE NAME OFF`, §5.13), which show only on their own
tab. Slices are re-cut only when the shown tab changes (or while the All
tab is shown), never while a slice is being edited.
-------------------------------------------------------------------------------]]

-- Key of the slice a parked slice follows (its anchor): "" for Base, else
-- the mode's name.
local function sliceKey(segment)
    return segment.kind == "BASE" and "" or segment.name
end

-- Sets allLineMap (the template line of each line shown on the All tab)
-- from the slices in template order, `hidden` marking the parked ones.
function UI:SetAllLineMap(slices, hidden)
    local lineMap, keyParts, line = {}, {}, 0
    for _, slice in ipairs(slices) do
        local count = slice.lineCount
        if hidden[slice] then
            table.insert(keyParts, line .. "+" .. count)
        else
            for offset = 1, count do
                table.insert(lineMap, line + offset)
            end
        end
        line = line + count
    end
    self.allLineMap, self.allLineKey = lineMap, table.concat(keyParts, ",")
end

-- The All tab's text: every slice but the parked ones. Remembers each
-- parked slice with the slice it follows (allParked), for CommitTab to put
-- it back in place, and the template line of each shown line (allLineMap).
-- Both are nil when nothing is parked: the All tab is then the whole text.
-- The parked set is fixed here, when All is shown: a mode switched to OFF
-- while All is shown stays shown until the tab is shown again.
function UI:BuildAllView()
    local segments = addon.Compiler.SplitModes(self.fullSource or "")
    local shown, parked, hidden = {}, {}, {}
    local anchor = ""
    for _, segment in ipairs(segments) do
        if segment.off then
            table.insert(parked, { segment = segment, anchor = anchor })
            hidden[segment] = true
        else
            table.insert(shown, segment)
            anchor = sliceKey(segment)
        end
    end
    if #parked == 0 then
        self.allParked, self.allLineMap, self.allLineKey = nil, nil, nil
        return self.fullSource or ""
    end
    self.allParked = parked
    self:SetAllLineMap(segments, hidden)
    return addon.Compiler.JoinModes(shown)
end

-- Shows the All tab.
function UI:ShowAllTab()
    self.activeTab = TAB_ALL
    self:ShowSourceText(self:BuildAllView())
end

-- Folds the source box's current text back into the full source.
function UI:CommitTab()
    if not self.source then
        return
    end
    local text = self.source:GetText() or ""
    local segment = type(self.activeTab) == "number" and self.modeSegments and self.modeSegments[self.activeTab]
    if segment then
        segment.text = text
        self.fullSource = addon.Compiler.JoinModes(self.modeSegments)
    elseif self.allParked then
        -- Each parked slice goes back after the slice it followed, or at
        -- the end when that slice is gone (renamed or deleted on All).
        local merged, placed, hidden = {}, {}, {}
        local function placeAfter(key)
            for index, entry in ipairs(self.allParked) do
                if not placed[index] and entry.anchor == key then
                    placed[index] = true
                    table.insert(merged, entry.segment)
                    hidden[entry.segment] = true
                end
            end
        end
        local shown = addon.Compiler.SplitModes(text)
        for _, slice in ipairs(shown) do
            table.insert(merged, slice)
            placeAfter(sliceKey(slice))
        end
        for index, entry in ipairs(self.allParked) do
            if not placed[index] then
                table.insert(merged, entry.segment)
                hidden[entry.segment] = true
            end
        end
        self.fullSource = addon.Compiler.JoinModes(merged)
        self:SetAllLineMap(merged, hidden)
    else
        self.fullSource = text
    end
end

-- The whole template source being edited, whatever tab is shown.
function UI:GetEditorSource()
    self:CommitTab()
    return self.fullSource or ""
end

-- Puts `text` into the source box without it counting as a user edit.
function UI:ShowSourceText(text)
    local editing = self.editing
    self.editing = false
    self.source:SetText(text)
    self.editing = editing
end

-- Line number (in the whole template) just before the shown slice.
function UI:TabLineOffset()
    local segment = type(self.activeTab) == "number" and self.modeSegments and self.modeSegments[self.activeTab]
    return segment and (segment.startLine - 1) or 0
end

-- The template line of line `shown` of the source box. On the All tab with
-- parked modes the shown lines skip theirs (allLineMap); a line past the
-- map (just typed at the end) continues from its last entry.
function UI:TemplateLine(shown)
    local lineMap = self.activeTab == TAB_ALL and self.allLineMap
    if lineMap then
        return lineMap[shown] or ((lineMap[#lineMap] or 0) + shown - #lineMap)
    end
    return self:TabLineOffset() + shown
end

-- Rebuilds the tab row from the current slices: All, then (with modes)
-- Base and one tab per mode, then "+ Mode". modeMarks colors a tab green
-- (its mode is the selected branch) or red (an error points into it).
function UI:RefreshTabs()
    if not self.tabStrip then
        return
    end
    local segments = self.modeSegments or {}
    local marks = self.modeMarks or {}
    local function label(text, mark)
        if mark == "error" then
            return "|cff" .. HIGHLIGHT_COLORS.bad .. text .. "|r"
        elseif mark == "active" then
            return "|cff" .. HIGHLIGHT_COLORS.active .. text .. "|r"
        end
        return text
    end
    local tabs = { { value = TAB_ALL, text = "All" } }
    if #segments > 1 then
        for index, segment in ipairs(segments) do
            if segment.kind == "BASE" then
                table.insert(tabs, { value = index, text = label("Base", marks[index]) })
            elseif segment.off and not marks[index] then
                -- Parked (OFF): dimmed, it never compiles.
                table.insert(tabs, { value = index, text = "|cff808080" .. segment.name .. "|r" })
            else
                table.insert(tabs, { value = index, text = label(segment.name, marks[index]) })
            end
        end
    end
    table.insert(tabs, { value = TAB_ADD, text = "+ Mode" })
    local key = {}
    for _, tab in ipairs(tabs) do
        table.insert(key, tostring(tab.value) .. "=" .. tab.text)
    end
    key = table.concat(key, ";")
    if key ~= self.tabKey then
        self.tabKey = key
        self.tabStrip:SetTabs(tabs)
    end
    self.tabStrip:SelectTab(self.activeTab)
end

-- Loads a whole template source into the editor, on the All tab.
function UI:LoadSource(text)
    self.fullSource = text or ""
    self.modeSegments = addon.Compiler.SplitModes(self.fullSource)
    self.modeMarks = {}
    self.tabKey = nil
    self:ResetAutoWatches(self.fullSource)
    self:ShowAllTab()
    self:RefreshTabs()
end

-- Switches the source box to another tab (TAB_ALL or a slice index).
function UI:SelectTab(value, tabButton)
    if value == TAB_ADD then
        self:OpenModeMenu(tabButton)
        if self.tabStrip then
            self.tabStrip:SelectTab(self.activeTab)
        end
        return
    end
    self:CommitTab()
    self.modeSegments = addon.Compiler.SplitModes(self.fullSource)
    local segment = type(value) == "number" and self.modeSegments[value]
    if segment and #self.modeSegments > 1 then
        self.activeTab = value
        self:ShowSourceText(segment.text)
    else
        self:ShowAllTab()
    end
    self.highlightKey = nil
    self:RefreshTabs()
    self:RefreshStatus(self:RefreshPreviewFromSource())
end

-- True when `source` already has `#WATCH <watch>` (with or without a
-- modifier) in its metadata.
local function hasWatch(source, watch)
    for line in ((source or "") .. "\n"):gmatch("(.-)\n") do
        local name = line:match("^%s*#WATCH%s+(%S+)")
        if name and string.upper(name) == watch then
            return true
        end
    end
    return false
end

local function splitSourceLines(source)
    local lines = {}
    for line in ((source or "") .. "\n"):gmatch("(.-)\n") do
        table.insert(lines, line)
    end
    return lines
end

local function findDefaultLine(lines)
    for index, line in ipairs(lines) do
        if line:match("^%s*#DEFAULT%s*$") then
            return index
        end
    end
end

-- The line the metadata ends above: #DEFAULT.
local function findBodyLine(lines, kind)
    -- A notification template (§5.20) has none: its first #IF or #MODE.
    if kind == "notify" then
        for index, line in ipairs(lines) do
            if line:match("^%s*#IF[%s%[]") or line:match("^%s*#MODE[%s%[]") then
                return index
            end
        end
        return nil
    end
    return findDefaultLine(lines)
end

-- Inserts "#WATCH <watch>" into `lines` after the last metadata line above
-- #DEFAULT (line `defaultLine`), leaving exactly one blank line between the
-- #WATCH block and #DEFAULT. Returns #DEFAULT's new line number.
local function insertWatchLine(lines, defaultLine, watch)
    local last = defaultLine - 1
    while last > 0 and lines[last]:match("^%s*$") do
        last = last - 1
    end
    for _ = last + 1, defaultLine - 1 do
        table.remove(lines, last + 1)
    end
    table.insert(lines, last + 1, "#WATCH " .. watch)
    table.insert(lines, last + 2, "")
    return last + 3
end

local function copySet(set)
    local copy = {}
    for key in pairs(set or {}) do
        copy[key] = true
    end
    return copy
end

-- Automatic #WATCH: a condition that needs a #WATCH the template lacks gets
-- it added once its line is finished; without it the condition's branch
-- could only be picked on login or save. Never added back once the player
-- removes it. A watch already missing when the template was loaded waits
-- for the first edit (or the save): merely opening a template never
-- changes it.
function UI:ResetAutoWatches(source)
    self.autoWatchSkip = {}
    self.autoWatchSeen = {}
    self.autoWatchDeferred = {}
    local parsed = self:Parse(source)
    if not parsed then
        return
    end
    for watch in pairs(addon.Compiler.NeededWatches(parsed)) do
        if not parsed.watchSet[watch] then
            self.autoWatchDeferred[watch] = true
        end
    end
    self.autoWatchSeen = copySet(parsed.watchSet)
end

-- Line number (in the whole template) the cursor is on.
function UI:CursorLine()
    local offset = self.source:GetCursorOffset()
    local _, breaks = (self.source:GetText() or ""):sub(1, offset):gsub("\n", "")
    return self:TemplateLine(breaks + 1)
end

-- Adds the missing #WATCHes the template's finished lines need. A line is
-- finished once the cursor has left it, so a condition still being typed
-- adds nothing; with `all` (saving) every line counts. While the cursor is
-- in the metadata nothing is added, so lines never move under it.
function UI:AutoAddWatches(all)
    if not self.source or not self.editing then
        return
    end
    local source = self:GetEditorSource()
    local parsed = self:Parse(source)
    if not parsed then
        return
    end
    local skip = self.autoWatchSkip or {}
    self.autoWatchSkip = skip
    for watch in pairs(self.autoWatchSeen or {}) do
        if not parsed.watchSet[watch] then
            skip[watch] = true
        end
    end
    self.autoWatchSeen = copySet(parsed.watchSet)
    if all or self:IsEditorDirty() then
        self.autoWatchDeferred = {}
    end
    local deferred = self.autoWatchDeferred or {}
    local lines = splitSourceLines(source)
    local defaultLine = findBodyLine(lines, self.kind)
    if not defaultLine then
        return
    end
    local cursorLine = self:CursorLine()
    local typing = not all and self.source.editBox:HasFocus()
    if typing and cursorLine <= defaultLine then
        return
    end
    local missing = {}
    for watch, needLines in pairs(addon.Compiler.NeededWatches(parsed)) do
        if not parsed.watchSet[watch] and not skip[watch] and not deferred[watch] then
            local first
            for line in pairs(needLines) do
                if not (typing and line == cursorLine) and (not first or line < first) then
                    first = line
                end
            end
            if first then
                table.insert(missing, { watch = watch, line = first })
            end
        end
    end
    if #missing == 0 then
        return
    end
    table.sort(missing, function(a, b)
        if a.line ~= b.line then
            return a.line < b.line
        end
        return a.watch < b.watch
    end)
    local oldCount = #lines
    for _, entry in ipairs(missing) do
        defaultLine = insertWatchLine(lines, defaultLine, entry.watch)
        self.autoWatchSeen[entry.watch] = true
    end
    local updated = table.concat(lines, "\n")
    local lineShift, byteShift = #lines - oldCount, #updated - #source
    local cursor = self.source:GetCursorOffset()
    if cursorLine < defaultLine - lineShift then
        -- Cursor above the inserted lines (only when not typing): stays put.
        lineShift, byteShift = 0, 0
    end
    self.fullSource = updated
    local segment = type(self.activeTab) == "number" and self.modeSegments and self.modeSegments[self.activeTab]
    local shown = updated
    if segment then
        self.modeSegments = addon.Compiler.SplitModes(updated)
        if segment.kind == "MODE" then
            -- The metadata is in Base: the shown mode slice is unchanged.
            return
        end
        shown = self.modeSegments[self.activeTab].text
    elseif self.allParked then
        -- All: the inserted lines are in Base, which the box shows first
        -- and whole, so swap the box's Base for the updated one.
        local oldBase = addon.Compiler.SplitModes(source)[1].text
        shown = addon.Compiler.SplitModes(updated)[1].text
            .. (self.source:GetText() or ""):sub(#oldBase + 1)
    end
    local editing = self.editing
    self.editing = false
    self.source:ReplaceText(shown, cursor + byteShift, lineShift)
    self.editing = editing
    if self.allParked and not segment then
        self:CommitTab() -- moves the All tab's line map down past the new lines
    end
    self.highlightKey = nil
end

-- Appends a new mode (a free name based on `name`) and shows its tab.
-- `watch`, when given, is added to the metadata if the template lacks it
-- (a preset's condition needs it to ever update).
function UI:AddMode(name, condition, watch)
    if not self.source then
        return
    end
    local source = self:GetEditorSource()
    local used = {}
    for _, segment in ipairs(addon.Compiler.SplitModes(source)) do
        if segment.kind == "MODE" then
            used[segment.name] = true
        end
    end
    local base = string.upper(name)
    local candidate, suffix = base, 2
    while used[candidate] do
        candidate = base .. "_" .. suffix
        suffix = suffix + 1
    end
    local lines = splitSourceLines(source)
    local defaultLine = findBodyLine(lines, self.kind)
    if not defaultLine and self.kind == "notify" then
        defaultLine = #lines + 1 -- no branch yet: the watch goes at the end
    end
    if not defaultLine then
        table.insert(lines, "#DEFAULT")
        defaultLine = #lines
    end
    if watch and not hasWatch(source, watch) then
        insertWatchLine(lines, defaultLine, watch)
    end
    while #lines > 0 and lines[#lines]:match("^%s*$") do
        table.remove(lines)
    end
    table.insert(lines, "")
    table.insert(lines, "#MODE " .. candidate .. " " .. condition)
    table.insert(lines, "")
    self.fullSource = table.concat(lines, "\n")
    self:ShowAllTab()
    local segments = addon.Compiler.SplitModes(self.fullSource)
    for index, segment in ipairs(segments) do
        if segment.kind == "MODE" and segment.name == candidate then
            self:SelectTab(index)
            break
        end
    end
    self:SetStatus("Added mode " .. candidate .. ".", OK_COLOR)
    return candidate
end

-- Runs continue() now, or -- when the editor has unsaved edits -- after
-- saving them (Bank:SaveOnLeave; a failed save stays on them, its error
-- shown, and runs cancel()), or after the unsaved-changes popup: Save
-- (only if the save succeeds), Discard, or Escape, which keeps editing and
-- runs cancel() (e.g. to put a dropdown back).
function UI:Guard(continue, cancel)
    if not self:IsEditorDirty() then
        continue()
        return
    end
    if addon.Bank:SaveOnLeave() then
        local name = self.nameBox:GetText() or ""
        local saved, message = self:SaveSelected()
        local compileError = saved and message
        if not saved then
            if cancel then
                cancel()
            end
            return
        end
        continue()
        if compileError then
            addon:Print(name .. ": saved, but compilation failed: " .. compileError)
        end
        return
    end
    self.guardContinue, self.guardCancel = continue, cancel
    local name = (not self.editingDraft and self.selectedName) or (self.nameBox and self.nameBox:GetText()) or ""
    Dialog:Show("WMC_DISCARD_CHANGES", name)
end

local function takeGuard(self)
    local continue, cancel = self.guardContinue, self.guardCancel
    self.guardContinue, self.guardCancel = nil, nil
    return continue, cancel
end

-- Closing saves the edits (Bank:SaveOnLeave). The window is already
-- going: a failed save says so in chat, and the edits stay in the editor.
function UI:SaveOnClose()
    if not (self:IsEditorDirty() and addon.Bank:SaveOnLeave()) then
        return
    end
    local name = self.nameBox:GetText() or ""
    local saved, message = self:SaveSelected()
    if not saved then
        addon:Print("'" .. name .. "' was not saved: " .. tostring(message) .. " Its edits are still in the Compiler.")
        return
    end
    if message then
        addon:Print(name .. ": saved, but compilation failed: " .. message)
    end
end

-- [Save]: save (Create for a draft); go on only if that worked. A failed
-- save (invalid or taken name...) leaves the editor as it is, with the
-- error in the status line, and runs cancel() like Escape.
function UI:GuardSave()
    local continue, cancel = takeGuard(self)
    if self:SaveSelected() then
        if continue then
            continue()
        end
    elseif cancel then
        cancel()
    end
end

-- [Discard]: go on without saving.
function UI:GuardDiscard()
    local continue = takeGuard(self)
    if continue then
        continue()
    end
end

-- Escape: keep editing.
function UI:GuardCancel()
    local _, cancel = takeGuard(self)
    if cancel then
        cancel()
    end
end

--[[-----------------------------------------------------------------------------
Template list
-------------------------------------------------------------------------------]]

-- Adds one template row to the list.
local function addTemplateRow(self, scope, name, record, indent)
    local id = addon:TemplateId(scope, name)
    local runtime = addon.runtime.byId[id]
    if self.kind == "notify" then
        runtime = addon.Notify.byId[id]
    end
    local disabled = record.enabled == false
    local hasError = runtime and runtime.error and true or false
    local isDirty = runtime and runtime.dirty and true or false
    local isSelected = self.selectedName == name

    local row = AceGUI:Create("WMC-ListRow")
    row:SetFullWidth(true)
    row:SetIndent(indent)
    local classCoords = scope ~= "GENERAL" and classIconCoords(scope)
    if record.icon then
        row:SetRowIcon(record.icon)
    elseif classCoords then
        row:SetRowIcon(CLASS_ICON, classCoords)
    else
        row:SetRowIcon(nil) -- nil shows the black-square placeholder
    end
    row:SetText(disabled and (name .. " (off)") or name)
    if disabled then
        row:SetTextColor(unpack(Theme.colors.disabled))
    elseif isDirty then
        row:SetTextColor(1, 1, 0.5)
    else
        row:SetTextColor(unpack(Theme.colors.text))
    end
    row:SetRowBackground(addon.TemplateRowColor(scope, hasError, isSelected, disabled))
    row:SetSelected(isSelected)
    row:SetError(hasError)
    if isSelected then
        self.selectedRow = row
    end
    local hoverColor = addon.ClassColor(scope)
    if hoverColor then
        row:SetHoverColor(hoverColor.r, hoverColor.g, hoverColor.b)
    end -- GENERAL scope: leave the default white hover from OnAcquire
    row:SetCallback("OnClick", function()
        if self.selectedName == name and self.selectedScope == scope and not self.editingDraft then
            return -- already open; don't prompt to discard our own edits
        end
        local kind = self.kind
        self:Guard(function()
            self:Select(scope, name, kind)
        end)
    end)
    row:SetCallback("OnIconClick", function()
        self:PickIconFor(scope, name)
    end)
    if self.kind == "notify" then
        -- No button, so no key to bind (§5.20).
        self.templateScroll:AddChild(row)
        return
    end
    -- Its key here at the row's end; a right-click binds one (KeyPrompt.lua).
    local id = addon:TemplateId(scope, name)
    local key, level = addon.Keys:KeyFor("template", id)
    row:SetKeyText(key and addon.Keys.ShortText(key))
    row:SetCallback("OnRightClick", function()
        addon.KeyPrompt:Open("template", id, name)
    end)
    if key then
        row:SetCallback("OnEnter", function(widget)
            local Tooltip = addon.Tooltip
            Tooltip:SetOwner(widget.frame, "ANCHOR_RIGHT")
            Tooltip:SetText(name)
            Tooltip:AddLine("Key: " .. addon.Keys.KeyText(key) .. " (" .. addon.Keys.LevelName(level) .. ")")
            Tooltip:AddLine("Right-click to change it.", 0.6, 0.6, 0.6)
            Tooltip:Show()
        end)
        row:SetCallback("OnLeave", function()
            addon.Tooltip:Hide()
        end)
    end
    self.templateScroll:AddChild(row)
end

-- Adds one category header row (collapsible, right-click menu) or, when
-- name is nil, the non-collapsible "Uncategorized" section header.
-- `forceOpen` (search active) shows it expanded without changing the
-- stored collapsed state.
local function addCategoryRow(self, scope, name, count, collapsed, forceOpen)
    local row = AceGUI:Create("WMC-ListRow")
    row:SetFullWidth(true)
    row:SetRowIcon(false)
    if name then
        row:SetText(name .. "  " .. COUNT_COLOR .. "(" .. count .. ")|r")
        row:SetTextColor(unpack(Theme.colors.category))
        if forceOpen then
            row:SetExpanded(nil)
        else
            row:SetExpanded(not collapsed)
            row:SetCallback("OnToggle", function()
                addon:SetCategoryCollapsed(scope, name, not collapsed, self.kind)
            end)
            row:SetCallback("OnClick", function()
                addon:SetCategoryCollapsed(scope, name, not collapsed, self.kind)
            end)
        end
        row:SetCallback("OnRightClick", function()
            self:OpenCategoryMenu(name)
        end)
    else
        row:SetText("Uncategorized" .. "  " .. COUNT_COLOR .. "(" .. count .. ")|r")
        row:SetTextColor(unpack(Theme.colors.categoryNone))
        row:SetExpanded(nil)
    end
    self.templateScroll:AddChild(row)
end

-- A template's name, or with inText its source too, holds the filter
-- (plain text, any case).
local function matchesFilter(name, record, filter, inText)
    if filter == "" then
        return true
    end
    filter = string.lower(filter)
    return string.lower(name):find(filter, 1, true) ~= nil
        or (inText and string.lower(record.source or ""):find(filter, 1, true) ~= nil)
end

-- Scroll position of the template list, in pixels from the top. The
-- ScrollFrame keeps it in status.offset and re-derives the scrollbar from it
-- on its deferred FixScroll; rebuilding the rows can reset it to 0 on the
-- way, so RefreshList saves it first and restores it after.
local function listScrollStatus(scroll)
    return scroll.status or scroll.localstatus
end

function UI:RefreshList()
    if not self.templateScroll or not addon.db then
        return
    end
    local scroll = self.templateScroll
    local status = listScrollStatus(scroll)
    local keepOffset = status and status.offset or 0
    local center = self.centerOnRefresh
    self.centerOnRefresh = nil
    self.selectedRow = nil
    scroll:ReleaseChildren()
    local scope = self.selectedScope
    local values = self:Records(scope)
    local categories = addon:CategoryStore(self.kind)[scope]
    local filter = self.filter or ""
    local searching = filter ~= ""
    local inText = addon.db.settings.searchInText == true

    local byCategory, uncategorized = {}, {}
    for name, record in pairs(values) do
        if matchesFilter(name, record, filter, inText) then
            local category = record.category
            if category and categories and categories[category] then
                byCategory[category] = byCategory[category] or {}
                table.insert(byCategory[category], name)
            else
                table.insert(uncategorized, name)
            end
        end
    end
    table.sort(uncategorized)

    local categoryNames = categories and sortedKeys(categories) or {}
    local hasCategories = #categoryNames > 0

    for _, category in ipairs(categoryNames) do
        local members = byCategory[category] or {}
        -- While searching, categories without a match are hidden and the
        -- rest are shown open.
        if not searching or #members > 0 then
            table.sort(members)
            local collapsed = categories[category].collapsed and not searching
            addCategoryRow(self, scope, category, #members, categories[category].collapsed, searching)
            if not collapsed then
                for _, name in ipairs(members) do
                    addTemplateRow(self, scope, name, values[name], 16)
                end
            end
        end
    end
    if #uncategorized > 0 then
        if hasCategories then
            addCategoryRow(self, scope, nil, #uncategorized)
        end
        for _, name in ipairs(uncategorized) do
            addTemplateRow(self, scope, name, values[name], 0)
        end
    end
    scroll:SetEmptyText(not next(values) and not hasCategories
        and "No " .. (self.kind == "notify" and "notifications" or "templates") .. " in " .. className(scope) .. " yet."
        or nil)
    self:RestoreListScroll(center and self.selectedRow or nil, keepOffset)
end

-- After a rebuild: centre `row` in the visible part of the list when given
-- (a template was just selected), otherwise keep the previous offset.
-- FixScroll clamps the offset to the content and moves the scrollbar; the
-- deferred FixScroll queued after layout reads the same offset.
function UI:RestoreListScroll(row, keepOffset)
    local scroll = self.templateScroll
    local status = listScrollStatus(scroll)
    if not status then
        return
    end
    local offset = keepOffset or 0
    if row then
        local top = 0
        for _, child in ipairs(scroll.children or {}) do
            if child == row then
                break
            end
            top = top + (child.frame:GetHeight() or 0)
        end
        local viewHeight = scroll.scrollframe and scroll.scrollframe:GetHeight() or 0
        offset = top + (row.frame:GetHeight() or 0) / 2 - viewHeight / 2
    end
    status.offset = math.max(0, math.floor(offset))
    -- Sizes are only reliable while the window is shown; when hidden, the
    -- stored offset is applied by the ScrollFrame's own FixScroll once shown.
    if scroll.FixScroll and self:EditorShown() then
        scroll:FixScroll()
    end
end

-- Dropdown items for the editor's category selector: "None" plus the
-- selected scope's categories (alphabetical).
function UI:BuildCategoryList()
    local list, order = {}, {}
    list[NO_CATEGORY] = DIM_COLOR .. "None|r"
    table.insert(order, NO_CATEGORY)
    local categories = addon.db and addon:CategoryStore(self.kind)[self.selectedScope]
    for _, category in ipairs(categories and sortedKeys(categories) or {}) do
        list[category] = category
        table.insert(order, category)
    end
    return list, order
end

-- Rebuilds the editor's category dropdown after category CRUD without
-- touching the rest of the editor (unsaved source edits stay intact).
function UI:RefreshCategoryDropdown()
    local dropdown = self.categoryDropdown
    if not dropdown then
        return
    end
    local list, order = self:BuildCategoryList()
    dropdown:SetList(list, order)
    local current
    if self.editingDraft then
        current = self.draftCategory
    else
        local record = self:Record(self.selectedScope, self.selectedName)
        current = record and record.category
    end
    if current and not list[current] then
        current = nil
    end
    dropdown:SetValue(current or NO_CATEGORY)
    self:RefreshHeader()
end

function UI:UpdateEditorIcon()
    if not self.iconWidget then
        return
    end
    local icon
    if self.editingDraft then
        icon = self.draftIcon
    else
        local record = self:Record(self.selectedScope, self.selectedName)
        icon = record and record.icon
    end
    local scope = self.selectedScope
    local classCoords = scope and scope ~= "GENERAL" and classIconCoords(scope)
    if icon then
        self.iconWidget:SetImage(icon, ICON_ZOOM, 1 - ICON_ZOOM, ICON_ZOOM, 1 - ICON_ZOOM)
        self.iconWidget.image:SetVertexColor(1, 1, 1, 1)
    elseif classCoords then
        self.iconWidget:SetImage(CLASS_ICON, unpack(classCoords))
        self.iconWidget.image:SetVertexColor(1, 1, 1, 1)
    else
        self.iconWidget:SetImage(BLACK_SQUARE)
        self.iconWidget.image:SetVertexColor(0.02, 0.02, 0.02, 1)
    end
end

function UI:PickIconFor(scope, name)
    local record = self:Record(scope, name)
    if not record then
        return
    end
    local kind = self.kind
    addon.IconPicker:Open(record.icon, function(icon)
        addon:SetTemplateIcon(scope, name, icon, kind)
        if self.selectedScope == scope and self.selectedName == name and not self.editingDraft then
            self:UpdateEditorIcon()
        end
    end, self.window and self.window.frame)
end

function UI:PickEditorIcon()
    if self.editingDraft then
        addon.IconPicker:Open(self.draftIcon, function(icon)
            self.draftIcon = icon
            self:UpdateEditorIcon()
        end, self.window and self.window.frame)
    elseif self.selectedName then
        self:PickIconFor(self.selectedScope, self.selectedName)
    end
end

-- Loads a saved template into the editor, showing its kind (`kind` as
-- addon:TemplateStore's; nil: a macro template). Internal: callers that act
-- on a player's click go through UI:Guard first.
function UI:Select(scope, name, kind)
    local store = addon.db and addon:TemplateStore(kind)
    local record = store and store[scope] and store[scope][name]
    if not record then
        return
    end
    local sameKind = kind == self.kind
    self.kind = kind
    self:RefreshPageTabs()
    -- The list rebuild that follows centres this template's row.
    self.centerOnRefresh = true
    -- Just saved (created, re-saved or renamed) from this editor: it already
    -- shows exactly this record, so update it in place. Rebuilding would
    -- destroy the Save button under the cursor mid-click (no press/hover
    -- feedback) and move keyboard focus.
    if sameKind and self.source and self.nameBox and scope == self.selectedScope
        and self.nameBox:GetText() == name and self:GetEditorSource() == (record.source or "") then
        self:AdoptSaved(scope, name, record)
        return
    end
    self.selectedScope = scope
    self.selectedName = name
    if self.scopeDropdown then
        self.scopeDropdown:SetValue(scope)
    end
    self:DrawEditor(savedTemplate(scope, name, record))
    self:RefreshList()
end

-- Turns the current editor contents into "the saved record" without
-- redrawing: heading, Save label, enabled actions, and the clean snapshot
-- the unsaved-changes guard compares against.
function UI:AdoptSaved(scope, name, record)
    self.selectedScope = scope
    self.selectedName = name
    self.editingDraft = false
    self.cleanName = name
    self.cleanSource = record.source or ""
    self.enabledValue = record.enabled ~= false
    self:RefreshHeader()
    if self.saveButton then
        self.saveButton:SetText("Save")
    end
    if self.moveDropdown then
        self.moveDropdown:SetDisabled(false)
        self.moveDropdown:SetValue(scope)
    end
    for _, button in ipairs(self.actionButtons or {}) do
        button:SetDisabled(false)
    end
    self:RefreshSourceIcons()
    self:RefreshCategoryDropdown()
    self:UpdateEditorIcon()
    self:RefreshList()
    self:RefreshSelected()
end

-- The guide's "Try it" (Guide.lua): opens `source` as a new, unsaved
-- GENERAL template (so any class can try it) of `kind` (nil: a macro
-- template), named from `base`, with the Preview-as line set to `state`
-- (nil: the live state). Opens the window if needed and goes through the
-- unsaved-changes guard.
function UI:OpenExample(source, state, base, kind)
    if not self.window then
        self:Initialize()
    end
    -- Above the guide, so the guard's dialog is not hidden under it.
    if self.window.frame.Raise then
        self.window.frame:Raise()
    end
    local function open()
        local scope = "GENERAL"
        self.selectedScope = scope
        self.selectedName = nil
        self.kind = kind
        self:RefreshPageTabs()
        if self.scopeDropdown then
            self.scopeDropdown:SetValue(scope)
        end
        local name = addon:UniqueName(scope, base) or DRAFT_NAME
        if kind == "notify" then
            name = addon.Notify:UniqueName(scope, base) or DRAFT_NOTIFY_NAME
        end
        self:DrawEditor({
            name = name,
            scope = scope,
            source = source,
            enabled = true,
            isDraft = true,
        })
        self:RefreshList()
        if state then
            self:SetPreviewAs(state)
        end
    end
    self:OpenPage(EDITOR_PAGES[self.page] and self.page or "compiler", function()
        self:Guard(open)
    end)
end

-- A rail button's art (normal, hover glow, pressed, disabled).
local setRailPiece = Theme.SetRailPiece

-- title, text: strings, or functions returning them (read on each hover).
local function railButton(parent, piece, title, text, onClick)
    local button = CreateFrame("Button", nil, parent)
    local width, height = Theme.PieceSize(piece)
    button:SetWidth(width)
    button:SetHeight(height)
    setRailPiece(button, piece)
    Theme.HideHoverWhileHeld(button)
    button:SetScript("OnClick", function()
        if PlaySound then
            PlaySound("igMainMenuOption")
        end
        onClick()
    end)
    -- A disabled button still gets OnEnter: the tooltip says why.
    button:SetScript("OnEnter", function(frame)
        local tooltip = addon.Tooltip
        tooltip:SetOwner(frame, "ANCHOR_LEFT")
        tooltip:SetText(type(title) == "function" and title() or title)
        tooltip:AddLine(type(text) == "function" and text() or text, nil, nil, nil, true)
        tooltip:Show()
    end)
    button:SetScript("OnLeave", function()
        addon.Tooltip:Hide()
    end)
    return button
end

-- The template source box's icons, as the bank editor's: Make Macro, Key
-- Binding, Send and Mute Lines, down its top right corner. Built once; the box (pooled, rebuilt with the editor) carries
-- them while it's the editor's (TextArea:SetOverlay).
local SOURCE_ICON_INSET, SOURCE_ICON_TOP = 11, 10 -- from the box's right edge and its top
local SOURCE_ICON_GAP = 5

function UI:SourceIcons()
    if self.sourceIcons then
        return self.sourceIcons
    end
    local holder = CreateFrame("Frame", nil, UIParent)
    holder:Hide()
    local y, widest = 0, 0
    local function icon(piece, title, text, onClick)
        local button = railButton(holder, piece, title, text, onClick)
        local width, height = Theme.PieceSize(piece)
        button:SetPoint("TOPRIGHT", holder, "TOPRIGHT", 0, -y)
        y = y + height + SOURCE_ICON_GAP
        widest = math.max(widest, width)
        return button
    end
    local function saved()
        return not self.editingDraft and self.selectedName ~= nil
    end
    self.macroButton = icon("rail-macro", "Make Macro",
        function()
            return saved() and "A macro that clicks this template, on your cursor to drop on an action bar."
                or "Save the template first."
        end,
        function()
            if saved() then
                self:OpenMacroMenu(self.macroButton)
            end
        end)
    self.keyButton = icon("rail-key", "Key Binding",
        function()
            if not saved() then
                return "Save the template first."
            end
            local key, level = addon.Keys:KeyFor("template", addon:TemplateId(self.selectedScope, self.selectedName))
            return (key and ("Now " .. addon.Keys.KeyText(key) .. " (" .. addon.Keys.LevelName(level) .. "). ")
                or "") .. "A key that clicks this template, no macro needed. Also: right-click it in the list."
        end,
        function()
            if saved() then
                addon.KeyPrompt:Open("template", addon:TemplateId(self.selectedScope, self.selectedName),
                    self.selectedName, self.window and self.window.frame)
            end
        end)
    self.sendButton = icon("rail-send", "Send Template",
        function()
            return saved() and "Send this template to another player with Quintessence. They're asked first."
                or "Save the template first."
        end,
        function() self:SendSelected() end)
    self.muteButton = icon("rail-mute", "Mute Lines",
        "Switch lines off in one of this template's modes, in every template (/qmc mute).",
        function() addon.MuteDialog:Open(self:GetEditorSource(), self.window and self.window.frame) end)
    holder:SetWidth(widest)
    holder:SetHeight(y - SOURCE_ICON_GAP)
    holder.wmcWidth = widest
    self.sourceIcons = holder
    return holder
end

-- Make Macro, Key Binding and Send need a saved template: grey on a new one.
function UI:RefreshSourceIcons()
    local saved = not self.editingDraft and self.selectedName ~= nil
    for _, button in ipairs({ self.macroButton, self.keyButton, self.sendButton }) do
        if saved then
            button:Enable()
        else
            button:Disable()
        end
    end
end

-- The window's pages, down its left side.
function UI:BuildPageTabs(window)
    local frame = window.frame
    local tabs = {
        { value = "compiler", sign = "compiler", text = "Compiler", onClick = function() self:ShowPage("compiler") end },
        { value = "alerts", sign = "alerts", text = "Alerts", onClick = function() self:ShowPage("alerts") end },
        { value = "macros", sign = "macros", text = "Macros", onClick = function() self:ShowPage("macros") end },
        { value = "keys", sign = "keys", text = "Keys", onClick = function() self:ShowPage("keys") end },
        { value = "loadouts", sign = "loadouts", text = "Loadouts", onClick = function() self:ShowPage("loadouts") end },
        { value = "guide", sign = "guide", text = "Guide", onClick = function() self:ShowPage("guide") end },
        { value = "settings", sign = "settings", text = "Settings", onClick = function() self:ShowPage("settings") end },
    }
    self.pageTabs = addon.CreatePageTabs(frame, tabs)
end

-- size: "smaller", "normal" or "larger". `anchor`, the button clicked, stays
-- where it is on screen, under the cursor: the window grows or shrinks
-- around it.
function UI:SetWindowSize(size, anchor)
    local window = self.window
    local frame = window.frame
    local left, top = frame:GetLeft(), frame:GetTop()
    local anchorLeft, anchorTop = anchor:GetLeft(), anchor:GetTop()
    local before = frame:GetEffectiveScale()
    addon:SetWindowSize(size)
    local after = frame:GetEffectiveScale()
    if left and top and anchorLeft and anchorTop and after > 0 then
        local status = window.status or window.localstatus
        status.left = anchorLeft * before / after - (anchorLeft - left)
        status.top = anchorTop * before / after - (anchorTop - top)
        status.scale = frame:GetScale()
        window:ApplyStatus()
    end
end

-- The send dialog for the selected template (its saved version: unsaved
-- edits are saved or discarded first), to the target when it's a player,
-- else the last recipient.
function UI:SendSelected()
    if self.editingDraft or not self.selectedName then
        self:SetStatus("Save the template first, then send it.", NOTE_COLOR)
        return
    end
    self:Guard(function()
        local scope, name = self.selectedScope, self.selectedName
        local target = UnitIsPlayer and UnitIsPlayer("target") and not UnitIsUnit("target", "player")
            and UnitName("target") or (addon.db.settings.lastRecipient or "")
        Dialog:Show("WMC_SEND_TEMPLATE", name, { scope = scope, name = name, target = target })
    end)
end

-- Lights the tab of the page shown. Another kind of template opens at its
-- top.
function UI:RefreshPageTabs()
    if not self.pageTabs then
        return
    end
    if EDITOR_PAGES[self.page] then
        self.page = self.kind == "notify" and "alerts" or "compiler"
        if self.editorShows ~= self.page then
            self.editorShows = self.page
            self.editor.scrollbar:SetValue(0)
        end
    end
    if self.pageTabs.selected ~= self.page then
        self.pageTabs:Select(self.page)
    end
end

function UI:NewTemplate()
    self.selectedName = nil
    self.draftIcon = nil
    self.draftCategory = nil
    local name, source = DRAFT_NAME, DRAFT_SOURCE
    if self.kind == "notify" then
        name, source = DRAFT_NOTIFY_NAME, DRAFT_NOTIFY_SOURCE
    end
    self:DrawEditor({
        name = name,
        scope = self.selectedScope or currentClass(),
        source = source,
        enabled = true,
        isDraft = true,
    })
    self:RefreshList()
end

--[[-----------------------------------------------------------------------------
Editor
-------------------------------------------------------------------------------]]

-- The header: the open template's name, then its class, category and (a
-- macro template's) the click that runs it, under the name in the name box.
function UI:RefreshHeader()
    local heading = self.heading
    if not heading then
        return
    end
    local notify = self.kind == "notify"
    local record = not self.editingDraft and self:Record(self.selectedScope, self.selectedName)
    local category = self.draftCategory
    if record then
        category = record.category
    end
    heading:SetTitle(self.editingDraft and (notify and "New alert" or "New template") or self.selectedName or "")
    local note = classLabel(self.selectedScope) .. (category and "  /  " .. category or "")
    if not notify then
        note = note .. "      /click WMC_" .. (self.nameBox and self.nameBox:GetText() or "")
    end
    heading:SetNote(note)
end

function UI:DrawEditor(template)
    if not self.editor then
        return
    end
    -- A notification template (§5.20) drives no button: no compiled
    -- preview, Button block or button plates; its Forms block says which
    -- branches match and fired.
    local notify = self.kind == "notify"
    self.editing = false
    self.editorDrawnHidden = not self:EditorShown()
    self.editingDraft = template.isDraft and true or false
    self.draftIcon = template.icon
    self.draftCategory = template.category
    self.cleanName = template.name or ""
    self.cleanSource = template.source or ""
    self.editorLabelHeight = nil
    self.editor:ReleaseChildren()

    local heading = AceGUI:Create("WMC-Header")
    self.heading = heading
    heading:SetLayout("WMC-Fixed")
    heading:SetFullWidth(true)
    self.editor:AddChild(heading)

    -- The template's icon; clicking it opens the picker.
    local iconWidget = AceGUI:Create("WMC-Icon")
    iconWidget:SetImageSize(HEADER_ICON - 4, HEADER_ICON - 4)
    iconWidget:SetCallback("OnClick", function() self:PickEditorIcon() end)
    iconWidget:SetWidth(HEADER_ICON)
    iconWidget:SetHeight(HEADER_ICON)
    iconWidget:SetUserData("x", HEADER_ICON_X)
    iconWidget:SetUserData("y", HEADER_ICON_Y)
    heading:AddChild(iconWidget)
    self.iconWidget = iconWidget

    local enabledBox = AceGUI:Create("WMC-CheckBox")
    enabledBox:SetLabel("Enabled")
    enabledBox:SetWidth(ENABLED_WIDTH)
    enabledBox:SetValue(template.enabled ~= false)
    enabledBox:SetCallback("OnValueChanged", function(_, _, value)
        self.enabledValue = value and true or false
        -- A saved template is enabled/disabled right away (like the
        -- Category dropdown); a draft keeps the choice for "Create".
        if not self.editingDraft and self.selectedName then
            local ok, errorMessage = addon:SetTemplateEnabled(self.selectedScope, self.selectedName,
                self.enabledValue, self.kind)
            if not ok then
                self:SetStatus("Error: " .. errorMessage, ERROR_COLOR)
            end
            self:RefreshSelected()
        end
    end)
    enabledBox:SetUserData("x", ENABLED_X)
    enabledBox:SetUserData("y", ENABLED_Y)
    heading:AddChild(enabledBox)
    self.enabledBox = enabledBox
    self.enabledValue = template.enabled ~= false

    self.editor:AddChild(makeSpacer(HEADER_GAP))

    -- The fields and buttons, each at its own place on its row.
    local function placedRow()
        local row = AceGUI:Create("SimpleGroup")
        row:SetLayout("WMC-Fixed")
        row:SetFullWidth(true)
        self.editor:AddChild(row)
        stripGroupSkin(row)
        return function(widget, x, y)
            widget:SetUserData("x", x)
            widget:SetUserData("y", y or 0)
            row:AddChild(widget)
            return widget
        end
    end
    local function rowLabel(text)
        local label = AceGUI:Create("WMC-RowLabel")
        label:SetText(text)
        return label
    end
    local place = placedRow()

    local nameBox = AceGUI:Create("WMC-EditBox")
    self.nameBox = nameBox
    nameBox:SetWidth(NAME_WIDTH)
    nameBox:SetText(template.name or "")
    nameBox:SetCallback("OnTextChanged", function()
        if self.editing then
            self:RefreshHeader()
            self:RequestRefresh()
        end
    end)
    -- Enter creates/saves; the box's own "Okay" button is not needed. A
    -- template just created goes on to its source.
    nameBox:DisableButton(true)
    nameBox:SetCallback("OnEnterPressed", function()
        local wasDraft = self.editingDraft
        nameBox:ClearFocus()
        if self:SaveSelected() and wasDraft and self.source then
            self.source:SetFocus()
        end
    end)
    place(rowLabel("Name"), 0)
    place(nameBox, FIELD_X)
    local saveButton = makeButton(template.isDraft and "Create" or "Save", BUTTON_WIDTH, function() self:SaveSelected() end)
    saveButton:SetStyle("gold")
    self.saveButton = place(saveButton, SAVE_X)
    self.actionButtons = {
        place(makeButton("Duplicate", BUTTON_WIDTH, function() self:DuplicateSelected() end), DUPLICATE_X),
        place(makeButton("Export", LAST_BUTTON_WIDTH, function() self:ExportSelected() end), EXPORT_X),
    }
    for _, button in ipairs(self.actionButtons) do
        button:SetDisabled(template.isDraft and true or false)
    end

    local categoryDropdown = AceGUI:Create("WMC-Dropdown")
    categoryDropdown:SetWidth(FIELD_WIDTH)
    local categoryList, categoryOrder = self:BuildCategoryList()
    categoryDropdown:SetList(categoryList, categoryOrder)
    categoryDropdown:SetValue(template.category or NO_CATEGORY)
    categoryDropdown:SetCallback("OnValueChanged", function(_, _, value)
        local category = value ~= NO_CATEGORY and value or nil
        if self.editingDraft then
            self.draftCategory = category
            self:RefreshHeader()
        else
            addon:SetTemplateCategory(self.selectedScope, self.selectedName, category, self.kind)
        end
    end)
    place(rowLabel("Category"), 0, ROW_STEP)
    self.categoryDropdown = place(categoryDropdown, FIELD_X, ROW_STEP)

    -- Move a saved template to another class (or GENERAL).
    local moveDropdown = AceGUI:Create("WMC-Dropdown")
    moveDropdown:SetWidth(FIELD_WIDTH)
    local moveList, moveOrder = {}, {}
    for _, class in ipairs(CLASS_ORDER) do
        moveList[class] = classLabel(class)
        table.insert(moveOrder, class)
    end
    moveDropdown:SetList(moveList, moveOrder)
    moveDropdown:SetValue(template.scope)
    moveDropdown:SetDisabled(template.isDraft and true or false)
    moveDropdown:SetCallback("OnValueChanged", function(_, _, value)
        self:MoveSelected(value)
    end)
    place(rowLabel("Move to"), FIELD2_LABEL_X, ROW_STEP)
    self.moveDropdown = place(moveDropdown, FIELD2_X, ROW_STEP)
    self:RefreshHeader()

    -- Breathing room between the dropdowns and the source tab.
    self.editor:AddChild(makeSpacer(EDITOR_SECTION_GAP))

    -- "Template source" heading and the All / Base / mode tabs, right on top of
    -- the source box (which therefore carries no label of its own).
    local tabStrip = AceGUI:Create("WMC-TabStrip")
    tabStrip:SetFullWidth(true)
    tabStrip:SetCaption("Template source")
    tabStrip:SetCallback("OnTabClicked", function(_, _, value, tabButton)
        self:SelectTab(value, tabButton)
    end)
    self.editor:AddChild(tabStrip)
    self.tabStrip = tabStrip

    local source = AceGUI:Create("WMC-TextArea")
    source:SetLabel("")
    source:SetNumLines(17)
    source:SetFullWidth(true)
    source:SetBarInside(true)
    source:SetHighlighter(highlightSource)
    self.editor:AddChild(source)
    self.source = source
    tabStrip:RestOn(source.box)
    if not notify then
        local icons = self:SourceIcons()
        source:SetOverlay(icons, SOURCE_ICON_INSET, icons.wmcWidth, SOURCE_ICON_TOP)
        self:RefreshSourceIcons()
    end
    self.highlightKey = nil
    self:LoadSource(template.source or "")

    self.editor:AddChild(makeSpacer(PREVIEW_AS_GAP))

    -- Preview-As (§13.5): a state to simulate, in condition syntax. Empty
    -- means the live state. Per editor session: every redraw starts empty.
    self.previewAs = ""
    self.previewHint = nil
    self.previewError = nil
    self.previewLabelText = nil
    local placeAs = placedRow()
    local asBox = AceGUI:Create("WMC-EditBox")
    asBox:SetPlaceholder("empty = live state")
    asBox:SetWidth(PREVIEW_AS_WIDTH)
    asBox:DisableButton(true)
    asBox:SetText("")
    asBox:SetCallback("OnTextChanged", function(_, _, value)
        self.previewAs = value or ""
        self.previewHint = nil
        if self.editing then
            self:RequestRefresh()
        end
    end)
    asBox:SetCallback("OnEnterPressed", function()
        asBox:ClearFocus()
    end)
    placeAs(rowLabel("Preview as"), 0)
    self.previewAsBox = placeAs(asBox, PREVIEW_AS_X)
    self.previewModeButton = placeAs(makeButton("This mode", LAST_BUTTON_WIDTH, function() self:PreviewThisMode() end),
        PREVIEW_MODE_X)
    self.previewClearButton = placeAs(makeButton("Live", 78, function() self:SetPreviewAs("") end), PREVIEW_LIVE_X)
    local asNote = CreateLabel()
    asNote:SetFullWidth(true)
    asNote:SetText(" ")
    self.editor:AddChild(asNote)
    self.previewAsNote = asNote

    self.previewText = ""
    self.preview = nil
    local status = CreateLabel()
    status:SetFullWidth(true)
    status:SetColor(unpack(Theme.colors.text))
    status:SetText(" ")
    self.status = status
    if not notify then
        local preview = AceGUI:Create("WMC-TextArea")
        preview:SetHeading("Compiled preview", "current game state")
        preview:SetNumLines(9)
        preview:SetFullWidth(true)
        preview:SetBarInside(true)
        preview:SetReadOnly(true) -- selectable and copyable, not editable
        self.editor:AddChild(preview)
        self.preview = preview
        self.editor:AddChild(makeSpacer(SECTION_GAP))

        -- Below the preview, three captioned blocks (§13.6): Button (the
        -- secure button's state and the output size), Forms (notes, then
        -- one row per #IF form), State (flags, pins, then the live state as
        -- label/value rows).
        local buttonSection = addSection(self.editor, "Button")
        buttonSection:AddChild(status)
    end

    self.editor:AddChild(makeSpacer(SECTION_GAP))
    local formsSection = addSection(self.editor, notify and "Alerts" or "Forms")
    if notify then
        -- No Button block: the status (errors, unsaved changes) heads Forms.
        formsSection:AddChild(status)
    end
    -- Simulation notes, warnings and which form won.
    local explain = CreateLabel()
    explain:SetFullWidth(true)
    explain:SetColor(unpack(Theme.colors.text))
    explain:SetText(" ")
    formsSection:AddChild(explain)
    self.explainLabel = explain
    local forms = AceGUI:Create("SimpleGroup")
    forms:SetLayout("List")
    forms:SetFullWidth(true)
    stripGroupSkin(forms)
    formsSection:AddChild(forms)
    self.formsGroup = forms
    self.formRowCount = nil
    self.formRowKind = nil
    self.formWidgets = {}
    self.formRowsData = {}

    self.editor:AddChild(makeSpacer(SECTION_GAP))
    local stateBlock = addSection(self.editor, "State")
    -- Live state the player controls (§13.4): flag toggles and group pins.
    local section = AceGUI:Create("SimpleGroup")
    section:SetLayout("Flow")
    section:SetFullWidth(true)
    stripGroupSkin(section)
    stateBlock:AddChild(section)
    self.stateSection = section
    self.stateSectionKey = nil
    self:RefreshStateSection()
    -- The rest of the live state, one label/value row per subject; rows with
    -- nothing to show (no target, not in an arena, solo) are left out.
    local grid = AceGUI:Create("SimpleGroup")
    grid:SetLayout("List")
    grid:SetFullWidth(true)
    stripGroupSkin(grid)
    stateBlock:AddChild(grid)
    self.stateGrid = grid
    self.stateGridKey = nil
    self.stateValueLabels = {}
    self:RefreshStateGrid()
    self.editor:AddChild(makeSpacer(SECTION_GAP))

    self:UpdateEditorIcon()

    source:SetCallback("OnTextChanged", function()
        if self.editing then
            self:RequestRefresh()
        end
    end)
    -- Moving to another line finishes the one left (automatic #WATCH).
    source:SetCallback("OnCursorChanged", function()
        if self.editing then
            local line = self:CursorLine()
            if line ~= self.cursorLine then
                self.cursorLine = line
                self:RequestRefresh()
            end
        end
    end)
    self.editing = true
    self:RefreshStatus(self:RefreshPreviewFromSource())
end

--[[-----------------------------------------------------------------------------
State section (§13.4): one toggle per known flag and one row per class pin.
Rebuilt only when what it shows changes (the key below), never on every
refresh, so a click is never swallowed by a redraw.
-------------------------------------------------------------------------------]]
local STATE_LABEL_WIDTH = 56
local DIM = DIM_COLOR
local PIN_STATUS_TEXT = { absent = " (not in group)", offline = " (offline)", active = "" }

local function stateRow(parent)
    local row = AceGUI:Create("SimpleGroup")
    row:SetLayout("Flow")
    row:SetFullWidth(true)
    stripGroupSkin(row)
    parent:AddChild(row)
    return row
end

local function stateCaption(row, text)
    local label = CreateLabel()
    label:SetText(text)
    label:SetWidth(STATE_LABEL_WIDTH)
    label:SetColor(unpack(Theme.colors.caption))
    row:AddChild(label)
    return label
end

-- Removable entries (pins, mutes): a grid of cells, each its brass x, an
-- optional checkbox (a remembered mute: on / off), then its text. Columns
-- line up, and rows after the first start under the first cell rather than
-- under the caption. Two columns, or one when a text would not fit its
-- column (a long muted line).
local STATE_X_SIZE = Theme.PieceSize("pin-x")
local STATE_X_GAP = 6        -- an x -> its checkbox / text
local STATE_BOX_SIZE = 20    -- the checkbox art
local STATE_COLUMN_GAP = 16  -- a cell's text -> the next cell's x
local STATE_TEXT_WIDTH = 222 -- a cell's text, in two columns: both fit the panel (572)
local STATE_WIDE_TEXT_WIDTH = 2 * STATE_TEXT_WIDTH + STATE_COLUMN_GAP + STATE_X_SIZE + STATE_X_GAP

local function stateSpacer(width)
    local gap = AceGUI:Create("WMC-Spacer")
    gap:SetWidth(width)
    gap:SetHeight(1)
    return gap
end

-- entries: { text, onRemove [, checked, onToggle(checked)] } each; an entry
-- with `checked` gets a checkbox. Returns { label, button, box } per entry,
-- in order. Empty: shows `emptyText` instead.
local function stateEntryGrid(section, caption, entries, emptyText)
    local row = stateRow(section)
    stateCaption(row, caption)
    if #entries == 0 then
        local none = CreateLabel()
        none:SetText(DIM .. emptyText .. "|r")
        none:SetWidth(300)
        row:AddChild(none)
        return {}
    end
    local cells = {}
    local widest = 0
    for index, entry in ipairs(entries) do
        local label = CreateLabel()
        label:SetText(entry.text)
        local fontString = label.label
        if fontString and fontString.GetStringWidth then
            widest = math.max(widest, fontString:GetStringWidth() or 0)
        end
        local remove = makeButton("x", STATE_X_SIZE, entry.onRemove)
        remove:SetStyle("pinx")
        local box
        if entry.checked ~= nil then
            box = AceGUI:Create("WMC-CheckBox")
            box:SetValue(entry.checked)
            box:SetWidth(STATE_BOX_SIZE)
            box:SetHeight(STATE_BOX_SIZE)
            box:SetCallback("OnValueChanged", function(_, _, checked)
                entry.onToggle(checked)
            end)
        end
        cells[index] = { label = label, button = remove, box = box }
    end
    -- A checkbox takes its room from the text.
    local boxRoom = cells[1].box and STATE_BOX_SIZE + STATE_X_GAP or 0
    local columns = widest > STATE_TEXT_WIDTH - boxRoom and 1 or 2
    local textWidth = (columns == 1 and STATE_WIDE_TEXT_WIDTH or STATE_TEXT_WIDTH) - boxRoom
    for index, cell in ipairs(cells) do
        local column = (index - 1) % columns
        if column == 0 and index > 1 then
            row = stateRow(section)
            row:AddChild(stateSpacer(STATE_LABEL_WIDTH))
        elseif column > 0 then
            row:AddChild(stateSpacer(STATE_COLUMN_GAP))
        end
        cell.label:SetWidth(textWidth)
        row:AddChild(cell.button)
        row:AddChild(stateSpacer(STATE_X_GAP))
        if cell.box then
            row:AddChild(cell.box)
            row:AddChild(stateSpacer(STATE_X_GAP))
        end
        row:AddChild(cell.label)
    end
    return cells
end

function UI:RefreshStateSection()
    local section = self.stateSection
    if not section or not addon.State then
        return
    end
    local flags = addon:KnownFlags()
    local pins = addon.State:ActivePins()
    local muteRows = addon.State:MuteRows()
    local rival = addon:RivalPlate()
    local parts = { rival.key, "|" }
    for _, flag in ipairs(flags) do
        table.insert(parts, flag.name .. (flag.on and "+" or "-"))
    end
    table.insert(parts, "|")
    for _, pin in ipairs(pins) do
        table.insert(parts, pin.class .. ">" .. pin.name .. ">" .. pin.status)
    end
    table.insert(parts, "|")
    for _, row in ipairs(muteRows) do
        table.insert(parts, row.mode .. ">" .. row.entry .. (row.on and "+" or "-"))
    end
    local key = table.concat(parts, ",")
    if key == self.stateSectionKey then
        return
    end
    self.stateSectionKey = key
    section:ReleaseChildren()
    self.flagButtons, self.pinLabels, self.pinButtons = {}, {}, {}
    self.muteButtons = {}

    local flagRow = stateRow(section)
    stateCaption(flagRow, "Flags:")
    -- The rival's plate leads, a little apart: not a flag, but switched
    -- like one.
    local rivalButton = makeButton(rival.text, FLAG_BUTTON_WIDTH, function()
        addon:RivalCommand("")
    end)
    rivalButton:SetStyle(rival.style)
    rivalButton:SetCallback("OnEnter", function(widget)
        local tooltip = addon.Tooltip
        tooltip:SetOwner(widget.frame, "ANCHOR_TOPLEFT")
        tooltip:SetText(rival.title)
        for _, text in ipairs(rival.lines) do
            tooltip:AddLine(text, nil, nil, nil, true)
        end
        tooltip:Show()
    end)
    rivalButton:SetCallback("OnLeave", function()
        addon.Tooltip:Hide()
    end)
    flagRow:AddChild(rivalButton)
    flagRow:AddChild(makeGap(BUTTON_GAP + RIVAL_GAP))
    self.rivalButton = rivalButton
    if #flags == 0 then
        local none = CreateLabel()
        none:SetText(DIM .. "none yet (use FLAG=NAME in a template)|r")
        none:SetWidth(300)
        flagRow:AddChild(none)
    end
    for index, flag in ipairs(flags) do
        local name = flag.name
        -- The plate, not the words, says whether it is on.
        local button = makeButton(name, FLAG_BUTTON_WIDTH, function()
            addon:FlagCommand(name)
        end)
        button:SetStyle(flag.on and "flagon" or "flagoff")
        if index > 1 then
            flagRow:AddChild(makeGap(BUTTON_GAP))
        end
        flagRow:AddChild(button)
        self.flagButtons[name] = button
    end

    -- Pins: each x (the close button's small brass art) unpins its class.
    local pinEntries = {}
    for _, pin in ipairs(pins) do
        local class = pin.class
        local text = class .. " -> " .. pin.name .. PIN_STATUS_TEXT[pin.status]
        if pin.status ~= "active" then
            text = DIM .. text .. "|r"
        end
        table.insert(pinEntries, { text = text, onRemove = function()
            addon:UnpinCommand(class)
        end })
    end
    local pinCells = stateEntryGrid(section, "Pins:", pinEntries, "none (/qmc pin CLASS or ANY)")
    for index, pin in ipairs(pins) do
        self.pinLabels[pin.class] = pinCells[index].label
        self.pinButtons[pin.class] = pinCells[index].button
    end

    -- Mutes (§5.16): every line muted on this class, remembered. Its
    -- checkbox mutes / unmutes it; its x forgets it (unmuting it first).
    local muteEntries = {}
    for _, row in ipairs(muteRows) do
        local mode, entry = row.mode, row.entry
        local text = mode .. ": " .. entry
        if not row.on then
            text = DIM .. text .. "|r"
        end
        table.insert(muteEntries, { text = text, checked = row.on,
            onToggle = function(checked)
                addon[checked and "MuteCommand" or "UnmuteCommand"](addon, mode .. " " .. entry)
            end,
            onRemove = function()
                addon:ForgetMute(mode, entry)
            end })
    end
    local muteCells = stateEntryGrid(section, "Muted:", muteEntries, "none (/qmc mute MODE Line)")
    for index, row in ipairs(muteRows) do
        table.insert(self.muteButtons, { mode = row.mode, entry = row.entry, on = row.on,
            button = muteCells[index].button, box = muteCells[index].box })
    end
    section:DoLayout()
    if self.editor then
        self.editor:DoLayout()
    end
end

-- Sum of the given widgets' heights, to notice a text that wrapped.
local function heightsOf(widgets)
    local total = 0
    for _, widget in pairs(widgets) do
        total = total + (widget.frame and (widget.frame.height or widget.frame:GetHeight()) or 0)
    end
    return total
end

local FORM_COLUMN_WIDTHS = { line = 40, prio = 36, result = 60, alert = 56, test = 40 }
-- The columns before the condition.
local FORM_COLUMNS = { { "line", "Line" }, { "prio", "Prio" }, { "result", "Result" } }
local CONDITION_WIDTH = 0.74
-- A notification template's (§5.20) add where each branch's alert stands
-- and a Test link that shows it now.
local NOTIFY_FORM_COLUMNS = { { "line", "Line" }, { "prio", "Prio" }, { "result", "Result" }, { "alert", "Alert" },
    { "test", "" } }
local NOTIFY_CONDITION_WIDTH = 0.58

local function formCell(row, width, kind)
    local label = CreateLabel(kind)
    label:SetWidth(width)
    row:AddChild(label)
    return label
end

-- Form rows (Forms block): Line / Prio / Result / Condition columns. The
-- widgets are rebuilt only when the number of rows (or the kind) changes;
-- otherwise their texts are updated in place, so typing in the source stays
-- cheap.
function UI:RenderForms(rows, more)
    local group = self.formsGroup
    if not group then
        return
    end
    local columns, conditionWidth = FORM_COLUMNS, CONDITION_WIDTH
    if self.kind == "notify" then
        columns, conditionWidth = NOTIFY_FORM_COLUMNS, NOTIFY_CONDITION_WIDTH
    end
    self.formRowsData = rows
    local plain = {}
    for _, data in ipairs(rows) do
        table.insert(plain, data.plain)
    end
    self.formsPlain = table.concat(plain, "\n")
    local count = #rows + (more and 1 or 0)
    local rebuilt = false
    if count ~= self.formRowCount or columns ~= self.formRowKind then
        self.formRowCount = count
        self.formRowKind = columns
        rebuilt = true
        group:ReleaseChildren()
        self.formWidgets = {}
        self.formMoreLabel = nil
        if #rows > 0 then
            local header = stateRow(group)
            for _, column in ipairs(columns) do
                formCell(header, FORM_COLUMN_WIDTHS[column[1]]):SetText(DIM_COLOR .. column[2] .. "|r")
            end
            local conditionHeader = CreateLabel()
            conditionHeader:SetRelativeWidth(conditionWidth)
            conditionHeader:SetText(DIM_COLOR .. "Condition  (hover for details)|r")
            header:AddChild(conditionHeader)
        end
        for index = 1, #rows do
            local row = stateRow(group)
            local cells = {}
            for _, column in ipairs(columns) do
                local key = column[1]
                cells[key] = formCell(row, FORM_COLUMN_WIDTHS[key], key == "test" and "InteractiveLabel" or nil)
            end
            if cells.test then
                cells.test:SetCallback("OnClick", function()
                    self:TestBranch(index)
                end)
                cells.test:SetCallback("OnEnter", function(widget)
                    local data = self.formRowsData and self.formRowsData[index]
                    if not (data and data.test) then
                        return
                    end
                    local tooltip = addon.Tooltip
                    tooltip:SetOwner(widget.frame, "ANCHOR_TOPLEFT")
                    tooltip:SetText("Test")
                    tooltip:AddLine("Shows this branch's alert and cast bar now, as written in the source"
                        .. " (saved or not), without its WAIT.", nil, nil, nil, true)
                    tooltip:Show()
                end)
                cells.test:SetCallback("OnLeave", function()
                    addon.Tooltip:Hide()
                end)
            end
            local condition = CreateLabel("InteractiveLabel")
            condition:SetRelativeWidth(conditionWidth)
            condition:SetCallback("OnEnter", function(widget)
                self:ShowFormTooltip(widget, index)
            end)
            condition:SetCallback("OnLeave", function()
                addon.Tooltip:Hide()
            end)
            row:AddChild(condition)
            cells.condition = condition
            self.formWidgets[index] = cells
        end
        if more then
            local row = stateRow(group)
            self.formMoreLabel = formCell(row, 300)
        end
        if count == 0 then
            -- never 0 tall (see nonEmpty): an empty group keeps a 1px spacer
            group:AddChild(makeSpacer(1))
        end
    end
    local labels = {}
    for index, data in ipairs(rows) do
        local cells = self.formWidgets[index]
        cells.line:SetText(data.textColor .. data.line .. "|r")
        cells.prio:SetText(data.textColor .. data.prio .. "|r")
        cells.result:SetText(data.resultColor .. data.result .. "|r")
        if cells.alert then
            cells.alert:SetText(data.alertColor .. data.alert .. "|r")
            cells.test:SetText(data.test and (OK_COLOR .. "Test|r") or "")
        end
        cells.condition:SetText(data.textColor .. data.condition .. "|r")
        table.insert(labels, cells.condition)
    end
    if self.formMoreLabel then
        self.formMoreLabel:SetText(DIM_COLOR .. "... " .. tostring(more) .. " more|r")
    end
    local height = heightsOf(labels)
    if rebuilt or height ~= self.formRowsHeight then
        self.formRowsHeight = height
        group:DoLayout()
        if self.editor then
            self.editor:DoLayout()
        end
    end
end

function UI:ShowFormTooltip(widget, index)
    local data = self.formRowsData and self.formRowsData[index]
    if not (data and widget and widget.frame) then
        return
    end
    local tooltip = addon.Tooltip
    tooltip:SetOwner(widget.frame, "ANCHOR_TOPLEFT")
    tooltip:AddLine("Line " .. tostring(data.lineNumber) .. (data.mode and ("  (mode " .. data.mode .. ")") or ""))
    tooltip:AddLine(data.expression, 1, 1, 1, true)
    for _, text in ipairs(data.details) do
        tooltip:AddLine(text, 0.75, 0.75, 0.75, true)
    end
    tooltip:Show()
end

-- Live state as label/value rows (State block). Only rows with something
-- to show; flags are on their own toggles above. `plain` mirrors the rows
-- without colour codes (tests, /qmc output).
local STATE_SEPARATOR = DIM_COLOR .. " / |r"

local function countKeys(value)
    local count = 0
    if type(value) == "table" then
        for _ in pairs(value) do
            count = count + 1
        end
    end
    return count
end

local function stateRows()
    local v = addon.State and addon.State.values or {}
    local rows = {}
    local function add(caption, parts)
        if #parts > 0 then
            table.insert(rows, { caption = caption, parts = parts })
        end
    end
    local function auras(count)
        return count .. (count == 1 and " aura" or " auras")
    end

    local target = {}
    if v.NAME or v.CLASS then
        for _, value in ipairs({ v.NAME, v.CLASS, v.REACTION }) do
            if value then
                table.insert(target, tostring(value))
            end
        end
        if v.SPEC and v.SPEC ~= "UNKNOWN" then
            table.insert(target, "spec " .. tostring(v.SPEC))
        end
        if v["CAST:TARGET"] then
            table.insert(target, "casting " .. tostring(v["CAST:TARGET"]) .. " (" .. formatSchool(v["SCHOOL:TARGET"]) .. ")")
        end
        local count = countKeys(v["AURA:TARGET"])
        if count > 0 then
            table.insert(target, auras(count))
        end
    end
    add("Target:", target)

    local player = {}
    if v.PLAYER_SPEC then
        table.insert(player, "spec " .. tostring(v.PLAYER_SPEC))
    end
    table.insert(player, auras(countKeys(v["AURA:SELF"])))
    if v.PET then
        table.insert(player, "pet " .. tostring(v.PET))
    end
    add("Player:", player)

    local zone = {}
    for _, value in ipairs({ v.ZONE, v.INSTANCE_NAME }) do
        if value then
            table.insert(zone, tostring(value))
        end
    end
    if v.INSTANCE and v.INSTANCE ~= "NONE" then
        table.insert(zone, "instance " .. tostring(v.INSTANCE))
    end
    add("Zone:", zone)

    local arena = {}
    for index = 1, 5 do
        if v["ARENA" .. index] then
            table.insert(arena, index .. ": " .. tostring(v["ARENA" .. index]))
        end
    end
    add("Arena:", arena)

    local party = {}
    for index = 1, 4 do
        if v["PARTY" .. index] then
            table.insert(party, index .. ": " .. tostring(v["PARTY" .. index]))
        end
    end
    add("Party:", party)

    local duel = {}
    if v.DUEL_NAME then
        table.insert(duel, tostring(v.DUEL_NAME) .. (v.DUEL and (" (" .. tostring(v.DUEL) .. ")") or ""))
        if v.RIVAL == "ARENA" or v.RIVAL == "WORLD" then
            table.insert(duel, "rival (" .. string.lower(v.RIVAL) .. (v.DUEL_UNIT and (", " .. v.DUEL_UNIT) or "") .. ")")
        end
        if v.DUEL_SUCCUBUS then
            table.insert(duel, "succubus " .. tostring(v.DUEL_SUCCUBUS))
        end
    end
    add("Duel:", duel)

    local group = v._GROUP
    if group then
        local tanks, assists = {}, {}
        for _, member in ipairs(group.members or {}) do
            if member.MAINTANK then
                table.insert(tanks, member.name or "?")
            end
            if member.MAINASSIST then
                table.insert(assists, member.name or "?")
            end
        end
        local parts = { tostring(group.kind) .. " (" .. #(group.members or {}) .. ")" }
        if #tanks > 0 then
            table.insert(parts, "main tank: " .. table.concat(tanks, ", "))
        end
        if #assists > 0 then
            table.insert(parts, "main assist: " .. table.concat(assists, ", "))
        end
        add("Group:", parts)
    end
    return rows
end
UI.StateRows = stateRows

-- Rebuilt only when the set of rows changes (a target appears, the arena
-- starts); otherwise the values are updated in place.
function UI:RefreshStateGrid()
    local grid = self.stateGrid
    if not grid then
        return
    end
    local rows = stateRows()
    local captions, plain = {}, {}
    for _, row in ipairs(rows) do
        table.insert(captions, row.caption)
        table.insert(plain, row.caption .. " " .. table.concat(row.parts, " / "))
    end
    self.statePlain = table.concat(plain, "\n")
    local key = table.concat(captions, ",")
    local rebuilt = false
    if key ~= self.stateGridKey then
        self.stateGridKey = key
        rebuilt = true
        grid:ReleaseChildren()
        self.stateValueLabels = {}
        for index, row in ipairs(rows) do
            local line = stateRow(grid)
            stateCaption(line, row.caption)
            local value = CreateLabel()
            value:SetRelativeWidth(0.86)
            line:AddChild(value)
            self.stateValueLabels[index] = value
        end
        if #rows == 0 then
            grid:AddChild(makeSpacer(1)) -- never 0 tall (see nonEmpty)
        end
    end
    for index, row in ipairs(rows) do
        self.stateValueLabels[index]:SetText(table.concat(row.parts, STATE_SEPARATOR))
    end
    local height = heightsOf(self.stateValueLabels)
    if rebuilt or height ~= self.stateGridHeight then
        self.stateGridHeight = height
        grid:DoLayout()
        if self.editor then
            self.editor:DoLayout()
        end
    end
end

local function shorten(text, limit)
    if #text <= limit then
        return text
    end
    return text:sub(1, limit - 3) .. "..."
end

-- Builds the evaluation panel text: warnings, output size, and every
-- flattened #IF form with its match state against the current game state.
-- Output size, for the Button block: { text } or { error }.
local function plural(count, word)
    return count .. " " .. word .. (count == 1 and "" or "s")
end

local function measureOutput(output, buttonName)
    local buttons, measureError, sequence = addon.Secure.Measure(buttonName ~= "" and buttonName or "x", output)
    if not buttons then
        return { error = measureError }
    end
    if sequence then
        -- A long #PRE / #POST counts against every step (§12.1): say how
        -- many steps it pushed onto chain buttons.
        local text = plural(sequence.steps, "step") .. ", longest " .. plural(sequence.largest, "character")
            .. ", " .. plural(buttons, "button")
        if sequence.chained > 0 then
            text = text .. " (" .. sequence.chained .. " of " .. sequence.steps .. " steps chained)"
        end
        return { text = text }
    end
    return { text = #output .. (#output == 1 and " character, " or " characters, ")
        .. (buttons == 1 and "1 button" or ("chained across " .. buttons .. " buttons")) }
end

-- The preview of a compiled output: the text itself, or a stepped output's
-- blocks under numbered headers (in cycle order: openers first).
local function previewOf(output)
    if type(output) ~= "table" then
        return output or ""
    end
    local lines = {}
    if output.pre ~= "" then
        table.insert(lines, "#PRE (every press)")
        table.insert(lines, output.pre)
    end
    for index, text in ipairs(output.openers) do
        table.insert(lines, "#STEP " .. index .. " (once)")
        table.insert(lines, text)
    end
    for index, text in ipairs(output.steps) do
        table.insert(lines, "#STEP " .. (#output.openers + index))
        table.insert(lines, text)
    end
    if output.post ~= "" then
        table.insert(lines, "#POST (every press)")
        table.insert(lines, output.post)
    end
    return table.concat(lines, "\n")
end

-- The resets a stepped template has (§5.17), for the Forms notes.
local function resetsText(resets, buttonName)
    local parts = { "recompile" }
    if resets.combat then
        table.insert(parts, "combat end")
    end
    if resets.combatStart then
        table.insert(parts, "combat start")
    end
    if resets.noTarget then
        table.insert(parts, "no target / dead target")
    end
    if resets.condition then
        table.insert(parts, "pressed with " .. resets.condition)
    end
    table.insert(parts, "/click WMC_" .. (buttonName ~= "" and buttonName or "<name>") .. "_RESET")
    return table.concat(parts, ", ")
end

-- Notes above the form rows: what is simulated, warnings, which form won.
local function buildFormsNotes(parsed, explanation, simulated, buttonName)
    local lines = {}
    if simulated then
        table.insert(lines, NOTE_COLOR .. "Simulated state: " .. simulated .. "|r")
        table.insert(lines, DIM_COLOR .. "Not simulated: the raid/party roster (group placeholders use your live group).|r")
    end
    for _, warning in ipairs(parsed.warnings or {}) do
        table.insert(lines, WARN_COLOR .. "Warning:|r " .. warning.message)
    end
    -- Mutes (§5.16): what they removed, and where one was kept because the
    -- branch would have been left without a macro line.
    local mutedCount = 0
    local holders = { unpack(parsed.forms or {}) }
    if parsed.default then
        table.insert(holders, 1, parsed.default)
    end
    for _, form in ipairs(holders) do
        for _ in pairs(form.mutedLines or {}) do
            mutedCount = mutedCount + 1
        end
        if form.muteSkipped then
            table.insert(lines, NOTE_COLOR .. (form.kind == "DEFAULT" and "Not muted in #DEFAULT:|r "
                or ("Not muted at line " .. tostring(form.line) .. ":|r "))
                .. table.concat(form.muteSkipped, ", ") .. DIM_COLOR .. " (the branch would be empty)|r")
        end
    end
    if mutedCount > 0 then
        table.insert(lines, DIM_COLOR .. "Muted: " .. mutedCount .. (mutedCount == 1 and " line" or " lines")
            .. " (dimmed in the source).|r")
    end
    if parsed.stepped then
        table.insert(lines, "Sequence resets: " .. resetsText(parsed.resets, buttonName or ""))
    end
    if explanation.defaultSteps then
        table.insert(lines, DIM_COLOR .. "#DEFAULT: " .. plural(explanation.defaultSteps, "step") .. ".|r")
    end
    if #explanation.forms == 0 then
        table.insert(lines, DIM_COLOR .. "No #IF forms: the #DEFAULT body is used.|r")
    else
        local winner = "#DEFAULT (no #IF matches)"
        if explanation.tie then
            winner = ERROR_COLOR .. "tie (see the error above)|r"
        else
            for _, row in ipairs(explanation.forms) do
                if row.selected then
                    winner = OK_COLOR .. "#IF at line " .. tostring(row.line) .. "|r"
                    break
                end
            end
        end
        table.insert(lines, #explanation.forms .. (#explanation.forms == 1 and " form" or " forms")
            .. ", selected: " .. winner)
    end
    return table.concat(lines, "\n")
end

-- One entry per form row (at most EXPLAIN_MAX_FORMS) plus how many more
-- there are. The result is spelled out ("selected", "matched", "no") so the
-- colour is never the only cue; the details go in the row's tooltip.
local FORM_RESULTS = {
    tie = { "tie", ERROR_COLOR, "Tie: another match has the same specificity and priority." },
    selected = { "selected", OK_COLOR, "Selected: the most specific match." },
    yields = { "yields", DIM_COLOR, "Matched, but yields to a live mode: " },
    matched = { "matched", TEXT_COLOR, "Matched, but a more specific or higher-priority form won." },
    no = { "no", DIM_COLOR, "Not matched." },
}
local FORM_CONDITION_LENGTH = 58

local function buildFormRows(explanation)
    local rows = {}
    for index, row in ipairs(explanation.forms) do
        if index > EXPLAIN_MAX_FORMS then
            break
        end
        local kind = (row.tied and "tie") or (row.selected and "selected") or (row.yieldedTo and "yields")
            or (row.specificity and "matched") or "no"
        local result = FORM_RESULTS[kind]
        local modeTag = row.mode and (row.mode .. ": ") or ""
        local condition = modeTag .. row.expression
        if row.steps then
            condition = "(" .. plural(row.steps, "step") .. ") " .. condition
        end
        local details = { result[3] .. (kind == "yields" and tostring(row.yieldedTo) or "") }
        if row.specificity then
            table.insert(details, "Specificity: " .. row.specificity .. " (conditions met)")
        end
        table.insert(details, "Priority: " .. tostring(row.priority))
        if row.steps then
            table.insert(details, "Sequence: " .. plural(row.steps, "step")
                .. (row.openers > 0 and (", " .. row.openers .. " once") or ""))
        end
        local strong = kind == "selected" or kind == "matched" or kind == "tie"
        local textColor = kind == "selected" and OK_COLOR or kind == "tie" and ERROR_COLOR
            or strong and TEXT_COLOR or DIM_COLOR
        local prio = row.priority ~= 0 and tostring(row.priority) or "-"
        table.insert(rows, {
            line = "L" .. tostring(row.line),
            prio = prio,
            result = result[1],
            resultColor = result[2],
            textColor = textColor,
            condition = shorten(condition, FORM_CONDITION_LENGTH),
            expression = row.expression,
            mode = row.mode,
            lineNumber = row.line,
            details = details,
            plain = "L" .. tostring(row.line) .. " " .. prio .. " " .. result[1] .. " " .. condition,
        })
    end
    local more = #explanation.forms - #rows
    return rows, more > 0 and more or nil
end

-- Notification templates (§5.20): every matching branch fires on its own,
-- so a row says whether it matches, and, for the saved template as it runs
-- (`runtime`, nil while edited, simulated or not active), where its alert
-- stands (Notify:BranchState).
local NOTIFY_RESULTS = {
    matched = { "matched", OK_COLOR, "Matched: it fires when it starts matching." },
    yields = { "yields", DIM_COLOR, "Matched, but yields to a live mode: " },
    no = { "no", DIM_COLOR, "Not matched." },
}
local NOTIFY_ALERTS = {
    fired = { "fired", OK_COLOR, "Fired: it showed its alert when it started matching." },
    waiting = { "waiting", NOTE_COLOR, "Waiting: its WAIT runs; the alert shows unless the branch stops matching first." },
    noted = { "noted", TEXT_COLOR, "Noted: it was already matching when the template became active (login, save,"
        .. " enable), so it did not fire. It fires when it starts matching again." },
}
local NOTIFY_CONDITION_LENGTH = 44

-- One entry per branch (at most EXPLAIN_MAX_FORMS), how many more, and how
-- many match.
local function buildNotifyRows(parsed, values, runtime)
    local explanation = addon.Compiler.Explain(parsed, values)
    local terms, castTerms, matching = {}, {}, 0
    for _, match in ipairs(addon.Compiler.NotifyMatches(parsed, values)) do
        terms[match.form] = match.term
        castTerms[match.form] = match.castTerm
        matching = matching + 1
    end
    local rows = {}
    for index, form in ipairs(parsed.forms) do
        if index > EXPLAIN_MAX_FORMS then
            break
        end
        local row = explanation.forms[index]
        local kind = (terms[form] and "matched") or (row.yieldedTo and "yields") or "no"
        local result = NOTIFY_RESULTS[kind]
        local details = { result[3] .. (kind == "yields" and tostring(row.yieldedTo) or "") }
        local alert, alertColor = "-", DIM_COLOR
        if not (form.notify or form.castbar) then
            alert = "none"
            table.insert(details, "No #NOTIFY or #CASTBAR line: this branch shows nothing.")
        elseif not form.notify then
            alert = "bar"
            local runtimeForm = runtime and runtime.parsed.forms[index]
            if runtimeForm and addon.Notify:BarShowing(runtime, runtimeForm) then
                alertColor = OK_COLOR
                table.insert(details, "Showing: its cast bar is up.")
            end
        else
            table.insert(details, "Alert: \"" .. form.notify.text .. "\"")
            local state = runtime and runtime.parsed.forms[index]
                and addon.Notify:BranchState(runtime, runtime.parsed.forms[index])
            if state then
                alert, alertColor = NOTIFY_ALERTS[state][1], NOTIFY_ALERTS[state][2]
                table.insert(details, NOTIFY_ALERTS[state][3])
            end
        end
        if form.castbar then
            table.insert(details, "Cast bar: " .. (form.castbar.color and ("colour " .. form.castbar.color)
                or "the caster's class colour") .. (form.castbar.noIcon and ", no icon" or ", with the spell's icon"))
        end
        if row.priority ~= 0 then
            table.insert(details, "Priority: " .. tostring(row.priority) .. " (orders alerts that show at the same moment)")
        end
        local condition = (row.mode and (row.mode .. ": ") or "") .. row.expression
        local prio = row.priority ~= 0 and tostring(row.priority) or "-"
        table.insert(rows, {
            line = "L" .. tostring(row.line),
            prio = prio,
            result = result[1],
            resultColor = result[2],
            alert = alert,
            alertColor = alertColor,
            test = (form.notify or form.castbar) and true or nil,
            notify = form.notify,
            castbar = form.castbar,
            term = terms[form],
            castTerm = castTerms[form],
            textColor = kind == "matched" and TEXT_COLOR or DIM_COLOR,
            condition = shorten(condition, NOTIFY_CONDITION_LENGTH),
            expression = row.expression,
            mode = row.mode,
            lineNumber = row.line,
            details = details,
            plain = "L" .. tostring(row.line) .. " " .. prio .. " " .. result[1] .. " " .. alert .. " " .. condition,
        })
    end
    local more = #parsed.forms - #rows
    return rows, more > 0 and more or nil, matching
end

-- Notes above a notification template's rows.
local function buildNotifyNotes(parsed, matching, simulated, liveNote)
    local lines = {}
    if simulated then
        table.insert(lines, NOTE_COLOR .. "Simulated state: " .. simulated .. "|r")
        table.insert(lines, DIM_COLOR .. "Not simulated: the raid/party roster (group placeholders use your live group).|r")
    end
    for _, warning in ipairs(parsed.warnings or {}) do
        table.insert(lines, WARN_COLOR .. "Warning:|r " .. warning.message)
    end
    if #parsed.forms == 0 then
        table.insert(lines, DIM_COLOR .. "No branches yet: write #IF <condition>, then #NOTIFY \"text\" on the line"
            .. " under it.|r")
    else
        table.insert(lines, #parsed.forms .. (#parsed.forms == 1 and " branch, " or " branches, ") .. matching
            .. " matching")
    end
    if liveNote then
        table.insert(lines, DIM_COLOR .. liveNote .. "|r")
    end
    table.insert(lines, DIM_COLOR .. "A branch fires when it starts matching: saving, enabling, or switching on a"
        .. " flag that is already on fires nothing.|r")
    return table.concat(lines, "\n")
end

-- Re-parses and re-compiles the editor's (possibly unsaved) source against
-- the current game state. Fills the preview and the evaluation panel;
-- returns the preview branch or nil and the error.
-- Index of the slice (modeSegments) holding a given template line.
local function segmentForLine(segments, line)
    local found
    for index, segment in ipairs(segments or {}) do
        if segment.startLine <= line then
            found = index
        end
    end
    return found
end

-- Pushes the error / active-branch marks to the source box's highlighter
-- and the mode tabs. `parsed` is nil on a parse error.
function UI:UpdateMarks(parsed, parseError, values)
    if not self.source then
        return
    end
    local errorLines, activeLines, mutedLines = {}, {}, {}
    local modeMarks = {}
    if self.activeTab == TAB_ALL then
        -- Tabs follow the text live while the whole source is shown.
        self.modeSegments = addon.Compiler.SplitModes(self.fullSource or "")
    end
    local segments = self.modeSegments
    local function markError(line)
        errorLines[line] = true
        local index = segmentForLine(segments, line)
        if index then
            modeMarks[index] = "error"
        end
    end
    if not parsed then
        local line = tonumber((parseError or ""):match("^Line (%d+):") or "")
        if line then
            markError(line)
        end
    else
        local explanation = addon.Compiler.Explain(parsed, values)
        if parsed.kind == "notify" then
            -- Every matching branch is live (§5.20): each is marked.
            explanation = { forms = {} }
            for _, match in ipairs(addon.Compiler.NotifyMatches(parsed, values)) do
                table.insert(explanation.forms, { line = match.form.line, mode = match.form.mode, selected = true })
            end
        end
        local modeLines = {}
        for _, mode in ipairs(parsed.modes or {}) do
            modeLines[mode.name] = mode.lineNumber
        end
        for _, form in ipairs({ parsed.default or {}, unpack(parsed.forms) }) do
            for line in pairs(form.mutedLines or {}) do
                mutedLines[line] = true
            end
        end
        for _, row in ipairs(explanation.forms) do
            if row.tied then
                markError(row.line)
            elseif row.selected then
                activeLines[row.line] = true
                local header = row.mode and modeLines[row.mode]
                if header then
                    activeLines[header] = true
                    local index = segmentForLine(segments, header)
                    if index and not modeMarks[index] then
                        modeMarks[index] = "active"
                    end
                end
            end
        end
    end
    self.modeMarks = modeMarks
    self:RefreshTabs()
    local offset = self:TabLineOffset()
    local lineMap = self.activeTab == TAB_ALL and self.allLineMap or nil
    local keyParts = { tostring(offset) .. (lineMap and ("/" .. self.allLineKey) or "") }
    for _, set in ipairs({ errorLines, activeLines, mutedLines }) do
        local numbers = {}
        for line in pairs(set) do
            table.insert(numbers, line)
        end
        table.sort(numbers)
        table.insert(keyParts, table.concat(numbers, ","))
    end
    self.source:SetHighlightContext({
        errorLines = errorLines,
        activeLines = activeLines,
        mutedLines = mutedLines,
        lineOffset = offset,
        lineMap = lineMap,
    }, table.concat(keyParts, "|"))
end

-- Preview-As: the values the preview compiles against. The live snapshot,
-- or a COPY of it with the Preview-As line applied (never State.values).
-- Returns base, info and the simulated-state text (all nil when the line is
-- empty or invalid); the parse error, if any, is kept for the note.
function UI:ResolvePreviewAs()
    self.previewError = nil
    local text = self.previewAs or ""
    if not text:find("%S") then
        return nil
    end
    local overrides, order = addon.Compiler.ParseOverrides(text)
    if not overrides then
        self.previewError = order
        return nil
    end
    if not next(overrides) then
        return nil
    end
    local base, info = addon.Compiler.BuildPreviewValues(addon.State.values, overrides)
    return base, info, addon.Compiler.FormatOverrides(overrides, order)
end

-- The note under the line (error in red, hint, or what is simulated) and
-- the preview box's heading.
function UI:UpdatePreviewAsUI(simulated)
    local label = simulated and "Preview" or "Compiled preview"
    if self.preview and label ~= self.previewLabelText then
        self.previewLabelText = label
        self.preview:SetHeading(label, simulated and "simulated" or "current game state")
    end
    if not self.previewAsNote then
        return
    end
    local note = " "
    if self.previewError then
        note = ERROR_COLOR .. self.previewError .. "|r"
    elseif self.previewHint then
        note = NOTE_COLOR .. self.previewHint .. "|r"
    elseif simulated then
        local affected = "the button is"
        affected = self.kind == "notify" and "alerts are" or affected
        note = NOTE_COLOR .. "Simulated: " .. simulated .. " (" .. affected .. " not affected)|r"
    end
    self.previewAsNote:SetText(note)
end

-- Sets the Preview-As line (and its box) from code.
function UI:SetPreviewAs(text, hint)
    self.previewAs = text or ""
    self.previewHint = hint
    if self.previewAsBox then
        self.previewAsBox:SetText(self.previewAs)
    end
    self:RefreshStatus(self:RefreshPreviewFromSource())
end

function UI:ClearPreviewAs()
    self.previewAs = ""
    self.previewHint = nil
    self.previewError = nil
    if self.previewAsBox then
        self.previewAsBox:SetText("")
    end
end

-- "This mode": prefills the line from the shown mode tab's condition when
-- it is a plain AND of FIELD=VALUE terms; otherwise says why it cannot.
function UI:PreviewThisMode()
    local segment = type(self.activeTab) == "number" and self.modeSegments and self.modeSegments[self.activeTab]
    if not segment or segment.kind ~= "MODE" then
        self:SetPreviewAs(self.previewAs or "", "Open a mode's tab first, then press \"This mode\".")
        return
    end
    local parsed = self:Parse(self:GetEditorSource())
    local mode
    for _, candidate in ipairs(parsed and parsed.modes or {}) do
        if candidate.name == segment.name then
            mode = candidate
            break
        end
    end
    if not mode then
        self:SetPreviewAs(self.previewAs or "", "Fix the template's errors first; the mode could not be read.")
        return
    end
    if mode.off then
        self:SetPreviewAs(self.previewAs or "", segment.name .. " is parked (OFF): it never compiles.")
        return
    end
    local text, reason = addon.Compiler.OverridesFromGroups(mode.groups)
    if text then
        self:SetPreviewAs(text)
    else
        self:SetPreviewAs(self.previewAs or "", "Nothing prefilled for " .. segment.name .. ": " .. reason .. ".")
    end
end

function UI:RefreshPreviewFromSource()
    if not self.source or not (self.preview or self.kind == "notify") then
        return nil
    end
    local base, info, simulated = self:ResolvePreviewAs()
    self.previewSimulated = simulated and true or false
    self:UpdatePreviewAsUI(simulated)
    if self.kind == "notify" then
        return self:RefreshNotifyFromSource(base, info, simulated)
    end
    local parsed, parseError = addon.Compiler.Parse(self:GetEditorSource())
    if parsed then
        addon.Compiler.ApplyMutes(parsed, addon:MuteTable())
        local shown = self:EditorShown()
        addon:SetEditorGroupAuras(shown and addon.Compiler.UsesPlaceholderAuras(parsed))
    end
    if not parsed then
        self.previewText = ""
        self.preview:SetText(parseError and (ERROR_COLOR .. parseError:gsub("|", "||") .. "|r") or "")
        self.previewMeasure = nil
        if self.explainLabel then
            self.explainLabel:SetText(" ")
        end
        self:RenderForms({})
        self:UpdateMarks(nil, parseError)
        return nil, parseError
    end
    local values = addon:CompileValuesFor(parsed, base, info)
    local output, branch, compileError = addon.Compiler.Compile(parsed, values, false)
    self.previewText = previewOf(output)
    self.preview:SetText(self.previewText)
    self.previewMeasure = output and measureOutput(output, self.nameBox and self.nameBox:GetText() or "") or nil
    local explanation = addon.Compiler.Explain(parsed, values)
    if self.explainLabel then
        self.explainLabel:SetText(nonEmpty(buildFormsNotes(parsed, explanation, simulated,
            self.nameBox and self.nameBox:GetText() or "")))
    end
    self:RenderForms(buildFormRows(explanation))
    self:UpdateMarks(parsed, nil, values)
    if not output then
        return nil, compileError
    end
    return branch
end

-- A notification template's Forms block (§5.20): its branches against the
-- live (or simulated) state. Returns nil, or nil and the parse error.
function UI:RefreshNotifyFromSource(base, info, simulated)
    local parsed, parseError = self:Parse(self:GetEditorSource())
    if not parsed then
        if self.explainLabel then
            self.explainLabel:SetText(" ")
        end
        self:RenderForms({})
        self:UpdateMarks(nil, parseError)
        return nil, parseError
    end
    local shown = self:EditorShown()
    addon:SetEditorGroupAuras(shown and addon.Compiler.UsesPlaceholderAuras(parsed))
    local values = addon:CompileValuesFor(parsed, base, info)
    local runtime, liveNote
    local saved = not self.editingDraft and self.selectedName
    if saved and simulated then
        liveNote = "Alert: for the live state only, not the simulated one."
    elseif saved and self:IsEditorDirty() then
        liveNote = "Alert: for the saved version; save to see this one's."
    elseif saved then
        runtime = addon.Notify.byId[addon:TemplateId(self.selectedScope, self.selectedName)]
        if not (runtime and runtime.parsed and #runtime.parsed.forms == #parsed.forms) then
            runtime = nil
        end
    end
    local rows, more, matching = buildNotifyRows(parsed, values, runtime)
    if self.explainLabel then
        self.explainLabel:SetText(nonEmpty(buildNotifyNotes(parsed, matching, simulated, liveNote)))
    end
    self:RenderForms(rows, more)
    self:UpdateMarks(parsed, nil, values)
    return nil
end

-- A Forms row's Test: the branch's alert and cast bar, now.
function UI:TestBranch(index)
    local data = self.formRowsData and self.formRowsData[index]
    if data and data.notify then
        addon.Notify:Test(data.notify, data.term)
    end
    if data and data.castbar then
        addon.Notify:TestBar(data.castbar, data.castTerm)
    end
end

-- A notification template's status: errors, whether it runs here, unsaved
-- changes.
function UI:RefreshNotifyStatus(previewError)
    local lines = {}
    if previewError then
        table.insert(lines, ERROR_COLOR .. "Error: " .. previewError .. "|r")
    end
    if self.selectedName and not self.editingDraft then
        local template = addon.Notify.byId[addon:TemplateId(self.selectedScope, self.selectedName)]
        if not template then
            table.insert(lines, DIM_COLOR .. "Not active on this character (disabled or another class): nothing fires.|r")
        elseif template.error and template.error ~= previewError then
            table.insert(lines, ERROR_COLOR .. "Saved template: " .. template.error .. "|r")
        end
    end
    if self:IsEditorDirty() then
        table.insert(lines, NOTE_COLOR .. (self.editingDraft and "Not created yet." or "Unsaved changes.") .. "|r")
    end
    self.status:SetText(nonEmpty(table.concat(lines, "\n")))
    self:FitEditor()
end

-- Status line: the preview's result, then (for saved templates) the live
-- secure button's state, then an unsaved-changes note.
function UI:RefreshStatus(previewBranch, previewError)
    if not self.status then
        return
    end
    if self.kind == "notify" then
        self:RefreshNotifyStatus(previewError)
        return
    end
    local lines = {}
    if previewError then
        table.insert(lines, ERROR_COLOR .. "Error: " .. previewError .. "|r")
    end
    -- One line for the button: branch / applied state / output size.
    local parts = {}
    local template = self.selectedName and not self.editingDraft
        and addon.runtime.byId[addon:TemplateId(self.selectedScope, self.selectedName)]
    if template then
        if template.error and template.error ~= previewError then
            table.insert(lines, ERROR_COLOR .. "Saved template: " .. template.error .. "|r")
        end
        table.insert(parts, "Branch: " .. tostring(template.previewBranch or template.branch or "DEFAULT"))
        if template.dirty then
            table.insert(parts, NOTE_COLOR .. "secure output pending until combat ends|r")
        elseif template.lastAppliedOutput and addon.Compiler.SameOutput(template.lastAppliedOutput, template.output) then
            table.insert(parts, OK_COLOR .. "up to date|r")
        end
    elseif self.selectedName and not self.editingDraft then
        table.insert(parts, DIM_COLOR .. "not active on this character (disabled or another class)|r")
    elseif previewBranch and not self.previewSimulated then
        table.insert(parts, "Preview branch: " .. previewBranch)
    end
    local measure = self.previewMeasure
    if measure and measure.error then
        table.insert(lines, ERROR_COLOR .. "Output: " .. measure.error .. "|r")
    elseif measure then
        table.insert(parts, DIM_COLOR .. measure.text .. "|r")
    end
    if #parts > 0 then
        table.insert(lines, table.concat(parts, DIM_COLOR .. "  /  |r"))
    end
    -- The simulated branch is always labelled and kept apart from the live
    -- button state above, so it is never mistaken for what the button does.
    if self.previewSimulated and previewBranch then
        table.insert(lines, NOTE_COLOR .. "Simulated branch (preview only): " .. previewBranch .. "|r")
    end
    if self:IsEditorDirty() then
        table.insert(lines, NOTE_COLOR .. (self.editingDraft and "Not created yet." or "Unsaved changes (preview shows the edited source).") .. "|r")
    end
    self.status:SetText(nonEmpty(table.concat(lines, "\n")))
    self:FitEditor()
end

-- The status, evaluation and state labels change height as their text
-- changes (more forms, more warnings), but the editor's scroll area only
-- learns its content height when it is laid out. Re-lay it out whenever
-- their combined height changes, so the bottom is always reachable; checked
-- again one frame later, as a wrapped text's height may settle late.
local function labelHeight(widget)
    local frame = widget and widget.frame
    return frame and (frame.height or frame:GetHeight()) or 0
end

local fitFrame = CreateFrame("Frame")
fitFrame:Hide()
UI.fitFrame = fitFrame

function UI:FitEditor(deferred)
    if not self.editor then
        return
    end
    local key = labelHeight(self.status) + labelHeight(self.explainLabel)
        + labelHeight(self.formsGroup) + labelHeight(self.stateGrid)
    if key ~= self.editorLabelHeight then
        self.editorLabelHeight = key
        self.editor:DoLayout()
    end
    if not deferred then
        fitFrame:Show()
    end
end

fitFrame:SetScript("OnUpdate", function(frame)
    frame:Hide()
    UI:FitEditor(true)
end)

-- Called on every relevant state change (coalesced through
-- RequestRefresh): re-renders the state summary, the live compiled preview,
-- the evaluation panel and the secure-button status so the editor always
-- mirrors what the secure button actually compiled to.
function UI:RefreshSelected()
    if not self:EditorShown() then
        return
    end
    self:RefreshStateSection()
    self:RefreshStateGrid()
    self:AutoAddWatches()
    self:RefreshStatus(self:RefreshPreviewFromSource())
end

local MAX_CHAT_WARNINGS = 3

-- Returns true when the template was saved (even if it then failed to
-- compile), false when the save was refused.
function UI:SaveSelected()
    local wasDraft = self.editingDraft
    local draftIcon, draftCategory = self.draftIcon, self.draftCategory
    local name = self.nameBox:GetText()
    self:AutoAddWatches(true)
    if self.kind == "notify" then
        return self:SaveNotify(name, wasDraft, draftIcon, draftCategory)
    end
    local ok, errorMessage = addon:SaveTemplate(
        self.selectedScope,
        name,
        self:GetEditorSource(),
        self.selectedScope,
        self.selectedName,
        self.enabledValue,
        wasDraft
    )
    if not ok then
        self:SetStatus("Error: " .. errorMessage, ERROR_COLOR)
        return false, errorMessage
    end
    if wasDraft then
        -- SaveTemplate re-selected the new template; apply draft metadata
        -- now that the record exists, then redraw so the editor shows it.
        if draftIcon then
            addon:SetTemplateIcon(self.selectedScope, self.selectedName, draftIcon)
        end
        if draftCategory then
            addon:SetTemplateCategory(self.selectedScope, self.selectedName, draftCategory)
        end
        self:Select(self.selectedScope, self.selectedName)
    end
    if errorMessage then
        self:SetStatus("Saved, but compilation failed: " .. errorMessage, NOTE_COLOR)
        return true, errorMessage
    end
    self:PrintWarnings()
    return true
end

-- Warnings go to chat once per save (the editor shows them all).
function UI:PrintWarnings()
    local parsed = self:Parse(self:GetEditorSource())
    local warnings = parsed and parsed.warnings or {}
    for index, warning in ipairs(warnings) do
        if index > MAX_CHAT_WARNINGS then
            addon:Print(self.selectedName .. ": ... " .. (#warnings - MAX_CHAT_WARNINGS) .. " more warning(s), see the editor.")
            break
        end
        addon:Print(self.selectedName .. ": " .. warning.message)
    end
end

-- SaveSelected for a notification template (§5.20).
function UI:SaveNotify(name, wasDraft, draftIcon, draftCategory)
    local scope = self.selectedScope
    local record, message = addon.Notify:Save(scope, name, self:GetEditorSource(),
        not wasDraft and self.selectedName or nil, self.enabledValue, wasDraft)
    if not record then
        self:SetStatus("Error: " .. message, ERROR_COLOR)
        return false, message
    end
    if wasDraft then
        record.icon = draftIcon
        local categories = addon:CategoryStore("notify")[scope]
        if draftCategory and categories and categories[draftCategory] then
            record.category = draftCategory
        end
    end
    self:Select(scope, record.name, "notify")
    if message then
        self:SetStatus("Saved, but it has an error: " .. message, NOTE_COLOR)
        return true, message
    end
    self:PrintWarnings()
    return true
end

function UI:DeleteSelected()
    if not self.selectedName or self.editingDraft then
        return
    end
    Dialog:Show("WMC_DELETE_TEMPLATE", self.selectedName,
        { scope = self.selectedScope, name = self.selectedName, kind = self.kind })
end

function UI:DeleteTemplateConfirmed(scope, name, kind)
    local ok, errorMessage = addon:DeleteTemplate(scope, name, kind)
    if not ok then
        self:SetStatus("Error: " .. errorMessage, ERROR_COLOR)
        return
    end
    if self.kind == kind and self.selectedScope == scope and self.selectedName == name then
        self.selectedName = nil
        self:NewTemplate()
    end
    self:RefreshList()
end

-- What the Bind selected key binds (Keys:BindSelected): kind, id, name;
-- or nil, nil, nil and why not.
function UI:KeyTarget()
    if self.kind then
        return nil, nil, nil, "notification templates have no keys."
    end
    if not self.selectedName or self.editingDraft then
        return nil, nil, nil, "save the template first."
    end
    return "template", addon:TemplateId(self.selectedScope, self.selectedName), self.selectedName
end

function UI:DuplicateSelected()
    if self.editingDraft or not self.selectedName then
        return
    end
    local scope, name, kind = self.selectedScope, self.selectedName, self.kind
    self:Guard(function()
        local newName, errorMessage = addon:DuplicateTemplate(scope, name, kind)
        if not newName then
            self:SetStatus("Error: " .. errorMessage, ERROR_COLOR)
            return
        end
        self:Select(scope, newName, kind)
        self:SetStatus("Duplicated as " .. newName .. ".", OK_COLOR)
    end)
end

function UI:MoveSelected(newScope)
    local scope, name = self.selectedScope, self.selectedName
    if self.editingDraft or not name or newScope == scope then
        return
    end
    local function revert()
        if self.moveDropdown then
            self.moveDropdown:SetValue(scope)
        end
    end
    local kind = self.kind
    self:Guard(function()
        local ok, errorMessage = addon:MoveTemplate(scope, name, newScope, kind)
        if not ok then
            revert()
            self:SetStatus("Error: " .. errorMessage, ERROR_COLOR)
            return
        end
        -- SaveTemplate already selected a macro template in its new scope.
        self:Select(newScope, name, kind)
        self:SetStatus("Moved to " .. newScope .. ".", OK_COLOR)
    end, revert)
end

function UI:MakeMacro(perCharacter)
    if self.editingDraft or not self.selectedName then
        return
    end
    local index, result = addon:MakeMacro(self.selectedScope, self.selectedName, perCharacter)
    if not index then
        self:SetStatus("Error: " .. result, ERROR_COLOR)
        addon:Print(result)
        return
    end
    local message
    if result == "existing" then
        message = "That macro already exists; it is on your cursor. Drop it on an action bar."
    else
        message = "Created a " .. (perCharacter and "character" or "general")
            .. " macro; it is on your cursor. Drop it on an action bar."
    end
    -- Into the bank category loaded in that tab, so a loadout keeps it:
    -- only when asked for (the bank's settings).
    local Bank = addon.Bank
    if Bank and Bank.SaveToLoaded and Bank:AutoSave() then
        local id, banked, place = Bank:SaveToLoaded(index)
        if id and banked ~= "linked" then
            message = message .. " Saved to the bank: " .. Bank.SectionName(place.section) .. " / "
                .. (place.category or Bank.UNSORTED) .. "."
        elseif place and not id then
            message = message .. " Not saved to the bank: " .. tostring(banked)
        end
    end
    self:SetStatus(message, OK_COLOR)
    addon:Print(message)
end

--[[-----------------------------------------------------------------------------
Export / import window: a smaller window in the popups' look (Theme.POPUP_FRAMES).
-------------------------------------------------------------------------------]]
local TEXT_BUTTON_GAP = 14 -- between the box and the buttons under it
local TEXT_HEAD = 24 -- the line over the box

function UI:GetTextWindow()
    if self.textWindow then
        return self.textWindow
    end
    local window = AceGUI:Create("WMC-Window")
    window:SetFrameStyle("text")
    window:SetLayout("List")
    window:SetCallback("OnClose", function(widget)
        widget:Hide()
    end)
    if window.sizer_se then
        window.sizer_se:Hide()
    end
    _G.WMCTextWindow = window.frame
    if UISpecialFrames then
        table.insert(UISpecialFrames, "WMCTextWindow")
    end

    local content = window.content
    -- What the text is, and what to press, in a line over the box.
    local name = content:CreateFontString(nil, "OVERLAY", "QuintessenceFontNormalLarge")
    name:SetPoint("LEFT", content, "TOPLEFT", 0, -9)
    name:SetJustifyH("LEFT")
    name:SetHeight(TEXT_HEAD)
    name:SetTextColor(unpack(Theme.colors.ink))
    local hint = content:CreateFontString(nil, "OVERLAY", "QuintessenceFontHighlight")
    hint:SetTextColor(unpack(Theme.colors.dim))
    window:AddChild(makeSpacer(TEXT_HEAD))
    local box = AceGUI:Create("WMC-TextArea")
    box:SetFullWidth(true)
    box:SetNumLines(17)
    box:SetBarInside(true)
    window:AddChild(box)

    -- Close at the bottom, its right edge on the box's; Import, when shown,
    -- left of it.
    local closeButton = makeButton("Close", 110, function()
        window:Hide()
    end)
    local importButton = makeButton("Import", 110, function()
        local onImport = self.textWindow.onImport
        if onImport then
            onImport(box:GetText())
        else
            self:ImportText(box:GetText())
        end
    end)
    closeButton.frame:SetParent(content)
    closeButton.frame:ClearAllPoints()
    closeButton.frame:SetPoint("TOPRIGHT", box.box, "BOTTOMRIGHT", 0, -TEXT_BUTTON_GAP)
    importButton.frame:SetParent(content)
    importButton.frame:ClearAllPoints()
    importButton.frame:SetPoint("TOPRIGHT", closeButton.frame, "TOPLEFT", -BUTTON_GAP, 0)
    closeButton.frame:Show()
    window:AddChild(makeSpacer(TEXT_BUTTON_GAP + closeButton.frame:GetHeight()))

    self.textWindow = { window = window, box = box, name = name, hint = hint, importButton = importButton,
        closeButton = closeButton }
    return self.textWindow
end

-- Centred on `owner` (on whole pixels when placed); a drag moves it from
-- there as before. -> the top and left it was given, or nil.
local function centreOn(window, owner)
    local x, y
    if owner.GetCenter then
        x, y = owner:GetCenter()
    end
    if not (x and y) then
        return nil
    end
    local frame = window.frame
    local ratio = owner:GetEffectiveScale() / frame:GetEffectiveScale()
    local status = window.status or window.localstatus
    status.top = y * ratio + frame:GetHeight() / 2
    status.left = x * ratio - frame:GetWidth() / 2
    window:ApplyStatus()
    return { top = status.top, left = status.left }
end

-- title: the window's; name: what is exported (nil: nothing named); hint: what
-- to press. importing: true (the templates' import), a function(text) (another
-- import: the Macro Bank's), or false (an export to copy). owner: the
-- frame it goes above and opens centred on (nil: the main window; it opens
-- where it was left, except that a place given by an owner and not
-- dragged since goes back to the screen's centre).
local function showTextWindow(self, title, name, hint, text, importing, owner)
    local tw = self:GetTextWindow()
    tw.onImport = type(importing) == "function" and importing or nil
    tw.window:SetTitle(title)
    tw.name:SetText(name or "")
    tw.hint:SetText(hint or "")
    tw.hint:ClearAllPoints()
    if name then
        tw.hint:SetPoint("RIGHT", tw.window.content, "TOPRIGHT", 0, -9)
        -- a long name is cut short of the hint
        tw.name:SetPoint("RIGHT", tw.hint, "LEFT", -12, 0)
    else
        tw.hint:SetPoint("LEFT", tw.window.content, "TOPLEFT", 0, -9)
    end
    tw.box:SetText(text or "")
    if importing then
        tw.importButton.frame:Show()
    else
        tw.importButton.frame:Hide()
    end
    tw.window:Show()
    local status = tw.window.status or tw.window.localstatus
    if owner then
        tw.centred = centreOn(tw.window, owner)
    elseif tw.centred then
        if status.top == tw.centred.top and status.left == tw.centred.left then
            status.top, status.left = nil, nil
            tw.window:ApplyStatus()
        end
        tw.centred = nil
    end
    -- Float above the main window and its frame art (both live in
    -- FULLSCREEN_DIALOG; the main window's frame is at its level + 20).
    local main = owner or (self.window and self.window.frame)
    tw.window.frame:SetFrameLevel((main and main:GetFrameLevel() or 100) + 50)
    tw.box.editBox:SetFocus()
    if not importing then
        tw.box.editBox:HighlightText()
    end
end

-- For the Macro Bank (Bank/UI.lua): the same window, its own import.
function UI:ShowTextWindow(title, name, hint, text, onImport, owner)
    showTextWindow(self, title, name, hint, text, onImport or false, owner)
end

function UI:HideTextWindow()
    if self.textWindow then
        self.textWindow.window:Hide()
    end
end

function UI:ExportSelected()
    if self.editingDraft or not self.selectedName then
        return
    end
    local text = addon:ExportTemplates({ { scope = self.selectedScope, name = self.selectedName, kind = self.kind } })
    showTextWindow(self, "Export", self.selectedName, "Copy this text (Ctrl+C)", text, false)
end

function UI:ExportScope()
    local values = self:Records(self.selectedScope)
    local entries = {}
    for _, name in ipairs(sortedKeys(values)) do
        table.insert(entries, { scope = self.selectedScope, name = name, kind = self.kind })
    end
    if #entries == 0 then
        self:SetStatus("Nothing to export in this class.", NOTE_COLOR)
        return
    end
    local scope = className(self.selectedScope) .. " (" .. #entries .. ")"
    showTextWindow(self, "Export", scope, "Copy this text (Ctrl+C)", addon:ExportTemplates(entries), false)
end

function UI:OpenImport()
    showTextWindow(self, "Import templates", nil, "Paste exported text (Ctrl+V), then press Import", "", true)
end

function UI:ImportText(text)
    local results, errorMessage = addon:ImportTemplates(text)
    if not results then
        addon:Print("Import failed: " .. errorMessage)
        return
    end
    local imported, lastScope, lastName, lastKind = 0, nil, nil, nil
    for _, result in ipairs(results) do
        if result.error then
            addon:Print("Import of " .. tostring(result.originalName) .. " failed: " .. result.error)
        else
            imported = imported + 1
            lastScope, lastName, lastKind = result.scope, result.name, result.kind
            if result.name ~= result.originalName then
                addon:Print("Imported " .. result.originalName .. " as " .. result.name .. " (name was taken).")
            else
                addon:Print("Imported " .. result.scope .. " template " .. result.name .. ".")
            end
        end
    end
    if self.textWindow then
        self.textWindow.window:Hide()
    end
    if lastName then
        self:Select(lastScope, lastName, lastKind)
        self:SetStatus("Imported " .. imported .. " template(s).", OK_COLOR)
    end
end
