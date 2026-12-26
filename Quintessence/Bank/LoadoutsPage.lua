local addon = WMacroCompiler
local AceGUI = LibStub("AceGUI-3.0")
local Theme = addon.Theme
local Settings = addon.Settings
local Macros = addon.Macros
local Bank = addon.Bank
local Loadouts = addon.Loadouts
local BankUI = addon.BankUI

--[[-----------------------------------------------------------------------------
LoadoutsPage (addon.LoadoutsPage): the window's Loadouts page: the class's
loadouts (Loadouts.lua) in the column, the chosen one beside them.

  ROGUE ------------ | [sign  Arena 3v3                      [Apply] ]
  [Arena 3v3  in use]| Macros
  [Subtlety         ]| General tab    Rogue / Arena  x        [Add...]
   Raid              | Character tab  ...                     [Add...]
   Combat            | Action bars    (while Loadouts:BarsOn)
                     | Subtlety       saved 24 Dec  [Copy from...] [Save] [Revert]
                     | Combat         no saved copy
                     | Gear
                     | Subtlety       PvP Sub  x              [Add...]
                     | Keys
                     | Key profile    [Rogue PvP    v] (whether it is in use)
                     | When it is used
                     | By talents     Subtlety  x      [Spec...] [Talent...]
                     | Otherwise      [ ] On login  [ ] Primary  [ ] Secondary
                     | (a line for what happened)
  [New] [Import]     | [Rename] [Export]                     [Delete]

Apply is gold for a loadout that isn't in use, dark for the one that is:
applying it again puts its macros and bars back. Save and Revert stand on
the row of the talent group in use, the only one whose bars are on screen;
so does Copy from..., when there are others' bars to put in their place.
The sections scroll when they are longer than their room, and so does the
column.

The loadout chosen is BankUI.loadout: this character's in use until another
is picked.

  LoadoutsPage:Open(), :IsShown(), :Refresh(), :SetStatus(text, color)
  LoadoutsPage:AskKeys(name)  the question before an applied loadout sets its
                              key profile, over whatever is on screen
  Fields: page, list, listRows (the column's: .name, .use, .state), title,
  applyButton, newButton, importButton, renameButton, exportButton,
  deleteButton, status, keysDropdown, useBoxes, scroll, rows (the sections' pooled rows:
  { text, button }), headings, labels, notes, buttons (pooled too).
-------------------------------------------------------------------------------]]
local LoadoutsPage = { listRows = {}, rows = {}, buttons = {}, headings = {}, labels = {}, notes = {}, useBoxes = {} }
addon.LoadoutsPage = LoadoutsPage

-- The page, from its top left.
local COLUMN_WIDTH, COLUMN_X, COLUMN_INNER = 258, 13, 232
local HEADING_TOP, LIST_TOP, LIST_BOTTOM = 6, 29, 596
local FOOT_TOP = 606
local NEW_WIDTH, IMPORT_WIDTH = 88, 136
local LEFT, WIDTH = 270, Settings.WIDTH
local BAND_TOP, BAND_HEIGHT = 10, Settings.BAND_HEIGHT
local APPLY_WIDTH, APPLY_INSET = 94, 8
local SCROLL_TOP, SCROLL_BOTTOM = 54, 578
local STATUS_TOP, STATUS_HEIGHT = 584, 16

-- A loadout in the column: its name over when it is used.
local ITEM_HEIGHT, ITEM_STEP, ITEM_TEXT_X = 44, 48, 13
local ITEM_NAME_Y, ITEM_USE_Y, ITEM_LINE = 13, 30, 16 -- the lines' middles

-- The sections. The scroll area reaches a little further on both sides, for
-- the shadows of what stands at its edges.
local SCROLL_REACH, SCROLL_WIDTH, BAR_SPACE = 8, 636, 24
local HEADING_STEP = 28                     -- from a heading to its first row
local ROW_H, GROUP_GAP, SECTION_GAP = Settings.ROW_HEIGHT, 4, 10
local FIELD_X = 104
local KEYS_WIDTH = 236
local USE_WIDTH = 160                       -- a box of when it is used, with its words
local BUTTON_W, BUTTON_STEP = 88, 94
local NOTE_LINE = 14
local X_SIZE = Theme.PieceSize("pin-x")
local X_GAP = 4

local DIM_COLOR = Theme.DIM_CODE
local IN_USE = "|cff80ff80in use|r"
local ERROR_COLOR = "|cffff4040"

local NO_KEYS = "" -- the list's value for none; no profile's name

local USES = { { "login", "On login" }, { "primary", "Primary talents" }, { "secondary", "Secondary talents" } }
local USE_WORDS = { login = "on login", primary = "primary talents", secondary = "secondary talents" }

--[[ The page ]]

function LoadoutsPage:IsShown()
    return addon.UI:IsPageShown("loadouts")
end

function LoadoutsPage:Open()
    addon.UI:OpenPage("loadouts")
end

local function chosen()
    return BankUI.loadout
end

-- Nil before PLAYER_LOGIN. The Macros page is made with it: it holds the
-- unsaved edits an apply asks about.
function LoadoutsPage:BuildPage()
    if self.page or not (Macros.db and BankUI:BuildPage()) then
        return self.page
    end
    local page = addon.UI:CreatePage()
    self.page = page
    self:BuildColumn(page)

    local band = Settings.CreateBand(page, LEFT, BAND_TOP)
    band:SetSign("loadouts")
    self.title = band.title
    self.title:SetWidth(WIDTH - Settings.BAND_TITLE_X - APPLY_WIDTH - 2 * APPLY_INSET)
    self.title:SetHeight(20) -- one line; a longer one is cut
    self.title:SetJustifyH("LEFT")
    self.applyButton = Settings.Put(Settings.Button(band, "Apply", APPLY_WIDTH, function()
        BankUI:ApplyLoadout()
    end), band, WIDTH - APPLY_WIDTH - APPLY_INSET, (BAND_HEIGHT - ROW_H) / 2)

    local scroll = AceGUI:Create("WMC-ScrollFrame")
    scroll:SetLayout("WMC-Loadout")
    scroll:SetBarSpace(BAR_SPACE)
    scroll:SetLeftReach(SCROLL_REACH)
    scroll:SetWidth(SCROLL_WIDTH)
    scroll:SetHeight(SCROLL_BOTTOM - SCROLL_TOP)
    self.scroll = Settings.Put(scroll, page, LEFT, SCROLL_TOP)
    self.content = scroll.content
    for _, use in ipairs(USES) do
        self.useBoxes[use[1]] = Settings.Check(self.content, use[2], USE_WIDTH, function(checked)
            Loadouts:SetUse(use[1], checked and chosen() or nil)
        end)
    end

    local keys = AceGUI:Create("WMC-Dropdown")
    keys:SetLabel("")
    keys:SetWidth(KEYS_WIDTH)
    keys.frame:SetParent(self.content)
    keys:SetCallback("OnValueChanged", function(_, _, value)
        Loadouts:SetKeys(chosen(), value ~= NO_KEYS and value or nil)
    end)
    self.keysDropdown = keys

    local status = page:CreateFontString(nil, "OVERLAY", "QuintessenceFontHighlight")
    status:SetPoint("TOPLEFT", page, "TOPLEFT", LEFT, -STATUS_TOP)
    status:SetWidth(WIDTH)
    status:SetHeight(STATUS_HEIGHT) -- one line; a longer one is cut
    status:SetJustifyH("LEFT")
    self.status = status

    local function foot(text, x, onClick)
        return Settings.Put(Settings.Button(page, text, BUTTON_W, onClick), page, LEFT + x, FOOT_TOP)
    end
    local function ask(dialog)
        return function()
            addon.Dialog:Show(dialog, chosen(), { name = chosen() })
        end
    end
    self.renameButton = foot("Rename", 0, ask("QMB_RENAME_LOADOUT"))
    self.exportButton = foot("Export", BUTTON_STEP, function() BankUI:ExportLoadout(chosen()) end)
    self.deleteButton = foot("Delete", WIDTH - BUTTON_W, function() self:AskDelete(chosen()) end)
    self.deleteButton:SetStyle("red")
    return page
end

function LoadoutsPage:PageShown()
    self:SetStatus("")
    self:Refresh()
end

function LoadoutsPage:PageHidden()
    addon.Tooltip:Hide()
end

function LoadoutsPage:WindowClosed()
    self:PageHidden()
end

-- (color: a code; nil: none)
function LoadoutsPage:SetStatus(text, color)
    if self.status then
        self.status:SetText(text and text ~= "" and (color or "") .. text .. (color and "|r" or "") or "")
    end
end

--[[ The column ]]

function LoadoutsPage:BuildColumn(page)
    Theme.CreateColumn(page, COLUMN_WIDTH)
    local heading = Theme.CreateHeading(page, true, true)
    heading:SetPoint("TOPLEFT", page, "TOPLEFT", COLUMN_X, -HEADING_TOP)
    heading:SetWidth(COLUMN_INNER)
    heading:SetText(Bank.SectionName(select(2, UnitClass("player"))))

    local list = AceGUI:Create("WMC-ScrollFrame")
    list:SetLayout("WMC-LoadoutList")
    list:SetLeftReach(SCROLL_REACH)
    list:SetWidth(COLUMN_INNER)
    list:SetHeight(LIST_BOTTOM - LIST_TOP)
    self.list = Settings.Put(list, page, COLUMN_X, LIST_TOP)

    self.newButton = Settings.Put(Settings.Button(page, "New", NEW_WIDTH, function()
        addon.Dialog:Show("QMB_NEW_LOADOUT")
    end), page, COLUMN_X, FOOT_TOP)
    self.importButton = Settings.Put(Settings.Button(page, "Import", IMPORT_WIDTH, function()
        BankUI:OpenImport(true)
    end), page, COLUMN_X + COLUMN_INNER - IMPORT_WIDTH, FOOT_TOP)
end

local function Item_Paint(item)
    local on = item.loadout == chosen()
    if on or item.hovered then
        item.plate:SetPiece(on and "header" or "key-row-hover")
        item.plate:Show()
    else
        item.plate:Hide()
    end
    item.use:SetTextColor(unpack(on and Theme.colors.text or Theme.colors.label))
end

local function createItem(self)
    local item = CreateFrame("Button", nil, self.list.content)
    item:SetHeight(ITEM_HEIGHT)
    item.plate = Theme.CreateSlice(item, "BACKGROUND")
    local function line(font, y)
        local text = item:CreateFontString(nil, "OVERLAY", font)
        text:SetPoint("LEFT", item, "TOPLEFT", ITEM_TEXT_X, -y)
        text:SetHeight(ITEM_LINE) -- one line; a longer one is cut
        text:SetJustifyH("LEFT")
        return text
    end
    item.name = line("QuintessenceFontHighlight", ITEM_NAME_Y)
    item.use = line("QuintessenceFontNormal", ITEM_USE_Y)
    item.state = item:CreateFontString(nil, "OVERLAY", "QuintessenceFontNote")
    item.state:SetPoint("RIGHT", item, "TOPRIGHT", -ITEM_TEXT_X, -ITEM_HEIGHT / 2)
    item:SetScript("OnEnter", function()
        item.hovered = true
        Item_Paint(item)
    end)
    item:SetScript("OnLeave", function()
        item.hovered = false
        Item_Paint(item)
    end)
    item:SetScript("OnClick", function()
        if PlaySound then
            PlaySound("igMainMenuOption")
        end
        self:Choose(item.loadout)
    end)
    return item
end

-- When this character uses it: "Subtlety or Combat with Shadow Dance, on
-- login".
local function useLine(name)
    local trees, talents, parts = {}, {}, {}
    local seen = {}
    for _, use in ipairs(Loadouts:UsesOf(name)) do
        if type(use) == "string" then
            parts[#parts + 1] = USE_WORDS[use]
        else
            if use.tree and not seen[use.tree] then
                seen[use.tree] = true
                trees[#trees + 1] = BankUI.SpecName(use.tree)
            end
            talents[#talents + 1] = use.talent
        end
    end
    local rules = table.concat(trees, " or ")
    if #talents > 0 then
        rules = rules .. (rules ~= "" and " " or "") .. "with " .. table.concat(talents, " and ")
    end
    if rules ~= "" then
        table.insert(parts, 1, rules)
    end
    return #parts > 0 and table.concat(parts, ", ") or "by hand only"
end

function LoadoutsPage:LayList()
    local names = Loadouts:Names()
    local current = Bank:Character().loadout
    local width = COLUMN_INNER - (self.list.scrollBarShown and self.list.barSpace or 0)
    for index, name in ipairs(names) do
        local item = self.listRows[index]
        if not item then
            item = createItem(self)
            self.listRows[index] = item
        end
        item.loadout = name
        item:ClearAllPoints()
        item:SetPoint("TOPLEFT", self.list.content, "TOPLEFT", 0, -(index - 1) * ITEM_STEP)
        item:SetWidth(width)
        item.state:SetText(name == current and IN_USE or "")
        local room = width - 2 * ITEM_TEXT_X
        if name == current then
            room = room - math.ceil(item.state:GetStringWidth() or 0) - ITEM_TEXT_X
        end
        item.name:SetWidth(room)
        item.name:SetText(name)
        item.use:SetWidth(room)
        item.use:SetText(useLine(name))
        Item_Paint(item)
        item:Show()
    end
    for index = #names + 1, #self.listRows do
        self.listRows[index]:Hide()
    end
    self.list:LayoutFinished(nil, math.max(1, #names * ITEM_STEP))
end

function LoadoutsPage:Choose(name)
    if name == chosen() then
        return
    end
    BankUI.loadout = name
    addon.Menu:Close()
    self:SetStatus("")
    self.scroll.scrollbar:SetValue(0)
    self.scroll:SetScroll(0)
    self:Refresh()
end

-- The list, then the chosen loadout: with none, or one that is gone, the one
-- in use, else the first.
function LoadoutsPage:Refresh()
    if not self:IsShown() then
        return
    end
    if not Loadouts:Get(chosen()) then
        local current = Bank:Character().loadout
        BankUI.loadout = Loadouts:Get(current) and current or Loadouts:Names()[1]
    end
    local name = chosen()
    local loadout = Loadouts:Get(name)
    self:LayList()
    self.title:SetText(loadout and name or DIM_COLOR .. "No loadouts yet|r")
    self.applyButton:SetStyle(loadout and name ~= Bank:Character().loadout and "gold" or "onband")
    for _, widget in ipairs({ self.applyButton, self.renameButton, self.exportButton, self.deleteButton }) do
        widget:SetDisabled(not loadout)
    end
    if loadout then self.applyButton.frame:Show() else self.applyButton.frame:Hide() end
    self:Lay()
end

--[[ The sections' parts ]]

-- Pooled pieces, handed out in order by each refresh.
local function pooled(self, kind, create)
    local count = self.used[kind] + 1
    self.used[kind] = count
    local piece = self[kind][count]
    if not piece then
        piece = create()
        self[kind][count] = piece
    end
    return piece
end

local function place(region, self, x, y)
    region:ClearAllPoints()
    region:SetPoint("TOPLEFT", self.content, "TOPLEFT", x, -y)
    region:Show()
end

-- Returns where its first row goes.
local function heading(self, text, y)
    local piece = pooled(self, "headings", function() return Theme.CreateHeading(self.content, true) end)
    place(piece, self, 0, y)
    piece:SetWidth(self.width)
    piece:SetText(text)
    return y + HEADING_STEP
end

local function label(self, text, y)
    local piece = pooled(self, "labels", function() return Settings.Label(self.content, "", 0, 0) end)
    place(piece, self, 0, y - Theme.LabelY(piece, ROW_H))
    piece:SetText(text)
end

-- Returns where the next thing goes.
local function note(self, text, y, x)
    local piece = pooled(self, "notes", function() return Settings.Note(self.content, "", 0, 0) end)
    place(piece, self, x, y)
    piece:SetWidth(self.width - x)
    piece:SetText(text)
    local height = piece:GetStringHeight()
    return y + math.max(NOTE_LINE, type(height) == "number" and math.ceil(height) or 0) + 2
end

local function Remove_OnEnter(frame)
    if frame.tip then
        addon.Tooltip:SetOwner(frame, "ANCHOR_RIGHT")
        addon.Tooltip:SetText(frame.tip)
        addon.Tooltip:Show()
    end
end

local function Remove_OnLeave()
    addon.Tooltip:Hide()
end

-- A line of text; with onClick, the X that removes it stands after it, its
-- tooltip `tip`. `buttons`: how many the row has at its end. Returns the
-- next row's place.
local function row(self, text, y, buttons, tip, onClick)
    local entry = pooled(self, "rows", function()
        local line = self.content:CreateFontString(nil, "OVERLAY", "QuintessenceFontHighlight")
        line:SetJustifyH("LEFT")
        local remove = Settings.Button(self.content, "x", X_SIZE)
        remove:SetStyle("pinx")
        remove:SetHeight(X_SIZE)
        remove.frame:HookScript("OnEnter", Remove_OnEnter)
        remove.frame:HookScript("OnLeave", Remove_OnLeave)
        return { text = line, button = remove }
    end)
    local line = entry.text
    line:ClearAllPoints()
    line:SetPoint("LEFT", self.content, "TOPLEFT", FIELD_X, -(y + ROW_H / 2))
    line:SetWidth(0) -- measured as it is
    line:SetText(text)
    local room = self.width - FIELD_X - buttons * BUTTON_STEP - (onClick and X_GAP + X_SIZE or 0)
    local width = math.min(room, math.ceil(line:GetStringWidth() or 0) + 1)
    line:SetWidth(width)
    line:SetHeight(16) -- one line: a longer one is cut
    line:Show()
    if onClick then
        entry.button.frame.tip = tip
        entry.button:SetCallback("OnClick", onClick)
        place(entry.button.frame, self, FIELD_X + width + X_GAP, y + (ROW_H - X_SIZE) / 2)
    else
        entry.button.frame:Hide()
    end
    return y + ROW_H
end

-- A button at the row's end, the `fromRight`th from there. onClick(its
-- frame).
local function button(self, text, y, fromRight, onClick)
    local widget = pooled(self, "buttons", function() return Settings.Button(self.content, "", BUTTON_W) end)
    widget:SetText(text)
    widget:SetWidth(BUTTON_W)
    widget:SetDisabled(false)
    widget:SetCallback("OnClick", function() onClick(widget.frame) end)
    place(widget.frame, self, self.width - BUTTON_W - (fromRight - 1) * BUTTON_STEP, y)
    return widget
end

--[[ The sections ]]

-- As wide as the scrollbar leaves them: laid again when the bar comes or
-- goes (the scroll frame's layout).
function LoadoutsPage:Lay()
    self.width = self.scroll.scrollBarShown and SCROLL_WIDTH - BAR_SPACE or WIDTH
    self.used = { headings = 0, labels = 0, notes = 0, rows = 0, buttons = 0 }
    local name = chosen()
    local loadout = Loadouts:Get(name)
    local y
    if loadout then
        y = self:LayMacros(5, name, loadout)
        if Loadouts:BarsOn() then
            y = self:LayBars(y + SECTION_GAP, name)
        end
        y = self:LayGear(y + SECTION_GAP, name)
        y = self:LayKeys(y + SECTION_GAP, name)
        y = self:LayUse(y + SECTION_GAP, name)
    else
        self.keysDropdown.frame:Hide()
        for _, box in pairs(self.useBoxes) do
            box.frame:Hide()
        end
        y = note(self, "New: a loadout of the categories the tabs were last loaded from.", 8, 0)
    end
    for kind, count in pairs(self.used) do
        for index = count + 1, #self[kind] do
            local piece = self[kind][index]
            if kind == "rows" then
                piece.text:Hide()
                piece.button.frame:Hide()
            else
                (piece.frame or piece):Hide()
            end
        end
    end
    self.scroll:LayoutFinished(nil, y)
end

AceGUI:RegisterLayout("WMC-Loadout", function()
    if LoadoutsPage.used then
        LoadoutsPage:Lay()
    end
end)

AceGUI:RegisterLayout("WMC-LoadoutList", function()
    if LoadoutsPage.used then
        LoadoutsPage:LayList()
    end
end)

function LoadoutsPage:LayMacros(y, name, loadout)
    y = heading(self, "Macros", y)
    for index, tab in ipairs(Macros.TABS) do
        y = index > 1 and y + GROUP_GAP or y
        label(self, Macros.TAB_NAMES[tab] .. " tab", y)
        button(self, "Add...", y, 1, function(anchor) self:AddCategory(tab, anchor) end)
        local places = loadout[tab] or {}
        if #places == 0 then
            y = row(self, DIM_COLOR .. "left as it is|r", y, 1)
        end
        for at, where in ipairs(places) do
            y = row(self, BankUI.PlaceName(where), y, 1, "Remove from this loadout", function()
                Loadouts:RemovePlace(name, tab, at)
            end)
        end
    end
    return y
end

-- A category for `tab` of the loadout: a section, its categories beside it.
function LoadoutsPage:AddCategory(tab, anchor)
    local name = chosen()
    local items = {}
    for _, section in ipairs(Bank.SECTIONS) do
        items[#items + 1] = { text = BankUI.SectionLabel(section), items = function()
            return BankUI.CategoryItems(section, function(category)
                local added, addError = Loadouts:AddPlace(name, tab, { section = section, category = category })
                if not added then
                    BankUI:SetStatus(addError, ERROR_COLOR)
                end
            end)
        end }
    end
    addon.Menu:Open(items, anchor)
end

local function activeGroup()
    return GetActiveTalentGroup and GetActiveTalentGroup() or 1
end

local function groupSpec(group)
    return addon.State.PlayerSpecOfGroup(group)
end

-- A talent group by its spec; by its number too when both have the same, or
-- it has no points.
local function groupName(group)
    local spec = groupSpec(group)
    if not spec then
        return "Talents " .. group
    end
    local name = BankUI.SpecName(spec)
    return groupSpec(3 - group) == spec and GetNumTalentGroups and GetNumTalentGroups() > 1
        and name .. " " .. group or name
end

-- The specs a loadout's rules name: { [spec] = true }; nil: no rule names
-- one, it may be used in any.
local function ruleSpecs(name)
    local specs
    for _, rule in ipairs(Loadouts:Rules()) do
        if rule.loadout == name and rule.tree then
            specs = specs or {}
            specs[rule.tree] = true
        end
    end
    return specs
end

-- This character's saved copy of the loadout's bars, per talent group;
-- saved and reverted for the group in use, while the loadout is. A group of
-- a spec the loadout isn't for has a row only with a copy, or while the
-- loadout is used in it all the same.
function LoadoutsPage:LayBars(y, name)
    y = heading(self, "Action bars", y)
    local can = Loadouts:CanCopy(name)
    local active = activeGroup()
    local groups = GetNumTalentGroups and GetNumTalentGroups() or 1
    local hasSources = #Loadouts:BarSources(name) > 0
    local inUse, specs, shown = name == Bank:Character().loadout, ruleSpecs(name), false
    for group = 1, 2 do
        local copy = Loadouts:Copy(name, group)
        if copy or (group == active and inUse)
            or (group <= groups and (not specs or specs[groupSpec(group) or ""])) then
            shown = true
            label(self, groupName(group), y)
            if group == active then
                button(self, "Save", y, 2, function()
                    local _, summary = Loadouts:SaveCopy(name)
                    addon:Print(summary)
                end):SetDisabled(not can)
                button(self, "Revert", y, 1, function() self:AskRevert(name) end):SetDisabled(not (can and copy))
                if hasSources then
                    button(self, "Copy from...", y, 3, function(anchor) self:PickBars(name, anchor) end)
                        :SetDisabled(not can)
                end
            end
            local text = DIM_COLOR .. "no saved copy|r"
            if copy then
                local count = Loadouts.CopyCount(copy)
                text = "saved " .. Loadouts.SavedWhen(copy) .. DIM_COLOR .. "  " .. count
                    .. (count == 1 and " button|r" or " buttons|r")
            end
            y = row(self, text, y, group == active and (hasSources and 3 or 2) or 0)
        end
    end
    if not shown then
        return row(self, DIM_COLOR .. "neither of your talents is for this loadout|r", y, 0)
    end
    return can and y or note(self, "Apply it to save or revert its bars.", y, FIELD_X)
end

-- What a set of bars is for, among its owner's: the spec, else the talent
-- group's number; both when two are of one spec.
local function setName(set, sets)
    if not set.spec then
        return "Talents " .. set.group
    end
    local same = 0
    for _, other in ipairs(sets) do
        same = same + (other.spec == set.spec and 1 or 0)
    end
    return BankUI.SpecName(set.spec) .. (same > 1 and " " .. set.group or "")
end

-- Whose bars to put in place of these: the characters, their sets beside.
function LoadoutsPage:PickBars(name, anchor)
    local items = {}
    for _, source in ipairs(Loadouts:BarSources(name)) do
        local who = source.own and "This character" or source.imported and "Imported bars" or source.name
        local about = (source.level and "  " .. source.level or "") .. (source.realm and "  " .. source.realm or "")
        items[#items + 1] = { text = who .. (about ~= "" and DIM_COLOR .. about .. "|r" or ""), items = function()
            local list = {}
            for _, set in ipairs(source.sets) do
                local text = setName(set, source.sets)
                local when = set.saved and "saved " .. Loadouts.SavedWhen(set) or not source.imported and "as last played"
                list[#list + 1] = { text = text .. (when and DIM_COLOR .. "  " .. when .. "|r" or ""), func = function()
                    self:AskCopy(name, set, (source.own and "your " or source.imported and "the imported "
                        or source.name .. "'s ") .. text .. " bars")
                end }
            end
            return list
        end }
    end
    addon.Menu:Open(items, anchor)
end

function LoadoutsPage:AskCopy(name, set, whose)
    local copy, count = Loadouts:Copy(name), Loadouts.CopyCount(set)
    addon.Dialog:Show("QMB_COPY_BARS", "Replace your " .. groupName(activeGroup()) .. " bars with " .. whose .. " ("
        .. count .. (count == 1 and " button" or " buttons") .. ")? " .. (copy
            and "Revert brings back those saved on " .. Loadouts.SavedWhen(copy) .. "; what has changed since is lost."
            or "Yours have no saved copy: Save them first if you may want them back."), { name = name, set = set })
end

function LoadoutsPage:AskRevert(name)
    local copy = Loadouts:Copy(name)
    if copy then
        addon.Dialog:Show("QMB_REVERT_BARS", "Put the bars of " .. groupName(activeGroup()) .. " back as saved on "
            .. Loadouts.SavedWhen(copy) .. "? What has changed since is lost.", { name = name })
    end
end

function LoadoutsPage:AskDelete(name)
    local text = "Delete loadout '" .. name .. "'? Its categories and macros stay in the bank."
    local count, bars, gear = Loadouts:KeptFor(name)
    if count > 0 then
        text = text .. " The " .. (bars and gear and "action bars and gear sets" or bars and "action bars" or "gear sets")
            .. " " .. (count == 1 and "1 character keeps" or count .. " characters keep") .. " for it are deleted too."
    end
    addon.Dialog:Show("QMB_DELETE_LOADOUT", text, { name = name })
end

local function classSpecs()
    local _, class = UnitClass("player")
    return addon.State.CLASS_SPECS[class] or {}
end

-- A menu of the class's three specs, the current one marked: a click is
-- onPick(spec), or itemsFor(spec) is the list beside each.
function LoadoutsPage:SpecMenu(anchor, onPick, itemsFor)
    local current = groupSpec(activeGroup())
    local items = {}
    for _, spec in ipairs(classSpecs()) do
        items[#items + 1] = { text = BankUI.SpecName(spec) .. (spec == current and DIM_COLOR .. "  (now)|r" or ""),
            func = onPick and function() onPick(spec) end,
            items = itemsFor and function() return itemsFor(spec) end }
    end
    addon.Menu:Open(items, anchor)
end

-- This character's equipment sets for the loadout, per spec: the first one
-- put on with the loadout in use is learned; set (a spec, then its set) or
-- cleared here. The specs the loadout is for always have a row (with no spec
-- rule, those the character has points in), and so has the one it is used in.
function LoadoutsPage:LayGear(y, name)
    y = heading(self, "Gear", y)
    local sets = Loadouts:GearSets()
    if #sets > 0 then
        button(self, "Add...", y, 1, function(anchor) self:PickGear(name, sets, anchor) end)
    end
    local specs, seen = {}, {} -- its own first, in the bars' order
    local function add(spec)
        if spec and not seen[spec] then
            seen[spec] = true
            specs[#specs + 1] = spec
        end
    end
    local ruled = ruleSpecs(name)
    for group = 1, GetNumTalentGroups and GetNumTalentGroups() or 1 do
        local spec = groupSpec(group)
        if not ruled or ruled[spec or ""] or (group == activeGroup() and name == Bank:Character().loadout) then
            add(spec)
        end
    end
    for _, spec in ipairs(classSpecs()) do
        if ruled and ruled[spec] then
            add(spec)
        end
    end
    local own = #specs
    for _, spec in ipairs(classSpecs()) do
        add(spec)
    end
    local any, rows = false, 0
    for index, spec in ipairs(specs) do
        local set = Loadouts:Gear(name, spec)
        if set or index <= own then
            rows = rows + 1
            any = any or set ~= nil
            label(self, BankUI.SpecName(spec), y)
            if set then
                y = row(self, set, y, 1, "Don't change gear in this spec", function()
                    Loadouts:SetGear(name, spec, nil)
                end)
            else
                y = row(self, DIM_COLOR .. "left as it is|r", y, 1)
            end
        end
    end
    if rows == 0 then
        y = row(self, DIM_COLOR .. "left as it is|r", y, 1)
    end
    if #sets == 0 then
        return note(self, "No equipment sets: make them in the character window.", y, FIELD_X)
    end
    return any and y or note(self, "Or put a set on with this loadout in use: its spec keeps it.", y, FIELD_X)
end

-- A spec, the sets for it beside.
function LoadoutsPage:PickGear(name, sets, anchor)
    self:SpecMenu(anchor, nil, function(spec)
        local choices = {}
        for _, set in ipairs(sets) do
            choices[#choices + 1] = { text = set, func = function()
                Loadouts:SetGear(name, spec, set)
            end }
        end
        return choices
    end)
end

-- The key profile it sets. What stands beside it: nothing is set until the
-- loadout is applied, nor on a character that chose to keep its keys.
function LoadoutsPage:LayKeys(y, name)
    local KeyProfiles = addon.KeyProfiles
    y = heading(self, "Keys", y)
    label(self, "Key profile", y)
    local names, profile = KeyProfiles:Names(), Loadouts:Keys(name)
    local texts, order = { [NO_KEYS] = "Leave the keys as they are" }, { NO_KEYS }
    for index, other in ipairs(names) do
        texts[other], order[index + 1] = other, other
    end
    local dropdown = self.keysDropdown
    dropdown:SetList(texts, order)
    dropdown:SetValue(profile or NO_KEYS)
    if profile and not texts[profile] then
        dropdown:SetText(DIM_COLOR .. profile .. " (gone)|r")
    end
    dropdown:SetDisabled(#names == 0 and not profile)
    place(dropdown.frame, self, FIELD_X, y)
    local text
    if #names == 0 then
        text = "None yet: Save on the Keys page makes one."
    elseif profile and name == Bank:Character().loadout and KeyProfiles:InUse() ~= profile then
        text = "Not the keys you have now: Apply sets them."
    end
    if text then
        note(self, text, y + 6, FIELD_X + KEYS_WIDTH + 12)
    end
    return y + ROW_H
end

addon.Dialog:Register("QMB_LOADOUT_KEYS", {
    title = "The loadout's keys",
    text = "%s",
    buttons = {
        { text = "Set the keys", action = function(_, data)
            if Loadouts:Keys(data.name) ~= data.profile or Bank:Character().loadout ~= data.name then
                return -- (another loadout came meanwhile)
            end
            addon.BindMode:Stop()
            local set, why = addon.KeyProfiles:Apply(data.profile)
            addon:Print(set and "Keys: " .. data.profile .. "." or why)
        end },
        { text = "Leave them", cancel = true },
    },
    default = 2,
    onCancel = function()
        addon:Print("Your keys stay as they are. Apply on the Loadouts page asks again.")
    end,
})

function LoadoutsPage:AskKeys(name)
    local profile = Loadouts:Keys(name)
    addon.Dialog:Show("QMB_LOADOUT_KEYS", "Loadout '" .. name .. "' sets the key profile '" .. profile .. "'. "
        .. table.concat(addon.ProfileRow.Warnings(), " "), { name = name, profile = profile })
end

local function ruleName(rule)
    local parts = {}
    if rule.tree then
        parts[1] = BankUI.SpecName(rule.tree)
    end
    if rule.talent then
        parts[#parts + 1] = "Talent: " .. rule.talent
    end
    return table.concat(parts, ", ")
end

-- In the order Loadouts:Choose goes by: the talent rules, then the boxes.
function LoadoutsPage:LayUse(y, name)
    y = heading(self, "When it is used", y)
    label(self, "By talents", y)
    -- Any of the class's three specs, not only the current one: a hybrid's
    -- loadout set up without respeccing first.
    button(self, "Spec...", y, 2, function(anchor)
        self:SpecMenu(anchor, function(spec) Loadouts:AddRule({ tree = spec, loadout = name }) end)
    end)
    button(self, "Talent...", y, 1, function()
        addon.Dialog:Show("QMB_LOADOUT_TALENT", name, { name = name })
    end)
    local any = false
    for index, rule in ipairs(Loadouts:Rules()) do
        if rule.loadout == name then
            any = true
            y = row(self, ruleName(rule), y, 2, "Remove this rule", function()
                Loadouts:RemoveRule(index)
            end)
        end
    end
    if not any then
        y = row(self, DIM_COLOR .. "not chosen by talents|r", y, 2)
    end
    local rivals = Loadouts:Rivals(name)
    if #rivals > 0 then
        y = note(self, table.concat(rivals, ", ") .. (#rivals == 1 and " fits" or " fit")
            .. " your talents too: the one applied here last is used.", y + 2, FIELD_X)
    end
    y = y + GROUP_GAP
    label(self, "Otherwise", y)
    local character = Bank:Character()
    for index, use in ipairs(USES) do
        local box = self.useBoxes[use[1]]
        box:SetValue(character[use[1]] == name)
        place(box.frame, self, FIELD_X + (index - 1) * math.floor((self.width - FIELD_X) / 3), y)
    end
    return note(self, "Talents count for every " .. (UnitClass("player") or "character"):lower()
        .. ", the boxes for this character only.", y + ROW_H + 2, FIELD_X) + GROUP_GAP
end
