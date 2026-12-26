local addon = WMacroCompiler
local Theme = addon.Theme
local Settings = addon.Settings
local Macros = addon.Macros
local Bank = addon.Bank
local Loadouts = addon.Loadouts
local BankUI = addon.BankUI

--[[-----------------------------------------------------------------------------
BankSettings (addon.BankSettings): the Macro Bank's topics on the Settings
page (Core/Settings.lua):

  Macro bank
    Macro window
    [x] /macro and the game menu's Macros open the Macro Bank
    [ ] Show macro names on their icons  (opt-in: the slots' icons)
    Saving
    [ ] Save new macros to the bank       (opt-in: Bank:AutoSave)

  Loadouts (for every loadout; what each one holds: LoadoutsPage.lua)
    General tab
    [ ] Give each class its own General tab  (opt-in: a class without
        loadouts gets one named after it; Loadouts:EnsureClassLoadout)
    Action bars
    [x] Put the bars back when a loadout is applied   (Loadouts:BarsOn)
    [x] Start a new character's bars from a classmate's (:SeedOn)

  Key bindings
    [x] Key bindings on (this character)  (Keys:SetOn)
    [x] The game menu's Key Bindings opens the Keys page  (Takeover.lua)

  Other addons
    [Import from MacroBank], [Import from BindPad]  (when its data is loaded)

  Fields: takeoverBox, optionBoxes (by setting key), keysBox, keysTakeoverBox,
  importButton, bindPadButton.
-------------------------------------------------------------------------------]]
local BankSettings = { optionBoxes = {} }
addon.BankSettings = BankSettings

local WIDTH = Settings.WIDTH
local FIRST_HEADING, HEADING_STEP = 9, 28   -- a topic's first heading; from a heading to its first row
local OPTION_STEP, GROUP_GAP = 30, 13
local OPTION_TEXT_X = 26                    -- a check box's label, and the note under it
local NOTE_STEP = 22
local FIELD_X = 104
local WIDE_BUTTON_W = 176

--[[ The topics made of check boxes ]]

-- Each switch under its heading; on unless switched off, except where
-- `optIn`.
local BANK_OPTIONS = {
    { key = "slotNames", optIn = true, label = "Show macro names on their icons",
        note = "As many letters as fit. Pointing at a macro shows its whole name.",
        changed = function() BankUI:Refresh() end },
    { caption = "Saving", key = "autoBank", optIn = true, label = "Save new macros to the bank",
        note = "Into the category their tab was loaded from." },
}
local LOADOUT_OPTIONS = {
    { caption = "General tab", key = "classGeneral", optIn = true, label = "Give each class its own General tab",
        note = "A class with no loadouts gets one, named after it.",
        ticked = function() Loadouts:ClassGeneralTicked() end },
    { caption = "Action bars", key = "restoreBars", label = "Put the bars back when a loadout is applied" },
    { key = "seedBars", label = "Start a new character's bars from a classmate's" },
}

-- Their boxes, from `y` down.
local function buildOptions(frame, options, y)
    for index, option in ipairs(options) do
        if option.caption then
            y = index > 1 and y + GROUP_GAP or y
            Settings.Heading(frame, option.caption, y)
            y = y + HEADING_STEP
        end
        local box = Settings.Check(frame, option.label, WIDTH, function(checked)
            Macros.db.settings[option.key] = checked
            BankUI:SetStatus("")
            if option.changed then
                option.changed()
            end
            if checked and option.ticked then
                option.ticked()
                Settings:Refresh()
            end
        end)
        BankSettings.optionBoxes[option.key] = Settings.Put(box, frame, 0, y)
        y = y + OPTION_STEP
        if option.note then
            Settings.Note(frame, option.note, OPTION_TEXT_X, y - 3)
            y = y + NOTE_STEP
        end
    end
end

local function refreshOptions(options)
    local saved = Macros.db.settings
    for _, option in ipairs(options) do
        local value = saved[option.key]
        if option.optIn then
            value = value == true
        else
            value = value ~= false
        end
        BankSettings.optionBoxes[option.key]:SetValue(value)
    end
end

-- The topics act on the Macros page (its slots, its status line):
-- made first when it was not opened yet.
local function buildMacrosPage()
    BankUI:BuildPage()
end

Settings:Register("bank", {
    text = "Macro bank",
    sign = "bank",
    Build = function(frame)
        Settings.Heading(frame, "Macro window", FIRST_HEADING)
        local box = Settings.Check(frame, "/macro and the game menu's Macros open the Macro Bank", WIDTH, function(checked)
            Macros.db.settings.takeover = checked
        end)
        local y = FIRST_HEADING + HEADING_STEP
        BankSettings.takeoverBox = Settings.Put(box, frame, 0, y)
        buildOptions(frame, BANK_OPTIONS, y + OPTION_STEP)
    end,
    Shown = buildMacrosPage,
    Refresh = function()
        BankSettings.takeoverBox:SetValue(addon.Takeover:Enabled())
        refreshOptions(BANK_OPTIONS)
    end,
})

Settings:Register("loadouts", {
    text = "Loadouts",
    sign = "loadouts",
    Build = function(frame) buildOptions(frame, LOADOUT_OPTIONS, FIRST_HEADING) end,
    Shown = buildMacrosPage,
    Refresh = function() refreshOptions(LOADOUT_OPTIONS) end,
})

--[[ Key bindings, Other addons ]]

Settings:Register("keys", {
    text = "Key bindings",
    sign = "keys",
    Build = function(frame)
        Settings.Heading(frame, "On this character", FIRST_HEADING)
        local y = FIRST_HEADING + HEADING_STEP
        BankSettings.keysBox = Settings.Put(Settings.Check(frame, "Key bindings on (this character)", WIDTH,
            function(checked)
                addon.Keys:SetOn(checked)
            end), frame, 0, y)
        Settings.Note(frame, "Off: none of its keys run. They are kept for when it is on again.", OPTION_TEXT_X,
            y + OPTION_STEP - 3)
        y = y + OPTION_STEP + NOTE_STEP + GROUP_GAP
        Settings.Heading(frame, "The game's window", y)
        y = y + HEADING_STEP
        local box = Settings.Check(frame, "The game menu's Key Bindings opens the Keys page", WIDTH, function(checked)
            Macros.db.settings.keysTakeover = checked
        end)
        BankSettings.keysTakeoverBox = Settings.Put(box, frame, 0, y)
        box:SetCallback("OnEnter", function(widget)
            local Tooltip = addon.Tooltip
            Tooltip:SetOwner(widget.frame, "ANCHOR_TOPLEFT")
            Tooltip:AddLine("Key Bindings")
            Tooltip:AddLine("Hold Shift while opening it for the game's own window: it can reset the keys to the"
                .. " defaults, or go back to the account's.", nil, nil, nil, true)
            Tooltip:Show()
        end)
        box:SetCallback("OnLeave", function() addon.Tooltip:Hide() end)
    end,
    Refresh = function()
        BankSettings.keysBox:SetValue(addon.Keys:IsOn())
        BankSettings.keysTakeoverBox:SetValue(addon.Takeover:KeysEnabled())
    end,
})

-- A button that needs another addon's data, or why it is not there.
local function setAvailable(button, note, available)
    if available then
        button.frame:Show()
        note:Hide()
    else
        button.frame:Hide()
        note:Show()
    end
end

Settings:Register("import", {
    text = "Other addons",
    sign = "import",
    Build = function(frame)
        local self = BankSettings
        local y = FIRST_HEADING
        Settings.Heading(frame, "Bring in from", y)
        y = y + HEADING_STEP
        Settings.Label(frame, "MacroBank", 0, y)
        self.importButton = Settings.Put(Settings.Button(frame, "Import from MacroBank", WIDE_BUTTON_W, function()
            BankUI:ImportMacroBank()
            Settings:Refresh()
        end), frame, FIELD_X, y)
        self.importNote = Settings.Note(frame, "Its data isn't loaded: enable MacroBank to import.", FIELD_X, y + 6)
        y = y + 36
        Settings.Label(frame, "BindPad", 0, y)
        self.bindPadButton = Settings.Put(Settings.Button(frame, "Import from BindPad", WIDE_BUTTON_W, function()
            addon.BindPad:Run()
            Settings:Refresh()
        end), frame, FIELD_X, y)
        self.bindPadNote = Settings.Note(frame, "Its data isn't loaded: enable BindPad to import.", FIELD_X, y + 6)
    end,
    Shown = buildMacrosPage,
    Refresh = function()
        local self = BankSettings
        setAvailable(self.importButton, self.importNote, type(MacroBankDB) == "table")
        setAvailable(self.bindPadButton, self.bindPadNote, addon.BindPad:Available())
    end,
})
