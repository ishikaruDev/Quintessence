local addon = WMacroCompiler
local AceGUI = LibStub("AceGUI-3.0")
local Theme = addon.Theme
local Keys = addon.Keys
local KeyPrompt = addon.KeyPrompt
local KeyProfiles = addon.KeyProfiles

--[[-----------------------------------------------------------------------------
BindMode (addon.BindMode): setting many keys in a row on the Keys page. Point
at a row of the three lists or of the game keys' panel and press a key: it is
set. "Bind mode" at the page's foot starts it; Done, Escape, leaving the page
or a fight ends it. A band over the key profiles' row says what to do, then
what was done:

  Bind mode   Point at a row and press a key...                    [Done]

An item of Quintessence's gets the key at its row's level, in place of the
one it had there (as in the key prompt); a command of the game's keeps its
other keys. Mouse buttons from the 3rd count as keys; the wheel does while
Shift, Ctrl or Alt is held, and scrolls without. A right-click clears the
row's keys. The last key of the game's menu can't be taken or cleared.

All the keyboard goes to the mode while it is on, but for a focused edit box.
Print Screen is left out: it takes pictures of the page. The lists keep
their rows and their order meanwhile (:KeepRows, :Keeps), so that one whose
key was cleared or taken can be given another at once; where another item
comes under the pointer all the same, it has to be pointed at again.

  BindMode:Start(), :Stop(), :Toggle(), :IsOn()
  BindMode:Point(row), :Leave(row)   the row under the pointer: a key list's
                             (.entry) or the panel's (.item.row)
  BindMode:Press(key), :Clear()
  BindMode:RowMouseDown(row, button), :RowWheel(delta) -> whether it was a key
  BindMode:Scrolled()        other rows are under the pointer by choice
  BindMode.HINT              the rows' tooltips' last line
-------------------------------------------------------------------------------]]
local BindMode = { on = false }
addon.BindMode = BindMode

local BAND_X, BAND_TOP, BAND_WIDTH, BAND_HEIGHT = 13, 3, 884, 37
local TITLE_X, TEXT_X = 14, 112
local DONE_WIDTH, DONE_HEIGHT, DONE_RIGHT = 70, 26, 6
local BAND_LEVEL = 20           -- over the profiles' row

local HELP = "Point at a row, here or in Game keys, and press a key. Right-click clears it. Escape ends."
BindMode.HINT = "Press a key to set it. Right-click to clear it."

--[[ What is pointed at ]]

-- One row's item, by a name that stays when its key changes.
local function identity(row)
    if not row then
        return nil
    elseif row.entry then
        return row.entry.kind .. ":" .. row.entry.id
    end
    local game = row.item and row.item.row
    return game and "game:" .. game.command
end

function BindMode:Point(row)
    self.row, self.moved = row, false
end

function BindMode:Leave(row)
    if self.row == row then
        self.row = nil
    end
end

function BindMode:Scrolled()
    self.moved = false
end

--[[ The rows, kept ]]

local function entryKeys(entry)
    local item = entry.kind .. ":" .. entry.id
    return item .. "@" .. (entry.level or ""), item
end

-- The lists of keys only: an item without one isn't in them.
local KEYS_ONLY = { "template", "macro" }

-- A game command's row stays without a key when it had one at the start.
function BindMode:Keeps(command)
    return self.on and self.commands[command] == true
end

-- Remembers each list's rows at the start. Into the lists read later it puts
-- those that lost their key, as unbound entries at their level, and gives
-- all their first order; what is new goes last.
function BindMode:KeepRows(lists)
    if not self.on then
        return
    end
    if not self.order then
        self.order, self.kept = {}, {}
        for _, name in ipairs(KEYS_ONLY) do
            self.kept[name] = {}
            for index, entry in ipairs(lists[name]) do
                self.kept[name][index] = { kind = entry.kind, id = entry.id, name = entry.name, level = entry.level,
                    unbound = true }
            end
        end
        for name, list in pairs(lists) do
            local places = {}
            for index, entry in ipairs(list) do
                local exact, item = entryKeys(entry)
                places[exact] = index
                places[item] = places[item] or index
            end
            self.order[name] = places
        end
        return
    end
    for _, name in ipairs(KEYS_ONLY) do
        local bound = {}
        for _, entry in ipairs(lists[name]) do
            bound[entryKeys(entry)] = true
        end
        for _, entry in ipairs(self.kept[name]) do
            if not bound[entryKeys(entry)] then
                table.insert(lists[name], entry)
            end
        end
    end
    for name, list in pairs(lists) do
        local places, at = self.order[name], {}
        for index, entry in ipairs(list) do
            local exact, item = entryKeys(entry)
            at[entry] = { places[exact] or places[item] or math.huge, index }
        end
        table.sort(list, function(a, b)
            if at[a][1] ~= at[b][1] then
                return at[a][1] < at[b][1]
            end
            return at[a][2] < at[b][2]
        end)
    end
end

--[[ Setting ]]

function BindMode:Say(text, color)
    self.text:SetText(text)
    self.text:SetTextColor(unpack(color or Theme.colors.text))
end

-- After a change: is the pointer still on the same item?
local function follow(self, before)
    addon.Tooltip:Hide()
    if identity(self.row) ~= before then
        self.moved = true
    end
end

local function setOwn(entry, key)
    local done, taken
    if not entry.level then
        done, taken = Keys:Set(entry.kind, entry.id, key)
    else
        done, taken = Keys:SetAt(entry.kind, entry.id, key, entry.level)
    end
    if not done then
        return nil, taken
    end
    local over = Keys.BlizzardAction(key)
    return entry.name .. ": " .. Keys.KeyText(key) .. "." .. (taken and " It was " .. taken .. "'s." or "")
        .. (over and " It overrides the game's: " .. over .. "." or "")
end

local function setGame(row, key)
    local done, taken = KeyProfiles:SetKey(row.command, key)
    if not done then
        return nil, taken
    end
    local own = addon.Keyboard.own[key]
    return row.name .. ": " .. Keys.KeyText(key) .. "." .. (taken and " It was " .. Keys.CommandText(taken) .. "'s." or "")
        .. (own and " " .. own.entry.name .. " covers it here." or "")
end

function BindMode:Report(before, said, why)
    if said then
        self:Say(said, Theme.colors.done)
        follow(self, before)
    else
        self:Say(why, Theme.colors.danger)
    end
end

-- Runs `change` on a game command's row; a character on the account's keys
-- is asked first, since it gets keys of its own.
local function changeGame(self, change)
    if KeyProfiles:OnAccountKeys() then
        addon.Dialog:Show("QMK_OWN_KEYS", nil, { change = change })
    else
        change()
    end
end

addon.Dialog:Register("QMK_OWN_KEYS", {
    title = "Keys of its own",
    text = "This character uses the account's keys. To change one it gets keys of its own; your other characters keep theirs.",
    buttons = {
        { text = "Change it", action = function(_, data)
            if BindMode.on then
                data.change()
            end
        end },
        { text = "Cancel", cancel = true },
    },
    default = 2,
})

-- The row to change, or nil, said why.
local function target(self)
    if self.moved then
        self:Say("Another row came under the pointer: point at the one you want again.", Theme.colors.danger)
        return nil
    elseif not identity(self.row) then
        self:Say("Point at a row first, then press the key.", Theme.colors.danger)
        return nil
    end
    return self.row
end

-- `key` as the client names it, without modifiers: the held ones are added.
function BindMode:Press(key)
    if not self.on or KeyPrompt.MODIFIER_KEYS[key] or key == "PRINTSCREEN" then
        return
    end
    local row = target(self)
    local full = Keys.Normalize(KeyPrompt.Held() .. key)
    if not row or not full then
        return
    end
    local before = identity(row)
    if row.entry then
        self:Report(before, setOwn(row.entry, full))
    else
        local game = row.item.row
        changeGame(self, function() self:Report(before, setGame(game, full)) end)
    end
end

function BindMode:Clear()
    local row = target(self)
    if not row then
        return
    end
    local before = identity(row)
    local entry, game = row.entry, row.item and row.item.row
    if (entry and entry.unbound) or (game and not game.keys[1]) then
        self:Say((entry or game).name .. " has no key.")
    elseif entry then
        addon.KeyList:Remove(entry)
        self:Report(before, entry.name .. ": " .. Keys.KeyText(entry.key) .. " cleared.")
    else
        changeGame(self, function()
            local done, why = KeyProfiles:ClearKeys(game.command)
            self:Report(before, done and game.name .. ": cleared.", why)
        end)
    end
end

function BindMode:RowMouseDown(row, button)
    if not self.on then
        return
    end
    -- The pointer may have been there before the mode started.
    if self.row ~= row then
        self:Point(row)
    end
    local number = button == "MiddleButton" and 3 or tonumber((button or ""):match("^Button(%d+)$"))
    if button == "RightButton" then
        self:Clear()
    elseif number then
        self:Press("BUTTON" .. number)
    end
end

function BindMode:RowWheel(delta)
    if not self.on or KeyPrompt.Held() == "" or not identity(self.row) then
        return false
    end
    self:Press(delta > 0 and "MOUSEWHEELUP" or "MOUSEWHEELDOWN")
    return true
end

--[[ On and off ]]

function BindMode:Build()
    if self.band then
        return
    end
    local page = addon.KeyList:BuildPage()
    local band = CreateFrame("Frame", nil, page)
    band:Hide()
    band:SetPoint("TOPLEFT", page, "TOPLEFT", BAND_X, -BAND_TOP)
    band:SetWidth(BAND_WIDTH)
    band:SetHeight(BAND_HEIGHT)
    band:SetFrameLevel(page:GetFrameLevel() + BAND_LEVEL)
    band:EnableMouse(true)
    Theme.CreatePanel(band)
    band:EnableKeyboard(true)
    band:SetScript("OnKeyDown", function(_, key)
        if key == "ESCAPE" then
            self:Stop()
        else
            self:Press(key)
        end
    end)
    self.band = band

    local title = band:CreateFontString(nil, "OVERLAY", "QuintessenceFontNormal")
    title:SetPoint("LEFT", band, "LEFT", TITLE_X, 0)
    title:SetTextColor(unpack(Theme.colors.heading))
    title:SetText("Bind mode")
    local text = band:CreateFontString(nil, "OVERLAY", "QuintessenceFontHighlight")
    text:SetPoint("LEFT", band, "LEFT", TEXT_X, 0)
    text:SetPoint("RIGHT", band, "RIGHT", -(DONE_WIDTH + 2 * DONE_RIGHT), 0)
    text:SetJustifyH("LEFT")
    self.text = text

    local done = AceGUI:Create("WMC-Button")
    done:SetStyle("gold")
    done:SetText("Done")
    done:SetWidth(DONE_WIDTH)
    done:SetHeight(DONE_HEIGHT)
    done:SetCallback("OnClick", function() self:Stop() end)
    done.frame:SetParent(band)
    done.frame:SetFrameLevel(band:GetFrameLevel() + 2)
    done.frame:ClearAllPoints()
    done.frame:SetPoint("RIGHT", band, "RIGHT", -DONE_RIGHT, 0)
    done.frame:Show()
    self.doneButton = done
end

function BindMode:IsOn()
    return self.on
end

function BindMode:Start()
    if self.on then
        return
    end
    if addon:IsInCombat() then
        addon:Print("Keys can't be bound in a fight.")
        return
    end
    self:Build()
    addon.Dialog.ReleaseKeyboard()
    -- The keys in use are the ones to change, not a profile's looked at.
    KeyProfiles.chosen = KeyProfiles:InUse()
    addon.Keyboard:Refresh()
    self.on, self.row, self.moved, self.order = true, nil, false, nil
    self.commands = {}
    for _, group in ipairs(addon.Keyboard.gameGroups) do
        for _, row in ipairs(group.rows) do
            self.commands[row.command] = row.keys[1] ~= nil or nil
        end
    end
    self:Say(HELP)
    self.band:Show()
    addon.KeyList:Reload()
end

function BindMode:Stop()
    if not self.on then
        return
    end
    self.on, self.row, self.order = false, nil, nil
    self.band:Hide()
    addon.Tooltip:Hide()
    if addon.KeyList:IsShown() then
        addon.KeyList:Reload()
    end
end

function BindMode:Toggle()
    if self.on then
        self:Stop()
    else
        self:Start()
    end
end
