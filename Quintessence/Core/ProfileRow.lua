local addon = WMacroCompiler
local AceGUI = LibStub("AceGUI-3.0")
local Theme = addon.Theme
local Dialog = addon.Dialog
local KeyProfiles = addon.KeyProfiles

--[[-----------------------------------------------------------------------------
ProfileRow (addon.ProfileRow): the key profiles (KeyProfiles.lua) at the top
of the Keys page.

  Key profile [Arena rogue   v] [Apply] [Save] [gear]  not in use yet

Choosing a profile shows its keys on the keyboard and in the game keys'
panel; Apply sets them. Apply is gold for a profile that isn't in use. Save
puts the keys in use into the profile chosen, and asks first; with none
chosen it makes a new one. The list ends with "Before profiles", this
character's keys from before the first change: it can only be applied. "Your
keys now" is in the list while no profile is in use.

  ProfileRow:Create(page, y), :Refresh()
  ProfileRow.Warnings()      what applying one would cost now, a sentence
                             each (none: nothing to ask about)
  ProfileRow.NameOf(id)      what a profile, or the copy from before, is called
  .dropdown, .applyButton, .saveButton, .gear, .status, .statusHover (its
  tooltip lists what changed since the profile was saved)
-------------------------------------------------------------------------------]]
local ProfileRow = {}
addon.ProfileRow = ProfileRow

-- On the page, from its left.
local LABEL_X, LIST_X, LIST_WIDTH = 14, 88, 186
ProfileRow.LIST_X = LIST_X
local APPLY_X, SAVE_X, BUTTON_WIDTH, BUTTON_HEIGHT = 282, 352, 64, 26
local GEAR_X = 420
local STATUS_X, STATUS_WIDTH = 460, 206

local NOW = "" -- the list's value for the keys in use; no profile's name
local STATUS = {
    none = "not saved in a profile",
    other = "not in use yet",
    inuse = "in use",
    changed = "in use, changed since",
}
local CHANGES_MOST = 12         -- in the tooltip, before "and 3 more"
local PENDING = "waits for the fight's end"

local function report(done, why)
    if not done then
        addon:Print(why)
    end
end

local function cancelButton()
    return { text = "Cancel", cancel = true }
end

Dialog:Register("QMK_NEW_PROFILE", {
    title = "New key profile",
    text = "It gets the game's keys as you have them now. Name:",
    hasEditBox = true,
    maxLetters = KeyProfiles.NAME_LETTERS,
    buttons = {
        { text = "Create", action = function(text) report(KeyProfiles:Create(text)) end },
        cancelButton(),
    },
})

Dialog:Register("QMK_RENAME_PROFILE", {
    title = "Rename key profile",
    text = "Rename '%s':",
    hasEditBox = true,
    maxLetters = KeyProfiles.NAME_LETTERS,
    editText = function(data) return data.name end,
    highlight = true,
    buttons = {
        { text = "Rename", action = function(text, data) report(KeyProfiles:Rename(data.name, text)) end },
        cancelButton(),
    },
})

Dialog:Register("QMK_SAVE_PROFILE", {
    title = "Save key profile",
    text = "Replace the keys in '%s' with the ones you have now?",
    buttons = {
        { text = "Save", action = function(_, data) report(KeyProfiles:Save(data.name)) end },
        cancelButton(),
    },
})

Dialog:Register("QMK_DELETE_PROFILE", {
    title = "Delete key profile",
    text = "Delete '%s'? Your keys stay as they are.",
    buttons = {
        { text = "Delete", style = "red", action = function(_, data) report(KeyProfiles:Delete(data.name)) end },
        cancelButton(),
    },
    default = 2,
})

Dialog:Register("QMK_APPLY_PROFILE", {
    title = "Apply key profile",
    text = "%s",
    buttons = {
        { text = "Apply", action = function(_, data) report(KeyProfiles:Apply(data.id)) end },
        cancelButton(),
    },
    default = 2,
})

function ProfileRow.NameOf(id)
    return id == KeyProfiles.BEFORE and "Before profiles" or id
end

function ProfileRow.Warnings()
    local reasons = {}
    if KeyProfiles:IsUnsaved() then
        reasons[#reasons + 1] = "The keys you have now aren't in any profile: they will be lost."
    end
    if KeyProfiles:OnAccountKeys() then
        reasons[#reasons + 1] = "This character uses the account's keys: it will get its own, and your other characters keep theirs."
    end
    return reasons
end

local function apply()
    local id = KeyProfiles.chosen
    if not id then
        return
    end
    local reasons = ProfileRow.Warnings()
    if #reasons > 0 then
        Dialog:Show("QMK_APPLY_PROFILE", "Apply '" .. ProfileRow.NameOf(id) .. "'? " .. table.concat(reasons, " "), { id = id })
    else
        report(KeyProfiles:Apply(id))
    end
end

local function save()
    local id = KeyProfiles.chosen
    if id then
        Dialog:Show("QMK_SAVE_PROFILE", id, { name = id })
    else
        Dialog:Show("QMK_NEW_PROFILE")
    end
end

local function openMenu(anchor)
    local id = KeyProfiles.chosen
    local fixed = not id or id == KeyProfiles.BEFORE
    addon.Menu:Open({
        { text = "New profile...", func = function() Dialog:Show("QMK_NEW_PROFILE") end },
        { text = "Rename...", disabled = fixed, func = function()
            Dialog:Show("QMK_RENAME_PROFILE", id, { name = id })
        end },
        { text = "Delete", danger = true, disabled = fixed, func = function()
            Dialog:Show("QMK_DELETE_PROFILE", id, { name = id })
        end },
    }, anchor)
end

-- `lines`: function() -> a tooltip's title and its text.
local function tooltipFor(widget, frame, lines)
    local function show()
        local title, text = lines()
        local tooltip = addon.Tooltip
        tooltip:SetOwner(frame, "ANCHOR_RIGHT")
        tooltip:SetText(title)
        tooltip:AddLine(text, nil, nil, nil, true)
        tooltip:Show()
    end
    local function hide()
        addon.Tooltip:Hide()
    end
    if widget then
        widget:SetCallback("OnEnter", show)
        widget:SetCallback("OnLeave", hide)
    else
        frame:SetScript("OnEnter", show)
        frame:SetScript("OnLeave", hide)
    end
end

function ProfileRow:Create(page, y)
    local list = AceGUI:Create("WMC-Dropdown")
    list:SetLabel("")
    list:SetWidth(LIST_WIDTH)
    list.frame:SetParent(page)
    list.frame:ClearAllPoints()
    list.frame:SetPoint("TOPLEFT", page, "TOPLEFT", LIST_X, -y)
    list.frame:Show()
    list:SetCallback("OnValueChanged", function(_, _, value)
        KeyProfiles.chosen = value ~= NOW and value or nil
        addon.KeyList:Reload()
    end)
    self.dropdown = list

    local label = page:CreateFontString(nil, "OVERLAY", "QuintessenceFontNormal")
    label:SetPoint("LEFT", list.frame, "LEFT", LABEL_X - LIST_X, 0)
    label:SetText("Key profile")

    local function button(text, x, onClick)
        local widget = AceGUI:Create("WMC-Button")
        widget:SetText(text)
        widget:SetWidth(BUTTON_WIDTH)
        widget:SetHeight(BUTTON_HEIGHT)
        widget:SetCallback("OnClick", onClick)
        widget.frame:SetParent(page)
        widget.frame:ClearAllPoints()
        widget.frame:SetPoint("LEFT", list.frame, "LEFT", x - LIST_X, 0)
        widget.frame:Show()
        return widget
    end
    self.applyButton = button("Apply", APPLY_X, apply)
    tooltipFor(self.applyButton, self.applyButton.frame, function()
        return "Apply", "Gives this character the game's keys as the profile has them. Quintessence's own keys stay."
    end)
    self.saveButton = button("Save", SAVE_X, save)
    tooltipFor(self.saveButton, self.saveButton.frame, function()
        return "Save", KeyProfiles.chosen and "Puts the game's keys as you have them now into this profile."
            or "Makes a profile of the game's keys as you have them now."
    end)

    local gear = Theme.CreateIconButton(page)
    gear:SetIcon("bank-gear")
    gear:SetPoint("LEFT", list.frame, "LEFT", GEAR_X - LIST_X, 0)
    gear:SetScript("OnClick", openMenu)
    tooltipFor(nil, gear, function()
        return "Key profiles", "New, rename, delete."
    end)
    self.gear = gear

    local status = page:CreateFontString(nil, "OVERLAY", "QuintessenceFontNote")
    status:SetPoint("LEFT", list.frame, "LEFT", STATUS_X - LIST_X, 0)
    status:SetWidth(STATUS_WIDTH)
    status:SetJustifyH("LEFT")
    self.status = status

    local hover = CreateFrame("Frame", nil, page)
    hover:SetAllPoints(status)
    hover:EnableMouse(true)
    hover:SetScript("OnEnter", function()
        self:ShowChanges(hover)
    end)
    hover:SetScript("OnLeave", function()
        addon.Tooltip:Hide()
    end)
    hover:Hide()
    self.statusHover = hover
end

function ProfileRow:ShowChanges(owner)
    local function name(command)
        return command and addon.Keys.CommandText(command) or "nothing"
    end
    local tooltip = addon.Tooltip
    tooltip:SetOwner(owner, "ANCHOR_RIGHT")
    tooltip:SetText("Changed since it was saved")
    local changes = KeyProfiles:Changes(KeyProfiles.chosen)
    for index = 1, math.min(#changes, CHANGES_MOST) do
        local change = changes[index]
        tooltip:AddLine(addon.Keys.KeyText(change.key) .. ": " .. name(change.now) .. ", was " .. name(change.saved),
            1, 1, 1, true)
    end
    if #changes > CHANGES_MOST then
        tooltip:AddLine("And " .. (#changes - CHANGES_MOST) .. " more.", nil, nil, nil, true)
    end
    tooltip:AddLine("Save keeps the keys as they are now, Apply puts the profile's back.", nil, nil, nil, true)
    tooltip:Show()
end

local DIM = Theme.ShadeCode(0.53)

function ProfileRow:Refresh()
    if not self.dropdown then
        return
    end
    local inUse, before = KeyProfiles:InUse(), KeyProfiles:Before()
    if not KeyProfiles:Commands(KeyProfiles.chosen) then
        KeyProfiles.chosen = nil
    end
    -- "Your keys now" is only offered while no profile is in use.
    if not KeyProfiles.chosen then
        KeyProfiles.chosen = inUse
    end
    local id = KeyProfiles.chosen

    local texts, order = {}, {}
    local function add(value, text, note)
        order[#order + 1] = value
        texts[value] = text .. (note and DIM .. "  " .. note .. "|r" or "")
    end
    if not inUse then
        add(NOW, "Your keys now")
    end
    for _, name in ipairs(KeyProfiles:Names()) do
        add(name, name, name == inUse and "in use" or nil)
    end
    if before then
        add(KeyProfiles.BEFORE, "Before profiles", inUse == KeyProfiles.BEFORE and "in use" or date("%d %b", before.time))
    end
    self.dropdown:SetList(texts, order)
    self.dropdown:SetValue(id or NOW)
    self.dropdown:SetText(id and ProfileRow.NameOf(id) or "Your keys now")

    local state = KeyProfiles:State(id)
    self.applyButton:SetStyle(state == "other" and "gold" or "normal")
    self.applyButton:SetDisabled(state == "none")
    self.saveButton:SetDisabled(id == KeyProfiles.BEFORE or state == "inuse")
    self.status:SetText(KeyProfiles.pending and KeyProfiles.pending == id and PENDING or STATUS[state])
    if state == "changed" then self.statusHover:Show() else self.statusHover:Hide() end
end
