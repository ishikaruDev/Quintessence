local addon = WMacroCompiler
local AceGUI = LibStub("AceGUI-3.0")
local Theme = addon.Theme
local Keys = addon.Keys

--[[-----------------------------------------------------------------------------
Keyboard (addon.Keyboard): the keyboard drawn over the Keys page's lists
(KeyList.lua): each key's cap in the colour of what it runs, and beside it
the mouse's keys, the modifier shown and what the colours mean.

  [Esc] [F1][F2]...                        |  Mouse
  [`][1][2]...            [Backspace]      |  [M3][M4][M5][WU][WD]
  [Tab ][Q][W]...                          |  Show keys with
  ...                                      |  [Any][Alone][Shift][Ctrl][Alt]
                                           |  Whose they are ...

A key is the list colour of the item it runs here; with a red end when
another item wants it too; blue-grey when the game has it; dark when it is
free. "Alone", "Shift", "Ctrl" and "Alt" show the keys with exactly that;
"Any" a key's most telling combination (one two items want, else one of
Quintessence's, else the game's). Two modifiers together show in "Any" and
in the tooltip, which lists every combination a key has. A click on one of
Quintessence's opens its key prompt (KeyList:Change), on one of the game's
the panel of its keys, there (GamePanel.lua).

The client doesn't say which layout the keyboard has: it is chosen on the
page and saved for the account (settings.keyboard), first guessed from the
client's language. Nor which buttons a mouse has: those past the 5th show
once they have a key's work or are pressed over the keyboard.

  Keyboard:Create(page, x, y), :Refresh()
  Keyboard:LayoutName(), :SetLayout(name), Keyboard.ORDER, .LAYOUTS
  Keyboard:SetPad(shown)     the number pad and the keys above the arrows
                             in place of the letters
  Keyboard:SetShown(name)    "any" | "alone" | "shift" | "ctrl" | "alt"
  Keyboard:KeyNames()        -> every key there is a place for, by name
  Keyboard:Undrawn()         -> the bound keys neither part has
  Keyboard.own, .gameGroups  whose the keys are, as last read: ours, key ->
                             { entry, losers }; the game's (GameKeys:Read)
  Keyboard:GameCommand(key)  what the game has on it: now, or in the key
                             profile being looked at (KeyProfiles:Viewed)
  Keyboard.keys              the key frames on screen: .spec, .shown
-------------------------------------------------------------------------------]]
local Keyboard = { mode = "alone", pad = false, extraButtons = {} }
addon.Keyboard = Keyboard

-- In the page's units, from the keyboard's top left.
local WIDTH, HEIGHT = 884, 232
local KEYS_X, KEYS_Y = 14, 10
local UNIT, ROW = 38, 36
local CAP_GAP, CAP_HEIGHT = 3, 34
local TALL_NOTCH = 10          -- how much narrower a tall key's lower row is, at its left
local LINE_X, LINE_TOP, LINE_HEIGHT = 590, 12, 208
local SIDE_X, SIDE_WIDTH = 608, 264
local MOUSE_HEADING, MOUSE_TOP = 22, 34
local MODE_HEADING, MODE_TOP = 90, 102
local MODE_WIDTH, MODE_HEIGHT, MODE_STEP = 49, 24, 53
local MARK_HEADING, MARK_TOP, MARK_STEP = 148, 170, 24
local MARK_COLUMN, MARK_TEXT_X = 130, 32
local HEADING_LINE = 16
local LOST_END = 4              -- a losing key's letters, clear of its red end
local TALL_LOST_END = 6
local MOUSE_MOST = 8            -- the mouse's keys that fit in their row
local FAINT = 0.45              -- a key the client has no name for

Keyboard.WIDTH, Keyboard.HEIGHT = WIDTH, HEIGHT

local MODES = {
    { name = "any", text = "Any" },
    { name = "alone", text = "Alone", modifiers = { "" } },
    { name = "shift", text = "Shift", modifiers = { "SHIFT-" } },
    { name = "ctrl", text = "Ctrl", modifiers = { "CTRL-" } },
    { name = "alt", text = "Alt", modifiers = { "ALT-" } },
}
local MARKS = {
    { "quintessence", "Quintessence" }, { "template", "Compiler" },
    { "macro", "Macros" }, { "game", "The game" },
    { "lost", "Two want it" }, { "idle", "Free" },
}
-- The colour of what a key runs, by its item's kind.
local OWNERS = { action = "quintessence", flag = "quintessence", template = "template", macro = "macro" }

--[[ Layouts

A row is a list of keys from the left: the client's name for one, drawn as
it is, or { the client's name, wide = in keys (1), text = what is on it,
also = another name it may have, tall = it goes on into the row under it }. { gap = n } leaves room. A key with no
client's name is drawn for its place: Shift, Ctrl and Alt, which only go with
another, and with `dead` one that types an accent on the next letter. ]]

local function letters(row, text)
    for letter in text:gmatch("%S+") do
        row[#row + 1] = letter
    end
end

local function row(...)
    local result = {}
    for index = 1, select("#", ...) do
        local part = select(index, ...)
        if type(part) == "string" then
            letters(result, part)
        else
            result[#result + 1] = part
        end
    end
    return result
end

local FUNCTION_ROW = row({ "ESCAPE", text = "Esc" }, { gap = 1 }, "F1 F2 F3 F4", { gap = 0.5 }, "F5 F6 F7 F8",
    { gap = 0.5 }, "F9 F10 F11 F12")
local BOTTOM_ROW = row({ text = "Ctrl", wide = 1.5 }, { text = "Alt", wide = 1.5 },
    { "SPACE", text = "Space", wide = 8 }, { "LEFT", arrow = "←" }, { "UP", arrow = "↑" }, { "DOWN", arrow = "↓" },
    { "RIGHT", arrow = "→" })
local BACKSPACE = { "BACKSPACE", text = "Backspace", wide = 2 }
local TAB = { "TAB", text = "Tab", wide = 1.5 }
local CAPS = { "CAPSLOCK", text = "Caps", wide = 1.75 }

Keyboard.LAYOUTS = {
    us = {
        text = "US",
        rows = {
            FUNCTION_ROW,
            row("` 1 2 3 4 5 6 7 8 9 0 - =", BACKSPACE),
            row(TAB, "Q W E R T Y U I O P [ ]", { "\\", wide = 1.5 }),
            row(CAPS, "A S D F G H J K L ; '", { "ENTER", text = "Enter", wide = 2.25 }),
            row({ text = "Shift", wide = 2.25 }, "Z X C V B N M , . /", { text = "Shift", wide = 2.75 }),
            BOTTOM_ROW,
        },
    },
    es = {
        text = "Spanish",
        rows = {
            FUNCTION_ROW,
            row({ "º", also = "ª" }, "1 2 3 4 5 6 7 8 9 0 '", { "¡", also = "¿" }, BACKSPACE),
            row(TAB, "Q W E R T Y U I O P", { text = "`", dead = true }, "+",
                { "ENTER", text = "Enter", wide = 1.5, tall = true }),
            row(CAPS, "A S D F G H J K L", { "Ñ", also = "ñ" }, { text = "´", dead = true }, { "Ç", also = "ç" }),
            row({ text = "Shift", wide = 1.25 }, "< Z X C V B N M , . -", { text = "Shift", wide = 2.75 }),
            BOTTOM_ROW,
        },
    },
}
Keyboard.ORDER = { "us", "es" }
local GUESSES = { esES = "es", esMX = "es" }

-- The same on every layout.
local PAD_ROWS = {
    row({ "PRINTSCREEN", text = "Prt" }, { "SCROLLLOCK", text = "Scr" }, { "PAUSE", text = "Pau" }),
    row({ "INSERT", text = "Ins" }, { "HOME", text = "Hm" }, { "PAGEUP", text = "PU" }, { gap = 1 },
        { "NUMLOCK", text = "Num" }, { "NUMPADDIVIDE", text = "/" }, { "NUMPADMULTIPLY", text = "*" },
        { "NUMPADMINUS", text = "-" }),
    row({ "DELETE", text = "Del" }, { "END", text = "End" }, { "PAGEDOWN", text = "PD" }, { gap = 1 },
        { "NUMPAD7", text = "7" }, { "NUMPAD8", text = "8" }, { "NUMPAD9", text = "9" },
        { "NUMPADPLUS", text = "+" }),
    row({ gap = 4 }, { "NUMPAD4", text = "4" }, { "NUMPAD5", text = "5" }, { "NUMPAD6", text = "6" }),
    row({ gap = 4 }, { "NUMPAD1", text = "1" }, { "NUMPAD2", text = "2" }, { "NUMPAD3", text = "3" }),
    row({ gap = 4 }, { "NUMPAD0", text = "0", wide = 2 }, { "NUMPADDECIMAL", text = "." }),
}

local function settings()
    return addon.db and addon.db.settings
end

function Keyboard:LayoutName()
    local saved = settings() and settings().keyboard
    if self.LAYOUTS[saved] then
        return saved
    end
    return GUESSES[GetLocale and GetLocale() or ""] or "us"
end

-- A key's names on this layout: the client's, and the other one it may have.
local function namesOf(spec)
    if type(spec) == "string" then
        return { spec }
    end
    return { spec[1], spec.also }
end

--[[ What a key does ]]

-- "ALT-CTRL-F" -> "F", as bound with whatever modifiers.
local function withoutModifiers(key)
    local base = key
    for _, modifier in ipairs({ "ALT-", "CTRL-", "SHIFT-" }) do
        if #base > #modifier and base:sub(1, #modifier) == modifier then
            base = base:sub(#modifier + 1)
        end
    end
    return base
end

-- Quintessence's keys at work here: key -> { entry, losers (the entries that
-- want it too) }.
local function readOwn()
    local own = {}
    if not Keys:IsOn() then
        return own
    end
    local entries = Keys:Entries()
    for _, entry in ipairs(entries) do
        if entry.inEffect and not entry.problem then
            own[entry.key] = { entry = entry, losers = {} }
        end
    end
    for _, entry in ipairs(entries) do
        if entry.winner and own[entry.key] then
            table.insert(own[entry.key].losers, entry)
        end
    end
    return own
end

function Keyboard:GameCommand(key)
    if self.viewed then
        return self.viewed[key]
    end
    return Keys.GameCommand(key)
end

-- What a key with a modifier does: { key, piece, own | game }, or nil: free.
function Keyboard:Use(names, modifier)
    for _, name in ipairs(names) do
        local key = modifier .. name
        local own = self.own[key]
        if own then
            return { key = key, own = own, piece = OWNERS[own.entry.kind] .. (#own.losers > 0 and "-lost" or "") }
        end
        local game = self:GameCommand(key)
        if game then
            return { key = key, game = Keys.CommandText(game), piece = "game" }
        end
    end
    return nil
end

-- What the cap shows: with several combinations, the most telling one.
local function rank(use)
    return use.game and 1 or #use.own.losers > 0 and 3 or 2
end

function Keyboard:Shown(names)
    local best
    for _, mode in ipairs(MODES) do
        if mode.name == self.mode then
            for _, modifier in ipairs(mode.modifiers or Keys.COMBINATIONS) do
                local use = self:Use(names, modifier)
                if use and (not best or rank(use) > rank(best)) then
                    best = use
                end
            end
        end
    end
    return best
end

-- The bound keys that neither the letters nor the number pad have:
-- Quintessence's, then the game's, as they are listed.
function Keyboard:Undrawn()
    -- The mouse's first two are the game's to click with.
    local drawn = { BUTTON1 = true, BUTTON2 = true }
    local function mark(rows)
        for _, specs in ipairs(rows) do
            for _, spec in ipairs(specs) do
                for _, name in ipairs(namesOf(spec)) do
                    drawn[name] = true
                end
            end
        end
    end
    mark(self.LAYOUTS[self:LayoutName()].rows)
    mark(PAD_ROWS)
    for _, spec in ipairs(self:MouseSpecs()) do
        drawn[spec[1]] = true
    end
    local list, seen = {}, {}
    local function add(key)
        if not seen[key] and not drawn[withoutModifiers(key)] then
            seen[key] = true
            list[#list + 1] = key
        end
    end
    local function addSorted(keys)
        table.sort(keys)
        for _, key in ipairs(keys) do
            add(key)
        end
    end
    local own = {}
    for key in pairs(self.own) do
        own[#own + 1] = key
    end
    addSorted(own)
    addSorted(addon.GameKeys:Keys(self.gameGroups))
    return list
end

-- The names of every key there is a place for, on any layout, and of the
-- mouse's further buttons.
local MOUSE_BUTTONS = 31
function Keyboard:KeyNames()
    if self.keyNames then
        return self.keyNames
    end
    local names, seen = {}, {}
    local function add(name)
        if name and not seen[name] then
            seen[name] = true
            names[#names + 1] = name
        end
    end
    local function addRows(rows)
        for _, specs in ipairs(rows) do
            for _, spec in ipairs(specs) do
                for _, name in pairs(namesOf(spec)) do
                    add(name)
                end
            end
        end
    end
    for _, layout in ipairs(self.ORDER) do
        addRows(self.LAYOUTS[layout].rows)
    end
    addRows(PAD_ROWS)
    for number = 1, MOUSE_BUTTONS do
        add("BUTTON" .. number)
    end
    add("MOUSEWHEELUP")
    add("MOUSEWHEELDOWN")
    self.keyNames = names
    return names
end

--[[ The key frames ]]

local function Key_OnClick(key)
    if key.shown and key.shown.own then
        addon.Tooltip:Hide()
        addon.KeyList:Change(key.shown.own.entry)
    elseif key.shown and key.shown.game then
        addon.Tooltip:Hide()
        addon.GamePanel:ShowKeys({ key.shown.key })
    end
end

local function addUse(tooltip, use)
    local name = Keys.KeyText(use.key) .. ": "
    if use.game then
        tooltip:AddLine(name .. use.game .. " (the game)", nil, nil, nil, true)
        return
    end
    local entry = use.own.entry
    tooltip:AddLine(name .. entry.name .. " (" .. Keys.LevelName(entry.level) .. ")"
        .. (entry.note and ", " .. entry.note or ""), 1, 1, 1, true)
    for _, loser in ipairs(use.own.losers) do
        tooltip:AddLine(loser.name .. " (" .. Keys.LevelName(loser.level) .. ") wants it too.",
            Theme.colors.danger[1], Theme.colors.danger[2], Theme.colors.danger[3], true)
    end
end

local function Key_OnEnter(key)
    local spec = key.spec
    local tooltip = addon.Tooltip
    if not key.names[1] then
        if spec.dead then
            tooltip:SetOwner(key, "ANCHOR_RIGHT")
            tooltip:SetText(spec.text)
            tooltip:AddLine("It waits for the next letter, so the game gives it no name: it can't be bound.",
                nil, nil, nil, true)
            tooltip:Show()
        end
        return
    end
    tooltip:SetOwner(key, "ANCHOR_RIGHT")
    tooltip:SetText(Keys.KeyText(key.names[1]))
    local any
    for _, modifier in ipairs(Keys.COMBINATIONS) do
        local use = Keyboard:Use(key.names, modifier)
        if use then
            any = true
            addUse(tooltip, use)
        end
    end
    if not any then
        tooltip:AddLine("Free.", nil, nil, nil, true)
    elseif key.shown and key.shown.own then
        tooltip:AddLine("Click to change " .. key.shown.own.entry.name .. "'s key.", nil, nil, nil, true)
    elseif key.shown then
        tooltip:AddLine("Click to see it among the game's keys.", nil, nil, nil, true)
    end
    tooltip:Show()
end

local function Key_OnLeave(key)
    if addon.Tooltip:IsOwned(key) then
        addon.Tooltip:Hide()
    end
end

-- A mouse button past the 5th, pressed over the keyboard, is one it has.
local function OnMouseDown(_, button)
    local number = tonumber((button or ""):match("^Button(%d+)$"))
    if number and number > 5 and not Keyboard.extraButtons[number] then
        Keyboard.extraButtons[number] = true
        Keyboard:Refresh()
    end
end

local function createKey(parent)
    local key = CreateFrame("Button", nil, parent)
    key:SetHeight(CAP_HEIGHT)
    key:RegisterForClicks("LeftButtonUp")
    key:SetScript("OnClick", Key_OnClick)
    key:SetScript("OnEnter", Key_OnEnter)
    key:SetScript("OnLeave", Key_OnLeave)
    key:SetScript("OnMouseDown", OnMouseDown)
    key.slice = Theme.CreateSlice(key, "BACKGROUND")
    key.text = key:CreateFontString(nil, "OVERLAY", "QuintessenceFontHighlight")
    key.text:SetShadowOffset(0, 0)
    -- The arrows are only in the default face.
    key.arrow = key:CreateFontString(nil, "OVERLAY", "QuintessenceFontHighlight")
    key.arrow:SetShadowOffset(0, 0)
    key.arrow:SetFont(addon.ThemeData.path .. Theme.UI_FACES.plex.file, Theme.TEXT_FONT_SIZE + 1)
    return key
end

-- The nth key frame of a pool, showing `spec` at x, y.
local function placeKey(pool, index, parent, spec, x, y, width)
    local key = pool[index]
    if not key then
        key = createKey(parent)
        pool[index] = key
    end
    key.spec = type(spec) == "table" and spec or { spec }
    key.names = namesOf(spec)
    key:ClearAllPoints()
    key:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
    key:SetWidth(width)
    key:SetHeight(key.spec.tall and ROW + CAP_HEIGHT or CAP_HEIGHT)
    key:SetHitRectInsets(key.spec.tall and TALL_NOTCH or 0, 0, 0, 0)
    key.text:SetText(key.spec.arrow and "" or key.spec.text or key.spec[1])
    key.arrow:SetText(key.spec.arrow or "")
    key:SetAlpha(key.spec.dead and FAINT or 1)
    key:Show()
    return key
end

local function hideFrom(pool, index)
    for later = index, #pool do
        pool[later]:Hide()
    end
end

function Keyboard:PaintKey(key)
    local shown = key.names[1] and self:Shown(key.names) or nil
    key.shown = shown
    key.slice:SetPiece("board-" .. (key.spec.tall and "enter-" or "") .. (shown and shown.piece or "idle"))
    local own = shown and shown.own
    local color = own and Theme.colors.carved or Theme.colors.label
    for _, text in ipairs({ key.text, key.arrow }) do
        text:SetTextColor(unpack(color))
        text:ClearAllPoints()
        -- A tall key's is in its upper row, the wider one.
        text:SetPoint("CENTER", key, "TOP", own and #own.losers > 0 and -(key.spec.tall and TALL_LOST_END or LOST_END) or 0,
            Theme.CAP_FACE - CAP_HEIGHT / 2)
    end
end

-- The chosen layout's keys, or the number pad's, in their places.
function Keyboard:Arrange()
    local rows = self.pad and PAD_ROWS or self.LAYOUTS[self:LayoutName()].rows
    local used = 0
    for index, specs in ipairs(rows) do
        local at = 0
        for _, spec in ipairs(specs) do
            local wide = type(spec) == "table" and (spec.gap or spec.wide) or 1
            if type(spec) == "string" or not spec.gap then
                used = used + 1
                placeKey(self.boardPool, used, self.frame, spec, KEYS_X + at * UNIT, KEYS_Y + (index - 1) * ROW,
                    wide * UNIT - CAP_GAP)
            end
            at = at + wide
        end
    end
    hideFrom(self.boardPool, used + 1)
    self.boardUsed = used
end

-- Buttons 3 to 5 and the wheel, then the further ones it is known to have,
-- as many as fit.
function Keyboard:MouseSpecs()
    local specs = { { "BUTTON3", text = "M3" }, { "BUTTON4", text = "M4" }, { "BUTTON5", text = "M5" } }
    local numbers, known = {}, {}
    local function know(number)
        if number and number > 5 and not known[number] then
            known[number] = true
            numbers[#numbers + 1] = number
        end
    end
    for number in pairs(self.extraButtons) do
        know(number)
    end
    for key in pairs(self.own) do
        know(tonumber(withoutModifiers(key):match("^BUTTON(%d+)$")))
    end
    for _, key in ipairs(self.gameKeys) do
        know(tonumber(withoutModifiers(key):match("^BUTTON(%d+)$")))
    end
    table.sort(numbers)
    for index = 1, math.min(#numbers, MOUSE_MOST - 5) do
        specs[#specs + 1] = { "BUTTON" .. numbers[index], text = "M" .. numbers[index] }
    end
    specs[#specs + 1] = { "MOUSEWHEELUP", text = "WU" }
    specs[#specs + 1] = { "MOUSEWHEELDOWN", text = "WD" }
    return specs
end

function Keyboard:ArrangeMouse()
    local specs = self:MouseSpecs()
    local width = math.floor((SIDE_WIDTH + CAP_GAP) / #specs) - CAP_GAP
    for index, spec in ipairs(specs) do
        placeKey(self.mousePool, index, self.frame, spec, SIDE_X + (index - 1) * (width + CAP_GAP), MOUSE_TOP, width)
    end
    hideFrom(self.mousePool, #specs + 1)
    self.mouseUsed = #specs
end

--[[ The board ]]

local function heading(parent, text, middle)
    local line = parent:CreateFontString(nil, "OVERLAY", "QuintessenceFontCaption")
    line:SetPoint("TOPLEFT", parent, "TOPLEFT", SIDE_X, -(middle - HEADING_LINE / 2))
    line:SetHeight(HEADING_LINE)
    line:SetText(text)
end

function Keyboard:Create(page, x, y)
    local frame = CreateFrame("Frame", nil, page)
    frame:SetPoint("TOPLEFT", page, "TOPLEFT", x, -y)
    frame:SetWidth(WIDTH)
    frame:SetHeight(HEIGHT)
    Theme.CreatePanel(frame)
    frame:EnableMouse(true)
    frame:SetScript("OnMouseDown", OnMouseDown)
    self.frame = frame
    self.boardPool, self.mousePool = {}, {}

    local line = frame:CreateTexture(nil, "ARTWORK")
    line:SetTexture(0.23, 0.22, 0.2, 1)
    line:SetPoint("TOPLEFT", frame, "TOPLEFT", LINE_X, -LINE_TOP)
    line:SetWidth(1)
    line:SetHeight(LINE_HEIGHT)

    heading(frame, "Mouse", MOUSE_HEADING)
    heading(frame, "Show keys with", MODE_HEADING)
    heading(frame, "Whose they are", MARK_HEADING)

    self.modeButtons = {}
    for index, mode in ipairs(MODES) do
        local button = AceGUI:Create("WMC-Button")
        button:SetText(mode.text)
        button:SetWidth(MODE_WIDTH)
        button:SetHeight(MODE_HEIGHT)
        button:SetCallback("OnClick", function()
            self:SetShown(mode.name)
        end)
        button.frame:SetParent(frame)
        button.frame:ClearAllPoints()
        button.frame:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDE_X + (index - 1) * MODE_STEP, -MODE_TOP)
        button.frame:Show()
        self.modeButtons[mode.name] = button
    end

    for index, mark in ipairs(MARKS) do
        local left = SIDE_X + (index - 1) % 2 * MARK_COLUMN
        local middle = MARK_TOP + math.floor((index - 1) / 2) * MARK_STEP
        local swatch = frame:CreateTexture(nil, "ARTWORK")
        local _, height = Theme.PieceSize("board-mark-" .. mark[1])
        Theme.PlacePiece(swatch, "board-mark-" .. mark[1], frame, "TOPLEFT", left, -(middle - height / 2))
        local text = frame:CreateFontString(nil, "OVERLAY", "QuintessenceFontHighlight")
        text:SetPoint("TOPLEFT", frame, "TOPLEFT", left + MARK_TEXT_X, -(middle - HEADING_LINE / 2))
        text:SetHeight(HEADING_LINE)
        text:SetText(mark[2])
    end

    -- The game's bindings change in its own window or by another addon, one
    -- event for each: read once, on the next frame.
    frame:RegisterEvent("UPDATE_BINDINGS")
    frame:SetScript("OnEvent", function()
        self.stale = true
    end)
    frame:SetScript("OnUpdate", function()
        if self.stale then
            addon.KeyList:Reload()
        end
    end)
    return frame
end

-- Reads every key again.
function Keyboard:Refresh()
    if not self.frame then
        return
    end
    self.stale = nil
    self.own = readOwn()
    local viewed = addon.KeyProfiles:Viewed()
    self.viewed = viewed and addon.KeyProfiles.ByKey(viewed)
    self.gameGroups = addon.GameKeys:Read(viewed)
    self.gameKeys = addon.GameKeys:Keys(self.gameGroups)
    self:Arrange()
    self:ArrangeMouse()
    self.keys = {}
    for index = 1, self.boardUsed do
        table.insert(self.keys, self.boardPool[index])
    end
    for index = 1, self.mouseUsed do
        table.insert(self.keys, self.mousePool[index])
    end
    for _, key in ipairs(self.keys) do
        self:PaintKey(key)
    end
    for name, button in pairs(self.modeButtons) do
        button:SetStyle(name == self.mode and "choiceon" or "choice")
    end
end

function Keyboard:SetShown(name)
    self.mode = name
    self:Refresh()
end

function Keyboard:SetPad(shown)
    self.pad = shown and true or false
    self:Refresh()
end

function Keyboard:SetLayout(name)
    if self.LAYOUTS[name] and settings() then
        settings().keyboard = name
        self:Refresh()
    end
end
