local addon = WMacroCompiler
local AceGUI = LibStub("AceGUI-3.0")
local Theme = addon.Theme

--[[-----------------------------------------------------------------------------
Small WMC-owned AceGUI widgets: WMC-Button, WMC-Spacer, WMC-TabStrip,
WMC-RowLabel, WMC-Header, WMC-Section and WMC-Window. (Input controls -- edit box,
dropdown, checkbox, icon, scroll frame -- are in Controls.lua.)

All of them own their pools: AceGUI widgets are pooled and shared with every
addon, so anything changed on one (an alignment offset, a texture) survives
its release and shows up wherever it is reused next. These are configured
once in their constructors and reset in OnAcquire. Their art comes from the
theme (Theme.lua), so the look does not depend on ElvUI or any other skin.

WMC-Button widget: every push button in the WMC window.

Styles (SetStyle): "normal" (brown), "red" (destructive: Delete), "gold" (a
page's main action: Save), "flagoff", "flagon" and "flagrival" (a flag or the
rival: a dark plate, its iris unlit, or a bone one, its iris green or red),
"choice" and "choiceon" (one of a few, and the one chosen), "onband" (dark,
for a brown band), "close" (the window's square X)
and "pinx" (the small X that removes a pin). Each style has normal, hover,
pressed and disabled art; labels are live text on a blank face.

Methods: SetText, GetText, SetDisabled, SetStyle. Callbacks: OnClick,
OnEnter, OnLeave.
Field: alignoffset -- Flow-layout alignment (see UI.lua alignWithEditBox);
reset to nil on every acquire.
-------------------------------------------------------------------------------]]
local Type, Version = "WMC-Button", 2
local HEIGHT = 26

local STYLES = {
    normal = { "button-normal", "button-hover", "button-pressed", "button-disabled" },
    red = { "red-normal", "red-hover", "red-pressed", "red-disabled" },
    gold = { "gold-normal", "gold-hover", "gold-pressed", "gold-disabled", dark = true },
    flagoff = { "flag-off", "flag-off-hover", "flag-off-pressed", "flag-off", textLeft = 14, font = "ButtonQuiet", hoverFont = "Button" },
    flagon = { "flag-on", "flag-on-hover", "flag-on-pressed", "flag-on", textLeft = 14, dark = true },
    flagrival = { "flag-rival", "flag-rival-hover", "flag-rival-pressed", "flag-rival", textLeft = 14, dark = true },
    choice = { "choice-normal", "choice-hover", "choice-pressed", "choice-normal", font = "ButtonQuiet", hoverFont = "Button" },
    choiceon = { "button-normal", "button-hover", "button-pressed", "button-normal" },
    onband = { "choice-normal", "choice-hover", "choice-pressed", "choice-normal" },
    close = { "window-close-normal", "window-close-hover", "window-close-pressed", "window-close-pressed", size = 26, noText = true },
    pinx = { "pin-x", "pin-x-hover", "pin-x-pressed", "pin-x-pressed", size = 20, noText = true },
}
addon.ButtonStyles = STYLES

-- The label on its plate (Theme.LabelY): textLeft units from its left end, or
-- in the middle.
local function placeLabel(self)
    local spec = STYLES[self.style] or STYLES.normal
    self.label:ClearAllPoints()
    local point = spec.textLeft and "TOPLEFT" or "TOP"
    self.label:SetPoint(point, self.frame, point, spec.textLeft or 0,
        Theme.LabelY(self.label, math.floor((self.frame:GetHeight() or HEIGHT) + 0.5)))
end

local function UpdateLook(self)
    local style = STYLES[self.style] or STYLES.normal
    local piece
    if self.disabled then
        piece = style[4]
    elseif self.down then
        piece = style[3]
    elseif self.hover then
        piece = style[2]
    else
        piece = style[1]
    end
    self.slice:SetPiece(piece)
end

local function OnClick(frame, ...)
    AceGUI:ClearFocus()
    if PlaySound then
        PlaySound("igMainMenuOption")
    end
    frame.obj:Fire("OnClick", ...)
end

local function OnEnter(frame)
    local self = frame.obj
    self.hover = true
    UpdateLook(self)
    self:Fire("OnEnter")
end

local function OnLeave(frame)
    local self = frame.obj
    self.hover = false
    self.down = false
    UpdateLook(self)
    self:Fire("OnLeave")
end

local function OnMouseDown(frame, button)
    local self = frame.obj
    if button == "LeftButton" and not self.disabled then
        self.down = true
        UpdateLook(self)
    end
end

local function OnMouseUp(frame)
    local self = frame.obj
    if self.down then
        self.down = false
        UpdateLook(self)
    end
end

local methods = {
    ["OnAcquire"] = function(self)
        self.alignoffset = nil
        self.hover, self.down = false, false
        self:SetStyle("normal")
        self:SetHeight(HEIGHT)
        self:SetWidth(200)
        self:SetDisabled(false)
        self:SetText("")
    end,

    ["SetText"] = function(self, text)
        self.text = text or ""
        local style = STYLES[self.style] or STYLES.normal
        self.frame:SetText(style.noText and "" or self.text)
    end,

    ["GetText"] = function(self)
        return self.text
    end,

    ["OnHeightSet"] = function(self)
        placeLabel(self)
    end,

    ["SetDisabled"] = function(self, disabled)
        self.disabled = disabled and true or false
        if self.disabled then
            self.frame:Disable()
        else
            self.frame:Enable()
        end
        UpdateLook(self)
    end,

    -- style: a key of STYLES (nil = "normal"). Sized styles (close, pinx)
    -- set their own width and height.
    ["SetStyle"] = function(self, style)
        self.style = STYLES[style] and style or "normal"
        local spec = STYLES[self.style]
        placeLabel(self)
        -- On a pale plate the name is dark, without a shadow.
        self.label:SetShadowOffset(spec.dark and 0 or 1, spec.dark and 0 or -1)
        local font = "QuintessenceFont" .. (spec.font or spec.dark and "ButtonDark" or "Button")
        self.frame:SetNormalFontObject(_G[font])
        self.frame:SetHighlightFontObject(_G[spec.hoverFont and "QuintessenceFont" .. spec.hoverFont or font])
        if spec.size then
            self:SetWidth(spec.size)
            self:SetHeight(spec.size)
        end
        if self.text then
            self.frame:SetText(spec.noText and "" or self.text)
        end
        UpdateLook(self)
    end,
}

local function Constructor()
    local frame = CreateFrame("Button", nil, UIParent)
    frame:Hide()
    frame:EnableMouse(true)
    frame:RegisterForClicks("LeftButtonUp")
    frame:SetScript("OnClick", OnClick)
    frame:SetScript("OnEnter", OnEnter)
    frame:SetScript("OnLeave", OnLeave)
    frame:SetScript("OnMouseDown", OnMouseDown)
    frame:SetScript("OnMouseUp", OnMouseUp)

    -- Live label on the blank face. The font string is created explicitly:
    -- a template-less 3.3.5 Button has none of its own.
    local label = frame:CreateFontString(nil, "OVERLAY")
    label:SetFontObject(QuintessenceFontButton)
    if frame.SetFontString then
        frame:SetFontString(label)
    end
    if frame.SetNormalFontObject then
        frame:SetNormalFontObject(QuintessenceFontButton)
        frame:SetHighlightFontObject(QuintessenceFontButton)
        frame:SetDisabledFontObject(QuintessenceFontDisable)
    end
    if frame.SetPushedTextOffset then
        frame:SetPushedTextOffset(1, -1)
    end

    local widget = {
        frame = frame,
        label = label,
        slice = Theme.CreateSlice(frame, "BACKGROUND"),
        text = "",
        style = "normal",
        type = Type,
    }
    for method, func in pairs(methods) do
        widget[method] = func
    end
    frame.obj = widget

    return AceGUI:RegisterAsWidget(widget)
end

AceGUI:RegisterWidgetType(Type, Constructor, Version)

--[[-----------------------------------------------------------------------------
WMC-Spacer widget: an empty, fixed-height block for vertical spacing in Flow
and List layouts. (A SimpleGroup with noAutoHeight would do the same, but
AceGUI never resets that flag when it re-pools the group, so it would leak
to whatever reuses it.)
-------------------------------------------------------------------------------]]
do
    local SpacerType, SpacerVersion = "WMC-Spacer", 1

    local spacerMethods = {
        ["OnAcquire"] = function(self)
            self:SetHeight(8)
            self:SetWidth(200)
        end,
    }

    local function SpacerConstructor()
        local frame = CreateFrame("Frame", nil, UIParent)
        frame:Hide()
        local widget = { frame = frame, type = SpacerType }
        for method, func in pairs(spacerMethods) do
            widget[method] = func
        end
        return AceGUI:RegisterAsWidget(widget)
    end

    AceGUI:RegisterWidgetType(SpacerType, SpacerConstructor, SpacerVersion)
end

--[[-----------------------------------------------------------------------------
WMC-TabStrip widget: a gold section tab ("TEMPLATE SOURCE") followed by a
row of mode tabs, above the template source box (§13.2).

Not AceGUI's TabGroup: that one wraps its content in its own bordered mode
and takes 60px of width from it, which fights the source TextArea's own
box. This strip is only the tab row; the caller swaps the content itself.
Tabs wrap onto extra rows when they do not fit; the widget's height follows.

The tabs stand on the top edge of the box laid out under the strip. RestOn
makes them and the caption the box's own children, drawn over it.

Methods: SetCaption(text), SetTabs({ { value = v, text = t }, ... }),
SelectTab(value) (look only -- fires nothing), GetSelected(), RestOn(box)
(the frame the strip stands on; until released).
Callback: OnTabClicked(value, tabButton).
-------------------------------------------------------------------------------]]
do
    local StripType, StripVersion = "WMC-TabStrip", 3
    local TAB_HEIGHT = 24
    local ROW_GAP = 0
    local TAB_GAP = 0
    local TEXT_PADDING = 22 -- at each end of a tab
    local TAB_MIN = 62
    local CAPTION_GAP = 16
    local LEVEL_ABOVE = 4 -- above the strip, or the box it stands on

    local function TabLook(button)
        local piece = button.selected and "tab-selected" or button.hovered and "tab-hover" or "tab-normal"
        button.slice:SetPiece(piece)
        button.label:SetTextColor(unpack((button.selected or button.hovered) and Theme.colors.ink or Theme.colors.label))
    end

    local function Tab_OnClick(button)
        button.obj:Fire("OnTabClicked", button.value, button)
    end

    local function Tab_OnEnter(button)
        button.hovered = true
        TabLook(button)
    end

    local function Tab_OnLeave(button)
        button.hovered = false
        TabLook(button)
    end

    local function createTab(self)
        local button = CreateFrame("Button", nil, self.box or self.frame)
        button:SetHeight(TAB_HEIGHT)
        button:RegisterForClicks("LeftButtonUp")
        button:SetScript("OnClick", Tab_OnClick)
        button:SetScript("OnEnter", Tab_OnEnter)
        button:SetScript("OnLeave", Tab_OnLeave)
        button.obj = self
        button.slice = Theme.CreateSlice(button, "BACKGROUND")
        local label = button:CreateFontString(nil, "OVERLAY", "QuintessenceFontHighlight")
        label:SetPoint("TOP", button, "TOP", 0, Theme.LabelY(label, TAB_HEIGHT))
        button.label = label
        TabLook(button)
        return button
    end

    -- insideParentLayout: called from OnWidthSet, i.e. while the parent's
    -- List/Flow layout is placing us -- it reads our height right after
    -- SetWidth, so it must not be asked to lay out again from in here.
    local function Layout(self, insideParentLayout)
        -- AceGUI's SetFullWidth puts "fill" in self.width until a layout
        -- gives the strip its real width.
        local width = type(self.width) == "number" and self.width or self.frame:GetWidth() or 0
        local x = 0
        if self.captionText and self.captionText ~= "" then
            -- measured again, like the tabs below: it may have been measured
            -- before the strip joined the window, at another scale
            self.caption:SetText(self.captionText)
            x = math.ceil(self.caption:GetWidth() or 0) + CAPTION_GAP
        end
        local startX = x
        local row = 0
        -- The parent's layout may have changed our frame level since the
        -- last pass (AceGUI sets it on AddChild): re-raise every time.
        local level = ((self.box or self.frame):GetFrameLevel() or 1) + LEVEL_ABOVE
        self.caption:SetFrameLevel(level)
        for index = 1, #self.tabList do
            local button = self.buttons[index]
            if not button then
                break -- tabs still being built (SetTabs lays out again once done)
            end
            local tabWidth = math.max(TAB_MIN, math.ceil(button.label:GetStringWidth() or 30) + 2 * TEXT_PADDING)
            if x > startX and width > 0 and x + tabWidth > width then
                row = row + 1
                x = startX
            end
            button:SetWidth(tabWidth)
            button:SetFrameLevel(level)
            button:ClearAllPoints()
            button:SetPoint("TOPLEFT", self.frame, "TOPLEFT", x, -row * (TAB_HEIGHT + ROW_GAP))
            x = x + tabWidth + TAB_GAP
        end
        local rows = row + 1
        local height = rows * TAB_HEIGHT + (rows - 1) * ROW_GAP
        if height ~= self.layoutHeight then
            self.layoutHeight = height
            self:SetHeight(height)
            -- A wrap changes our height: the parent must re-flow.
            if not insideParentLayout and self.parent and self.parent.DoLayout then
                self.parent:DoLayout()
            end
        end
    end

    local function UpdateLook(self)
        for index, tab in ipairs(self.tabList) do
            local button = self.buttons[index]
            if not button then
                break
            end
            button.selected = tab.value == self.selected
            TabLook(button)
        end
    end

    local stripMethods = {
        ["OnAcquire"] = function(self)
            self.tabList = {}
            self.selected = nil
            self.layoutHeight = nil
            self.width = nil
            for _, button in ipairs(self.buttons) do
                button:Hide()
            end
            self:SetCaption("")
            self:SetHeight(TAB_HEIGHT)
            self:SetWidth(200)
        end,

        ["OnRelease"] = function(self)
            self:RestOn(nil)
        end,

        -- They stay placed by the strip's own frame.
        ["RestOn"] = function(self, box)
            self.box = box
            self.caption:SetParent(box or self.frame)
            for _, button in ipairs(self.buttons) do
                button:SetParent(box or self.frame)
            end
            Layout(self)
        end,

        ["OnWidthSet"] = function(self, width)
            self.width = width
            Layout(self, true)
        end,

        ["SetCaption"] = function(self, text)
            self.captionText = text or ""
            self.caption:SetText(self.captionText)
            if self.captionText ~= "" then
                self.caption:Show()
            else
                self.caption:Hide()
            end
            Layout(self)
        end,

        -- tabs: { { value = <any>, text = <string, may carry color codes> } }
        -- Every button is created and filled BEFORE the new list is stored:
        -- showing a button can make AceGUI re-run our layout (OnWidthSet)
        -- right away, and that layout must never meet a tab with no button.
        ["SetTabs"] = function(self, tabs)
            tabs = tabs or {}
            for index, tab in ipairs(tabs) do
                local button = self.buttons[index]
                if not button then
                    button = createTab(self)
                    self.buttons[index] = button
                end
                button.value = tab.value
                button.label:SetText(tab.text)
            end
            self.tabList = tabs
            for index = 1, #tabs do
                self.buttons[index]:Show()
            end
            for index = #self.tabList + 1, #self.buttons do
                self.buttons[index]:Hide()
            end
            Layout(self)
            UpdateLook(self)
        end,

        ["SelectTab"] = function(self, value)
            self.selected = value
            UpdateLook(self)
        end,

        ["GetSelected"] = function(self)
            return self.selected
        end,
    }

    local function StripConstructor()
        local frame = CreateFrame("Frame", nil, UIParent)
        frame:Hide()
        -- The caption stands as over any box, on the first tab row's baseline.
        local caption = Theme.CreateHeading(frame)
        caption:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
        local widget = {
            frame = frame,
            caption = caption,
            buttons = {},
            tabList = {},
            type = StripType,
        }
        for method, func in pairs(stripMethods) do
            widget[method] = func
        end
        return AceGUI:RegisterAsWidget(widget)
    end

    AceGUI:RegisterWidgetType(StripType, StripConstructor, StripVersion)
end

--[[-----------------------------------------------------------------------------
"WMC-Fixed" layout: every child at its own place, from the content's top
left: userdata "x" and "y" (0 when not set). The group is as tall as its
lowest child reaches.
-------------------------------------------------------------------------------]]
AceGUI:RegisterLayout("WMC-Fixed", function(content, children)
    local bottom = 0
    for _, child in ipairs(children) do
        local x, y = child:GetUserData("x") or 0, child:GetUserData("y") or 0
        local frame = child.frame
        frame:ClearAllPoints()
        frame:SetPoint("TOPLEFT", content, "TOPLEFT", x, -y)
        frame:Show()
        bottom = math.max(bottom, y + (frame.height or frame:GetHeight() or 0))
    end
    local owner = content.obj
    if owner and owner.LayoutFinished then
        owner:LayoutFinished(nil, bottom)
    end
end)

--[[-----------------------------------------------------------------------------
WMC-RowLabel widget: the name of a field, left of it on its row.
Methods: SetText, GetText, SetDisabled.
-------------------------------------------------------------------------------]]
do
    local LabelType, LabelVersion = "WMC-RowLabel", 1
    local ROW_HEIGHT = 26 -- a field's

    local labelMethods = {
        ["OnAcquire"] = function(self)
            self:SetText("")
            self:SetHeight(ROW_HEIGHT)
        end,

        ["SetText"] = function(self, text)
            self.label:SetText(text or "")
            self:SetWidth(math.max(1, math.ceil(self.label:GetStringWidth() or 0)))
        end,

        ["GetText"] = function(self)
            return self.label:GetText()
        end,
    }

    local function LabelConstructor()
        local frame = CreateFrame("Frame", nil, UIParent)
        frame:Hide()
        local label = frame:CreateFontString(nil, "OVERLAY", "QuintessenceFontNormal")
        label:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, Theme.LabelY(label, ROW_HEIGHT))
        label:SetJustifyH("LEFT")
        local widget = { frame = frame, label = label, type = LabelType }
        for method, func in pairs(labelMethods) do
            widget[method] = func
        end
        return AceGUI:RegisterAsWidget(widget)
    end

    AceGUI:RegisterWidgetType(LabelType, LabelConstructor, LabelVersion)
end

--[[-----------------------------------------------------------------------------
WMC-Header container: the plate at the head of an editor: the name of what is
open and a line under it, right of the icon's place. Its children (the icon,
Enabled) are laid out on it by its owner's SetLayout("WMC-Fixed"): AceGUI
gives every new container "List".
Methods: SetTitle, GetTitle, SetNote, GetNote.
-------------------------------------------------------------------------------]]
do
    local HeaderType, HeaderVersion = "WMC-Header", 1
    local HEIGHT = 44
    local TEXT_LEFT = 54
    local TITLE_TOP, TITLE_HEIGHT = 1, 24
    local NOTE_TOP, NOTE_HEIGHT = 22, 16
    local TEXT_RIGHT = 110 -- kept clear for what stands at the right end

    local headerMethods = {
        ["OnAcquire"] = function(self)
            self:SetTitle("")
            self:SetNote("")
            self.noAutoHeight = true
            self:SetHeight(HEIGHT)
        end,

        ["SetTitle"] = function(self, text)
            self.titleLabel:SetText(text or "")
        end,

        ["GetTitle"] = function(self)
            return self.titleLabel:GetText()
        end,

        ["SetNote"] = function(self, text)
            self.noteLabel:SetText(text or "")
        end,

        ["GetNote"] = function(self)
            return self.noteLabel:GetText()
        end,

        ["LayoutFinished"] = function() end,

        ["OnWidthSet"] = function(self, width)
            self.content.width = width
        end,

        ["OnHeightSet"] = function(self, height)
            self.content.height = height
        end,
    }

    local function HeaderConstructor()
        local frame = CreateFrame("Frame", nil, UIParent)
        frame:Hide()
        Theme.CreateSlice(frame, "BACKGROUND"):SetPiece("header")
        local content = CreateFrame("Frame", nil, frame)
        content:SetAllPoints(frame)
        local function line(font, top, height)
            local text = frame:CreateFontString(nil, "OVERLAY", font)
            text:SetPoint("TOPLEFT", frame, "TOPLEFT", TEXT_LEFT, -top + Theme.LabelY(text, height))
            text:SetPoint("RIGHT", frame, "RIGHT", -TEXT_RIGHT, 0)
            text:SetHeight(height)
            text:SetJustifyH("LEFT")
            text:SetJustifyV("TOP")
            return text
        end
        local widget = {
            frame = frame,
            content = content,
            titleLabel = line("QuintessenceFontHeader", TITLE_TOP, TITLE_HEIGHT),
            noteLabel = line("QuintessenceFontNormal", NOTE_TOP, NOTE_HEIGHT),
            type = HeaderType,
        }
        for method, func in pairs(headerMethods) do
            widget[method] = func
        end
        return AceGUI:RegisterAsContainer(widget)
    end

    AceGUI:RegisterWidgetType(HeaderType, HeaderConstructor, HeaderVersion)
end

--[[-----------------------------------------------------------------------------
The window's pages: tabs down its left side.
addon.CreatePageTabs(window, tabs): tabs = { { value, sign, text, onClick } },
sign naming the art ("tab-<sign>"). Returns a frame with Select(value) (look
only) and buttons[value].
-------------------------------------------------------------------------------]]
do
    local LEFT, TOP, GAP = 8, 59, 4 -- from the window's top left
    local SIGN_TOP, LABEL_HEIGHT, LABEL_TOP = 9, 18, 40

    local function Look(button)
        local on = button.selected
        Theme.SetPiece(button.plate, on and "side-tab-selected" or button.hovered and "side-tab-hover" or "side-tab")
        Theme.SetPiece(button.sign, "tab-" .. button.signName .. (on and "-on" or ""))
        button.label:SetTextColor(unpack((on or button.hovered) and Theme.colors.ink or Theme.colors.label))
    end

    function addon.CreatePageTabs(window, tabs)
        local strip = CreateFrame("Frame", nil, window)
        local width, height = Theme.PieceSize("side-tab")
        strip:SetPoint("TOPLEFT", window, "TOPLEFT", LEFT, -TOP)
        strip:SetWidth(width)
        strip:SetHeight(#tabs * (height + GAP))
        strip:SetFrameLevel(window:GetFrameLevel() + Theme.FRAME_ART_LEVEL + 1)
        strip.buttons = {}
        for index, tab in ipairs(tabs) do
            local button = CreateFrame("Button", nil, strip)
            button:SetWidth(width)
            button:SetHeight(height)
            button:SetPoint("TOPLEFT", strip, "TOPLEFT", 0, -(index - 1) * (height + GAP))
            button.signName = tab.sign
            button.plate = button:CreateTexture(nil, "BACKGROUND")
            button.plate:SetAllPoints(button)
            button.sign = button:CreateTexture(nil, "ARTWORK")
            local signWidth, signHeight = Theme.PieceSize("tab-" .. tab.sign)
            button.sign:SetWidth(signWidth)
            button.sign:SetHeight(signHeight)
            button.sign:SetPoint("TOPLEFT", button, "TOPLEFT", (width - signWidth) / 2 + 1, -SIGN_TOP)
            button.label = button:CreateFontString(nil, "OVERLAY", "QuintessenceFontNormal")
            button.label:SetPoint("TOP", button, "TOP", 1, -LABEL_TOP + Theme.LabelY(button.label, LABEL_HEIGHT))
            button.label:SetText(tab.text)
            button:SetScript("OnEnter", function(self)
                self.hovered = true
                Look(self)
            end)
            button:SetScript("OnLeave", function(self)
                self.hovered = false
                Look(self)
            end)
            button:SetScript("OnClick", function()
                if PlaySound then
                    PlaySound("igCharacterInfoTab")
                end
                tab.onClick()
            end)
            Look(button)
            strip.buttons[tab.value] = button
        end
        function strip:Select(value)
            self.selected = value
            for key, button in pairs(self.buttons) do
                button.selected = key == value
                Look(button)
            end
        end
        return strip
    end
end

--[[-----------------------------------------------------------------------------
WMC-Section container: a panel with a gold section tab on its top-left
corner ("BUTTON", "FORMS", "STATE"); children are laid out inside it (List
layout by default) and the section grows to fit them.

The panel is as wide as the widget, as the text areas above it, whose
scrollbars are inside their boxes.
Methods: SetTitle(text), GetText() (the title as given).
-------------------------------------------------------------------------------]]
do
    local SectionType, SectionVersion = "WMC-Section", 2
    local PAD_X = 10
    local PAD_TOP = Theme.HEADING_RISE + 12
    local PAD_BOTTOM = 10
    local sectionMethods = {
        ["OnAcquire"] = function(self)
            self:SetTitle("")
            self:SetWidth(300)
            self:SetHeight(PAD_TOP + PAD_BOTTOM)
        end,

        ["SetTitle"] = function(self, text)
            self.title = text or ""
            self.heading:SetText(text or "")
            if text and text ~= "" then
                self.heading:Show()
            else
                self.heading:Hide()
            end
        end,

        ["GetText"] = function(self)
            return self.title
        end,

        ["LayoutFinished"] = function(self, width, height)
            if self.noAutoHeight then
                return
            end
            self:SetHeight((height or 0) + PAD_TOP + PAD_BOTTOM)
        end,

        ["OnWidthSet"] = function(self, width)
            local content = self.content
            local contentWidth = math.max(0, width - 2 * PAD_X)
            content:SetWidth(contentWidth)
            content.width = contentWidth
        end,

        ["OnHeightSet"] = function(self, height)
            local content = self.content
            local contentHeight = math.max(0, height - PAD_TOP - PAD_BOTTOM)
            content:SetHeight(contentHeight)
            content.height = contentHeight
        end,
    }

    local function SectionConstructor()
        local frame = CreateFrame("Frame", nil, UIParent)
        frame:Hide()
        -- The heading stands over the panel.
        local panelFrame = CreateFrame("Frame", nil, frame)
        panelFrame:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -Theme.HEADING_RISE)
        panelFrame:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
        local panel = Theme.CreatePanel(panelFrame)
        local heading = Theme.CreateHeading(panelFrame, true)
        heading:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
        heading:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
        heading:SetFrameLevel(panelFrame:GetFrameLevel() + 3)
        local content = CreateFrame("Frame", nil, frame)
        content:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD_X, -PAD_TOP)
        content:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -PAD_X, -PAD_TOP)
        content:SetHeight(1)
        local widget = {
            frame = frame,
            content = content,
            panel = panel,
            panelFrame = panelFrame,
            heading = heading,
            type = SectionType,
        }
        for method, func in pairs(sectionMethods) do
            widget[method] = func
        end
        return AceGUI:RegisterAsContainer(widget)
    end

    AceGUI:RegisterWidgetType(SectionType, SectionConstructor, SectionVersion)
end

--[[-----------------------------------------------------------------------------
WMC-Window container: a fixed-size window in a composed frame (replaces
AceGUI's Frame for the main window, Quintessence Macros and the
export/import window).

SetFrameStyle("main" | "text") picks the frame art and size (fixed: the frame
is composed offline for that size). The title is drawn on the frame's title
band, which is also the drag handle; the close button sits at the band's end.
A style in Theme.POPUP_FRAMES ("text") has the popups' look instead
(SetPopupLook): their page, the title at its top, which is the drag handle,
and a plain X. No status bar.

API kept from AceGUI's Frame, so UI.lua's calls stay the same: SetTitle
(which also takes shorter fallbacks: SetTitle(long, short, ...); a popup look
shows the last), SetStatusText (no-op), SetStatusTable, ApplyStatus, Show,
Hide, and the fields frame, content, title (drag handle), closebutton.
Callback: OnClose.
-------------------------------------------------------------------------------]]
do
    local WindowType, WindowVersion = "WMC-Window", 1

    local function Frame_OnClose(frame)
        frame.obj:Fire("OnClose")
    end

    -- Also on a UI scale or screen size change: the windows' own scale
    -- follows (Theme.AddonScale).
    local function Frame_OnShow(frame)
        local self = frame.obj
        if not self then
            return
        end
        self:ApplyScale()
    end

    local function Frame_OnMouseDown()
        AceGUI:ClearFocus()
    end

    local function Title_OnMouseDown(frame)
        frame:GetParent():StartMoving()
        AceGUI:ClearFocus()
    end

    local function Title_OnMouseUp(frame)
        local window = frame:GetParent()
        window:StopMovingOrSizing()
        local self = window.obj
        local status = self.status or self.localstatus
        status.top = window:GetTop()
        status.left = window:GetLeft()
        status.scale = window:GetScale() -- the units top / left are in
    end

    local function Close_OnClick(button)
        if PlaySound then
            PlaySound("gsTitleOptionExit")
        end
        button.window.obj:Hide()
    end

    local windowMethods = {
        ["OnAcquire"] = function(self)
            self.frame:SetParent(UIParent)
            self.frame:SetFrameStrata("FULLSCREEN_DIALOG")
            self:SetFrameStyle(self.style or "main")
            self:SetTitle()
            self:ApplyStatus()
            self:Show()
        end,

        ["OnRelease"] = function(self)
            self.status = nil
            for key in pairs(self.localstatus) do
                self.localstatus[key] = nil
            end
        end,

        ["SetFrameStyle"] = function(self, style)
            local popup = Theme.POPUP_FRAMES[style]
            local frameData = popup or Theme.FrameData(style)
            if not frameData then
                error("WMC-Window: unknown frame style " .. tostring(style), 2)
            end
            local frame = self.frame
            self.style = style
            self.arts = self.arts or {}
            for name, art in pairs(self.arts) do
                if name ~= style then
                    art:Hide()
                end
            end
            if popup then
                self:SetPopupLook(popup)
                return
            end
            if self.popupLook then
                self.popupLook.body:Hide()
            end
            if not self.arts[style] then
                self.arts[style] = Theme.BuildFrameArt(frame, style)
            end
            self.arts[style]:Show()
            Theme.ApplyBackground(frame, style)

            local insets = Theme.CONTENT_INSETS[style]
            self.insets = insets
            local content = self.content
            content:ClearAllPoints()
            content:SetPoint("TOPLEFT", frame, "TOPLEFT", insets.left, -insets.top)
            content:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -insets.right, insets.bottom)

            -- Drag handle: the title band, whose art has the name.
            local fx0, fy0, fx1, fy1 = Theme.Rect(style, "face")
            local title = self.title
            title:ClearAllPoints()
            title:SetPoint("TOPLEFT", frame, "TOPLEFT", math.floor(fx0), -math.floor(fy0))
            title:SetPoint("BOTTOMRIGHT", frame, "TOPLEFT", math.ceil(fx1), -math.ceil(fy1))
            title:SetFrameLevel(frame:GetFrameLevel() + Theme.FRAME_ART_LEVEL + 1)
            content:SetFrameLevel(frame:GetFrameLevel() + Theme.FRAME_ART_LEVEL + 1)

            -- Close button: centred on its bezel's opening, a little bigger so
            -- the bezel (drawn above it) overlaps its edge, at whole units: at
            -- a half unit the client snaps it a pixel to one side.
            local hx0, hy0, hx1, hy1 = Theme.Rect(style, "hole")
            local prefix, width, height = unpack(frameData.close)
            local close = self.closebutton
            Theme.SetButtonPiece(close, "Normal", prefix .. "-normal")
            Theme.SetButtonPiece(close, "Pushed", prefix .. "-pressed")
            Theme.SetButtonPiece(close, "Highlight", prefix .. "-hover")
            close:ClearAllPoints()
            close:SetWidth(width)
            close:SetHeight(height)
            close:SetPoint("TOPLEFT", frame, "TOPLEFT", math.floor((hx0 + hx1 - width) / 2 + 0.5),
                -math.floor((hy0 + hy1 - height) / 2 + 0.5))
            close:SetFrameLevel(frame:GetFrameLevel() + 5)
            close:Show()

            self:SetWidth(frameData.width)
            self:SetHeight(frameData.height)
            -- Keep the art above the window on screen too.
            if frame.SetClampRectInsets then
                -- (and the art past its right edge: a column's)
                frame:SetClampRectInsets(0, math.max(0, (frameData.reach or 0) - frameData.width), Theme.ArtAbove(style), 0)
            end
        end,

        -- The popup look (Theme.POPUP_FRAMES): the popups' page, its name at
        -- its top, the drag handle over it, and an X without a plate.
        ["SetPopupLook"] = function(self, popup)
            local frame = self.frame
            local look = self.popupLook
            if not look then
                local body = CreateFrame("Frame", nil, frame)
                body:SetAllPoints(frame)
                look = { body = body, page = Theme.CreatePopupPage(body), title = Theme.CreatePopupTitle(body, 26) }
                self.popupLook = look
            end
            -- under the content (the window's other children)
            look.body:SetFrameLevel(frame:GetFrameLevel())
            look.body:Show()
            if frame.wmcBackground then
                frame.wmcBackground:Hide() -- a frame style's dark iron
            end

            local insets = popup.insets
            self.insets = insets
            local content = self.content
            content:ClearAllPoints()
            content:SetPoint("TOPLEFT", frame, "TOPLEFT", insets.left, -insets.top)
            content:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -insets.right, insets.bottom)

            local title = self.title
            title:ClearAllPoints()
            title:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
            title:SetPoint("BOTTOMRIGHT", frame, "TOPRIGHT", 0, -Theme.POPUP_TITLE_HEIGHT)
            title:SetFrameLevel(frame:GetFrameLevel() + 2)
            if self.titles then
                self:ShowTitle()
            end

            local close = self.closebutton
            local size = Theme.PieceSize("pin-x")
            Theme.SetButtonPiece(close, "Normal", "pin-x")
            Theme.SetButtonPiece(close, "Pushed", "pin-x-pressed")
            Theme.SetButtonPiece(close, "Highlight", "pin-x-hover")
            close:ClearAllPoints()
            close:SetWidth(size)
            close:SetHeight(size)
            close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -9, -9)
            close:SetFrameLevel(title:GetFrameLevel() + 1)
            close:Show()

            self:SetWidth(popup.width)
            self:SetHeight(popup.height)
            if frame.SetClampRectInsets then
                frame:SetClampRectInsets(0, 0, 0, 0)
            end
        end,

        ["OnWidthSet"] = function(self, width)
            local insets = self.insets or Theme.CONTENT_INSETS.main
            local content = self.content
            local contentWidth = math.max(0, width - insets.left - insets.right)
            content.width = contentWidth
        end,

        ["OnHeightSet"] = function(self, height)
            local insets = self.insets or Theme.CONTENT_INSETS.main
            local content = self.content
            local contentHeight = math.max(0, height - insets.top - insets.bottom)
            content.height = contentHeight
        end,

        -- SetTitle(title, shorter...): a popup look shows the last one; a
        -- frame's art has its name.
        ["SetTitle"] = function(self, ...)
            self.titles = { ... }
            self:ShowTitle()
        end,

        ["ShowTitle"] = function(self)
            if Theme.POPUP_FRAMES[self.style] then
                self.popupLook.title:SetText(self.titles[#self.titles] or "")
            end
        end,

        ["SetStatusText"] = function()
            -- No status bar in the themed window.
        end,

        ["Hide"] = function(self)
            self.frame:Hide()
        end,

        ["Show"] = function(self)
            self.frame:Show()
        end,

        ["SetStatusTable"] = function(self, status)
            assert(type(status) == "table")
            self.status = status
            self:ApplyStatus()
        end,

        -- Position only: the size is fixed by the frame style. The corner
        -- lands on a whole screen pixel, so the art (whole units) does too.
        ["ApplyStatus"] = function(self)
            local status = self.status or self.localstatus
            local frame = self.frame
            frame:ClearAllPoints()
            local top, left = status.top, status.left
            if not (top and left) and Theme.PixelSize(frame) then
                -- centred, on whole pixels
                local width, height = frame:GetWidth(), frame:GetHeight()
                local scale = UIParent:GetEffectiveScale() / frame:GetEffectiveScale()
                left = (Theme.RoomFor(frame) - width) / 2
                top = (UIParent:GetHeight() * scale + height) / 2
            end
            if top and left then
                frame:SetPoint("TOP", UIParent, "BOTTOM", 0, Theme.SnapTop(frame, top))
                frame:SetPoint("LEFT", UIParent, "LEFT", Theme.SnapToPixel(frame, left), 0)
            else
                frame:SetPoint("CENTER")
            end
        end,

        -- Takes the windows' scale (Theme.AddonScale). The saved top / left
        -- are in the window's own units at the scale saved with them
        -- (status.scale; none: 1, from before the windows had a scale of
        -- their own): converted, so it stays put on screen.
        ["ApplyScale"] = function(self)
            local frame = self.frame
            local scale = Theme.AddonScale()
            local status = self.status or self.localstatus
            local saved = status.scale or 1
            if status.top and status.left and math.abs(scale - saved) >= 1e-4 then
                status.top, status.left = status.top * saved / scale, status.left * saved / scale
            end
            status.scale = scale
            if math.abs(scale - frame:GetScale()) < 1e-4 then
                return
            end
            frame:SetScale(scale)
            self:ApplyStatus()
        end,
    }

    local function WindowConstructor()
        local frame = CreateFrame("Frame", nil, UIParent)
        frame:Hide()
        frame:EnableMouse(true)
        frame:SetMovable(true)
        frame:SetClampedToScreen(true)
        frame:SetFrameStrata("FULLSCREEN_DIALOG")
        frame:SetToplevel(true)
        frame:SetScript("OnHide", Frame_OnClose)
        frame:SetScript("OnShow", Frame_OnShow)
        frame:SetScript("OnEvent", Frame_OnShow)
        frame:RegisterEvent("UI_SCALE_CHANGED")
        frame:RegisterEvent("DISPLAY_SIZE_CHANGED")
        frame:SetScript("OnMouseDown", Frame_OnMouseDown)

        local title = CreateFrame("Frame", nil, frame)
        title:EnableMouse(true)
        title:SetScript("OnMouseDown", Title_OnMouseDown)
        title:SetScript("OnMouseUp", Title_OnMouseUp)

        -- (its art is the frame style's: SetFrameStyle)
        local closebutton = CreateFrame("Button", nil, frame)
        closebutton.window = frame
        closebutton:SetScript("OnClick", Close_OnClick)
        Theme.HideHoverWhileHeld(closebutton)

        local content = CreateFrame("Frame", nil, frame)

        local widget = {
            localstatus = {},
            title = title,
            closebutton = closebutton,
            content = content,
            frame = frame,
            type = WindowType,
        }
        for method, func in pairs(windowMethods) do
            widget[method] = func
        end
        return AceGUI:RegisterAsContainer(widget)
    end

    AceGUI:RegisterWidgetType(WindowType, WindowConstructor, WindowVersion)
end
