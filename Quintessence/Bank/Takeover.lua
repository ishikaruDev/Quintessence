local addon = WMacroCompiler
local Macros = addon.Macros

--[[-----------------------------------------------------------------------------
Takeover (addon.Takeover): the Macro Bank opens wherever Blizzard's macro
window would (/macro, the game menu's Macros button), and the Keys page, with
the game's keys beside it, wherever its key bindings window would (the game
menu's Key Bindings button).

Blizzard_MacroUI and Blizzard_BindingUI are load-on-demand. Once one is
loaded, its frame gets an OnShow hook: it makes the frame invisible at once
and, on the next frame, closes it and shows ours (closing a panel from inside
its own OnShow would run in the middle of ShowUIPanel). No global is replaced,
so other addons' hooks on the frames keep working. A game menu that the
frame's closing brings back is closed too.

The way back to Blizzard's windows: Shift held while one opens, /qmb blizzard
and /qmb keys blizzard (Takeover:OpenBlizzard, :OpenBlizzardKeys), or the
takeover switched off (/qmb takeover off and the settings' boxes;
QuintessenceBankDB.settings.takeover, .keysTakeover = false).
-------------------------------------------------------------------------------]]
local Takeover = {}
addon.Takeover = Takeover

function Takeover:Enabled()
    return Macros.db ~= nil and Macros.db.settings.takeover ~= false
end

function Takeover:KeysEnabled()
    return Macros.db ~= nil and Macros.db.settings.keysTakeover ~= false
end

-- Blizzard's windows: the addon each is in, its frame's name, and ours.
local WINDOWS = {
    {
        addon = "Blizzard_MacroUI",
        frame = "MacroFrame",
        Enabled = function() return Takeover:Enabled() end,
        Open = function() addon.BankUI:Show() end,
    },
    {
        addon = "Blizzard_BindingUI",
        frame = "KeyBindingFrame",
        Enabled = function() return Takeover:KeysEnabled() end,
        Open = function() addon.KeyList:OpenGameKeys() end,
    },
}

local function hide(frame)
    if HideUIPanel then
        HideUIPanel(frame)
    else
        frame:Hide()
    end
end

local swapTimer = CreateFrame("Frame")
swapTimer:Hide()
swapTimer:SetScript("OnUpdate", function(frame)
    frame:Hide()
    Takeover:Swap()
end)
Takeover.swapTimer = swapTimer

-- Closes Blizzard's window (shown invisible by the hook) and opens ours.
function Takeover:Swap()
    local window = self.swapping
    self.swapping = nil
    local frame = window and _G[window.frame]
    if not frame then
        return
    end
    frame:SetAlpha(1)
    if not frame:IsShown() then
        return
    end
    local menuShown = GameMenuFrame and GameMenuFrame:IsShown()
    hide(frame)
    if GameMenuFrame and GameMenuFrame:IsShown() and not menuShown then
        hide(GameMenuFrame)
    end
    window.Open()
end

local function onShow(window, frame)
    if Takeover.passThrough or not window.Enabled() or (IsShiftKeyDown and IsShiftKeyDown()) then
        return
    end
    local other = Takeover.swapping
    if other and other ~= window then
        _G[other.frame]:SetAlpha(1)
    end
    frame:SetAlpha(0)
    Takeover.swapping = window
    swapTimer:Show()
end

-- Each window that is loaded, once.
Takeover.hooked = {}
function Takeover:Hook()
    for _, window in ipairs(WINDOWS) do
        local frame = _G[window.frame]
        if frame and not self.hooked[window.frame] then
            self.hooked[window.frame] = true
            frame:HookScript("OnShow", function(shown) onShow(window, shown) end)
        end
    end
end

-- PLAYER_LOGIN: either may already be loaded (another addon).
function Takeover:Initialize()
    self:Hook()
end

-- ADDON_LOADED.
function Takeover:AddonLoaded(name)
    for _, window in ipairs(WINDOWS) do
        if name == window.addon then
            self:Hook()
        end
    end
end

function Takeover:OpenBlizzard()
    if not ShowMacroFrame then
        addon:Print("Blizzard's macro window is not available.")
        return
    end
    self.passThrough = true
    ShowMacroFrame()
    self.passThrough = nil
end

function Takeover:OpenBlizzardKeys()
    if KeyBindingFrame_LoadUI then
        KeyBindingFrame_LoadUI()
    end
    if not (KeyBindingFrame and ShowUIPanel) then
        addon:Print("Blizzard's key bindings window is not available.")
        return
    end
    self.passThrough = true
    ShowUIPanel(KeyBindingFrame)
    self.passThrough = nil
end

-- /qmb takeover [on | off]
function Takeover:Command(argument)
    if not Macros.db then
        return
    end
    if argument == "on" or argument == "off" then
        Macros.db.settings.takeover = argument == "on"
        addon.Settings:Refresh()
    elseif argument ~= "" then
        addon:Print("Usage: /qmb takeover on | off.")
        return
    end
    addon:Print(self:Enabled()
        and "/macro opens the Macro Bank (hold Shift, or /qmb blizzard, for Blizzard's window)."
        or "/macro opens Blizzard's macro window (/qmb opens the Macro Bank).")
end
