local addon = WMacroCompiler
local AceGUI = LibStub("AceGUI-3.0")
local Theme = addon.Theme
local Keys = addon.Keys

--[[-----------------------------------------------------------------------------
GamePanel (addon.GamePanel): the game's keys (GameKeys.lua), in a panel at
the window's right edge while the Keys page is shown: the keys in use, or the
key profile's being looked at, whose name is then in the title. Only the
bind mode (BindMode.lua) changes them.

  Game keys ---------------- x
  [ ] Show commands with no key
  > Movement --------------- 6
  v Action Bar ------------- 9
    [ 1 ]  Action Button 1
           Sinister Strike
    [ F ]  Action Button 3
           covered by Blind
  > ElvUI Bar 6 ------------ 4

A group folds, by a click on its heading, which counts its keys; all are
folded at first. A row: a command's first key on a cap, blue-grey, dark where
Quintessence has the key; the name; and under it who covers it, what is on
the button now, and its other keys. The page's search filters the rows, and
unfolds the groups that have some. A group with no keys is left out, as are
the commands with none, unless the box is ticked.

It is as tall as the window and a child of the page: it moves, hides and
comes back with them. If it would run off the screen the window slides left,
as for the guide; one of the two is beside the window at a time. With no room
even so, it lies over the window's right side.

  GamePanel:Open(), :Close(), :Toggle(), :IsOpen()
  GamePanel:ShowKeys(keys)   opens it at those keys' rows, marked
  GamePanel:Reload()         after the keys were read (Keyboard.gameGroups)
  .items (every heading and row, top to bottom), .offset, .shown (the frames
  on screen, each .item), .unboundBox, :Scroll(delta)
-------------------------------------------------------------------------------]]
local GamePanel = { open = false, unbound = false, unfolded = {}, marked = {}, items = {}, shown = {}, offset = 0 }
addon.GamePanel = GamePanel

-- In the window's units.
local WIDTH = 316
local CLOSE_SIZE, CLOSE_MIDDLE, CLOSE_RIGHT = 20, 20, 24
local BOX_TOP, BOX_WIDTH = 42, 270
local LIST_X, LIST_TOP, LIST_BOTTOM = 16, 78, 16
local LIST_WIDTH = WIDTH - 2 * LIST_X
local LIST_HEIGHT = Theme.FrameData("main").height - LIST_TOP - LIST_BOTTOM
local LIST_PAD = 5
local HEADING_HEIGHT, ROW_HEIGHT = 28, 42
local ARROW_MIDDLE, HEADING_TEXT_X, HEADING_RIGHT, COUNT_WIDTH = 12, 28, 10, 26
local CAP_X, CAP_WIDTH, CAP_MOST, CAP_HEIGHT, CAP_PAD = 8, 56, 100, 30, 16
local TEXT_GAP, NAME_MIDDLE, NOTE_MIDDLE, LINE_HEIGHT = 11, 14, 29, 16
local BAR, BAR_ARROW = Theme.SCROLLBAR_WIDTH, Theme.SCROLL_ARROW_HEIGHT

-- What changes what is on the buttons.
local BAR_EVENTS = { "ACTIONBAR_SLOT_CHANGED", "ACTIONBAR_PAGE_CHANGED", "UPDATE_BONUS_ACTIONBAR", "UPDATE_MACROS" }

--[[ What a row says ]]

-- What of Quintessence's has a key here, by name; nil: nothing.
local function coverOf(key)
    local own = key and addon.Keyboard.own[key]
    return own and own.entry.name
end

local function noteText(row)
    local parts = {}
    local cover = coverOf(row.keys[1])
    parts[1] = cover and "covered by " .. cover or addon.GameKeys.Content(row)
    for index = 2, #row.keys do
        parts[#parts + 1] = "also " .. Keys.ListText(row.keys[index])
    end
    return table.concat(parts, " · ")
end

local function matches(row, group, filter)
    local function has(text)
        return text ~= nil and text:lower():find(filter, 1, true) ~= nil
    end
    if has(row.name) or has(group.name) or has(addon.GameKeys.Content(row)) then
        return true
    end
    for _, key in ipairs(row.keys) do
        if has(Keys.ListText(key)) or has(Keys.KeyText(key)) then
            return true
        end
    end
    return false
end

--[[ The list's lines: headings and rows ]]

local function Line_OnEnter(line)
    line.hovered = true
    line:Paint()
    local row = line.item.row
    if not row then
        return
    end
    addon.BindMode:Point(line)
    local tooltip = addon.Tooltip
    tooltip:SetOwner(line, "ANCHOR_RIGHT")
    tooltip:SetText(line.item.group.name .. ": " .. row.name)
    if #row.keys == 0 then
        tooltip:AddLine("No key.", 1, 1, 1, true)
    end
    for _, key in ipairs(row.keys) do
        local cover = coverOf(key)
        tooltip:AddLine(Keys.KeyText(key) .. (cover and ", covered by " .. cover or ""), 1, 1, 1, true)
    end
    local content = addon.GameKeys.Content(row)
    if content then
        tooltip:AddLine("On the button now: " .. content, nil, nil, nil, true)
    end
    if addon.BindMode:IsOn() then
        tooltip:AddLine(addon.BindMode.HINT, nil, nil, nil, true)
    end
    tooltip:Show()
end

local function Line_OnLeave(line)
    line.hovered = nil
    addon.BindMode:Leave(line)
    if line.item then
        line:Paint()
    end
    if addon.Tooltip:IsOwned(line) then
        addon.Tooltip:Hide()
    end
end

local function createLine(list, height)
    local line = CreateFrame("Button", nil, list)
    line:SetHeight(height)
    line:SetScript("OnEnter", Line_OnEnter)
    line:SetScript("OnLeave", Line_OnLeave)
    return line
end

local function Heading_Paint(line)
    line.name:SetTextColor(unpack(line.hovered and Theme.colors.ink or Theme.colors.heading))
end

local function Heading_OnClick(line)
    GamePanel:Fold(line.item.group)
end

local function createHeading(list)
    local line = createLine(list, HEADING_HEIGHT)
    line.Paint = Heading_Paint
    line:RegisterForClicks("LeftButtonUp")
    line:SetScript("OnClick", Heading_OnClick)
    line.arrow = line:CreateTexture(nil, "ARTWORK")
    line.name = line:CreateFontString(nil, "OVERLAY", "QuintessenceFontNormal")
    line.name:SetPoint("LEFT", line, "LEFT", HEADING_TEXT_X, 0)
    line.count = line:CreateFontString(nil, "OVERLAY", "QuintessenceFontNormal")
    line.count:SetPoint("RIGHT", line, "RIGHT", -HEADING_RIGHT, 0)
    line.count:SetTextColor(unpack(Theme.colors.count))
    line.rule = Theme.CreateRule(line)
    line.rule:SetPoint("LEFT", line.name, "RIGHT", HEADING_RIGHT, 0)
    line.rule:SetPoint("RIGHT", line, "RIGHT", -(HEADING_RIGHT + COUNT_WIDTH), 0)
    return line
end

local function Row_Paint(line)
    local row = line.item.row
    local marked = false
    for _, key in ipairs(row.keys) do
        marked = marked or GamePanel.marked[key] ~= nil
    end
    if marked or line.hovered then line.plate:Show() else line.plate:Hide() end
    local covered = coverOf(row.keys[1]) ~= nil
    line.cap.slice:SetPiece(not row.keys[1] and "key-none" or covered and "key-idle" or "key-game")
    line.name:SetTextColor(unpack((covered or not row.keys[1]) and Theme.colors.label or Theme.colors.text))
    line.note:SetTextColor(unpack(covered and Theme.colors.done or Theme.colors.faint))
end

local function createRow(list)
    local line = createLine(list, ROW_HEIGHT)
    line.Paint = Row_Paint
    line:SetScript("OnMouseDown", function(_, button) addon.BindMode:RowMouseDown(line, button) end)
    line.plate = Theme.CreateSlice(line, "BACKGROUND")
    line.plate:SetPiece("key-row-hover")
    local cap = CreateFrame("Frame", nil, line)
    cap:SetHeight(CAP_HEIGHT)
    cap:SetPoint("LEFT", line, "LEFT", CAP_X, 0)
    cap.slice = Theme.CreateSlice(cap, "BACKGROUND")
    line.cap = cap
    line.key = Theme.CreateCapText(cap)
    line.key:SetTextColor(unpack(Theme.colors.label))
    for _, part in ipairs({ { "name", "QuintessenceFontHighlight" }, { "note", "QuintessenceFontNote" } }) do
        local text = line:CreateFontString(nil, "OVERLAY", part[2])
        text:SetHeight(LINE_HEIGHT)
        text:SetJustifyH("LEFT")
        if text.SetWordWrap then
            text:SetWordWrap(false)
        end
        line[part[1]] = text
    end
    return line
end

local function placeText(line, text, middle)
    text:ClearAllPoints()
    text:SetPoint("TOPLEFT", line.cap, "TOPRIGHT", TEXT_GAP, (ROW_HEIGHT - CAP_HEIGHT) / 2 - (middle - LINE_HEIGHT / 2))
    text:SetPoint("RIGHT", line, "RIGHT", -4, 0)
end

local function showHeading(line, item, open)
    Theme.PlacePiece(line.arrow, open and "arrow-down" or "arrow-right", line, "LEFT", 0, 0)
    line.arrow:ClearAllPoints()
    line.arrow:SetPoint("CENTER", line, "LEFT", ARROW_MIDDLE, 0)
    line.name:SetText(item.group.name)
    line.count:SetText(item.count)
end

local function showRow(line, item, capWidth)
    local row = item.row
    line.cap:SetWidth(capWidth)
    line.key:SetText(row.keys[1] and Keys.ListText(row.keys[1]) or "")
    local note = noteText(row)
    line.name:SetText(row.name)
    line.note:SetText(note)
    placeText(line, line.name, note ~= "" and NAME_MIDDLE or ROW_HEIGHT / 2)
    placeText(line, line.note, NOTE_MIDDLE)
end

--[[ The panel ]]

function GamePanel:Build()
    if self.frame then
        return self.frame
    end
    local page = addon.KeyList:BuildPage()
    local frame = CreateFrame("Frame", nil, page)
    frame:Hide()
    frame:SetWidth(WIDTH)
    frame:SetHeight(Theme.FrameData("main").height)
    frame:EnableMouse(true)
    Theme.CreatePopupPage(frame)
    self.title = Theme.CreatePopupTitle(frame, CLOSE_SIZE)
    self.title:SetText("Game keys")
    self.frame = frame

    local close = AceGUI:Create("WMC-Button")
    close:SetStyle("pinx")
    close:SetText("x")
    close:SetWidth(CLOSE_SIZE)
    close:SetHeight(CLOSE_SIZE)
    close.frame:SetParent(frame)
    close.frame:ClearAllPoints()
    close.frame:SetPoint("CENTER", frame, "TOPRIGHT", -CLOSE_RIGHT, -CLOSE_MIDDLE)
    close.frame:Show()
    close:SetCallback("OnClick", function() self:Close() end)
    self.closeButton = close

    local box = AceGUI:Create("WMC-CheckBox")
    box:SetWidth(BOX_WIDTH)
    box:SetLabel("Show commands with no key")
    box:SetValue(self.unbound)
    box:SetCallback("OnValueChanged", function(_, _, checked)
        self.unbound = checked and true or false
        self:Reload()
    end)
    box.frame:SetParent(frame)
    box.frame:ClearAllPoints()
    box.frame:SetPoint("TOPLEFT", frame, "TOPLEFT", LIST_X, -BOX_TOP)
    box.frame:Show()
    self.unboundBox = box

    local list = CreateFrame("Frame", nil, frame)
    list:SetPoint("TOPLEFT", frame, "TOPLEFT", LIST_X, -LIST_TOP)
    list:SetWidth(LIST_WIDTH)
    list:SetHeight(LIST_HEIGHT)
    Theme.CreatePanel(list)
    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(_, delta)
        if not addon.BindMode:RowWheel(delta) then
            self:Scroll(-delta)
        end
    end)
    self.list = list
    self.headingPool, self.rowPool = {}, {}
    self.measure = list:CreateFontString(nil, "OVERLAY", "QuintessenceFontHighlight")
    self.measure:Hide()
    self.emptyText = list:CreateFontString(nil, "OVERLAY", "QuintessenceFontNote")
    self.emptyText:SetPoint("TOPLEFT", list, "TOPLEFT", LIST_PAD + CAP_X, -(LIST_PAD + 6))

    -- Named: UIPanelScrollBarTemplate finds its arrows by global name.
    local bar = CreateFrame("Slider", "QuintessenceGameKeysScrollBar", list, "UIPanelScrollBarTemplate")
    bar:SetScript("OnValueChanged", nil)
    bar:SetMinMaxValues(0, 0)
    bar:SetValueStep(1)
    bar:SetValue(0)
    bar:Hide()
    local up, down = Theme.ScrollBarButtons(bar)
    Theme.SkinScrollBar(bar, up, down)
    bar:SetPoint("TOPRIGHT", list, "TOPRIGHT", -4, -(5 + BAR_ARROW))
    bar:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", -4, 5 + BAR_ARROW)
    if up then
        up:SetScript("OnClick", function() self:Scroll(-1) end)
    end
    if down then
        down:SetScript("OnClick", function() self:Scroll(1) end)
    end
    bar:SetScript("OnValueChanged", function(_, value) self:SetOffset(value) end)
    self.scrollbar, self.up, self.down = bar, up, down

    -- The buttons change many at a time (a stance, a talent swap): the rows
    -- are written once, on the next frame.
    for _, event in ipairs(BAR_EVENTS) do
        frame:RegisterEvent(event)
    end
    frame:SetScript("OnEvent", function()
        self.stale = true
    end)
    frame:SetScript("OnUpdate", function()
        if self.stale then
            self:Reload()
        end
    end)
    return frame
end

--[[ The list ]]

function GamePanel:IsUnfolded(group)
    return addon.KeyList.filter ~= "" or self.unfolded[group.id] == true
end

-- The headings and rows to show, and the widest cap's width.
function GamePanel:BuildItems()
    local filter = addon.KeyList.filter
    local items, widest = {}, 0
    for _, group in ipairs(addon.Keyboard.gameGroups or {}) do
        local rows, count = {}, 0
        for _, row in ipairs(group.rows) do
            if (row.keys[1] or self.unbound or addon.BindMode:Keeps(row.command)) and (filter == "" or matches(row, group, filter)) then
                rows[#rows + 1] = row
                count = count + #row.keys
            end
        end
        if #rows > 0 then
            items[#items + 1] = { group = group, count = count }
            for _, row in ipairs(self:IsUnfolded(group) and rows or {}) do
                items[#items + 1] = { group = group, row = row }
                if row.keys[1] then
                    self.measure:SetText(Keys.ListText(row.keys[1]))
                    widest = math.max(widest, self.measure:GetStringWidth() or 0)
                end
            end
        end
    end
    self.items = items
    self.capWidth = math.max(CAP_WIDTH, math.min(CAP_MOST, math.ceil(widest) + CAP_PAD))
end

local function heightOf(item)
    return item.row and ROW_HEIGHT or HEADING_HEIGHT
end

-- The first line's place when the last one is at the box's foot.
function GamePanel:MaxOffset()
    local room = LIST_HEIGHT - 2 * LIST_PAD
    for index = #self.items, 1, -1 do
        room = room - heightOf(self.items[index])
        if room < 0 then
            return index
        end
    end
    return 0
end

-- Fills the box from the offset down.
function GamePanel:Refresh()
    local top = self:MaxOffset()
    local used = { [self.headingPool] = 0, [self.rowPool] = 0 }
    local y, width = LIST_PAD, LIST_WIDTH - 2 * LIST_PAD - (top > 0 and BAR or 0)
    self.shown = {}
    for index = self.offset + 1, #self.items do
        local item = self.items[index]
        if y + heightOf(item) > LIST_HEIGHT - LIST_PAD then
            break
        end
        local pool = item.row and self.rowPool or self.headingPool
        used[pool] = used[pool] + 1
        local line = pool[used[pool]]
        if not line then
            line = (item.row and createRow or createHeading)(self.list)
            pool[used[pool]] = line
        end
        line.item = item
        line:ClearAllPoints()
        line:SetPoint("TOPLEFT", self.list, "TOPLEFT", LIST_PAD, -y)
        line:SetWidth(width)
        if item.row then
            showRow(line, item, self.capWidth)
        else
            showHeading(line, item, self:IsUnfolded(item.group))
        end
        line:Paint()
        line:Show()
        self.shown[#self.shown + 1] = line
        y = y + heightOf(item)
    end
    for pool, count in pairs(used) do
        for index = count + 1, #pool do
            pool[index].item = nil
            pool[index]:Hide()
        end
    end
    if self.up then
        if self.offset > 0 then self.up:Enable() else self.up:Disable() end
    end
    if self.down then
        if self.offset < top then self.down:Enable() else self.down:Disable() end
    end
end

-- Reads the lists again, keeping the scroll position.
function GamePanel:Reload()
    if not (self.open and self.frame) then
        return
    end
    self.stale = nil
    self.title:SetText(addon.KeyProfiles:Viewed() and "Game keys: " .. addon.ProfileRow.NameOf(addon.KeyProfiles.chosen)
        or "Game keys")
    self:BuildItems()
    self.emptyText:SetText(#self.items > 0 and "" or addon.KeyList.filter ~= "" and "Nothing matches the search."
        or "The game has no keys.")
    local top = self:MaxOffset()
    self.offset = math.min(self.offset, top)
    local bar = self.scrollbar
    if top > 0 then
        Theme.SetThumbShare(bar, 1 - top / #self.items)
        bar:SetMinMaxValues(0, top)
        bar:SetValue(self.offset)
        bar:Show()
    else
        bar:Hide()
        bar:SetMinMaxValues(0, 0)
    end
    self:Refresh()
end

function GamePanel:SetOffset(value)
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

function GamePanel:Scroll(delta)
    self:SetOffset(self.offset + (delta or 0))
end

-- Folds a group, or unfolds it. A search has them all unfolded.
function GamePanel:Fold(group)
    if addon.KeyList.filter ~= "" then
        return
    end
    self.unfolded[group.id] = not self.unfolded[group.id] or nil
    self:Reload()
end

--[[ Placement ]]

function GamePanel:Place()
    local main = addon.UI.window.frame
    local Guide = addon.Guide
    local width = main:GetWidth() or 0
    local offset = width + Guide.MainOverhang() + Guide.DOCK_GAP
    local room = Theme.RoomFor(main)
    local left = main:GetLeft() or 0
    if left + offset + WIDTH > room then
        left = math.max(0, room - offset - WIDTH)
        Guide:SlideMain(left)
        offset = math.min(offset, room - left - WIDTH)
    end
    self.frame:ClearAllPoints()
    self.frame:SetPoint("TOPLEFT", main, "TOPRIGHT", offset - width, 0)
end

-- The window was dragged: the pair may need to slide again.
function GamePanel:MainMoved()
    if self:IsShown() then
        addon.Guide.slid = false
        self:Place()
    end
end

--[[ Open and closed ]]

function GamePanel:IsOpen()
    return self.open
end

function GamePanel:IsShown()
    return self.open and addon.KeyList:IsShown()
end

function GamePanel:PageShown()
    if not self.open then
        return
    end
    if addon.Guide:BesideShown() then
        self:Close()
        return
    end
    self:Build()
    self:Reload()
    self.frame:Show()
    self:Place()
end

-- The page or the window went: the window goes back where it was.
function GamePanel:PageHidden()
    if self.open and not addon.Guide:BesideShown() then
        addon.Guide:RestoreMain()
    end
end

function GamePanel:Open()
    if self.open then
        return
    end
    addon.Guide:Hide()
    self.open = true
    self.marked = {}
    self:PageShown()
end

function GamePanel:Close()
    if not self.open then
        return
    end
    addon.Tooltip:Hide()
    self:PageHidden()
    self.open = false
    if self.frame then
        self.frame:Hide()
    end
end

function GamePanel:Toggle()
    if self.open then
        self:Close()
    else
        self:Open()
    end
end

function GamePanel:ShowKeys(keys)
    self:Open()
    self.marked = {}
    for _, key in ipairs(keys) do
        self.marked[key] = true
    end
    if addon.KeyList.filter ~= "" then
        addon.KeyList.searchBox:SetText("")
        addon.KeyList:SetFilter("")
    end
    for _, group in ipairs(addon.Keyboard.gameGroups) do
        for _, key in ipairs(addon.GameKeys:Keys({ group })) do
            if self.marked[key] then
                self.unfolded[group.id] = true
            end
        end
    end
    self:Reload()
    for index, item in ipairs(self.items) do
        for _, key in ipairs(item.row and item.row.keys or {}) do
            if self.marked[key] then
                -- its group's heading above it, when that is next to it
                self:SetOffset(self.items[index - 1].row and index - 1 or index - 2)
                return
            end
        end
    end
end
