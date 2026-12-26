local addon = WMacroCompiler
local AceGUI = LibStub("AceGUI-3.0")
local Theme = addon.Theme
local Keys = addon.Keys

--[[-----------------------------------------------------------------------------
KeyPrompt (addon.KeyPrompt): binding a key to a template or a bank macro,
opened by a right-click on a template's row, or the bank macro menu's "Key
binding...". A popup in the dialogs' look
(Theme.CreatePopupLook), over the window the row is in:

  Key binding ---------------------------------------------------
  [icon] sample_template_2
         Press a key or a mouse button. Escape closes.
  Now [Alt-F]
  [ ] Rogue only        [ ] Subtlety only
  (the first for a General template's only)
  Alt-F set. It overrides your binding: Action Button 3.
  [Clear]                                                    [Close]

A key pressed while it is open is bound at once at the level the boxes say
(Keys:Set), replacing the template's key at that level; what the key had
before is said under the boxes. Middle, 4th and 5th mouse buttons and the
wheel count as keys (a click on the popup itself); left and right clicks
are for its boxes and buttons. Clear removes the key at that level.
Escape, Close or a click outside closes it.

  KeyPrompt:Open(kind, id, name, owner), :Close(), :Cancel(), :IsShown()
  KeyPrompt:Press(key)   a key as the client names it, without modifiers
                         (the held ones are added)
-------------------------------------------------------------------------------]]
local KeyPrompt = {}
addon.KeyPrompt = KeyPrompt

local PAD = Theme.POPUP_PAD
local WIDTH = 350
local BUTTON_W = 96
local BUTTON_H = 26
local BOX_H = 26

local NAME_TOP = Theme.POPUP_CONTENT_TOP
local HINT_TOP = NAME_TOP + 20
local ICON = 34           -- with its rim, two units thick
local ICON_ROOM = ICON + 9
local NOW_TOP = NAME_TOP + ICON + 11
local CAP_H = 30
local CAP_MIN_W, CAP_PAD = 70, 16
local BOXES_TOP = NOW_TOP + CAP_H + 8
local SPEC_X = 130        -- the second box, right of the first
local GAP = 10
local STATUS_LINE = 13      -- QuintessenceFontHighlightSmall's line, for a status not yet measured
-- The height follows the content:
-- the status only when there is one; it grows downward
-- from its top, which stays put.

local ERROR_COLOR = "|cffff6060"
-- A key's cap, by what the key runs.
local CAPS = { template = "key-template", macro = "key-macro" }

-- Keys that only modify another.
local MODIFIER_KEYS = { LSHIFT = true, RSHIFT = true, LCTRL = true, RCTRL = true, LALT = true, RALT = true,
    UNKNOWN = true }
local MOUSE_KEYS = { MiddleButton = "BUTTON3", Button4 = "BUTTON4", Button5 = "BUTTON5" }

local function held()
    return ((IsAltKeyDown and IsAltKeyDown()) and "ALT-" or "")
        .. ((IsControlKeyDown and IsControlKeyDown()) and "CTRL-" or "")
        .. ((IsShiftKeyDown and IsShiftKeyDown()) and "SHIFT-" or "")
end

-- Shared with the bind mode (BindMode.lua).
KeyPrompt.Held, KeyPrompt.MODIFIER_KEYS = held, MODIFIER_KEYS

local function Frame_OnKeyDown(frame, key)
    if key == "ESCAPE" then
        KeyPrompt:Cancel()
    elseif not MODIFIER_KEYS[key] then
        KeyPrompt:Press(key)
    end
end

local function Frame_OnMouseDown(frame, button)
    if MOUSE_KEYS[button] then
        KeyPrompt:Press(MOUSE_KEYS[button])
    end
end

local function Frame_OnMouseWheel(frame, delta)
    KeyPrompt:Press(delta > 0 and "MOUSEWHEELUP" or "MOUSEWHEELDOWN")
end

local function makeButton(parent, text, onClick)
    local button = AceGUI:Create("WMC-Button")
    button.frame:SetParent(parent)
    button:SetText(text)
    button:SetWidth(BUTTON_W)
    button:SetHeight(BUTTON_H)
    button:SetCallback("OnClick", onClick)
    return button
end

local function makeBox(parent, onChange)
    local box = AceGUI:Create("WMC-CheckBox")
    box.frame:SetParent(parent)
    box:SetWidth(WIDTH - 2 * PAD)
    box:SetCallback("OnValueChanged", function(_, _, checked)
        onChange(checked)
    end)
    return box
end

local function line(parent, font, top)
    local text = parent:CreateFontString(nil, "OVERLAY", font)
    text:SetPoint("TOPLEFT", parent, "TOPLEFT", PAD, -top)
    text:SetWidth(WIDTH - 2 * PAD)
    text:SetJustifyH("LEFT")
    return text
end

function KeyPrompt:Build()
    if self.frame then
        return
    end
    local frame = CreateFrame("Frame", "QuintessenceKeyPrompt", UIParent)
    frame:Hide()
    frame:SetFrameStrata("FULLSCREEN_DIALOG")
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:SetWidth(WIDTH)
    if frame.EnableKeyboard then
        frame:EnableKeyboard(true)
    end
    frame:SetScript("OnKeyDown", Frame_OnKeyDown)
    frame:SetScript("OnMouseDown", Frame_OnMouseDown)
    if frame.EnableMouseWheel then
        frame:EnableMouseWheel(true)
    end
    frame:SetScript("OnMouseWheel", Frame_OnMouseWheel)
    self.frame = frame

    local catcher = CreateFrame("Frame", nil, UIParent)
    catcher:Hide()
    catcher:SetFrameStrata("FULLSCREEN_DIALOG")
    catcher:SetAllPoints(UIParent)
    catcher:EnableMouse(true)
    catcher:SetScript("OnMouseDown", function() KeyPrompt:Cancel() end)
    self.catcher = catcher

    Theme.CreatePopupLook(self, frame, "Key binding")

    -- Texts on a frame of their own, raised with the other children.
    local texts = CreateFrame("Frame", nil, frame)
    texts:SetAllPoints(frame)
    self.texts = texts
    self.nameText = line(texts, "QuintessenceFontNormalLarge", NAME_TOP)
    self.nameText:SetTextColor(unpack(Theme.colors.ink))
    self.hintText = line(texts, "QuintessenceFontHighlightSmall", HINT_TOP)
    self.hintText:SetTextColor(unpack(Theme.colors.dim))
    self.hintText:SetText("Press a key or a mouse button. Escape closes.")
    local icon = CreateFrame("Frame", nil, texts)
    icon:SetWidth(ICON)
    icon:SetHeight(ICON)
    icon:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -NAME_TOP)
    icon.texture = icon:CreateTexture(nil, "ARTWORK")
    icon.texture:SetPoint("TOPLEFT", icon, "TOPLEFT", 2, -2)
    icon.texture:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", -2, 2)
    local rim = Theme.CreateSlice(icon, "OVERLAY")
    rim:SetHollow(true)
    rim:SetPiece("icon-slot")
    self.icon = icon
    -- "Now", then the key on its cap, in its owner's colour, then who has it here.
    self.nowText = line(texts, "QuintessenceFontNormal", NOW_TOP + (CAP_H - 14) / 2 - Theme.CAP_FACE + 1)
    local cap = CreateFrame("Frame", nil, texts)
    cap:SetHeight(CAP_H)
    cap.slice = Theme.CreateSlice(cap, "BACKGROUND")
    cap.text = Theme.CreateCapText(cap)
    self.cap = cap
    local holder = texts:CreateFontString(nil, "OVERLAY", "QuintessenceFontHighlightSmall")
    holder:SetPoint("LEFT", cap, "RIGHT", 8, Theme.CAP_FACE)
    holder:SetPoint("RIGHT", frame, "RIGHT", -PAD, 0)
    holder:SetJustifyH("LEFT")
    holder:SetTextColor(unpack(Theme.colors.dim))
    self.holderText = holder
    self.statusText = line(texts, "QuintessenceFontHighlightSmall", BOXES_TOP)
    self.statusText:SetJustifyV("TOP")

    self.classBox = makeBox(frame, function(checked)
        if not checked then
            self.specBox:SetValue(false)
        end
        self:SetStatus("")
        self:Refresh()
    end)
    self.specBox = makeBox(frame, function(checked)
        if checked and self.classBox.frame:IsShown() then
            self.classBox:SetValue(true)
        end
        self:SetStatus("")
        self:Refresh()
    end)

    self.clearButton = makeButton(frame, "Clear", function() self:ClearKey() end)
    self.closeButton = makeButton(frame, CLOSE or "Close", function() self:Cancel() end)
end

-- The icon of what the key runs, with its name beside it; a flag or one of
-- Quintessence's own actions has none.
function KeyPrompt:ShowIcon()
    local texture, left, right, top, bottom
    if self.kind == "template" then
        local scope, name = self.id:match("^([^:]+):(.+)$")
        texture, left, right, top, bottom = addon.UI:TemplateIcon(scope, name)
    elseif self.kind == "macro" then
        local record = addon.Bank:Get(self.id)
        texture = record and record.icon or addon.Macros.DEFAULT_ICON
        left, right, top, bottom = 0.08, 0.92, 0.08, 0.92
    end
    local x = PAD
    if texture then
        self.icon.texture:SetTexture(texture)
        self.icon.texture:SetTexCoord(left, right, top, bottom)
        self.icon:Show()
        x = PAD + ICON_ROOM
    else
        self.icon:Hide()
    end
    for text, y in pairs({ [self.nameText] = NAME_TOP, [self.hintText] = HINT_TOP }) do
        text:ClearAllPoints()
        text:SetPoint("TOPLEFT", self.frame, "TOPLEFT", x, -y)
        text:SetWidth(WIDTH - PAD - x)
    end
end

-- Places the status (when there is one) and the buttons under the boxes,
-- and sizes the popup to them.
function KeyPrompt:Layout()
    local frame = self.frame
    local y = BOXES_TOP + BOX_H + GAP
    local status = self.statusText
    if (status:GetText() or "") ~= "" then
        status:ClearAllPoints()
        status:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -y)
        status:Show()
        local height = status:GetStringHeight()
        if type(height) ~= "number" or height <= 0 then
            height = STATUS_LINE * math.ceil(#status:GetText() / 52)
        end
        y = y + math.ceil(height) + GAP
    else
        status:Hide()
    end
    y = y - GAP + Theme.POPUP_BUTTON_GAP
    for _, button in ipairs({ { self.clearButton, PAD }, { self.closeButton, WIDTH - PAD - BUTTON_W } }) do
        button[1].frame:ClearAllPoints()
        button[1].frame:SetPoint("TOPLEFT", frame, "TOPLEFT", button[2], -y)
    end
    local height = y + BUTTON_H + Theme.POPUP_BOTTOM
    frame:SetHeight(height)
end

function KeyPrompt:IsShown()
    return self.frame ~= nil and self.frame:IsShown()
end

-- The level the boxes say: "SPEC", "CLASS" or "ALL".
function KeyPrompt:Scope()
    if self.specBox:GetValue() then
        return "SPEC"
    end
    if self.home or self.classBox:GetValue() then
        return "CLASS"
    end
    return "ALL"
end

function KeyPrompt:SetStatus(text)
    self.statusText:SetText(text or "")
    if self:IsShown() then
        self:Layout()
    end
end

function KeyPrompt:Refresh()
    local kind, id = self.kind, self.id
    self.nameText:SetText(self.name)
    self:ShowIcon()
    local class = select(2, UnitClass("player"))
    local spec = addon.State and addon.State.values.PLAYER_SPEC
    local specX = PAD
    if self.home then
        self.classBox.frame:Hide()
    else
        self.classBox:SetLabel(addon.Bank.SectionName(class) .. " only")
        self.classBox.frame:ClearAllPoints()
        self.classBox.frame:SetPoint("TOPLEFT", self.frame, "TOPLEFT", PAD, -BOXES_TOP)
        self.classBox.frame:Show()
        specX = PAD + SPEC_X
    end
    self.classBox:SetWidth(SPEC_X)
    self.specBox:SetWidth(WIDTH - PAD - specX)
    self.specBox:SetLabel(spec and (addon.BankUI.SpecName(spec) .. " only") or "Spec only (no talents yet)")
    self.specBox:SetDisabled(spec == nil or self.blocked)
    self.classBox:SetDisabled(self.blocked)
    self.specBox.frame:ClearAllPoints()
    self.specBox.frame:SetPoint("TOPLEFT", self.frame, "TOPLEFT", specX, -BOXES_TOP)
    self.specBox.frame:Show()
    self:Layout()

    local key = not self.blocked and Keys:KeyAt(kind, id, self:Scope())
    self.cap:Hide()
    self.holderText:SetText("")
    if self.blocked then
        self.nowText:SetText("")
    elseif key then
        self.nowText:SetText("Now")
        local cap = self.cap
        cap.slice:SetPiece(CAPS[kind] or "key-quintessence")
        cap.text:SetText(Keys.KeyText(key))
        cap:SetWidth(math.max(CAP_MIN_W, math.ceil(cap.text:GetStringWidth() or 0) + CAP_PAD))
        cap:ClearAllPoints()
        cap:SetPoint("TOPLEFT", self.frame, "TOPLEFT",
            PAD + math.ceil(self.nowText:GetStringWidth() or 0) + 8, -NOW_TOP)
        cap:Show()
        local holder, level = Keys:HolderOf(key)
        if holder ~= self.name then
            self.holderText:SetText("(here " .. (holder and (Keys.LevelName(level) .. "'s " .. holder) or "nothing")
                .. " has it)")
        end
    else
        self.nowText:SetText(Theme.ShadeCode(0.53) .. "No key at this level.|r")
    end
    self.clearButton:SetDisabled(not key)
end

function KeyPrompt:Press(key)
    if not self:IsShown() or self.blocked then
        return
    end
    local full = Keys.Normalize(held() .. key)
    local done, taken = Keys:Set(self.kind, self.id, full, self:Scope())
    if not done then
        self:SetStatus(ERROR_COLOR .. tostring(taken) .. "|r")
        return
    end
    local text = Keys.KeyText(full) .. " set."
    if taken then
        text = text .. " It was " .. taken .. "'s."
    end
    local blizzard = Keys.BlizzardAction(full)
    if blizzard then
        text = text .. " It overrides your binding: " .. blizzard .. "."
    end
    if addon:IsInCombat() then
        text = text .. " It takes effect when combat ends."
    end
    self:SetStatus(Theme.ColorCode(Theme.colors.done) .. text .. "|r")
    self:Refresh()
end

function KeyPrompt:ClearKey()
    if Keys:Clear(self.kind, self.id, self:Scope()) > 0 then
        self:SetStatus(Theme.ColorCode(Theme.colors.done) .. "Removed.|r")
    end
    self:Refresh()
end

-- Child levels don't follow a later change of the parent's: set each.
local function setLevels(self, level)
    self.body:SetFrameLevel(level + 1)
    local childLevel = level + 3
    self.texts:SetFrameLevel(childLevel)
    self.cap:SetFrameLevel(childLevel)
    self.icon:SetFrameLevel(childLevel)
    for _, widget in ipairs({ self.classBox, self.specBox, self.clearButton, self.closeButton }) do
        -- Created on UIParent by AceGUI: set the strata, don't inherit it.
        widget.frame:SetFrameStrata(self.frame:GetFrameStrata())
        widget.frame:SetFrameLevel(childLevel)
    end
end

-- kind "template" | "macro", id its template id | bank id, name what the
-- popup calls it, owner the window it goes over (nil: the Compiler's).
-- options.level: the level whose key it shows first (the key list's row;
-- default: the level of its key here); options.onClose: called once when
-- it closes (the key list comes back).
function KeyPrompt:Open(kind, id, name, owner, options)
    options = options or {}
    self:Build()
    local Dialog = addon.Dialog
    Dialog:Cancel()
    addon.MuteDialog:Cancel()
    addon.IconPicker:Cancel()
    addon.Menu:Close()
    Dialog.ReleaseKeyboard()
    addon.Tooltip:Hide()

    self.kind, self.id, self.name = kind, id, name
    local canBind, why = Keys:CanBind(kind, id)
    self.blocked = not canBind
    self.home = Keys:HomeOf(kind, id)
    -- The boxes start at the level of its key here, if it has one.
    local level = options.level
    if not level or (level:find(":") and level ~= Keys.SpecLevel()) then
        level = select(2, Keys:KeyFor(kind, id))
    end
    self.onClose = options.onClose
    self.specBox:SetValue(level ~= nil and level:find(":") ~= nil)
    self.classBox:SetValue(level ~= nil and level ~= "ALL")
    self:SetStatus(canBind and "" or (ERROR_COLOR .. tostring(why) .. "|r"))

    owner = owner or Dialog.mainOwner
    local ownerLevel = Dialog.OwnerLevel(owner)
    if owner then
        if not self.veil or self.veil:GetParent() ~= owner then
            self.veil = Dialog.CreateVeil(owner)
        end
        self.veil:SetFrameLevel(ownerLevel + Dialog.LEVEL_VEIL)
        self.veil:Show()
    end
    local frame = self.frame
    Theme.ScalePopup(frame)
    frame:SetFrameStrata("FULLSCREEN_DIALOG")
    frame:SetFrameLevel(ownerLevel + Dialog.LEVEL_DIALOG)
    self.catcher:SetFrameLevel(ownerLevel + Dialog.LEVEL_DIALOG - 1)
    self.catcher:Show()
    setLevels(self, ownerLevel + Dialog.LEVEL_DIALOG)
    frame:ClearAllPoints()
    if owner and owner.IsShown and owner:IsShown() then
        frame:SetPoint("TOP", owner, "CENTER", 0, 110)
    else
        frame:SetPoint("TOP", UIParent, "CENTER", 0, 150)
    end
    self.clearButton.frame:Show()
    self.closeButton.frame:Show()
    frame:Show()
    self:Refresh()
    if PlaySound then
        PlaySound("igMainMenuOpen")
    end
end

function KeyPrompt:Close()
    if self.frame then
        self.frame:Hide()
        self.classBox.frame:Hide()
        self.specBox.frame:Hide()
        self.clearButton.frame:Hide()
        self.closeButton.frame:Hide()
    end
    if self.veil then
        self.veil:Hide()
    end
    if self.catcher then
        self.catcher:Hide()
    end
    local onClose = self.onClose
    self.onClose = nil
    if onClose then
        onClose()
    end
end

function KeyPrompt:Cancel()
    if not self:IsShown() then
        return
    end
    self:Close()
    if PlaySound then
        PlaySound("igMainMenuClose")
    end
end
