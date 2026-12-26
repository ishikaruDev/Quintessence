local addon = WMacroCompiler
local AceGUI = LibStub("AceGUI-3.0")
local Theme = addon.Theme

-- Template-list row colours. A row's plate takes its hue from its color
-- divided by classScale (PlateTint): the plate's own light darkens it.
addon.RowPalette = {
    -- selected = { 0.13, 0.26, 0.47 }, -- dark steel blue
    selected = { 0.08, 0.35, 0.30 }, -- lighter pine green
    error = { 0.40, 0.07, 0.07 }, -- dark red
    header = { 0.07, 0.07, 0.09 }, -- category headers
    general = { 0.17, 0.17, 0.17 }, -- GENERAL scope rows
    classScale = 0.45, -- darkened class color for normal rows
    disabledScale = 0.10, -- even darker for disabled templates
    hoverAlpha = 0.28, -- the hovered row's plate (selected: full)
    errorPlate = { 0.95, 0.22, 0.23 }, -- the plate of a row in error
}

-- The raw (unscaled) class color for a scope, or false for GENERAL / unknown
-- scopes. Shared by TemplateRowColor (selected-row fill) and the row's
-- hover tint, so both agree on what "this row's class color" means.
function addon.ClassColor(scope)
    return scope ~= "GENERAL" and RAID_CLASS_COLORS and RAID_CLASS_COLORS[scope]
end

-- Background color for a template row. Priority: error > selected > resting.
-- Resting (unselected, non-error) rows return nil -- no fill at all, so the
-- class-color wash only ever shows up on the one row that's actually
-- selected.
function addon.TemplateRowColor(scope, isError, isSelected, isDisabled)
    local palette = addon.RowPalette
    if isError then
        return unpack(palette.error)
    end
    if isSelected then
        local color = addon.ClassColor(scope)
        local scale = isDisabled and palette.disabledScale or palette.classScale
        if color then
            return color.r * scale, color.g * scale, color.b * scale
        end
        return unpack(palette.selected) -- GENERAL scope: no class to color by
    end
    return nil -- intentional: resting rows are unfilled
end

--[[-----------------------------------------------------------------------------
WMC-ListRow widget: one row in the template list.

A plain Button with an optional collapse toggle (category headers: the
theme's gold arrows), an optional clickable icon (templates; black square when
no icon is set) in a metal rim, and a left-justified label. The
rim turns gold while the row is hovered or selected (SetSelected). A template
row lies on the painted plate, in its class's hue, while selected, on a red one
while in error (SetError), and on a faint one while hovered. A header has no
plate: a quiet rule runs from its name to the row's end.

A template's key, when it has one, ends the row on a small cap (SetKeyText,
as an action button's hotkey); the label then stops short of it, a long
name cut with "...".

Callbacks: OnClick, OnRightClick, OnIconClick, OnToggle, OnEnter, OnLeave.
-------------------------------------------------------------------------------]]
local Type, Version = "WMC-ListRow", 7

local ROW_HEIGHT = 26      -- category headers (no icon)
local ICON_ROW_HEIGHT = 32 -- template rows
local ICON_SIZE = 26       -- the icon with its rim
local ICON_RIM = 2         -- the rim, over the icon's edge
-- Left inset for row content (header toggles, the label's right end).
local PADDING = 3
-- The icon's left inset; equals its vertical padding so the icon is
-- uniformly padded, clear of the row frame's rim.
local ICON_PADDING = (ICON_ROW_HEIGHT - ICON_SIZE) / 2
local PLATE_INSET = 1        -- the plate's, from the row's top and bottom
local RULE_GAP, RULE_MIN = 8, 24 -- a header's rule: after its name; a shorter one is left out
local TOGGLE_SIZE = 12
local KEY_GAP = 4            -- between the label and the key
local KEY_CAP_PAD, KEY_CAP_HEIGHT = 7, 20 -- the key's small cap, round its letters
local BLACK_SQUARE = "Interface\\Buttons\\WHITE8X8"
-- Same corner-notch crop as UI.lua's editor icon (see comment there),
-- applied here so the small row icons read as squares too.
local ICON_ZOOM = 0.08

-- The drawn plate is grey light: the vertex colour that gives it the hue of
-- the row color r, g, b.
local function PlateTint(r, g, b)
    local scale = addon.RowPalette.classScale
    return math.min(1, r / scale), math.min(1, g / scale), math.min(1, b / scale)
end

-- The icon's rim: grey metal at rest, gold while hovered or selected.
local function UpdateRim(self)
    Theme.PlacePiece(self.rim, (self.hovered or self.selected) and "icon-slot" or "icon-slot-dull", self.iconButton)
end

-- The plate: full while selected or in error, faint while hovered, none at
-- rest or on category headers (rows without an icon).
local function UpdatePlate(self)
    local palette = addon.RowPalette
    local full = self.selected or self.error
    if not self.iconShown or not (full or self.hovered) then
        self.plate:Hide()
        return
    end
    local r, g, b
    if self.error then
        r, g, b = unpack(palette.errorPlate)
    elseif full and self.fillColor then
        r, g, b = PlateTint(unpack(self.fillColor))
    else
        local scale, glow = palette.classScale, self.hoverColor
        r, g, b = PlateTint(glow[1] * scale, glow[2] * scale, glow[3] * scale)
    end
    self.plate:SetVertexColor(r, g, b, full and 1 or palette.hoverAlpha)
    self.plate:Show()
end

local function Row_OnClick(frame, button)
    if button == "RightButton" then
        frame.obj:Fire("OnRightClick")
    else
        frame.obj:Fire("OnClick")
    end
end

local function Row_OnEnter(frame)
    local self = frame.obj
    self.hovered = true
    UpdateRim(self)
    UpdatePlate(self)
    self:Fire("OnEnter")
end

local function Row_OnLeave(frame)
    local self = frame.obj
    self.hovered = false
    UpdateRim(self)
    UpdatePlate(self)
    self:Fire("OnLeave")
end

local function Toggle_OnClick(frame)
    frame.obj:Fire("OnToggle")
end

local function Icon_OnClick(frame)
    frame.obj:Fire("OnIconClick")
end

-- Re-anchors the row's children according to indent, toggle and icon
-- visibility: [indent][padding][toggle][icon][label].
local function LayoutRow(self)
    local left = self.indent + (self.iconShown and ICON_PADDING or PADDING)
    if self.toggleShown then
        self.toggle:ClearAllPoints()
        self.toggle:SetPoint("LEFT", self.frame, "LEFT", left + 2, 0)
        left = left + 17
    end
    if self.iconShown then
        self.iconButton:ClearAllPoints()
        self.iconButton:SetPoint("LEFT", self.frame, "LEFT", left, 0)
        left = left + ICON_SIZE + 4
    end
    self.label:ClearAllPoints()
    self.label:SetPoint("LEFT", self.frame, "LEFT", left, 0)
    if self.keyShown then
        self.keyCap:SetWidth(math.ceil(self.keyLabel:GetStringWidth() or 0) + 2 * KEY_CAP_PAD)
        self.label:SetPoint("RIGHT", self.keyCap, "LEFT", -KEY_GAP, 0)
    else
        self.label:SetPoint("RIGHT", self.frame, "RIGHT", -PADDING, 0)
    end
    local start = left + math.ceil(self.label:GetStringWidth() or 0) + RULE_GAP
    local width = type(self.frame.width) == "number" and self.frame.width or self.frame:GetWidth() or 0
    if not self.iconShown and width - PADDING - 1 - start >= RULE_MIN then
        self.rule:ClearAllPoints()
        self.rule:SetPoint("LEFT", self.frame, "LEFT", start, 0)
        self.rule:SetPoint("RIGHT", self.frame, "RIGHT", -PADDING - 1, 0)
        self.rule:Show()
    else
        self.rule:Hide()
    end
end

local methods = {
    ["OnAcquire"] = function(self)
        self:SetHeight(ROW_HEIGHT)
        self.indent = 0
        self.toggleShown = false
        self.iconShown = false
        self.hovered = false
        self.selected = false
        self.error = false
        self.fillColor = nil
        self.hoverColor = { 1, 1, 1 } -- reset; class rows recolor via SetHoverColor
        UpdateRim(self)
        UpdatePlate(self)
        self.toggle:Hide()
        self.iconButton:Hide()
        self.label:SetText("")
        self.label:SetTextColor(unpack(Theme.colors.text))
        self.keyShown = false
        self.keyLabel:SetText("")
        self.keyCap:Hide()
        self.frame:EnableMouse(true)
        LayoutRow(self)
    end,

    -- The key at the row's end (nil or "": none).
    ["SetKeyText"] = function(self, text)
        self.keyShown = text ~= nil and text ~= ""
        self.keyLabel:SetText(text or "")
        if self.keyShown then
            self.keyCap:Show()
        else
            self.keyCap:Hide()
        end
        LayoutRow(self)
    end,

    ["SetText"] = function(self, text)
        self.label:SetText(text)
        LayoutRow(self)
    end,

    ["OnWidthSet"] = function(self, width)
        self.frame.width = width
        LayoutRow(self)
    end,

    ["SetTextColor"] = function(self, r, g, b)
        self.label:SetTextColor(r, g, b)
    end,

    -- The hovered row's plate takes this color's hue. Defaults back to white
    -- on every OnAcquire.
    ["SetHoverColor"] = function(self, r, g, b)
        self.hoverColor = { r or 1, g or 1, b or 1 }
        UpdatePlate(self)
    end,

    -- The selected template's row: its icon rim stays gold, and it
    -- lies on its plate.
    ["SetSelected"] = function(self, selected)
        self.selected = selected and true or false
        UpdateRim(self)
        UpdatePlate(self)
    end,

    -- A template in error lies on a red plate.
    ["SetError"] = function(self, isError)
        self.error = isError and true or false
        UpdatePlate(self)
    end,

    -- The selected row's color (addon.TemplateRowColor); nil: none.
    ["SetRowBackground"] = function(self, r, g, b)
        self.fillColor = r and { r, g, b } or nil
        UpdatePlate(self)
    end,

    ["SetIndent"] = function(self, pixels)
        self.indent = pixels or 0
        LayoutRow(self)
    end,

    -- expanded=true/false shows the arrow toggle (down = open, right =
    -- collapsed); nil hides it.
    ["SetExpanded"] = function(self, expanded)
        if expanded == nil then
            self.toggleShown = false
            self.toggle:Hide()
        else
            self.toggleShown = true
            local piece = expanded and "arrow-down" or "arrow-right"
            local width, height = Theme.PieceSize(piece)
            Theme.SetPiece(self.toggleArt, piece)
            self.toggleArt:SetWidth(width)
            self.toggleArt:SetHeight(height)
            self.toggle:Show()
        end
        LayoutRow(self)
    end,

    -- Template icon; nil shows the black-square placeholder; false hides the
    -- icon button entirely (category headers). coords, when given, is a
    -- {left, right, top, bottom} texcoord quad (the class-icon fallback's
    -- sprite-sheet slice) used verbatim instead of the custom-icon crop.
    ["SetRowIcon"] = function(self, path, coords)
        if path == false then
            self.iconShown = false
            self.iconButton:Hide()
            self:SetHeight(ROW_HEIGHT)
        else
            self.iconShown = true
            self:SetHeight(ICON_ROW_HEIGHT)
            if path then
                self.iconTexture:SetTexture(path)
                if coords then
                    self.iconTexture:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
                else
                    self.iconTexture:SetTexCoord(ICON_ZOOM, 1 - ICON_ZOOM, ICON_ZOOM, 1 - ICON_ZOOM)
                end
                self.iconTexture:SetVertexColor(1, 1, 1, 1)
            else
                self.iconTexture:SetTexture(BLACK_SQUARE)
                self.iconTexture:SetTexCoord(0, 1, 0, 1)
                self.iconTexture:SetVertexColor(0.10, 0.10, 0.10, 1)
            end
            self.iconButton:Show()
        end
        LayoutRow(self)
        UpdatePlate(self)
    end,
}

local function Constructor()
    local frame = CreateFrame("Button", nil, UIParent)
    frame:Hide()
    frame:SetHeight(ROW_HEIGHT)
    frame:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    frame:SetScript("OnClick", Row_OnClick)
    frame:SetScript("OnEnter", Row_OnEnter)
    frame:SetScript("OnLeave", Row_OnLeave)

    -- Under the label; the icon (a child frame) is above it.
    local plate = Theme.CreateSlice(frame, "BACKGROUND")
    plate:SetOutset(0, 0, -PLATE_INSET, -PLATE_INSET)
    plate:SetPiece("selection")
    plate:Hide()
    local rule = Theme.CreateRule(frame)
    rule:Hide()

    local toggle = CreateFrame("Button", nil, frame)
    toggle:SetWidth(TOGGLE_SIZE + 4)
    toggle:SetHeight(TOGGLE_SIZE + 4)
    toggle:SetScript("OnClick", Toggle_OnClick)
    toggle:SetScript("OnEnter", Row_OnEnter)
    toggle:SetScript("OnLeave", Row_OnLeave)
    toggle:Hide()
    local toggleArt = toggle:CreateTexture(nil, "ARTWORK")
    toggleArt:SetPoint("CENTER", toggle, "CENTER", 0, 0)

    local iconButton = CreateFrame("Button", nil, frame)
    iconButton:SetWidth(ICON_SIZE)
    iconButton:SetHeight(ICON_SIZE)
    iconButton:SetScript("OnClick", Icon_OnClick)
    iconButton:SetScript("OnEnter", Row_OnEnter)
    iconButton:SetScript("OnLeave", Row_OnLeave)
    iconButton:Hide()

    local iconTexture = iconButton:CreateTexture(nil, "ARTWORK")
    iconTexture:SetPoint("TOPLEFT", iconButton, "TOPLEFT", ICON_RIM, -ICON_RIM)
    iconTexture:SetPoint("BOTTOMRIGHT", iconButton, "BOTTOMRIGHT", -ICON_RIM, ICON_RIM)
    local rim = iconButton:CreateTexture(nil, "OVERLAY")

    local label = frame:CreateFontString(nil, "OVERLAY", "QuintessenceFontHighlight")
    label:SetJustifyH("LEFT")
    label:SetJustifyV("MIDDLE")
    -- (one line: a long name is cut, not wrapped under the key)
    if label.SetWordWrap then
        label:SetWordWrap(false)
    end

    local keyCap = CreateFrame("Frame", nil, frame)
    keyCap:SetHeight(KEY_CAP_HEIGHT)
    keyCap:SetPoint("RIGHT", frame, "RIGHT", -ICON_PADDING - 2, 0)
    Theme.CreateSlice(keyCap, "BACKGROUND"):SetPiece("key-small")
    keyCap:Hide()
    local keyLabel = keyCap:CreateFontString(nil, "OVERLAY", "QuintessenceFontHighlightSmall")
    keyLabel:SetPoint("CENTER", keyCap, "CENTER", 0, Theme.CAP_FACE)
    keyLabel:SetTextColor(unpack(Theme.colors.text))

    local widget = {
        frame = frame,
        plate = plate,
        rule = rule,
        toggle = toggle,
        toggleArt = toggleArt,
        iconButton = iconButton,
        iconTexture = iconTexture,
        rim = rim,
        keyCap = keyCap,
        label = label,
        keyLabel = keyLabel,
        indent = 0,
        toggleShown = false,
        iconShown = false,
        type = Type,
    }
    toggle.obj, iconButton.obj, frame.obj = widget, widget, widget
    for method, func in pairs(methods) do
        widget[method] = func
    end

    return AceGUI:RegisterAsWidget(widget)
end

AceGUI:RegisterWidgetType(Type, Constructor, Version)
