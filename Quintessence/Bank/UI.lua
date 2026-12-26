local addon = WMacroCompiler
local AceGUI = LibStub("AceGUI-3.0")
local Theme = addon.Theme
local Macros = addon.Macros
local Bank = addon.Bank
local Dialog = addon.Dialog
local Menu = addon.Menu

--[[-----------------------------------------------------------------------------
BankUI (addon.BankUI): the Macro Bank, the window's Macros page (/qmb), in
place of Blizzard's macro window (Takeover.lua).

  column: the bank (Store.lua): the section (General or a class), search,
          the list (categories, their macros; white: in a slot of this
          character), Load, New Category, Import. Right-click a macro or a
          category for the rest; Shift-right-click a macro for its key
          prompt. The bank's settings: the Settings page, at Macro bank.
  page:   the General and Character slots side by side, each a panel
          under a heading with its count ("General 12 / 36"; free slots
          drawn empty); the tab in use is lit; New, Delete.
          A click selects a macro (and its tab), a click on a free slot
          starts a new macro there, a drag puts it on the cursor (for the
          action bars), a Shift-right-click opens its key prompt.
  under:  the editor: the macro's name and tab, and where it is in the bank;
          icon (the icon picker), name (Enter on a new macro goes on to its
          text), Save / Revert / Duplicate; the text, in its box a column of
          icons: Bank, Template, Key, Send (to another player: Send.lua);
          under it its length (past 255: a long macro, Macros.lua) with the
          status line at the row's right end.

The editor holds a slot's macro, a bank macro, or a new one that Save
creates in the tab in use, or (a category's "Create a new macro") in that
category only, no slot needed. A tab that is full offers the bank instead. A slot linked to a bank macro (Store.lua) is
edited as that bank macro: Save writes the bank and every linked slot.
Leaving unsaved edits (another macro, the other tab, New) saves them, and
so does closing the window (Bank:SaveOnLeave); a save that fails stays on
them. With the setting off, leaving asks first (BankUI:Guard), as the
compiler does.

The client moves slots on every change, so the selection is followed by
the macro's name and slot body (BankUI:MacrosChanged, on UPDATE_MACROS),
never trusted as a number.

  BankUI:Toggle(), :Show(), :Hide(), :IsShown()
  BankUI:SelectTab(tab), :Load(index or nil), :LoadBank(id), :New(),
  :NewInBank(section, category), :CreateInBank(section, category),
  :Save(), :Revert(), :DeleteSelected(), :DuplicateSelected(),
  :DuplicateBank(id), :DuplicateSlot(index), :BindBank(id), :BindSlot(index),
  :PickIcon(), :Refresh(),
  :RefreshBank(), :IsDirty(), :SetSection(section), :SaveToBank(category),
  :LoadSelected(wholeCategory), :ImportMacroBank(), :SendSelected(),
  :ExportMacro(id), :ExportCategory(section, category), :ExportLoadout(name),
  :OpenImport(forLoadout), :ImportText(text, without) (Exchange.lua's text, in
  the compiler's text window; a loadout that carries bars or keys
  asks first: without nil)
  Fields: window (the one window), page, tab, selected (a slot index or nil), bankId (a bank id
  or nil), newPlace (a new macro's { section, category } in the bank, or
  nil), section, filter, cells, bankRows (the list's rows: .id or
  .category), nameBox, textArea, saveButton, revertButton, deleteButton,
  toBankButton, sendButton, loadButton, importButton, tabLabels, linkLine, counter, status. cells
  and tabLabels are per tab: cells.general[slot].
-------------------------------------------------------------------------------]]
local BankUI = { tab = "general", cells = {}, bankRows = {}, section = "GENERAL", filter = "" }
addon.BankUI = BankUI

-- The page, from its top left. The darker column with the bank: its fields,
-- the list's well and the buttons under it.
local COLUMN_WIDTH = 258
local COLUMN_X, COLUMN_INNER = 14, 232
local SECTION_TOP, SEARCH_TOP, LIST_TOP = 4, 54, 110
local LIST_BOTTOM, COLUMN_BUTTONS_TOP = 594, 606
local LOAD_WIDTH, NEW_CATEGORY_WIDTH, IMPORT_WIDTH, COLUMN_BUTTON_GAP = 58, 90, 74, 5
-- The rest: General and Character side by side, General 9 x 4 (its 36),
-- Character 5 x 4 (its 18 and two spare), each under its heading; the editor
-- under them, as wide.
local LEFT, WIDTH = 270, 626
local SLOT_COLUMNS = { general = 9, character = 5 }
local SLOT_ROWS = 4
-- Each slot: its rim (Theme.CreateSlotRing), the icon inside it.
local CELL = Theme.SLOT_SIZE
local SLOT_RIM = Theme.SLOT_RIM
local PITCH = 42
local GRID_PAD = 8
local GRID_TOP = 42             -- the slots' wells, their headings over them
local SLOT_BUTTONS_TOP = 231    -- New, Delete
local HEADING_TOP = 269         -- the open macro's name
local ICON_TOP, ICON_SIZE = 293, 36
local FIELD_TOP = 298           -- the name and the buttons on its row
local NAME_LABEL_X, NAME_X, NAME_WIDTH = 45, 84, 254
local SAVE_X, REVERT_X, DUPLICATE_X = 350, 444, 538
local BUTTON_WIDTH, LAST_BUTTON_WIDTH = 86, 88
local TEXT_TOP, TEXT_LINES = 338, 17 -- the box ends level with the list
local COUNTER_TOP = 601
local GAP = 8
local LINE_HEIGHT = 16
local CATEGORY_INDENT = 16

local ICON_ZOOM = 0.08
local NAME_INSET = 0            -- the name's margin inside the icon
local HOVER_ALPHA = 0.15

local ERROR_COLOR = "|cffff4040"
local OK_COLOR = "|cff80ff80"
local NOTE_COLOR = "|cffffff80"
local DIM_COLOR = Theme.DIM_CODE
local CAPTION_COLOR = "|cff99ccff"
local COUNT_COLOR = "|cffb9ad96" -- how full a tab is: the labels' colour

local function tabName(tab)
    return Macros.TAB_NAMES[tab]
end

-- A section's name, in its class's color.
local function sectionLabel(section)
    local color = addon.ClassColor(section)
    local name = Bank.SectionName(section)
    if not color then
        return name
    end
    return string.format("|cff%02x%02x%02x%s|r", color.r * 255, color.g * 255, color.b * 255, name)
end

-- "Rogue / PvP" (a record's section and category).
local function placeName(record)
    local categories = Macros.db.categories[record.section]
    local category = record.category and categories and categories[record.category] and record.category
    return Bank.SectionName(record.section) .. " / " .. (category or Bank.UNSORTED)
end

--[[ Popups ]]

local function bankWindow()
    return BankUI.window and BankUI.window.frame
end

local ACCEPT_TEXT, CANCEL_TEXT, DELETE_TEXT = ACCEPT or "Accept", CANCEL or "Cancel", DELETE or "Delete"

local function cancelButton()
    return { text = CANCEL_TEXT, cancel = true }
end

Dialog:Register("QMB_DISCARD_CHANGES", {
    title = "Unsaved changes",
    text = "Save changes to '%s' before leaving?",
    hint = "Esc to keep editing",
    owner = bankWindow,
    buttons = {
        { text = "Save", style = "gold", action = function() BankUI:GuardSave() end },
        { text = "Discard", style = "red", action = function() BankUI:GuardDiscard() end },
    },
    default = 1,
    onCancel = function()
        BankUI.guardContinue = nil
    end,
})

Dialog:Register("QMB_DELETE_MACRO", {
    title = "Delete macro",
    text = "%s", -- DeleteSelected words it: a banked macro's copy stays
    owner = bankWindow,
    buttons = {
        {
            text = DELETE_TEXT,
            style = "red",
            action = function(_, data)
                BankUI:DeleteConfirmed(data)
            end,
        },
        cancelButton(),
    },
    -- Enter never deletes: it presses Cancel.
    default = 2,
})

Dialog:Register("QMB_MOVE_MACRO", {
    title = "Move macro",
    text = "%s", -- DropMacro words it: the tab, and where its bank macro goes
    hint = "Copy keeps it in this tab too, its bank macro copied there.",
    owner = bankWindow,
    buttons = {
        { text = "Move", action = function(_, data) BankUI:MoveSlotTo(data.index, data.tab, data.place) end },
        { text = "Copy", action = function(_, data) BankUI:MoveSlotTo(data.index, data.tab, data.place, true) end },
        cancelButton(),
    },
    default = 1,
})

-- BankUI:Save: a new macro the tab has no slot for.
Dialog:Register("QMB_TAB_FULL", {
    title = "Tab full",
    text = "%s", -- BankUI:Save words it: the tab, the macro, the section
    hint = "In the bank it needs no slot; Load puts it in one later.",
    owner = bankWindow,
    buttons = {
        { text = "Choose a category", action = function() BankUI:OfferBankCategories() end },
        cancelButton(),
    },
    default = 1,
})

Dialog:Register("QMB_DELETE_BANK_MACRO", {
    title = "Delete from the bank",
    text = "Delete '%s' from the bank? A slot that holds it keeps its macro.",
    owner = bankWindow,
    buttons = {
        {
            text = DELETE_TEXT,
            style = "red",
            action = function(_, data)
                BankUI:DeleteBankConfirmed(data.id)
            end,
        },
        cancelButton(),
    },
    default = 2,
})

Dialog:Register("QMB_NEW_CATEGORY", {
    title = "New category",
    text = "New category name:",
    hasEditBox = true,
    maxLetters = 40,
    owner = bankWindow,
    buttons = {
        {
            text = ACCEPT_TEXT,
            action = function(text)
                local name, createError = Bank:CreateCategory(BankUI.section, text)
                BankUI:SetStatus(name and ("Created the category '" .. name .. "'.") or createError,
                    name and OK_COLOR or ERROR_COLOR)
            end,
        },
        cancelButton(),
    },
})

Dialog:Register("QMB_RENAME_CATEGORY", {
    title = "Rename category",
    text = "Rename category '%s':",
    hasEditBox = true,
    maxLetters = 40,
    owner = bankWindow,
    editText = function(data)
        return data.name
    end,
    highlight = true,
    buttons = {
        {
            text = ACCEPT_TEXT,
            action = function(text, data)
                local name, renameError = Bank:RenameCategory(data.section, data.name, text)
                if not name then
                    BankUI:SetStatus(renameError, ERROR_COLOR)
                end
            end,
        },
        cancelButton(),
    },
})

Dialog:Register("QMB_DELETE_CATEGORY", {
    title = "Delete category",
    text = "Delete category '%s'? Its macros become unsorted.",
    owner = bankWindow,
    buttons = {
        {
            text = DELETE_TEXT,
            style = "red",
            action = function(_, data)
                Bank:DeleteCategory(data.section, data.name)
            end,
        },
        cancelButton(),
    },
    default = 2,
})

Dialog:Register("QMB_DELETE_UNSORTED", {
    title = "Delete unsorted",
    text = "Delete %s from the bank? A slot that holds one keeps its macro.",
    owner = bankWindow,
    buttons = {
        {
            text = DELETE_TEXT,
            style = "red",
            action = function(_, data)
                BankUI:DeleteUnsortedConfirmed(data.section)
            end,
        },
        cancelButton(),
    },
    default = 2,
})

Dialog:Register("QMB_MAKE_TEMPLATE", {
    title = "Make template",
    text = "%s", -- BankUI:MakeTemplate: the name, and a warning when there is one
    owner = bankWindow,
    buttons = {
        { text = "Switch", action = function(_, data) BankUI:TemplateConfirmed(data, true) end },
        { text = "Make", action = function(_, data) BankUI:TemplateConfirmed(data, false) end },
        cancelButton(),
    },
    default = 2,
})

-- BankUI:SendSelected: the saved macro to a player, who is asked first.
Dialog:Register("QMB_SEND_MACRO", {
    title = "Send macro",
    text = "Send '%s' to:",
    hint = "The player's name. They need Quintessence, and are asked first.",
    hasEditBox = true,
    maxLetters = 12,
    owner = bankWindow,
    editText = function(data)
        return data and data.target or ""
    end,
    highlight = true,
    buttons = {
        {
            text = "Send",
            action = function(text, data)
                addon.Send:OfferMacro(data.section, data.name, data.icon, data.text, text)
            end,
        },
        cancelButton(),
    },
})

Dialog:Register("QMB_IMPORT_BINDPAD", {
    title = "BindPad",
    text = "BindPad has %s with keys or macros. Bring its macros into the bank and its keys into Quintessence?",
    hint = "Later: Other addons in the settings, or /qmb keys import",
    owner = bankWindow,
    buttons = {
        { text = "Import", action = function() addon.BindPad:Run() end },
        { text = "Not now", cancel = true },
    },
})

Dialog:Register("QMB_IMPORT_MACROBANK", {
    title = "MacroBank",
    text = "MacroBank holds %s. Copy them into the Macro Bank?",
    hint = "Later: Other addons in the settings, or /qmb import",
    owner = bankWindow,
    buttons = {
        { text = "Import", action = function() BankUI:ImportMacroBank() end },
        { text = "Not now", cancel = true },
    },
})

-- What an imported loadout brings besides its macros, asked at once. Above
-- the import window, which keeps the text on Cancel.
Dialog:Register("QMB_IMPORT_LOADOUT", {
    title = function(data)
        local extras = data.extras
        return extras.bars and extras.keys and "Bars and keys" or extras.bars and "Action bars" or "Keys"
    end,
    text = "'%s' comes with more than its macros. Take with it:",
    checks = function(data)
        local checks = {}
        if data.extras.bars then
            checks[1] = { key = "bars", text = "Its action bars, the first time it is applied", on = true }
        end
        if data.extras.keys then
            checks[#checks + 1] = { key = "keys", text = "Its key profile, each time it is applied", on = false }
        end
        return checks
    end,
    hint = function(data)
        return data.extras.keys and "Left out, yours stay. A key profile replaces all your keys."
            or "Left out, your bars stay as they are when you apply it."
    end,
    owner = function()
        local textWindow = addon.UI.textWindow
        return textWindow and textWindow.window.frame or bankWindow()
    end,
    buttons = {
        { text = "Import", action = function(_, data)
            BankUI:ImportText(data.text, { bars = not data.bars, keys = not data.keys })
        end },
        cancelButton(),
    },
    default = 1,
})

Dialog:Register("QMB_NEW_LOADOUT", {
    title = "New loadout",
    text = "A loadout of the categories the tabs were last loaded from. Name:",
    hasEditBox = true,
    maxLetters = 40,
    owner = bankWindow,
    buttons = {
        { text = ACCEPT_TEXT, action = function(text) BankUI:NewLoadout(text) end },
        cancelButton(),
    },
})

Dialog:Register("QMB_RENAME_LOADOUT", {
    title = "Rename loadout",
    text = "Rename loadout '%s':",
    hasEditBox = true,
    maxLetters = 40,
    owner = bankWindow,
    editText = function(data)
        return data.name
    end,
    highlight = true,
    buttons = {
        {
            text = ACCEPT_TEXT,
            action = function(text, data)
                local name, renameError = addon.Loadouts:Rename(data.name, text)
                if name then
                    BankUI.loadout = name
                    addon.LoadoutsPage:Refresh()
                else
                    BankUI:SetStatus(renameError, ERROR_COLOR)
                end
            end,
        },
        cancelButton(),
    },
})

Dialog:Register("QMB_COPY_BARS", {
    title = "Copy action bars",
    text = "%s", -- the Loadouts page words it: whose, and what becomes of these
    owner = bankWindow,
    buttons = {
        {
            text = "Replace",
            style = "red",
            action = function(_, data)
                local _, summary = addon.Loadouts:CopyBars(data.name, data.set)
                addon:Print(summary)
            end,
        },
        cancelButton(),
    },
    default = 2,
})

Dialog:Register("QMB_REVERT_BARS", {
    title = "Revert the bars",
    text = "%s", -- the Loadouts page words it: the spec and when it was saved
    owner = bankWindow,
    buttons = {
        {
            text = "Revert",
            style = "red",
            action = function(_, data)
                local _, summary = addon.Loadouts:RevertToCopy(data.name)
                addon:Print(summary)
            end,
        },
        cancelButton(),
    },
    default = 2,
})

Dialog:Register("QMB_DELETE_LOADOUT", {
    title = "Delete loadout",
    text = "%s", -- the Loadouts page words it: what the characters keep for it goes too
    owner = bankWindow,
    buttons = {
        {
            text = DELETE_TEXT,
            style = "red",
            action = function(_, data)
                addon.Loadouts:Delete(data.name)
            end,
        },
        cancelButton(),
    },
    default = 2,
})

Dialog:Register("QMB_LOADOUT_TALENT", {
    title = "Use by a talent",
    text = "Use '%s' when this talent has points:",
    hasEditBox = true,
    maxLetters = 40,
    owner = bankWindow,
    buttons = {
        {
            text = ACCEPT_TEXT,
            action = function(text, data)
                text = (text or ""):gsub("^%s+", ""):gsub("%s+$", "")
                if text ~= "" then
                    addon.Loadouts:AddRule({ talent = text, loadout = data.name })
                end
            end,
        },
        cancelButton(),
    },
})

--[[ Slots ]]

local NAME_WIDTH_IN_ICON = CELL - 2 * SLOT_RIM - 2 * NAME_INSET

-- The names are measured on a font string of their own: in the same font,
-- with no width, outside the scaled window, out of sight.
local function nameProbe()
    if not BankUI.nameProbe then
        local probe = UIParent:CreateFontString(nil, "OVERLAY", "QuintessenceFontHighlightSmallOutline")
        probe:SetPoint("TOPLEFT", UIParent, "BOTTOMRIGHT", 100, -100)
        BankUI.nameProbe = probe
    end
    return BankUI.nameProbe
end

-- Shows as many of the name's first letters (whole UTF-8 characters) as fit
-- inside the icon, with no "...": the tooltip has the whole name.
local function fitName(fontString, text)
    local probe = nameProbe()
    local measure = probe.GetStringWidth
    if not measure then
        fontString:SetText(text)
        return
    end
    local chars = {}
    for char in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        chars[#chars + 1] = char
    end
    for n = #chars, 1, -1 do
        local cut = table.concat(chars, "", 1, n):gsub("%s+$", "")
        probe:SetText(cut)
        if (measure(probe) or 0) <= NAME_WIDTH_IN_ICON then
            fontString:SetText(cut)
            return
        end
    end
    fontString:SetText("")
end

local function updateRim(cell)
    if cell.index and cell.hovered then
        cell.hover:Show()
    else
        cell.hover:Hide()
    end
    if cell.index then
        cell.ring:SetSelected(cell.index == BankUI.selected)
    else
        cell.ring:SetEmpty()
    end
end

local function showTooltip(cell)
    local macro = cell.index and Macros.Get(cell.index)
    if not macro then
        return
    end
    local tooltip = addon.Tooltip
    tooltip:SetOwner(cell, "ANCHOR_RIGHT")
    tooltip:SetText(macro.name, 1, 1, 1)
    if macro.long then
        tooltip:AddLine("Long macro: " .. #macro.text .. " characters", unpack(Theme.colors.caption))
    end
    local record = Bank:Get(Bank:LinkOf(macro))
    if record then
        tooltip:AddLine("In the bank: " .. placeName(record), unpack(Theme.colors.caption))
    end
    tooltip:AddLine("Drag it onto an action bar, or onto the other tab.", unpack(Theme.colors.dim))
    if record then
        tooltip:AddLine("Shift-right-click: its key binding.", unpack(Theme.colors.dim))
    end
    tooltip:Show()
end

-- A macro let go over a slot of the other tab moves there.
local function Cell_OnReceiveDrag(cell)
    if not GetCursorInfo then
        return
    end
    local kind, index = GetCursorInfo()
    if kind ~= "macro" or not cell.tab then
        return
    end
    if ClearCursor then
        ClearCursor()
    end
    BankUI:DropMacro(index, cell.tab)
end

local function Cell_OnClick(cell, button)
    if button == "RightButton" then
        if cell.index and IsShiftKeyDown and IsShiftKeyDown() then
            BankUI:BindSlot(cell.index)
        end
        return
    end
    if GetCursorInfo and GetCursorInfo() == "macro" then
        Cell_OnReceiveDrag(cell)
    elseif cell.index then
        BankUI:ClickSlot(cell.index)
    elseif cell.tab then
        BankUI:NewIn(cell.tab)
    end
end

local function Cell_OnDragStart(cell)
    if cell.index and PickupMacro then
        PickupMacro(cell.index)
    end
end

local function Cell_OnEnter(cell)
    cell.hovered = true
    updateRim(cell)
    showTooltip(cell)
end

local function Cell_OnLeave(cell)
    cell.hovered = false
    updateRim(cell)
    addon.Tooltip:Hide()
end

local function createCell(parent)
    local cell = CreateFrame("Button", nil, parent)
    cell:SetWidth(CELL)
    cell:SetHeight(CELL)
    cell:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    cell:RegisterForDrag("LeftButton")
    cell:SetScript("OnClick", Cell_OnClick)
    cell:SetScript("OnDragStart", Cell_OnDragStart)
    cell:SetScript("OnReceiveDrag", Cell_OnReceiveDrag)
    cell:SetScript("OnEnter", Cell_OnEnter)
    cell:SetScript("OnLeave", Cell_OnLeave)
    local icon = cell:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", cell, "TOPLEFT", SLOT_RIM, -SLOT_RIM)
    icon:SetPoint("BOTTOMRIGHT", cell, "BOTTOMRIGHT", -SLOT_RIM, SLOT_RIM)
    cell.icon = icon
    -- The name's first letters along the icon's foot, as the game's macro
    -- frame shows them, when the settings ask for them (slotNames); cut to the icon's width (fitName). One anchor, no
    -- width: a label held to a width is cut short with "..." by the client
    -- before its text reaches that width.
    local name = cell:CreateFontString(nil, "OVERLAY", "QuintessenceFontHighlightSmallOutline")
    name:SetPoint("BOTTOMLEFT", icon, "BOTTOMLEFT", NAME_INSET, NAME_INSET)
    name:SetJustifyH("LEFT")
    if name.SetWordWrap then
        name:SetWordWrap(false)
    end
    cell.name = name
    local hover = cell:CreateTexture(nil, "OVERLAY")
    hover:SetAllPoints(icon)
    hover:SetTexture(1, 1, 1, HOVER_ALPHA)
    hover:SetBlendMode("ADD")
    hover:Hide()
    cell.hover = hover
    cell.ring = Theme.CreateSlotRing(cell)
    return cell
end

--[[ Page ]]

-- Puts an AceGUI widget at a fixed place in `parent` (no layout engine:
-- the page has a fixed size).
local function place(widget, parent, x, y)
    local frame = widget.frame
    frame:SetParent(parent)
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
    frame:Show()
    return widget
end

local function makeButton(text, width, onClick)
    local button = AceGUI:Create("WMC-Button")
    button:SetText(text)
    button:SetWidth(width)
    button:SetCallback("OnClick", onClick)
    return button
end

local function makeLine(parent, x, y, width, font)
    local line = parent:CreateFontString(nil, "OVERLAY", font or "QuintessenceFontHighlight")
    line:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
    line:SetWidth(width)
    line:SetJustifyH("LEFT")
    line:SetJustifyV("TOP")
    return line
end

-- Its frame on the window (UI:ShowPage), made on the first call; nil before
-- PLAYER_LOGIN.
function BankUI:BuildPage()
    if self.page or not Macros.db then
        return self.page
    end
    self.window = addon.UI.window
    local page = addon.UI:CreatePage()
    self.page = page
    -- The bank opens on this character's class;
    -- a section picked after stays until the next login or reload.
    local class = select(2, UnitClass("player"))
    if class and Bank.SectionName(class) ~= class then
        self.section = class
    end
    self:BuildColumn(page)
    self:BuildSlots(page)
    self:BuildEditor(page)
    self:Load(self:FirstSlot())
    return page
end

-- The bank's column.
function BankUI:BuildColumn(page)
    Theme.CreateColumn(page, COLUMN_WIDTH)
    local sectionDropdown = AceGUI:Create("WMC-Dropdown")
    sectionDropdown:SetLabel("Bank section")
    sectionDropdown:SetWidth(COLUMN_INNER)
    local list = {}
    for _, section in ipairs(Bank.SECTIONS) do
        list[section] = sectionLabel(section)
    end
    sectionDropdown:SetList(list, Bank.SECTIONS)
    sectionDropdown:SetValue(self.section)
    sectionDropdown:SetCallback("OnValueChanged", function(_, _, value)
        self:SetSection(value)
    end)
    place(sectionDropdown, page, COLUMN_X, SECTION_TOP)
    self.sectionDropdown = sectionDropdown

    local search = AceGUI:Create("WMC-EditBox")
    search:SetLabel("Search")
    search:SetWidth(COLUMN_INNER)
    search:SetCallback("OnTextChanged", function(_, _, value)
        self.filter = value or ""
        self:RefreshBank()
    end)
    -- Names only, or names and the macro text (settings.searchInText).
    self.searchModeButton = addon.SearchModeButton(
        function() return Macros.db.settings.searchInText == true end,
        function(on)
            Macros.db.settings.searchInText = on or nil
            self:RefreshBank()
        end)
    search:SetSearch(true)
    search:SetSideButton(self.searchModeButton)
    place(search, page, COLUMN_X, SEARCH_TOP)
    self.searchBox = search

    local scroll = AceGUI:Create("WMC-ScrollFrame")
    scroll:SetFramed(true)
    scroll:SetLayout("List")
    scroll:SetWidth(COLUMN_INNER)
    scroll:SetHeight(LIST_BOTTOM - LIST_TOP)
    place(scroll, page, COLUMN_X, LIST_TOP)
    self.bankScroll = scroll

    self.loadButton = place(makeButton("Load", LOAD_WIDTH, function()
        self:LoadSelected(IsShiftKeyDown and IsShiftKeyDown())
    end), page, COLUMN_X, COLUMN_BUTTONS_TOP)
    place(makeButton("New Category", NEW_CATEGORY_WIDTH, function()
        Dialog:Show("QMB_NEW_CATEGORY")
    end), page, COLUMN_X + LOAD_WIDTH + COLUMN_BUTTON_GAP, COLUMN_BUTTONS_TOP)
    self.importButton = place(makeButton("Import", IMPORT_WIDTH, function() self:OpenImport() end), page,
        COLUMN_X + COLUMN_INNER - IMPORT_WIDTH, COLUMN_BUTTONS_TOP)
end

-- The tabs side by side: each its slots in a panel, under a heading with its
-- count; the one in use (where New makes a macro) lit. Under them what acts
-- on them: New, Delete; next to them the drag hint.
function BankUI:BuildSlots(page)
    local gridHeight = 2 * GRID_PAD + (SLOT_ROWS - 1) * PITCH + CELL
    self.tabLabels = {}
    for _, tab in ipairs(Macros.TABS) do
        local columns = SLOT_COLUMNS[tab]
        local gridWidth = 2 * GRID_PAD + (columns - 1) * PITCH + CELL
        local grid = CreateFrame("Frame", nil, page)
        grid:SetPoint("TOPLEFT", page, "TOPLEFT", LEFT + (tab == "general" and 0 or WIDTH - gridWidth), -GRID_TOP)
        grid:SetWidth(gridWidth)
        grid:SetHeight(gridHeight)
        Theme.CreatePanel(grid)
        local label = Theme.CreateHeading(grid)
        label:SetPoint("TOPLEFT", grid, "TOPLEFT", 0, Theme.HEADING_RISE + 4)
        label:EnableMouse(true)
        label:SetScript("OnMouseUp", function()
            self:ClickTab(tab)
        end)
        self.tabLabels[tab] = label
        local cells = {}
        for slot = 1, columns * SLOT_ROWS do
            local cell = createCell(grid)
            cell.tab = tab
            local column, row = (slot - 1) % columns, math.floor((slot - 1) / columns)
            cell:SetPoint("TOPLEFT", grid, "TOPLEFT", GRID_PAD + column * PITCH, -(GRID_PAD + row * PITCH))
            cells[slot] = cell
        end
        self.cells[tab] = cells
    end

    place(makeButton("New", BUTTON_WIDTH, function() self:New() end), page, LEFT, SLOT_BUTTONS_TOP)
    local deleteButton = makeButton("Delete", BUTTON_WIDTH, function() self:DeleteSelected() end)
    deleteButton:SetStyle("red")
    place(deleteButton, page, LEFT + BUTTON_WIDTH + GAP, SLOT_BUTTONS_TOP)
    self.deleteButton = deleteButton
    local hintLeft = 2 * (BUTTON_WIDTH + GAP) + 4
    local hint = makeLine(page, LEFT + hintLeft, SLOT_BUTTONS_TOP + 6, WIDTH - hintLeft)
    hint:SetText(DIM_COLOR .. "Drag a macro onto an action bar.|r")
end

-- The editor: the heading naming the macro, with its place in the bank at the
-- row's right end; the icon, the name, Save, Revert and Duplicate; the text;
-- its length, and the status line at the right end.
function BankUI:BuildEditor(page)
    local heading = Theme.CreateHeading(page)
    heading:SetPoint("TOPLEFT", page, "TOPLEFT", LEFT, -HEADING_TOP)
    self.linkLine = makeLine(page, 0, 0, WIDTH)
    self.linkLine:ClearAllPoints()
    self.linkLine:SetPoint("TOPRIGHT", page, "TOPLEFT", LEFT + WIDTH,
        -HEADING_TOP + Theme.LabelY(self.linkLine, Theme.HEADING_HEIGHT))
    self.linkLine:SetJustifyH("RIGHT")
    self.linkLine:SetHeight(LINE_HEIGHT) -- one line; a longer one is cut
    -- (UpdateEditorState gives it "tab / name": the name, its tab after it)
    self.heading = {
        SetText = function(_, text)
            self.heading.text = text
            local tab, name = text:match("^(.-) / (.+)$")
            heading:SetText(name or text, tab)
            self.linkLine:SetWidth(math.max(1, WIDTH - math.ceil(heading:GetWidth() or 0) - 3 * GAP))
        end,
        GetText = function()
            return self.heading.text
        end,
    }

    local icon = AceGUI:Create("WMC-Icon")
    icon:SetImageSize(ICON_SIZE - 4, ICON_SIZE - 4)
    icon:SetWidth(ICON_SIZE)
    icon:SetHeight(ICON_SIZE)
    icon:SetCallback("OnClick", function() self:PickIcon() end)
    place(icon, page, LEFT, ICON_TOP)
    self.iconWidget = icon

    local nameLabel = AceGUI:Create("WMC-RowLabel")
    nameLabel:SetText("Name")
    place(nameLabel, page, LEFT + NAME_LABEL_X, FIELD_TOP)
    local nameBox = AceGUI:Create("WMC-EditBox")
    nameBox:SetWidth(NAME_WIDTH)
    nameBox:SetMaxLetters(Macros.NAME_MAX)
    nameBox:SetCallback("OnTextChanged", function() self:EditorChanged() end)
    -- Enter on a new macro goes on to its text; on a saved one, saves.
    nameBox:SetCallback("OnEnterPressed", function()
        if not self.selected and not Bank:Get(self.bankId) then
            self.textArea:SetFocus()
            return
        end
        nameBox:ClearFocus()
        self:Save()
    end)
    place(nameBox, page, LEFT + NAME_X, FIELD_TOP)
    self.nameBox = nameBox

    self.saveButton = place(makeButton("Save", BUTTON_WIDTH, function() self:Save() end), page, LEFT + SAVE_X, FIELD_TOP)
    self.saveButton:SetStyle("gold")
    self.revertButton = place(makeButton("Revert", BUTTON_WIDTH, function() self:Revert() end), page, LEFT + REVERT_X,
        FIELD_TOP)
    self.duplicateButton = place(makeButton("Duplicate", LAST_BUTTON_WIDTH, function() self:DuplicateSelected() end),
        page, LEFT + DUPLICATE_X, FIELD_TOP)

    local textArea = AceGUI:Create("WMC-TextArea")
    textArea:SetLabel("")
    textArea:SetNumLines(TEXT_LINES)
    textArea:SetWidth(WIDTH)
    textArea:SetBarInside(true)
    textArea:SetCallback("OnTextChanged", function() self:EditorChanged() end)
    -- the compiler editor's colors (its tokenizer reads plain macro lines
    -- too: slash commands, conditions, #showtooltip)
    if addon.UI and addon.UI.HighlightSource then
        textArea:SetHighlighter(addon.UI.HighlightSource)
    end
    place(textArea, page, LEFT, TEXT_TOP)
    self.textArea = textArea
    self:BuildEditorIcons(textArea)

    self.counter = makeLine(page, LEFT, COUNTER_TOP, WIDTH)
    self.counterWidth = WIDTH
    self.status = makeLine(page, 0, 0, WIDTH) -- as wide as the length leaves it (FitStatus)
    self.status:ClearAllPoints()
    self.status:SetPoint("TOPRIGHT", page, "TOPLEFT", LEFT + WIDTH, -COUNTER_TOP)
    self.status:SetJustifyH("RIGHT")
    self.status:SetHeight(LINE_HEIGHT) -- one line; a longer one is cut
end

--[[ Showing ]]

function BankUI:IsShown()
    return self.page ~= nil and addon.UI:IsPageShown("macros")
end

-- MacroBank's macros and categories, when its data is loaded.
local function macroBankCounts()
    local store = type(MacroBankDB) == "table" and MacroBankDB.global and MacroBankDB.global.Macros
    if type(store) ~= "table" then
        return nil
    end
    local macros, categories = 0, 0
    local function walk(entry)
        if type(entry) ~= "table" then
            return
        end
        categories = categories + 1
        macros = macros + (type(entry[2]) == "table" and #entry[2] or 0)
        for _, sub in ipairs(type(entry[3]) == "table" and entry[3] or {}) do
            walk(sub)
        end
    end
    for _, entry in ipairs(store) do
        walk(entry)
    end
    return macros, categories
end

function BankUI:Show()
    if Macros.db then -- (nil before PLAYER_LOGIN)
        addon.UI:OpenPage("macros")
    end
end

function BankUI:Hide()
    if self:IsShown() then
        addon.UI:Toggle()
    end
end

function BankUI:Toggle()
    if self:IsShown() then
        self:Hide()
    else
        self:Show()
    end
end

-- On screen (UI:PageShown).
function BankUI:PageShown()
    self:MacrosChanged()
    self:RefreshBank()
    -- Offered once: MacroBank's store.
    local settings = Macros.db.settings
    local macros, categories = macroBankCounts()
    if macros and macros > 0 and not settings.macroBankAsked and not (Macros.db.imported or {}).macroBank then
        settings.macroBankAsked = true
        Dialog:Show("QMB_IMPORT_MACROBANK", macros .. " macros in " .. categories .. " categories")
    elseif addon.BindPad then
        -- Offered once per character: BindPad's keys.
        addon.BindPad:Offer()
    end
end

function BankUI:PageHidden()
    addon.Tooltip:Hide()
end

-- Closing saves the edits (Bank:SaveOnLeave). The window is already
-- going: a failed save says so in chat, and the edits stay in the editor.
function BankUI:WindowClosed()
    self:PageHidden()
    if not (self:IsDirty() and Bank:SaveOnLeave()) then
        return
    end
    local name = self.nameBox:GetText()
    local saved, saveError = self:Save(true)
    if not saved then
        addon:Print("'" .. name .. "' was not saved: " .. tostring(saveError) .. " Its edits are still in the Macro Bank.")
    end
end

--[[ The grid ]]

function BankUI:FirstSlot()
    local macro = Macros.List(self.tab)[1]
    return macro and macro.index or nil
end

function BankUI:Refresh()
    if not self.window then
        return
    end
    for _, tab in ipairs(Macros.TABS) do
        local list = Macros.List(tab)
        local used, max = Macros.Count(tab)
        local label = self.tabLabels[tab]
        label:SetText(tabName(tab), COUNT_COLOR .. used .. " / " .. max .. "|r")
        label:SetDull(tab ~= self.tab)
        for slot, cell in ipairs(self.cells[tab]) do
            local macro = list[slot]
            cell.index = macro and macro.index or nil
            if slot > max then
                cell.hovered = false
                cell:Hide()
            else
                if macro then
                    cell.icon:SetTexture(macro.icon or Macros.DEFAULT_ICON)
                    cell.icon:SetTexCoord(ICON_ZOOM, 1 - ICON_ZOOM, ICON_ZOOM, 1 - ICON_ZOOM)
                    cell.icon:Show()
                    if Macros.db.settings.slotNames then
                        fitName(cell.name, macro.name or "")
                    else
                        cell.name:SetText("")
                    end
                else
                    cell.icon:Hide()
                    cell.name:SetText("")
                end
                updateRim(cell)
                cell:Show()
                if cell.hovered then
                    if macro then
                        showTooltip(cell)
                    else
                        addon.Tooltip:Hide()
                    end
                end
            end
        end
    end
    self.deleteButton:SetDisabled(not self.selected)
end

-- UPDATE_MACROS (and on show): the slots may have moved or changed under
-- the selection. It is found again by its name and slot body; a macro that
-- is gone leaves unsaved edits in the editor (as a new macro, or as its
-- bank macro), and otherwise gives the editor to whatever is in its place.
function BankUI:MacrosChanged()
    if not self:IsShown() or self.busy then
        return
    end
    local banked = self.bankId and Bank:Get(self.bankId)
    if self.selected then
        local now = Macros.Find(self.tab, self.identity.name, self.identity.body, self.selected)
        if now then
            self.selected = now
        elseif self:IsDirty() then
            self.selected, self.identity = nil, nil
            self:UpdateEditorState()
        elseif banked then
            self:LoadBank(self.bankId)
            return
        else
            self:Load(Macros.Get(self.selected) and self.selected or self:FirstSlot())
            return
        end
    elseif banked and not self:IsDirty() then
        self:LoadBank(self.bankId) -- it may be in a slot now
        return
    end
    self:Refresh()
    self:RefreshBank()
end

--[[ The bank's list ]]

-- Scrolls the list so `row` is in view, centred if it was out of it.
local function scrollTo(scroll, row, offset)
    local top = 0
    for _, child in ipairs(scroll.children or {}) do
        if child == row then
            break
        end
        top = top + (child.frame:GetHeight() or 0)
    end
    local height = row.frame:GetHeight() or 0
    local view = scroll.scrollframe and scroll.scrollframe:GetHeight() or 0
    if top >= offset and top + height <= offset + view then
        return offset
    end
    return math.max(0, math.floor(top + height / 2 - view / 2))
end

local function scrollStatus(scroll)
    return scroll.status or scroll.localstatus
end

function BankUI:RefreshBank()
    local scroll = self.bankScroll
    if not scroll then
        return
    end
    local status = scrollStatus(scroll)
    local keepOffset = status and status.offset or 0
    scroll:ReleaseChildren()
    scroll:PauseLayout() -- one layout for the whole list, not one per row
    self.bankRows = {}

    -- The bank macros in a slot of this character are drawn brighter.
    local inSlot = {}
    for _, tab in ipairs(Macros.TABS) do
        for _, macro in ipairs(Macros.List(tab)) do
            for _, id in ipairs(Bank:LinksOf(macro)) do
                inSlot[id] = true
            end
        end
    end

    local revealed
    local section = self.section
    local hover = addon.ClassColor(section)
    local inCategory = false
    for _, entry in ipairs(Bank:List(section, self.filter, nil, Macros.db.settings.searchInText == true)) do
        local row = AceGUI:Create("WMC-ListRow")
        row:SetFullWidth(true)
        if entry.id then
            local id, record = entry.id, entry.record
            local selected = id == self.bankId
            row.id = id
            row:SetIndent(inCategory and CATEGORY_INDENT or 0)
            row:SetRowIcon(record.icon or Macros.DEFAULT_ICON)
            row:SetText(record.name)
            if inSlot[id] then
                row:SetTextColor(unpack(Theme.colors.text))
            else
                row:SetTextColor(Theme.Shade(0.72))
            end
            row:SetRowBackground(addon.TemplateRowColor(section, false, selected, false))
            row:SetSelected(selected)
            if selected then
                revealed = row
            end
            if hover then
                row:SetHoverColor(hover.r, hover.g, hover.b)
            end
            row:SetCallback("OnClick", function() self:ClickBank(id) end)
            row:SetCallback("OnIconClick", function() self:ClickBank(id) end)
            row:SetCallback("OnRightClick", function()
                if IsShiftKeyDown and IsShiftKeyDown() then
                    self:BindBank(id)
                else
                    self:OpenMacroMenu(id)
                end
            end)
            -- Its key here at the row's end (Keys.lua).
            local key = addon.Keys:KeyFor("macro", id)
            row:SetKeyText(key and addon.Keys.ShortText(key))
        else
            local name = entry.category
            row.id = nil
            row.category = name
            inCategory = name and true or false
            row:SetRowIcon(false)
            row:SetText((name or Bank.UNSORTED) .. "  " .. Theme.COUNT_CODE .. "(" .. entry.count .. ")|r")
            if name then
                row:SetTextColor(unpack(Theme.colors.category))
            else
                row:SetTextColor(unpack(Theme.colors.categoryNone))
            end
            if name and not entry.forced then
                local function toggle()
                    Bank:SetCategoryCollapsed(section, name, not entry.collapsed)
                end
                row:SetExpanded(not entry.collapsed)
                row:SetCallback("OnToggle", toggle)
                row:SetCallback("OnClick", toggle)
            else
                row:SetExpanded(nil)
            end
            row:SetCallback("OnRightClick", function() self:OpenCategoryMenu(name) end)
        end
        scroll:AddChild(row)
        self.bankRows[#self.bankRows + 1] = row
    end
    scroll:SetEmptyText(#self.bankRows == 0 and self.filter == ""
        and "No macros in " .. Bank.SectionName(section) .. " yet." or nil)
    scroll:ResumeLayout()
    scroll:DoLayout()
    local reveal = self.revealing
    self.revealing = nil
    if status then
        status.offset = (reveal and revealed) and scrollTo(scroll, revealed, keepOffset) or keepOffset
        if scroll.FixScroll and self:IsShown() then
            scroll:FixScroll()
        end
    end
    local banked = self.bankId and Bank:Get(self.bankId)
    self.loadButton:SetDisabled(not banked)
    if banked then
        self.keyButton:Enable()
    else
        self.keyButton:Disable()
    end
    if self.selected then
        self.toBankButton:Enable()
    else
        self.toBankButton:Disable()
    end
end

-- The store changed (Store.lua).
function BankUI:BankChanged()
    if not self.window or self.busy then
        return
    end
    if self.bankId and not Bank:Get(self.bankId) then
        self.bankId = nil
    end
    -- a slot may have become linked, or stopped being
    if self.selected and not self:IsDirty() then
        self.bankId = Bank:LinkOf(Macros.Get(self.selected))
    end
    self:UpdateEditorState()
    self:Refresh()
    self:RefreshBank()
end

function BankUI:SetSection(section)
    self.section = section
    if self.sectionDropdown then
        self.sectionDropdown:SetValue(section)
    end
    self:RefreshBank()
end

--[[ The editor ]]

-- On the Loadouts and Settings pages, which act on the bank too, it is said
-- there.
function BankUI:SetStatus(text, color)
    if addon.Settings:IsShown() then
        addon.Settings:SetStatus(text, color)
    elseif addon.LoadoutsPage:IsShown() then
        addon.LoadoutsPage:SetStatus(text, color)
    end
    if not self.status then
        return
    end
    if not text or text == "" then
        self.status:SetText("")
    else
        self.status:SetText((color or "") .. text .. (color and "|r" or ""))
    end
end

-- The status line takes what the length line leaves of their row.
function BankUI:FitStatus()
    local width = self.counterWidth - math.ceil(self.counter:GetStringWidth() or 0) - GAP
    self.status:SetWidth(math.max(width, 1))
end

function BankUI:IsDirty()
    -- Before its first fill there is nothing to save.
    if not self.window or self.cleanName == nil then
        return false
    end
    return self.pendingIcon ~= nil or self.nameBox:GetText() ~= self.cleanName
        or self.textArea:GetText() ~= self.cleanText
end

-- The heading, the buttons, the place line and the length line, for the
-- editor as it is.
function BankUI:UpdateEditorState()
    local name = self.nameBox:GetText()
    local record = Bank:Get(self.bankId)
    local shownName = self.identity and self.identity.name or (record and record.name) or name
    if self.selected then
        self.heading:SetText(tabName(self.tab) .. " / " .. shownName)
    elseif record then
        self.heading:SetText("Bank / " .. shownName)
    elseif self.newPlace then
        self.heading:SetText("New bank macro")
    else
        self.heading:SetText("New " .. tabName(self.tab):lower() .. " macro")
    end
    self.saveButton:SetText((self.selected or record) and "Save" or "Create")
    self.revertButton:SetDisabled(not self:IsDirty())
    self.duplicateButton:SetDisabled(not self.selected and not record)
    self.iconWidget:SetImage(self.pendingIcon or self.cleanIcon or Macros.DEFAULT_ICON, ICON_ZOOM, 1 - ICON_ZOOM,
        ICON_ZOOM, 1 - ICON_ZOOM)

    if record and self.selected then
        self.linkLine:SetText(CAPTION_COLOR .. "In the bank: " .. placeName(record) .. "|r")
    elseif record then
        local held = Bank:SlotsOf(self.bankId)[1]
        local copy = held and Bank:Get(Bank:LinkOf(Macros.Get(held)))
        self.linkLine:SetText(CAPTION_COLOR .. placeName(record) .. "|r" .. DIM_COLOR
            .. (copy and "  (its slot holds the copy in " .. placeName(copy) .. ")|r"
                or "  (not in a slot of this character)|r"))
    elseif self.selected then
        self.linkLine:SetText(DIM_COLOR .. "Not in the bank.|r")
    elseif self.newPlace then
        self.linkLine:SetText(CAPTION_COLOR .. placeName(self.newPlace) .. "|r" .. DIM_COLOR
            .. "  (bank only: not in a slot)|r")
    else
        self.linkLine:SetText("")
    end

    local text = self.textArea:GetText()
    local length = #text
    if length <= Macros.BODY_MAX then
        self.counter:SetText(length .. " / " .. Macros.BODY_MAX)
        self:FitStatus()
        return
    end
    local buttons, measureError = addon.Secure.Measure("INTERNAL_QMB0000", text)
    if not buttons then
        self.counter:SetText(ERROR_COLOR .. length .. " characters. " .. measureError .. "|r")
    else
        self.counter:SetText(NOTE_COLOR .. "Long macro: " .. length .. " characters|r (its slot runs it with /click).")
    end
    self:FitStatus()
end

function BankUI:EditorChanged()
    self:SetStatus("")
    self:UpdateEditorState()
end

-- Fills the editor's fields and redraws both lists.
local function fill(self, name, text, icon)
    self.cleanName, self.cleanText, self.cleanIcon = name, text, icon
    self.pendingIcon = nil
    self.nameBox:SetText(name)
    self.textArea:SetText(text)
    self:SetStatus("")
    self:UpdateEditorState()
    self:Refresh()
    self:RefreshBank()
end

-- Fills the editor from a slot (nil: a new macro in the shown tab). A slot
-- linked to a bank macro is edited as that bank macro.
function BankUI:Load(index)
    local macro = index and Macros.Get(index)
    if macro then
        self.tab = macro.tab
    end
    self.selected = macro and macro.index or nil
    self.identity = macro and { name = macro.name, body = macro.body } or nil
    self.bankId = Bank:LinkOf(macro)
    self.newPlace = nil
    fill(self, macro and macro.name or "", macro and macro.text or "", macro and macro.icon or nil)
end

-- Fills the editor from a bank macro; its linked slot (the shown tab's
-- first, else the other tab's) is selected with it. A slot linked to an
-- identical copy in another category is not its.
function BankUI:LoadBank(id)
    local record = Bank:Get(id)
    if not record then
        self:Load(self:FirstSlot())
        return
    end
    local slot
    for _, index in ipairs(Bank:SlotsLinkedTo(id)) do
        if not slot or (Macros.TabOf(index) == self.tab and Macros.TabOf(slot) ~= self.tab) then
            slot = index
        end
    end
    local macro = slot and Macros.Get(slot)
    if macro then
        self.tab = macro.tab
    end
    self.selected = macro and macro.index or nil
    self.identity = macro and { name = macro.name, body = macro.body } or nil
    self.bankId = id
    self.newPlace = nil
    fill(self, record.name, record.text, macro and macro.icon or record.icon)
end

-- An empty editor for a new macro in the bank only: `category` of
-- `section` (nil: Unsorted).
function BankUI:LoadNewInBank(section, category)
    self:Load(nil)
    self.newPlace = { section = section, category = category }
    self:UpdateEditorState()
end

function BankUI:Revert()
    if self.bankId and Bank:Get(self.bankId) then
        self:LoadBank(self.bankId)
    elseif self.newPlace and not self.selected then
        self:LoadNewInBank(self.newPlace.section, self.newPlace.category)
    else
        self:Load(self.selected)
    end
end

-- Runs continue() now, or after saving the edits (Bank:SaveOnLeave; a
-- failed save stays on them, its error shown), or after the
-- unsaved-changes popup: Save (only if the save works), Discard; Escape
-- keeps editing.
function BankUI:Guard(continue)
    if not self:IsDirty() then
        continue()
        return
    end
    if Bank:SaveOnLeave() then
        local name = self.nameBox:GetText()
        local saved, saveError = self:Save()
        if not saved then
            self:SetStatus(tostring(saveError) .. " Revert drops the edits.", ERROR_COLOR)
            return
        end
        continue()
        if self.status:GetText() == "" then
            self:SetStatus("Saved '" .. name .. "'.", OK_COLOR)
        end
        return
    end
    self.guardContinue = continue
    local record = Bank:Get(self.bankId)
    Dialog:Show("QMB_DISCARD_CHANGES", self.identity and self.identity.name or (record and record.name)
        or self.nameBox:GetText())
end

function BankUI:GuardSave()
    local continue = self.guardContinue
    self.guardContinue = nil
    if self:Save() and continue then
        continue()
    end
end

function BankUI:GuardDiscard()
    local continue = self.guardContinue
    self.guardContinue = nil
    if continue then
        continue()
    end
end

-- A click on a slot. The guard's Save may move the slots: the clicked
-- macro is found again before it is loaded.
function BankUI:ClickSlot(index)
    if index == self.selected then
        self:Reveal(self.bankId)
        return
    end
    local macro = Macros.Get(index)
    if not macro then
        return
    end
    self:Guard(function()
        self:Load(Macros.Find(macro.tab, macro.name, macro.body, index))
        self:Reveal(self.bankId)
    end)
end

-- Shows bank macro `id` in the list: its section, its category open, the
-- search cleared if it hides it, and the list scrolled to it.
function BankUI:Reveal(id)
    local record = Bank:Get(id)
    if not record then
        return
    end
    if not Bank.Matches(record, self.filter, Macros.db.settings.searchInText == true) then
        self.filter = ""
        self.searchBox:SetText("")
    end
    local categories = Macros.db.categories[record.section]
    local category = record.category and categories and categories[record.category]
    if category and category.collapsed then
        self.busy = true -- one redraw, below
        Bank:SetCategoryCollapsed(record.section, record.category, false)
        self.busy = false
    end
    if record.section ~= self.section then
        self.section = record.section
        self.sectionDropdown:SetValue(record.section)
    end
    self.revealing = true
    self:RefreshBank()
end


function BankUI:ClickBank(id)
    if id == self.bankId then
        return
    end
    self:Guard(function()
        self:LoadBank(id)
    end)
end

function BankUI:SelectTab(tab)
    self.tab = tab
    self:Load(self:FirstSlot())
end

function BankUI:ClickTab(tab)
    if tab == self.tab then
        return
    end
    self:Guard(function()
        self:SelectTab(tab)
    end)
end

function BankUI:New()
    self:Guard(function()
        self:Load(nil)
        self.nameBox:SetFocus()
    end)
end

-- A click on an empty slot: a new macro in its tab.
function BankUI:NewIn(tab)
    self:Guard(function()
        self.tab = tab
        self:Load(nil)
        self.nameBox:SetFocus()
    end)
end

-- A category's "Create a new macro".
function BankUI:NewInBank(section, category)
    self:Guard(function()
        self:LoadNewInBank(section, category)
        self.nameBox:SetFocus()
    end)
end

-- The editor's macro as a new bank macro in `category` of `section`, in
-- no slot. Returns true when done.
function BankUI:CreateInBank(section, category)
    self.busy = true
    local id, addError = Bank:Add(section, category, self.nameBox:GetText(), self.pendingIcon,
        self.textArea:GetText())
    self.busy = false
    if not id then
        self:SetStatus(addError, ERROR_COLOR)
        return false, addError
    end
    self:LoadBank(id)
    self:Reveal(id)
    self:SetStatus("Created in the bank: " .. placeName(Bank:Get(id)) .. ". It is in no slot.", OK_COLOR)
    return true
end

-- The tab-full popup's Choose a category: the shown section's.
function BankUI:OfferBankCategories()
    Menu:Open(BankUI.CategoryItems(self.section, function(category)
        self:CreateInBank(self.section, category)
    end), nil, { owner = bankWindow() })
end

-- Save (a bank macro and its linked slots, or a slot) or Create (a new
-- slot macro, or a new bank macro: newPlace). Returns true when done.
-- quiet: a full tab fails without offering the bank (the window is going).
function BankUI:Save(quiet)
    local name, text = self.nameBox:GetText(), self.textArea:GetText()
    local banked = self.bankId and Bank:Get(self.bankId) and self.bankId
    local creating = not self.selected and not banked
    if creating and self.newPlace then
        return self:CreateInBank(self.newPlace.section, self.newPlace.category)
    end
    -- The client's UPDATE_MACROS arrives while the selection is stale.
    self.busy = true
    local index, saveError
    if banked then
        index, saveError = Bank:Update(banked, name, self.pendingIcon, text)
    elseif creating then
        index, saveError = Macros:Create(self.tab, name, self.pendingIcon, text)
    else
        index, saveError = Macros:Edit(self.selected, name, self.pendingIcon, text)
    end
    self.busy = false
    if not index then
        self:SetStatus(saveError, ERROR_COLOR)
        local used, max = Macros.Count(self.tab)
        if creating and not quiet and used >= max and Macros:Check(name, text) then
            Dialog:Show("QMB_TAB_FULL", "The " .. tabName(self.tab) .. " tab is full. Save '" .. name
                .. "' to the bank instead, in a category of " .. sectionLabel(self.section) .. "?")
        end
        return false, saveError
    end
    -- A new one into the category its tab was filled from, when asked for
    -- (the settings' Macro bank).
    local bankNote
    if creating and Bank:AutoSave() then
        self.busy = true
        local id, result, where = Bank:SaveToLoaded(index)
        self.busy = false
        if id then
            banked = id
            bankNote = " Saved to the bank: " .. placeName(Bank:Get(id)) .. "."
        elseif where then
            bankNote = " Not saved to the bank: " .. tostring(result)
        end
    end
    if banked then
        self:LoadBank(banked)
    else
        self:Load(index)
    end
    self:SetStatus((creating and "Created." or "Saved.") .. (bankNote or ""), OK_COLOR)
    return true
end

function BankUI:DeleteSelected()
    if not self.selected then
        return
    end
    local name = self.identity.name
    local record = self.bankId and Bank:Get(self.bankId)
    local text = record
        and "Delete macro '" .. name .. "' from this tab? Its copy in the bank (" .. placeName(record)
            .. ") stays."
        or "Delete macro '" .. name .. "'? It is not in the bank: this cannot be undone."
    Dialog:Show("QMB_DELETE_MACRO", text, { tab = self.tab, name = name,
        body = self.identity.body, index = self.selected, kept = record and placeName(record) })
end

-- data: the macro the popup was opened for (found again: the slots may
-- have moved while it was open).
function BankUI:DeleteConfirmed(data)
    local index = Macros.Find(data.tab, data.name, data.body, data.index)
    if not index then
        self:SetStatus("That macro no longer exists.", ERROR_COLOR)
        return
    end
    self.busy = true
    local done, deleteError = Macros:Delete(index)
    self.busy = false
    if not done then
        self:SetStatus(deleteError, ERROR_COLOR)
        return
    end
    -- The macro now in its place, or the tab's last one.
    local used = Macros.Count(data.tab)
    local first = index - (index - 1) % (MAX_ACCOUNT_MACROS or 36)
    self.tab = data.tab
    self:Load(used > 0 and math.min(index, first + used - 1) or nil)
    self:SetStatus("Deleted '" .. data.name .. "'." .. (data.kept and " Still in the bank: " .. data.kept .. "." or ""),
        OK_COLOR)
end

-- Reset in the picker gives the question mark: the icon the client
-- replaces with the macro's #showtooltip one.
--[[ The editor's icons ]]

-- A column of rail plates inside the text box, at its right: the chest
-- (the slot's macro into a bank category), the Compiler's emblem (the
-- macro as a template) and the rail's send (the saved macro to a player).
local EDITOR_ICON_INSET, EDITOR_ICON_TOP = 11, 9 -- from the box's right edge and its top
local EDITOR_ICON_GAP = 5       -- as the Compiler's rail

local function EditorIcon_OnEnter(button)
    local tooltip = addon.Tooltip
    tooltip:SetOwner(button, "ANCHOR_RIGHT")
    tooltip:SetText(button.title)
    tooltip:AddLine(button.text, nil, nil, nil, true)
    tooltip:Show()
end

local function EditorIcon_OnLeave(button)
    if addon.Tooltip:IsOwned(button) then
        addon.Tooltip:Hide()
    end
end

function BankUI:BuildEditorIcons(textArea)
    local holder = CreateFrame("Frame", nil, textArea.box)
    local y = 0
    local widest = 0
    local function icon(piece, title, text, onClick)
        local button = CreateFrame("Button", nil, holder)
        local width, height = Theme.PieceSize(piece)
        button:SetWidth(width)
        button:SetHeight(height)
        Theme.SetRailPiece(button, piece)
        Theme.HideHoverWhileHeld(button)
        button:SetPoint("TOPRIGHT", holder, "TOPRIGHT", 0, y)
        button.title, button.text = title, text
        button:SetScript("OnClick", function()
            if PlaySound then
                PlaySound("igMainMenuOption")
            end
            onClick(button)
        end)
        button:SetScript("OnEnter", EditorIcon_OnEnter)
        button:SetScript("OnLeave", EditorIcon_OnLeave)
        y = y - height - EDITOR_ICON_GAP
        widest = math.max(widest, width)
        return button
    end
    self.toBankButton = icon("rail-bank", "Bank",
        "This slot's macro into a bank category.", function(button)
            self:OpenSaveMenu(button)
        end)
    self.templateButton = icon("rail-template", "Make template",
        "This macro as a Compiler template, its text the #DEFAULT.", function()
            self:MakeTemplate()
        end)
    -- Keys bind bank macros, by their bank id.
    self.keyButton = icon("rail-key", "Key binding",
        "A key that runs this bank macro, no macro slot needed. Also in its menu in the list.", function()
            self:BindSelected()
        end)
    self.sendButton = icon("rail-send", "Send",
        "The saved macro to another player. They need Quintessence, and are asked first.", function()
            self:SendSelected()
        end)
    holder:SetWidth(widest)
    holder:SetHeight(-y - EDITOR_ICON_GAP)
    textArea:SetOverlay(holder, EDITOR_ICON_INSET, widest, EDITOR_ICON_TOP)
end

--[[ Duplicate ]]

-- A copy of the editor's macro as saved (unsaved edits: saved first),
-- named "<name> 2" (Bank.NumberedName): a bank macro's in its category,
-- in no slot; a slot's that isn't in the bank in its tab.
function BankUI:DuplicateSelected()
    if not self.selected and not Bank:Get(self.bankId) then
        return
    end
    self:Guard(function()
        if Bank:Get(self.bankId) then
            self:DuplicateBank(self.bankId)
        elseif self.selected then
            self:DuplicateSlot(self.selected)
        end
    end)
end

function BankUI:DuplicateBank(id)
    local record = Bank:Get(id)
    if not record then
        return
    end
    self.busy = true
    local copy, addError = Bank:Add(record.section, record.category, Bank:FreeName(record.section, record.name),
        record.icon, record.text)
    self.busy = false
    if not copy then
        self:SetStatus(addError, ERROR_COLOR)
        return
    end
    self:LoadBank(copy)
    self:Reveal(copy)
    local made = Bank:Get(copy)
    self:SetStatus("Duplicated as '" .. made.name .. "' in " .. placeName(made) .. ". It is in no slot.", OK_COLOR)
end

function BankUI:DuplicateSlot(index)
    local macro = Macros.Get(index)
    if not macro then
        return
    end
    local taken = {}
    for _, other in ipairs(Macros.List(macro.tab)) do
        taken[other.name:lower()] = true
    end
    local name = Bank.NumberedName(macro.name, taken)
    self.busy = true
    local copy, createError = Macros:Create(macro.tab, name, macro.icon, macro.text)
    self.busy = false
    if not copy then
        self:SetStatus(createError, ERROR_COLOR)
        return
    end
    self:Load(copy)
    self:SetStatus("Duplicated as '" .. name .. "'.", OK_COLOR)
end

--[[ Key binding ]]

-- The key prompt for the editor's macro; it has to be in the bank (keys
-- run bank macros, Keys.lua).
function BankUI:BindSelected()
    self:BindBank(self.bankId)
end

-- The key prompt for bank macro `id` (a Shift-right-click on its row).
function BankUI:BindBank(id)
    local record = id and Bank:Get(id)
    if not record then
        self:SetStatus("Bank the macro first: keys run bank macros.", NOTE_COLOR)
        return
    end
    addon.KeyPrompt:Open("macro", id, record.name, self.window and self.window.frame)
end

-- What the Bind selected key binds (Keys:BindSelected): kind, id, name;
-- or nil, nil, nil and why not.
function BankUI:KeyTarget()
    local record = Bank:Get(self.bankId)
    if not record then
        return nil, nil, nil, self.selected and "bank the macro first: keys run bank macros."
            or "select a macro first."
    end
    return "macro", self.bankId, record.name
end

-- A Shift-right-click on a slot: its bank macro's key prompt.
function BankUI:BindSlot(index)
    self:BindBank(Bank:LinkOf(Macros.Get(index)))
end

--[[ Send ]]

-- The send dialog for the editor's macro as saved (unsaved edits: saved
-- first), to the target when it's a player, else the last recipient. It
-- lands in the receiver's bank, Unsorted in its bank section; a slot's
-- macro not in the bank goes to General's, or the class's for the
-- Character tab.
function BankUI:SendSelected()
    local record = Bank:Get(self.bankId)
    if self:IsDirty() or not (self.selected or record) then
        self:SetStatus("Save the macro first, then send it.", NOTE_COLOR)
        return
    end
    local section = record and record.section
    if not section then
        section = self.tab == "character" and select(2, UnitClass("player")) or "GENERAL"
    end
    local target = UnitIsPlayer and UnitIsPlayer("target") and not UnitIsUnit("target", "player")
        and UnitName("target") or (addon.db.settings.lastRecipient or "")
    Dialog:Show("QMB_SEND_MACRO", self.cleanName, { section = section, name = self.cleanName,
        icon = self.cleanIcon, text = self.cleanText, target = target })
end

--[[ Make Template ]]

-- A template's (button's) name from a macro's: letters, digits and
-- underscores only ("Key and HP pots" -> "Key_and_HP_pots").
local function templateName(name)
    local cleaned = (name or ""):gsub("[^%w_]+", "_"):gsub("^_+", ""):gsub("_+$", "")
    return cleaned:sub(1, 40)
end
BankUI.TemplateName = templateName

-- The editor's macro (its text as it stands, edits included) as a Compiler
-- template's #DEFAULT, in the scope of its bank section (linked) or the
-- section shown.
function BankUI:MakeTemplate()
    local name = templateName(self.nameBox:GetText())
    if name == "" then
        self:SetStatus("The macro needs a name.", ERROR_COLOR)
        return
    end
    local record = self.bankId and Bank:Get(self.bankId)
    local scope = record and record.section or (self.newPlace and self.newPlace.section) or self.section
    if addon.db.templates[scope] and addon.db.templates[scope][name] then
        self:SetStatus("A template named " .. name .. " already exists in " .. Bank.SectionName(scope) .. ".",
            ERROR_COLOR)
        return
    end
    -- (short: a longer wording pushed the buttons past the dialog)
    local text = "Make template '" .. name .. "' from this macro.\nSwitch: the macro then clicks it."
    local warning = self:SwitchWarning(scope)
    if warning then
        text = text .. "\n\n" .. NOTE_COLOR .. warning .. "|r"
    end
    Dialog:Show("QMB_MAKE_TEMPLATE", text, { name = name, scope = scope, text = self.textArea:GetText(),
        icon = self.pendingIcon or self.cleanIcon })
end

-- A class template's button exists only on that class: switched, the macro
-- does nothing where another class loads it. Which tab it sits in doesn't
-- matter (loadouts give each class its General tab);
-- what does is another class's loadout loading its bank category.
function BankUI:SwitchWarning(scope)
    local record = self.bankId and Bank:Get(self.bankId)
    if scope == "GENERAL" or not record then
        return nil
    end
    local users = {}
    for class, loadouts in pairs(Macros.db.loadouts or {}) do
        if class ~= scope and type(loadouts) == "table" then
            for name, loadout in pairs(loadouts) do
                for _, tab in ipairs(Macros.TABS) do
                    for _, where in ipairs(type(loadout) == "table" and loadout[tab] or {}) do
                        if where.section == record.section and where.category == record.category then
                            users[#users + 1] = Bank.SectionName(class) .. " loadout '" .. name .. "'"
                        end
                    end
                end
            end
        end
    end
    if #users == 0 then
        return nil
    end
    table.sort(users)
    return table.concat(users, ", ") .. (#users == 1 and " loads" or " load") .. " this macro's category: switched,"
        .. " it would click a button that only " .. Bank.SectionName(scope) .. " characters have."
end

function BankUI:TemplateConfirmed(data, switch)
    local made, makeError = addon:SaveTemplate(data.scope, data.name, "#DEFAULT\n" .. (data.text or ""), nil, nil,
        true, true)
    if not made then
        self:SetStatus(makeError, ERROR_COLOR)
        return
    end
    if data.icon then
        addon:SetTemplateIcon(data.scope, data.name, data.icon)
    end
    local note = "Template " .. data.name .. " made in " .. Bank.SectionName(data.scope) .. "."
    if switch then
        self.textArea:SetText("/click WMC_" .. data.name)
        if not self:Save() then
            return
        end
        note = note .. " The macro now clicks it."
    end
    self:SetStatus(note, OK_COLOR)
    -- Into the Compiler, on the new template.
    local UI = addon.UI
    UI:OpenPage("compiler", function()
        UI:Guard(function()
            UI:Select(data.scope, data.name)
        end)
    end)
end

function BankUI:PickIcon()
    addon.IconPicker:Open(self.pendingIcon or self.cleanIcon, function(icon)
        self.pendingIcon = icon or Macros.DEFAULT_ICON
        self:EditorChanged()
    end, self.window.frame, true)
end

--[[ Bank and slots ]]

-- The selected slot's macro into the bank: `category` of the shown section
-- (nil: Unsorted). Already banked elsewhere, it is copied there.
function BankUI:SaveToBank(category)
    if not self.selected then
        return
    end
    if self:IsDirty() then
        self:SetStatus("Save your changes first.", ERROR_COLOR)
        return
    end
    self.busy = true
    local id, result = Bank:SaveCopy(self.selected, self.section, category)
    self.busy = false
    if not id then
        self:SetStatus(result, ERROR_COLOR)
        return
    end
    -- A copy the tab doesn't prefer leaves the slot to the one it holds.
    if Bank:SlotsLinkedTo(id)[1] then
        self:LoadBank(id)
    else
        self:Load(self.selected)
    end
    local record = Bank:Get(id)
    if result == "linked" then
        self:SetStatus("Already in the bank: " .. placeName(record) .. ".", NOTE_COLOR)
    else
        self:SetStatus((result == "updated" and "Updated in the bank: " or "Saved to the bank: ")
            .. placeName(record) .. ".", OK_COLOR)
    end
end

-- The selected bank macro into the shown tab; wholeCategory (Shift): every
-- macro of its category.
function BankUI:LoadSelected(wholeCategory)
    local record = Bank:Get(self.bankId)
    if not record then
        return
    end
    if self:IsDirty() then
        self:SetStatus("Save your changes first.", ERROR_COLOR)
        return
    end
    if wholeCategory then
        local categories = Macros.db.categories[record.section]
        self:LoadCategory(record.section, record.category and categories and categories[record.category]
            and record.category or nil, self.tab)
        return
    end
    self:LoadInto(self.bankId, self.tab)
end

function BankUI:LoadInto(id, tab)
    self.busy = true
    local index, loadError = Bank:Load(id, tab)
    self.busy = false
    if not index then
        self:SetStatus(loadError, ERROR_COLOR)
        return
    end
    self:Load(index)
    self:SetStatus("Loaded into " .. tabName(tab) .. ".", OK_COLOR)
end

-- A slot dropped on the other tab. Its bank macro has to be in a place
-- that tab is filled from, or the next fill takes it out again: the tab's
-- places are offered (a menu when there are several), then Move or Copy.
-- One already there, or a tab filled from nothing, just moves.
function BankUI:DropMacro(index, tab)
    local macro = Macros.Get(index)
    if not macro or macro.tab == tab then
        return
    end
    if addon:IsInCombat() then
        self:SetStatus("Macros can't be changed in combat.", ERROR_COLOR)
        return
    end
    local id = Bank:LinkOf(macro)
    local places = id and Bank:TabPlaces(tab) or {}
    for _, place in ipairs(places) do
        if Bank:HeldIn(macro, place.section, place.category) then
            places = {}
            break
        end
    end
    self:Guard(function()
        -- (a save may have moved it)
        index = Macros.Find(macro.tab, macro.name, macro.body, index) or index
        if #places == 0 then
            self:MoveSlotTo(index, tab)
            return
        end
        local function ask(place)
            Dialog:Show("QMB_MOVE_MACRO", "Move '" .. macro.name .. "' to the " .. tabName(tab)
                .. " tab? Its bank macro goes from " .. placeName(Bank:Get(id)) .. " to "
                .. placeName(place) .. ", which the tab is loaded from.",
                { index = index, tab = tab, place = place })
        end
        if #places == 1 then
            ask(places[1])
            return
        end
        local items = {}
        for _, place in ipairs(places) do
            items[#items + 1] = { text = placeName(place), func = function() ask(place) end }
        end
        Menu:Open(items, nil, { owner = bankWindow() })
    end)
end

function BankUI:MoveSlotTo(index, tab, place, keep)
    local macro = Macros.Get(index)
    if not macro then
        return
    end
    self.busy = true
    local now, moveError = Bank:MoveSlot(index, tab, place, keep)
    self.busy = false
    if not now then
        self:SetStatus(moveError, ERROR_COLOR)
        return
    end
    self:Load(now)
    self:SetStatus((keep and "Copied '" or "Moved '") .. macro.name .. "' to " .. tabName(tab)
        .. (place and "; in the bank: " .. placeName(place) or "") .. ".", OK_COLOR)
end

-- The tab then holds the category (Store.lua: FillTab).
function BankUI:LoadCategory(section, category, tab)
    self.busy = true
    local loaded, loadError, rescued, rescueSection, rescueCategory = Bank:LoadCategory(section, category, tab)
    self.busy = false
    self:FillDone(tab, loaded, loadError, rescued, rescueSection, rescueCategory)
end

-- After a tab was filled (a category, a loadout): the editor, and what
-- happened in the status line.
function BankUI:FillDone(tab, loaded, loadError, rescued, rescueSection, rescueCategory)
    if not self.window then
        return
    end
    self.tab = tab
    if self.bankId and Bank:Get(self.bankId) then
        self:LoadBank(self.bankId)
    else
        self:Load(self:FirstSlot())
    end
    local text = ""
    if loaded then
        text = "Loaded " .. loaded .. (loaded == 1 and " macro" or " macros") .. " into " .. tabName(tab) .. "."
    end
    if rescued and rescued > 0 then
        text = text .. " Saved " .. rescued .. " that " .. (rescued == 1 and "wasn't" or "weren't")
            .. " in the bank to " .. placeName({ section = rescueSection, category = rescueCategory }) .. "."
    end
    if loadError then
        self:SetStatus(text .. " " .. loadError, ERROR_COLOR)
    else
        self:SetStatus(text, OK_COLOR)
    end
end

-- A loadout was applied (Loadouts.lua), maybe by a spec swap: the
-- Loadouts page shows it; the editor follows the slots as on any change
-- (MacrosChanged), so the shown tab and unsaved edits stay.
function BankUI:LoadoutApplied(name, summary, failed)
    if not self.window then
        return
    end
    self.loadout = name
    self:MacrosChanged()
    addon.LoadoutsPage:Refresh()
    self:SetStatus(summary, failed and ERROR_COLOR or OK_COLOR)
end

-- The loadouts or a character's choices changed.
function BankUI:LoadoutsChanged()
    addon.LoadoutsPage:Refresh()
    addon.Settings:Refresh()
end

function BankUI:SaveTabTo(category)
    self.busy = true
    local saved, saveError, already = Bank:SaveTab(self.tab, self.section, category)
    self.busy = false
    if not saved then
        self:SetStatus(saveError, ERROR_COLOR)
        return
    end
    self:BankChanged()
    local status = "Saved " .. saved .. (saved == 1 and " macro" or " macros") .. " to "
        .. (category or Bank.UNSORTED) .. "."
    if already > 0 then
        status = status .. " " .. already .. (already == 1 and " was" or " were") .. " already there."
    end
    self:SetStatus(status, OK_COLOR)
end

function BankUI:DeleteBankConfirmed(id)
    local record = Bank:Get(id)
    if not record then
        return
    end
    local wasShown = id == self.bankId
    Bank:Delete(id)
    if wasShown and not self.selected then
        self:Load(self:FirstSlot())
    end
    self:SetStatus("Deleted '" .. record.name .. "' from the bank.", OK_COLOR)
end

--[[ Menus ]]

local function menuOptions()
    return { owner = bankWindow() }
end

-- A section's categories, to pick one: choose(category or nil).
function BankUI.CategoryItems(section, choose)
    local items = {}
    for _, name in ipairs(Bank:Categories(section)) do
        items[#items + 1] = { text = name, func = function() choose(name) end }
    end
    items[#items + 1] = { text = DIM_COLOR .. Bank.UNSORTED .. "|r", func = function() choose(nil) end }
    return items
end

-- "Bank" (by Save and Revert): where to; the categories that already hold
-- the macro are checked.
function BankUI:OpenSaveMenu(anchor)
    local macro = self.selected and Macros.Get(self.selected)
    if not macro then
        return
    end
    local items = BankUI.CategoryItems(self.section, function(category)
        self:SaveToBank(category)
    end)
    for index, item in ipairs(items) do
        item.checked = Bank:HeldIn(macro, self.section, index < #items and item.text or nil) and true or nil
    end
    local options = menuOptions()
    options.list = true
    Menu:Open(items, anchor, options)
end

function BankUI:OpenMacroMenu(id)
    local record = Bank:Get(id)
    if not record then
        return
    end
    local items = {}
    for _, tab in ipairs(Macros.TABS) do
        items[#items + 1] = { text = "Load into " .. tabName(tab), func = function()
            self:Guard(function() self:LoadInto(id, tab) end)
        end }
    end
    items[#items + 1] = { text = "Move to", items = function()
        return BankUI.CategoryItems(self.section, function(category)
            Bank:Move(id, self.section, category)
        end)
    end }
    items[#items + 1] = { text = "Key binding...", func = function()
        self:BindBank(id)
    end }
    items[#items + 1] = { text = "Duplicate", func = function()
        self:Guard(function() self:DuplicateBank(id) end)
    end }
    items[#items + 1] = { text = "Export...", func = function()
        self:ExportMacro(id)
    end }
    items[#items + 1] = { text = "Delete from the bank", danger = true, func = function()
        Dialog:Show("QMB_DELETE_BANK_MACRO", record.name, { id = id })
    end }
    Menu:Open(items, nil, menuOptions())
end

-- name: a category, or nil / false for Unsorted.
function BankUI:OpenCategoryMenu(name)
    name = name or nil
    local section = self.section
    local items = {}
    items[#items + 1] = { text = "Create a new macro", func = function()
        self:NewInBank(section, name)
    end }
    for _, tab in ipairs(Macros.TABS) do
        items[#items + 1] = { text = "Load all into " .. tabName(tab), func = function()
            self:Guard(function() self:LoadCategory(section, name, tab) end)
        end }
    end
    items[#items + 1] = { text = "Save the " .. tabName(self.tab) .. " tab's macros here", func = function()
        self:Guard(function() self:SaveTabTo(name) end)
    end }
    items[#items + 1] = { text = "Export...", func = function()
        self:ExportCategory(section, name)
    end }
    if name then
        items[#items + 1] = { text = "Move to section", items = function()
            return self:SectionItems(section, name)
        end }
        items[#items + 1] = { text = "Rename...", func = function()
            Dialog:Show("QMB_RENAME_CATEGORY", name, { section = section, name = name })
        end }
        items[#items + 1] = { text = "Delete", danger = true, func = function()
            Dialog:Show("QMB_DELETE_CATEGORY", name, { section = section, name = name })
        end }
    else
        items[#items + 1] = { text = "Delete its macros", danger = true, func = function()
            local count = #Bank:UnsortedIds(section)
            Dialog:Show("QMB_DELETE_UNSORTED", count == 1 and "the 1 unsorted macro"
                or ("the " .. count .. " unsorted macros"), { section = section })
        end }
    end
    Menu:Open(items, nil, menuOptions())
end

function BankUI:DeleteUnsortedConfirmed(section)
    self.busy = true -- one redraw, after
    local count = Bank:DeleteUnsorted(section)
    self.busy = false
    self:BankChanged()
    if self.bankId and not Bank:Get(self.bankId) then
        self.bankId = nil
    end
    if not self.selected and not self.bankId then
        self:Load(self:FirstSlot())
    end
    self:SetStatus("Deleted " .. count .. (count == 1 and " unsorted macro" or " unsorted macros")
        .. " from the bank.", OK_COLOR)
end

-- A category to another section (for the imported ones whose names don't
-- say their class).
function BankUI:SectionItems(section, name)
    local items = {}
    for _, target in ipairs(Bank.SECTIONS) do
        if target ~= section then
            items[#items + 1] = { text = sectionLabel(target), func = function()
                local moved, moveError = Bank:MoveCategory(section, name, target)
                if moved then
                    self:SetStatus("Moved '" .. name .. "' to " .. Bank.SectionName(target) .. ".", OK_COLOR)
                else
                    self:SetStatus(moveError, ERROR_COLOR)
                end
            end }
        end
    end
    return items
end

--[[ Loadouts ]]

-- "SUBTLETY" -> "Subtlety", "BEAST_MASTERY" -> "Beast Mastery".
local function specName(spec)
    return (spec:lower():gsub("_", " "):gsub("(%a)(%w*)", function(first, rest)
        return first:upper() .. rest
    end))
end

-- For the Loadouts page (LoadoutsPage.lua).
BankUI.SectionLabel, BankUI.PlaceName, BankUI.SpecName = sectionLabel, placeName, specName

function BankUI:ApplyLoadout()
    local name = self.loadout
    if not addon.Loadouts:Get(name) then
        return
    end
    self:Guard(function()
        local applied, message = addon.Loadouts:Apply(name)
        if not applied then
            self:SetStatus(message, ERROR_COLOR)
        end
    end)
end

function BankUI:NewLoadout(text)
    local places = addon.Loadouts:FromTabs()
    local name, saveError = addon.Loadouts:Save(text, places.general, places.character)
    if not name then
        self:SetStatus(saveError, ERROR_COLOR)
        return
    end
    self.loadout = name
    addon.LoadoutsPage:Refresh()
    self:SetStatus("Created the loadout '" .. name .. "'.", OK_COLOR)
end

--[[ MacroBank ]]

function BankUI:ImportMacroBank()
    if not Macros.db then
        return
    end
    if type(MacroBankDB) ~= "table" then
        addon:Print("MacroBank's data isn't loaded: enable MacroBank, then /qmb import.")
        return
    end
    local macros, categories = Bank:ImportMacroBank(MacroBankDB)
    if not macros then
        addon:Print(categories)
        return
    end
    local text = "Imported " .. macros .. (macros == 1 and " macro" or " macros") .. " and " .. categories
        .. (categories == 1 and " category" or " categories") .. " from MacroBank."
    addon:Print(text)
    if self.window then
        -- Show a section that has something in it.
        if #Bank:List(self.section, "") == 0 then
            for _, section in ipairs(Bank.SECTIONS) do
                if #Bank:List(section, "") > 0 then
                    self:SetSection(section)
                    break
                end
            end
        end
        self:SetStatus(text, OK_COLOR)
    end
end

--[[ Export / import (Exchange.lua) ]]

local function showText(title, name, hint, text, onImport)
    addon.UI:ShowTextWindow(title, name, hint, text, onImport, bankWindow())
end

function BankUI:ExportMacro(id)
    local record = Bank:Get(id)
    if record then
        showText("Export", record.name, "Copy this text (Ctrl+C)",
            addon.Exchange:ExportMacros({ id }))
    end
end

function BankUI:ExportCategory(section, category)
    if #Bank:CategoryIds(section, category) == 0 then
        self:SetStatus("Nothing to export in this category.", NOTE_COLOR)
        return
    end
    local title = category or Bank.UNSORTED
    showText("Export", title, "Copy this text (Ctrl+C)", addon.Exchange:ExportCategory(section, category))
end

function BankUI:ExportLoadout(name)
    local text, exportError = addon.Exchange:ExportLoadout(name)
    if not text then
        self:SetStatus(exportError, ERROR_COLOR)
        return
    end
    showText("Export", name, "Copy this text (Ctrl+C): its macros, templates and bars", text)
end

-- forLoadout: opened for a loadout, and named so; it takes any export.
function BankUI:OpenImport(forLoadout)
    showText(forLoadout and "Import loadout" or "Import macros", nil, "Paste " .. (forLoadout and "a loadout's exported" or "exported")
        .. " text (Ctrl+V), then press Import", "", function(text)
        self:ImportText(text)
    end)
end

function BankUI:ImportText(text, without)
    local extras = not without and addon.Exchange.Extras(text)
    if extras then
        Dialog:Show("QMB_IMPORT_LOADOUT", extras.name, { text = text, extras = extras })
        return
    end
    local report, importError = addon.Exchange:Import(text, without)
    if not report then
        addon:Print("Import failed: " .. importError)
        self:SetStatus("Import failed: " .. importError, ERROR_COLOR)
        return
    end
    addon.UI:HideTextWindow()
    local summary = addon.Exchange.Summary(report)
    addon:Print(summary)
    if report.loadout and report.loadoutClass == select(2, UnitClass("player")) then
        self.loadout = report.loadout
        addon.LoadoutsPage:Refresh()
    end
    if self.window then
        if report.section and report.section ~= self.section then
            self:SetSection(report.section)
        end
        self:SetStatus(summary, #report.errors > 0 and NOTE_COLOR or OK_COLOR)
    end
    addon.Settings:Refresh()
end

--[[ /qmb ]]

SLASH_QUINTESSENCEBANK1 = "/qmb"
SlashCmdList.QUINTESSENCEBANK = function(input)
    local command, rest = (input or ""):match("^(%S*)%s*(.-)$")
    command = string.lower(command or "")
    if command == "" then
        BankUI:Toggle()
    elseif command == "blizzard" then
        addon.Takeover:OpenBlizzard()
    elseif command == "takeover" then
        addon.Takeover:Command(string.lower(rest))
    elseif command == "import" then
        BankUI:ImportMacroBank()
    elseif command == "load" then
        BankUI:LoadoutCommand(rest)
    elseif command == "keys" then
        addon.Keys:Command(rest)
    elseif command == "bars" then
        local Loadouts = addon.Loadouts
        local action = string.lower(rest or "")
        if not Macros.db then
            return
        elseif action == "save" or action == "revert" then
            local name = Bank:Character().loadout
            local _, summary
            if not Loadouts:Get(name) then
                summary = "No loadout in use."
            elseif action == "save" then
                _, summary = Loadouts:SaveCopy(name)
            else
                _, summary = Loadouts:RevertToCopy(name)
            end
            addon:Print(summary)
        else
            for _, line in ipairs(Loadouts:BarsReport()) do
                addon:Print(line)
            end
        end
    else
        addon:Print("Commands: /qmb (the Macro Bank), /qmb blizzard (Blizzard's macro window),"
            .. " /qmb takeover on | off (whether /macro opens the Macro Bank),"
            .. " /qmb import (copy MacroBank's macros into the bank),"
            .. " /qmb load <loadout> (apply a loadout; no name: list them),"
            .. " /qmb bars (what the bank sees on the action bars; save | revert: the loadout's saved copy),"
            .. " /qmb keys (key bindings: /qmb keys help).")
    end
end

-- /qmb load <name> (any case); no name: the loadouts.
function BankUI:LoadoutCommand(name)
    if not Macros.db then
        return
    end
    local Loadouts = addon.Loadouts
    name = (name or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then
        local names = Loadouts:Names()
        local current = Bank:Character().loadout
        for index, loadout in ipairs(names) do
            if loadout == current then
                names[index] = loadout .. " (current)"
            end
        end
        addon:Print(#names > 0 and ("Loadouts: " .. table.concat(names, ", ") .. ".")
            or "No loadouts yet: make one on the window's Loadouts page.")
        return
    end
    for _, loadout in ipairs(Loadouts:Names()) do
        if loadout:lower() == name:lower() then
            local _, summary = Loadouts:Apply(loadout)
            addon:Print(summary)
            return
        end
    end
    addon:Print("No loadout named '" .. name .. "'. /qmb load lists them.")
end
