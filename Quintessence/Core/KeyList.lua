local addon = WMacroCompiler
local AceGUI = LibStub("AceGUI-3.0")
local Theme = addon.Theme
local Keys = addon.Keys

--[[-----------------------------------------------------------------------------
KeyList (addon.KeyList): the window's Keys page: every key that
can apply on this character, in three lists.

  Key profile [       v] [Apply] [Save] [gear]  [x] Key bindings on (this character)
  (the keyboard: Keyboard.lua)
  [:: Quintessence   2] [ Compiler   8] [ Macros        4]
  |  +   Bind selected | Ctrl-1 Kick  x| Shift-3 Blind Focus     x
  |      click to set  |        Rogue  |         Rogue
  | F9   Rival        x|               | Ctrl-1  Kidney Arena 1  x
  |      everyone      |               |         loses to Kick
  Search [   ] [Bind mode] [Game keys] Not drawn: Ctrl-Ñ  [ ] Number pad  Keyboard [US  v]

The row at the top is the key profiles' (ProfileRow.lua).

Quintessence has the addon's actions, then every known flag and every bound
one, whether they have a key or not: one without has a hollow cap with a
plus (and no X). The others list keys only (they are made from the items
themselves). A list's heading counts its keys.

A row: the key on a cap in its list's colour, its modifiers in full
("Ctrl-T", "Shift-M4"; a list's caps are as wide as its widest key); the
name, and under it the level and what the key is doing here. A key that
doesn't run here is on a dark cap; one that another item's more specific
key replaces has a red end, and its row a red edge. The full key name and
the rest again in the row's tooltip. The search looks in the names and the
keys. The check box turns all of this character's keys off or on
(Keys:SetOn); off, every cap is dark. At the foot, the bound keys that the
keyboard above lacks (a click shows the game's among them in the panel),
whether it shows the number pad, and its layout. "Game keys" opens the
panel of the game's keys beside the window (GamePanel.lua), which the
search filters too. "Bind mode" starts the bind mode (BindMode.lua): a key
pressed over a row is set.

The rows are Keys:Entries(): every character's keys, the class's and the
class's specs'. The X removes that one key at that level (Keys:ClearAt). A
click on a row opens the key prompt for its item at its level. Adding is
done from the items themselves (a template's right-click or the source
box's keycap, a bank macro's menu or the editor's keycap).

  KeyList:Open(), :OpenGameKeys(), :Toggle(), :IsShown(), :Reload(), :SetFilter(text)
  .columns[name], name: "quintessence" | "template" | "macro":
    .rows (the row frames shown, top to bottom, each .entry; an unbound
    entry: { kind, id, name, unbound = true }), .list (every entry),
    .offset, :Scroll(delta), .count, .emptyText, .scrollbar
-------------------------------------------------------------------------------]]
local KeyList = { filter = "" }
addon.KeyList = KeyList

-- The page, from its top left.
local TOP_ROW = 8               -- the key profiles and the switch
local SEARCH_LABEL_X, SEARCH_X, SEARCH_WIDTH = 14, 61, 126
local BIND_X, BIND_WIDTH = 200, 96
local GAME_X, GAME_WIDTH, GAME_HEIGHT = 306, 102, 26
local SWITCH_X, SWITCH_WIDTH = 676, 222
local COLUMN_X, COLUMN_STEP, COLUMN_WIDTH = 13, 299, 286
local KEYBOARD_TOP = 45
local HEADING_TOP, HEADING_HEIGHT = 289, 30
local HEADING_TEXT_X, HEADING_COUNT_RIGHT = 47, 12
local LIST_TOP, LIST_HEIGHT = 325, 278
local NOTE_X, NOTE_WIDTH = 420, 164
local NOTE_TOP, NOTE_STEP = 609, 15
local NOTE_ALONE = 616          -- the one line, level with the foot's fields
local FOOT_TOP = 610
local PAD_X, PAD_WIDTH = 590, 104
local LAYOUT_X, LAYOUT_WIDTH, LAYOUT_LABEL_GAP = 777, 120, 10
local UNDRAWN_MOST = 2          -- the keys named at the foot, before "and 3 more"

-- A list, inside its box.
local LIST_PAD = 7
local ROW_STEP, ROW_HEIGHT = 44, 40
local ROWS = math.floor((LIST_HEIGHT - 2 * LIST_PAD + ROW_STEP - ROW_HEIGHT) / ROW_STEP)
local CAP_X = 6
local CAP_WIDTH, CAP_HEIGHT = 70, 30
local CAP_MAX_WIDTH = 116
local CAP_PAD = 16
local CAP_END = 9               -- a losing key's red end, clear of its letters
local TEXT_GAP = 11
local NAME_MIDDLE, NOTE_MIDDLE = 13, 28
local LINE_HEIGHT = 16
local X_SIZE = 20
local BAR = Theme.SCROLLBAR_WIDTH
local BAR_ARROW = Theme.SCROLL_ARROW_HEIGHT

local COLUMNS = {
    { name = "quintessence", text = "Quintessence", empty = "" },
    { name = "template", text = "Compiler",
        empty = "No template keys yet. Right-click a template in the list, or use the keycap in its source box." },
    { name = "macro", text = "Macros",
        empty = "No macro keys yet. Shift-right-click a bank macro, or use the keycap in its editor." },
}
local NO_MATCH = "Nothing matches the search."
local LEVEL_NOTE = "On one key the most specific wins: your spec's, then your class's, then everyone's."
local OFF_NOTE = "Key bindings are off."
local ITEM_HINTS = {
    flag = "Its key toggles the flag, as /qmc flag does.",
    BIND_SELECTED = "Its key opens the key prompt for the template or bank macro selected, on the page shown.",
    RIVAL = "Its key marks your target as the rival, or ends the rival, as /qmc rival does.",
}
local PROBLEM = { 1, 0.416, 0.361 }

KeyList.ROWS = ROWS

--[[ What a row says ]]

local function runs(entry)
    return entry.inEffect and not entry.problem and Keys:IsOn()
end

-- Another item has this key here, or the same one at a closer level.
local function loses(entry)
    return entry.winner ~= nil and Keys:IsOn()
end

local function noteText(entry)
    if entry.unbound then
        return (entry.kind == "flag" and "flag, " or "")
            .. (addon.BindMode:IsOn() and "no key: press one" or "click to set a key")
    end
    if entry.winner then
        return "loses to " .. entry.winner
    end
    local parts = {}
    if entry.kind == "flag" then
        parts[1] = "flag"
    end
    if entry.level ~= "ALL" then
        parts[#parts + 1] = Keys.LevelName(entry.level)
    elseif entry.kind ~= "flag" then
        parts[#parts + 1] = "everyone"
    end
    parts[#parts + 1] = entry.note
    return table.concat(parts, " · ")
end

--[[ Rows ]]

local function Row_OnClick(row)
    if row.entry and not addon.BindMode:IsOn() then
        KeyList:Change(row.entry)
    end
end

local function Row_OnEnter(row)
    local entry = row.entry
    if not entry then
        return
    end
    row.hovered = true
    row:Paint()
    addon.BindMode:Point(row)
    local tooltip = addon.Tooltip
    tooltip:SetOwner(row, "ANCHOR_RIGHT")
    tooltip:SetText(entry.name)
    if entry.unbound then
        tooltip:AddLine("No key.", 1, 1, 1, true)
    else
        tooltip:AddLine(Keys.KeyText(entry.key) .. ", " .. Keys.LevelName(entry.level)
            .. (entry.level == "ALL" and " (every character)" or ""), 1, 1, 1, true)
    end
    if entry.note then
        tooltip:AddLine(entry.note, nil, nil, nil, true)
    end
    local hint = ITEM_HINTS[entry.kind == "action" and entry.id or entry.kind]
    if hint then
        tooltip:AddLine(hint, nil, nil, nil, true)
    end
    tooltip:AddLine(addon.BindMode:IsOn() and addon.BindMode.HINT or entry.unbound and "Click to set one." or "Click to change it.", nil, nil, nil, true)
    tooltip:Show()
end

local function Row_OnLeave(row)
    row.hovered = nil
    addon.BindMode:Leave(row)
    if row.entry then
        row:Paint()
    end
    if addon.Tooltip:IsOwned(row) then
        addon.Tooltip:Hide()
    end
end

local function Row_Paint(row)
    local entry = row.entry
    local lost, running = loses(entry), runs(entry)
    if lost or row.hovered then
        row.plate:SetPiece(lost and "key-row-lost" or "key-row-hover")
        row.plate:Show()
    else
        row.plate:Hide()
    end
    local lit = running or lost
    row.cap.slice:SetPiece(entry.unbound and "key-none" or not lit and "key-idle"
        or "key-" .. row.column.name .. (lost and "-lost" or ""))
    row.key:SetPoint("RIGHT", row.cap, "RIGHT", lost and -(4 + CAP_END) or -4, Theme.CAP_FACE)
    row.key:SetTextColor(unpack(lit and Theme.colors.carved or Theme.colors.label))
    if entry.unbound then
        Theme.PlacePiece(row.add, row.hovered and "key-add-hover" or "key-add", row.cap)
        row.add:Show()
    else
        row.add:Hide()
    end
    row.name:SetTextColor(unpack((lit or row.hovered) and Theme.colors.text or Theme.colors.label))
    row.note:SetTextColor(unpack((lost or entry.problem) and PROBLEM or Theme.colors.faint))
end

-- A line of a row, its middle `middle` units under the row's top.
local function rowLine(row, font, middle)
    local line = row:CreateFontString(nil, "OVERLAY", font)
    line:SetPoint("TOPLEFT", row.cap, "TOPRIGHT", TEXT_GAP, -(middle - LINE_HEIGHT / 2) + (ROW_HEIGHT - CAP_HEIGHT) / 2)
    line:SetPoint("RIGHT", row, "RIGHT", -(X_SIZE + 2), 0)
    line:SetHeight(LINE_HEIGHT)
    line:SetJustifyH("LEFT")
    if line.SetWordWrap then
        line:SetWordWrap(false)
    end
    return line
end

local function createRow(column, index)
    local row = CreateFrame("Button", nil, column.frame)
    row.column = column
    row.Paint = Row_Paint
    row:SetHeight(ROW_HEIGHT)
    row:SetPoint("TOPLEFT", column.frame, "TOPLEFT", LIST_PAD, -(LIST_PAD + (index - 1) * ROW_STEP))
    row:RegisterForClicks("LeftButtonUp")
    row:SetScript("OnClick", Row_OnClick)
    row:SetScript("OnMouseDown", function(_, button) addon.BindMode:RowMouseDown(row, button) end)
    row:SetScript("OnEnter", Row_OnEnter)
    row:SetScript("OnLeave", Row_OnLeave)
    row.plate = Theme.CreateSlice(row, "BACKGROUND")
    row.plate:SetPiece("key-row-hover")

    local cap = CreateFrame("Frame", nil, row)
    cap:SetHeight(CAP_HEIGHT)
    cap:SetPoint("TOPLEFT", row, "TOPLEFT", CAP_X, -(ROW_HEIGHT - CAP_HEIGHT) / 2)
    cap.slice = Theme.CreateSlice(cap, "BACKGROUND")
    cap.slice:SetPiece("key-idle")
    row.cap = cap
    row.key = Theme.CreateCapText(cap)
    row.add = cap:CreateTexture(nil, "OVERLAY")

    row.name = rowLine(row, "QuintessenceFontHighlight", NAME_MIDDLE)
    row.note = rowLine(row, "QuintessenceFontNote", NOTE_MIDDLE)

    local remove = AceGUI:Create("WMC-Button")
    remove.frame:SetParent(row)
    remove:SetStyle("pinx")
    remove:SetText("x")
    remove:SetWidth(X_SIZE)
    remove:SetHeight(X_SIZE)
    remove.frame:ClearAllPoints()
    remove.frame:SetPoint("CENTER", row, "RIGHT", -(X_SIZE / 2 - 2), 0)
    remove:SetCallback("OnClick", function()
        if row.entry then
            KeyList:Remove(row.entry)
        end
    end)
    row.remove = remove
    return row
end

--[[ A list: its heading, its box, as many rows as fit, its scrollbar ]]

local Column = {}
Column.__index = Column

local function createColumn(page, index, spec, measure)
    local column = setmetatable({ name = spec.name, empty = spec.empty, measure = measure,
        pool = {}, rows = {}, list = {}, offset = 0 }, Column)
    local x = COLUMN_X + (index - 1) * COLUMN_STEP

    local heading = CreateFrame("Frame", nil, page)
    heading:SetPoint("TOPLEFT", page, "TOPLEFT", x, -HEADING_TOP)
    heading:SetWidth(COLUMN_WIDTH)
    heading:SetHeight(HEADING_HEIGHT)
    Theme.CreateSlice(heading, "BACKGROUND"):SetPiece("keys-" .. spec.name)
    local title = heading:CreateFontString(nil, "OVERLAY", "QuintessenceFontHeading")
    title:SetPoint("LEFT", heading, "LEFT", HEADING_TEXT_X, 0)
    title:SetTextColor(unpack(Theme.colors.ink))
    title:SetText(spec.text)
    heading:EnableMouse(true)
    heading:SetScript("OnEnter", function()
        local tooltip = addon.Tooltip
        tooltip:SetOwner(heading, "ANCHOR_RIGHT")
        tooltip:SetText(spec.text)
        tooltip:AddLine(LEVEL_NOTE, nil, nil, nil, true)
        tooltip:Show()
    end)
    heading:SetScript("OnLeave", function()
        addon.Tooltip:Hide()
    end)
    column.count = heading:CreateFontString(nil, "OVERLAY", "QuintessenceFontNormal")
    column.count:SetPoint("RIGHT", heading, "RIGHT", -HEADING_COUNT_RIGHT, 0)

    local frame = CreateFrame("Frame", nil, page)
    frame:SetPoint("TOPLEFT", page, "TOPLEFT", x, -LIST_TOP)
    frame:SetWidth(COLUMN_WIDTH)
    frame:SetHeight(LIST_HEIGHT)
    Theme.CreatePanel(frame)
    frame:EnableMouseWheel(true)
    frame:SetScript("OnMouseWheel", function(_, delta)
        if not addon.BindMode:RowWheel(delta) then
            column:Scroll(-delta)
        end
    end)
    column.frame = frame

    local empty = frame:CreateFontString(nil, "OVERLAY", "QuintessenceFontNote")
    empty:SetPoint("TOPLEFT", frame, "TOPLEFT", LIST_PAD + CAP_X, -(LIST_PAD + 6))
    empty:SetWidth(COLUMN_WIDTH - 2 * (LIST_PAD + CAP_X))
    empty:SetJustifyH("LEFT")
    column.emptyText = empty

    -- Named: UIPanelScrollBarTemplate finds its arrows by global name.
    local bar = CreateFrame("Slider", "QuintessenceKeyList" .. index .. "ScrollBar", frame, "UIPanelScrollBarTemplate")
    bar:SetScript("OnValueChanged", nil)
    bar:SetMinMaxValues(0, 0)
    bar:SetValueStep(1)
    bar:SetValue(0)
    bar:Hide()
    local up, down = Theme.ScrollBarButtons(bar)
    Theme.SkinScrollBar(bar, up, down)
    bar:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -4, -(5 + BAR_ARROW))
    bar:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -4, 5 + BAR_ARROW)
    if up then
        up:SetScript("OnClick", function() column:Scroll(-1) end)
    end
    if down then
        down:SetScript("OnClick", function() column:Scroll(1) end)
    end
    bar:SetScript("OnValueChanged", function(_, value) column:SetOffset(value) end)
    column.scrollbar, column.up, column.down = bar, up, down
    return column
end

function Column:MaxOffset()
    return math.max(0, #self.list - ROWS)
end

-- The caps' width: the widest key's, for every row (the names line up).
function Column:CapWidth()
    local widest = 0
    for _, entry in ipairs(self.list) do
        if entry.key then
            self.measure:SetText(Keys.ListText(entry.key))
            local width = (self.measure:GetStringWidth() or 0) + (loses(entry) and CAP_END or 0)
            widest = math.max(widest, width)
        end
    end
    return math.max(CAP_WIDTH, math.min(CAP_MAX_WIDTH, math.ceil(widest) + CAP_PAD))
end

-- Shows another list of entries, keeping the scroll position; `filtered`:
-- some may have been left out.
function Column:SetList(list, filtered)
    self.list = list
    self.capWidth = self:CapWidth()
    local bound = 0
    for _, entry in ipairs(list) do
        if not entry.unbound then
            bound = bound + 1
        end
    end
    self.count:SetText(bound)
    self.emptyText:SetText(#list > 0 and "" or filtered and NO_MATCH or self.empty)
    if #list > 0 then self.emptyText:Hide() else self.emptyText:Show() end
    local top = self:MaxOffset()
    self.offset = math.min(self.offset, top)
    local bar = self.scrollbar
    if top > 0 then
        Theme.SetThumbShare(bar, ROWS / #list)
        bar:SetMinMaxValues(0, top)
        bar:SetValue(self.offset)
        bar:Show()
    else
        bar:Hide()
        bar:SetMinMaxValues(0, 0)
    end
    self:Refresh()
end

-- Fills the rows from the offset down.
function Column:Refresh()
    local top = self:MaxOffset()
    self.rows = {}
    for index = 1, ROWS do
        local entry = self.list[self.offset + index]
        local row = self.pool[index]
        if entry and not row then
            row = createRow(self, index)
            self.pool[index] = row
        end
        if entry then
            row.entry = entry
            row:SetWidth(COLUMN_WIDTH - 2 * LIST_PAD - (top > 0 and BAR or 0))
            row.cap:SetWidth(self.capWidth)
            row.key:SetText(entry.key and Keys.ListText(entry.key) or "")
            -- a flag's note says what it is
            row.name:SetText(entry.kind == "flag" and entry.id or entry.name)
            row.note:SetText(noteText(entry))
            if entry.unbound then
                row.remove.frame:Hide()
            else
                row.remove.frame:Show()
            end
            row:Paint()
            row:Show()
            self.rows[index] = row
        elseif row then
            row.entry = nil
            row:Hide()
        end
    end
    if self.up then
        if self.offset > 0 then self.up:Enable() else self.up:Disable() end
    end
    if self.down then
        if self.offset < top then self.down:Enable() else self.down:Disable() end
    end
end

function Column:SetOffset(value)
    value = math.floor((tonumber(value) or 0) + 0.5)
    value = math.max(0, math.min(self:MaxOffset(), value))
    if value == self.offset then
        return
    end
    self.offset = value
    addon.Tooltip:Hide()
    addon.BindMode:Scrolled()
    self:Refresh()
    self.scrollbar:SetValue(value)
end

function Column:Scroll(delta)
    self:SetOffset(self.offset + (delta or 0))
end

--[[ The page ]]

function KeyList:BuildPage()
    if self.page then
        return self.page
    end
    local page = addon.UI:CreatePage()
    self.page = page

    addon.ProfileRow:Create(page, TOP_ROW)

    local label = page:CreateFontString(nil, "OVERLAY", "QuintessenceFontNormal")
    label:SetText("Search")
    local search = AceGUI:Create("WMC-EditBox")
    search:SetLabel("")
    search:SetSearch(true)
    search:SetWidth(SEARCH_WIDTH)
    search:SetCallback("OnTextChanged", function(_, _, value)
        self:SetFilter(value)
    end)
    search.frame:SetParent(page)
    search.frame:ClearAllPoints()
    search.frame:SetPoint("TOPLEFT", page, "TOPLEFT", SEARCH_X, -FOOT_TOP)
    search.frame:Show()
    label:SetPoint("LEFT", search.frame, "LEFT", SEARCH_LABEL_X - SEARCH_X, 0)
    self.searchBox = search

    local bindButton = AceGUI:Create("WMC-Button")
    bindButton:SetText("Bind mode")
    bindButton:SetWidth(BIND_WIDTH)
    bindButton:SetHeight(GAME_HEIGHT)
    bindButton:SetCallback("OnClick", function()
        addon.BindMode:Toggle()
    end)
    bindButton.frame:SetParent(page)
    bindButton.frame:ClearAllPoints()
    bindButton.frame:SetPoint("LEFT", search.frame, "LEFT", BIND_X - SEARCH_X, 0)
    bindButton.frame:Show()
    self.bindButton = bindButton

    local gameButton = AceGUI:Create("WMC-Button")
    gameButton:SetText("Game keys")
    gameButton:SetWidth(GAME_WIDTH)
    gameButton:SetHeight(GAME_HEIGHT)
    gameButton:SetCallback("OnClick", function()
        addon.GamePanel:Toggle()
    end)
    gameButton.frame:SetParent(page)
    gameButton.frame:ClearAllPoints()
    gameButton.frame:SetPoint("LEFT", search.frame, "LEFT", GAME_X - SEARCH_X, 0)
    gameButton.frame:Show()
    self.gameButton = gameButton

    local onBox = AceGUI:Create("WMC-CheckBox")
    onBox:SetWidth(SWITCH_WIDTH)
    onBox:SetLabel("Key bindings on (this character)")
    onBox:SetCallback("OnValueChanged", function(_, _, checked)
        Keys:SetOn(checked and true or false)
    end)
    onBox.frame:SetParent(page)
    onBox.frame:ClearAllPoints()
    onBox.frame:SetPoint("LEFT", addon.ProfileRow.dropdown.frame, "LEFT", SWITCH_X - addon.ProfileRow.LIST_X, 0)
    onBox.frame:Show()
    self.onBox = onBox

    addon.Keyboard:Create(page, COLUMN_X, KEYBOARD_TOP)

    local measure = page:CreateFontString(nil, "OVERLAY", "QuintessenceFontHighlight")
    measure:Hide()
    self.columns = {}
    for index, spec in ipairs(COLUMNS) do
        self.columns[spec.name] = createColumn(page, index, spec, measure)
    end

    local note = page:CreateFontString(nil, "OVERLAY", "QuintessenceFontNote")
    note:SetPoint("TOPLEFT", page, "TOPLEFT", NOTE_X, -NOTE_TOP)
    self.noteText = note
    local undrawn = page:CreateFontString(nil, "OVERLAY", "QuintessenceFontNote")
    undrawn:SetWidth(NOTE_WIDTH)
    undrawn:SetJustifyH("LEFT")
    if undrawn.SetWordWrap then
        undrawn:SetWordWrap(false)
    end
    self.undrawnText = undrawn
    local undrawnButton = CreateFrame("Button", nil, page)
    undrawnButton:SetAllPoints(undrawn)
    undrawnButton:SetScript("OnClick", function()
        addon.GamePanel:ShowKeys(self.undrawnGame)
    end)
    undrawnButton:SetScript("OnEnter", function(button)
        local tooltip = addon.Tooltip
        tooltip:SetOwner(button, "ANCHOR_RIGHT")
        tooltip:SetText("Bound, but not on this keyboard")
        tooltip:AddLine(self.undrawnNames, 1, 1, 1, true)
        tooltip:AddLine("Click to see what the game has on them.", nil, nil, nil, true)
        tooltip:Show()
    end)
    undrawnButton:SetScript("OnLeave", function()
        addon.Tooltip:Hide()
    end)
    self.undrawnButton = undrawnButton

    local Keyboard = addon.Keyboard
    local padBox = AceGUI:Create("WMC-CheckBox")
    padBox:SetWidth(PAD_WIDTH)
    padBox:SetLabel("Number pad")
    padBox:SetValue(Keyboard.pad)
    padBox:SetCallback("OnValueChanged", function(_, _, checked)
        Keyboard:SetPad(checked)
    end)
    padBox.frame:SetParent(page)
    padBox.frame:ClearAllPoints()
    padBox.frame:Show()
    self.padBox = padBox

    local layoutBox = AceGUI:Create("WMC-Dropdown")
    layoutBox:SetLabel("")
    layoutBox:SetWidth(LAYOUT_WIDTH)
    local names = {}
    for name, layout in pairs(Keyboard.LAYOUTS) do
        names[name] = layout.text
    end
    layoutBox:SetList(names, Keyboard.ORDER)
    layoutBox:SetValue(Keyboard:LayoutName())
    layoutBox:SetCallback("OnValueChanged", function(_, _, name)
        Keyboard:SetLayout(name)
        self:ShowUndrawn()
    end)
    layoutBox.frame:SetParent(page)
    layoutBox.frame:ClearAllPoints()
    layoutBox.frame:SetPoint("TOPLEFT", page, "TOPLEFT", LAYOUT_X, -FOOT_TOP)
    layoutBox.frame:Show()
    self.layoutBox = layoutBox
    padBox.frame:SetPoint("LEFT", layoutBox.frame, "LEFT", PAD_X - LAYOUT_X, 0)
    local layoutLabel = page:CreateFontString(nil, "OVERLAY", "QuintessenceFontNormal")
    layoutLabel:SetPoint("RIGHT", layoutBox.frame, "LEFT", -LAYOUT_LABEL_GAP, 0)
    layoutLabel:SetText("Keyboard")
    return page
end

-- Names the bound keys the keyboard has no place for.
function KeyList:ShowUndrawn()
    local keys = addon.Keyboard:Undrawn()
    local names = {}
    for index, key in ipairs(keys) do
        names[index] = Keys.ListText(key)
    end
    self.undrawnNames = table.concat(names, ", ")
    local text = table.concat(names, ", ", 1, math.min(#keys, UNDRAWN_MOST))
    if #keys > UNDRAWN_MOST then
        text = text .. " and " .. (#keys - UNDRAWN_MOST) .. " more"
    end
    self.undrawnText:SetText(text ~= "" and "Not drawn: " .. text or "")
    self.undrawnGame = {}
    for _, key in ipairs(keys) do
        if addon.Keyboard:GameCommand(key) then
            table.insert(self.undrawnGame, key)
        end
    end
    if self.undrawnGame[1] then self.undrawnButton:Show() else self.undrawnButton:Hide() end
end

function KeyList:IsShown()
    return addon.UI:IsPageShown("keys")
end

function KeyList:Open()
    addon.UI:OpenPage("keys")
end

-- With the game's keys beside it.
function KeyList:OpenGameKeys()
    addon.UI:OpenPage("keys", function() addon.GamePanel:Open() end)
end

-- Opens the page, or closes the window on it.
function KeyList:Toggle()
    addon.UI:TogglePage("keys")
end

function KeyList:PageShown()
    self:Reload()
    addon.GamePanel:PageShown()
end

function KeyList:PageHidden()
    addon.Tooltip:Hide()
    addon.BindMode:Stop()
    addon.GamePanel:PageHidden()
end

function KeyList:WindowClosed()
    addon.BindMode:Stop()
    if addon.UI.page == "keys" then
        addon.GamePanel:PageHidden()
    end
end

-- The three lists' entries: each kind's keys, and in Quintessence's every
-- action, then each known or bound flag; one with no key here as one
-- unbound entry.
local function buildLists()
    local lists = { quintessence = {}, template = {}, macro = {} }
    local byItem = {}
    for _, entry in ipairs(Keys:Entries()) do
        if lists[entry.kind] then
            table.insert(lists[entry.kind], entry)
        else
            local item = entry.kind .. ":" .. entry.id
            byItem[item] = byItem[item] or {}
            table.insert(byItem[item], entry)
        end
    end
    local own = lists.quintessence
    local function add(kind, id)
        for _, entry in ipairs(byItem[kind .. ":" .. id] or { { kind = kind, id = id, unbound = true,
            name = kind == "flag" and Keys.FlagItemName(id) or Keys.ActionName(id) } }) do
            own[#own + 1] = entry
        end
    end
    for _, id in ipairs(Keys.ACTIONS) do
        add("action", id)
    end
    local flags, seen = {}, {}
    local function know(name)
        if name and not seen[name] then
            seen[name] = true
            flags[#flags + 1] = name
        end
    end
    for _, flag in ipairs(addon:KnownFlags()) do
        know(flag.name)
    end
    for item in pairs(byItem) do
        know(item:match("^flag:(.+)$"))
    end
    table.sort(flags)
    for _, name in ipairs(flags) do
        add("flag", name)
    end
    return lists
end

local function matches(entry, filter)
    if entry.name:lower():find(filter, 1, true) then
        return true
    end
    return entry.key ~= nil and (Keys.ListText(entry.key):lower():find(filter, 1, true)
        or Keys.KeyText(entry.key):lower():find(filter, 1, true)) ~= nil
end

-- Reads the keys again, keeping the scroll positions.
function KeyList:Reload()
    if not self.page then
        return
    end
    local lists = buildLists()
    addon.BindMode:KeepRows(lists)
    local filter = self.filter
    for name, column in pairs(self.columns) do
        local list = lists[name]
        if filter ~= "" then
            local kept = {}
            for _, entry in ipairs(list) do
                if matches(entry, filter) then
                    kept[#kept + 1] = entry
                end
            end
            list = kept
        end
        column:SetList(list, filter ~= "")
    end
    local on = Keys:IsOn()
    self.onBox:SetValue(on)
    self.noteText:SetText(on and "" or OFF_NOTE)
    self.undrawnText:ClearAllPoints()
    self.undrawnText:SetPoint("TOPLEFT", self.page, "TOPLEFT", NOTE_X, -(on and NOTE_ALONE or NOTE_TOP + NOTE_STEP))
    addon.ProfileRow:Refresh()
    addon.Keyboard:Refresh()
    addon.GamePanel:Reload()
    self:ShowUndrawn()
end

function KeyList:SetFilter(text)
    self.filter = (text or ""):lower():match("^%s*(.-)%s*$")
    self:Reload()
end

function KeyList:Remove(entry)
    if PlaySound then
        PlaySound("igMainMenuOptionCheckBoxOff")
    end
    addon.Tooltip:Hide()
    Keys:ClearAt(entry.level, entry.key)
    self:Reload()
end

-- The key prompt for a row's item, at its level; what it sets shows on the
-- page under it (Keys reloads the lists).
function KeyList:Change(entry)
    addon.BindMode:Stop()
    addon.KeyPrompt:Open(entry.kind, entry.id, entry.name, addon.UI.window.frame, { level = entry.level })
end
