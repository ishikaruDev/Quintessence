local addon = WMacroCompiler
local AceGUI = LibStub("AceGUI-3.0")
local Theme = addon.Theme

--[[-----------------------------------------------------------------------------
MuteDialog (addon.MuteDialog): mutes (§5.16) from the editor, without the
/qmc mute command. It lists the open template's base (BASE: #DEFAULT and
the #IFs before the first #MODE) and its modes, one at a time, and
under the current one every line a mute entry could switch off, each with a
checkbox: ticked = muted in that mode on this character. A tick runs exactly
what /qmc mute MODE Entry runs (and an untick /qmc unmute MODE Entry), chat
confirmation included. Mutes of the mode that match none of the template's
lines are listed after them, so they can be unticked here too.

In the dialogs' look (Theme.CreatePopupLook, "Mute lines", a veil over the
main window):

  [<]            DUEL             [>]
  [x] Global Thermal Sapper Charge
  [ ] Saronite Bomb
  [ ] /startattack                       [bar]
  Ticked lines are left out of DUEL in every template ...
                                     [Close]

  MuteDialog:Open(source, anchor) -- source: the template text (the editor's,
      unsaved edits included); anchor: the window to center on and veil
      (default: the dialogs' owner). Opening again replaces an open one.
  MuteDialog:SetMode(index), :NextMode(delta), :Toggle(row index),
  :Close(), :Cancel(), :IsShown(), :SetOffset(row), :Scroll(rows).
  Fields: modes ({ name, text } for BASE, then per mode name, in source
  order), mode (the
  current index), list (the rows: { entry, muted = the stored entry or nil,
  extra = a mute no line of the template matches }), offset.

Keyboard: Escape and Enter close it (through the frame, which takes the
keyboard while shown: it is modal). A click outside it closes it too, as
the icon picker's catcher does. The rows are virtual (ROWS slots relabelled
on scroll).
-------------------------------------------------------------------------------]]

local MuteDialog = { modes = {}, list = {}, mode = 1, offset = 0 }
addon.MuteDialog = MuteDialog

local ROWS = 8
local ROW_H = 24
local LIST_H = ROWS * ROW_H

local PAD = Theme.POPUP_PAD
local WIDTH = 380
local MARGIN = 8          -- round the rows in their well
local BAR_INSET = 6       -- the scrollbar's, from the well's sides
local BAR = Theme.SCROLLBAR_WIDTH
local BAR_ARROW = Theme.SCROLL_ARROW_HEIGHT
local WELL_H = LIST_H + 2 * MARGIN
local ROW_W = WIDTH - 2 * PAD - MARGIN - 3 - BAR - 2 * BAR_INSET

local ARROW = 28          -- the guide's page arrows
local BUTTON_WIDTH = 88
local BUTTON_HEIGHT = 26

local MODE_TOP = Theme.POPUP_CONTENT_TOP
local WELL_TOP = MODE_TOP + ARROW + 10
local LIST_TOP = WELL_TOP + MARGIN
local NOTE_TOP = WELL_TOP + WELL_H + 8
local BUTTONS_TOP = NOTE_TOP + 28 + Theme.POPUP_BUTTON_GAP
local HEIGHT = BUTTONS_TOP + BUTTON_HEIGHT + Theme.POPUP_BOTTOM
-- No #MODE: only the message and Close, in a smaller dialog.
local EMPTY_LINES_H = 32        -- two lines of QuintessenceFontHighlight
local COMPACT_BUTTONS_TOP = MODE_TOP + EMPTY_LINES_H
local COMPACT_HEIGHT = COMPACT_BUTTONS_TOP + BUTTON_HEIGHT + Theme.POPUP_BOTTOM

MuteDialog.ROWS, MuteDialog.WIDTH, MuteDialog.HEIGHT, MuteDialog.COMPACT_HEIGHT = ROWS, WIDTH, HEIGHT, COMPACT_HEIGHT

--[[ Rows ]]

local function Row_OnClick(row)
    if row.index then
        MuteDialog:Toggle(row.index)
    end
end

local function Row_OnEnter(row)
    row.hovered = true
    Theme.SetPiece(row.box, "check-hover")
    row.text:SetTextColor(unpack(Theme.colors.label))
end

local function Row_OnLeave(row)
    row.hovered = false
    Theme.SetPiece(row.box, "check-box")
    MuteDialog:PaintRow(row)
end

local function createRow(parent)
    local row = CreateFrame("Button", nil, parent)
    row:SetWidth(ROW_W)
    row:SetHeight(ROW_H)
    row:RegisterForClicks("LeftButtonUp")
    row:SetScript("OnClick", Row_OnClick)
    row:SetScript("OnEnter", Row_OnEnter)
    row:SetScript("OnLeave", Row_OnLeave)
    local boxWidth = Theme.PieceSize("check-box")
    local box = row:CreateTexture(nil, "ARTWORK")
    Theme.PlacePiece(box, "check-box", row, "LEFT")
    local checkWidth, checkHeight = Theme.PieceSize("check-mark")
    local check = row:CreateTexture(nil, "OVERLAY")
    check:SetWidth(checkWidth)
    check:SetHeight(checkHeight)
    check:SetPoint("CENTER", box, "CENTER", 0, 0)
    Theme.SetPiece(check, "check-mark")
    local text = row:CreateFontString(nil, "OVERLAY", "QuintessenceFontHighlight")
    text:SetJustifyH("LEFT")
    text:SetHeight(ROW_H)
    text:SetPoint("LEFT", row, "LEFT", boxWidth + 8, 0)
    text:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    row.box, row.check, row.text = box, check, text
    return row
end

--[[ Frame ]]

local function Frame_OnKeyDown(frame, key)
    if key == "ESCAPE" or key == "ENTER" then
        MuteDialog:Cancel()
    end
end

local function Frame_OnMouseWheel(frame, delta)
    MuteDialog:Scroll(-delta)
end

local function Catcher_OnMouseDown()
    MuteDialog:Cancel()
end

local function Catcher_OnMouseWheel()
    -- swallowed: nothing under the dialog scrolls
end

local function Bar_OnValueChanged(slider, value)
    MuteDialog:SetOffset(value)
end

local function UpButton_OnClick()
    MuteDialog:Scroll(-1)
end

local function DownButton_OnClick()
    MuteDialog:Scroll(1)
end

local function createArrow(frame, piece, x, delta)
    local button = CreateFrame("Button", nil, frame)
    button:SetWidth(ARROW)
    button:SetHeight(ARROW)
    button:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -MODE_TOP)
    Theme.SetButtonPiece(button, "Normal", piece)
    Theme.SetButtonPiece(button, "Highlight", piece .. "-hover")
    Theme.SetButtonPiece(button, "Pushed", piece .. "-pressed")
    Theme.SetButtonPiece(button, "Disabled", piece .. "-disabled")
    button:SetScript("OnClick", function()
        MuteDialog:NextMode(delta)
    end)
    return button
end

function MuteDialog:Build()
    if self.frame then
        return
    end
    local frame = CreateFrame("Frame", "WMCMuteDialog", UIParent)
    frame:Hide()
    frame:SetFrameStrata("FULLSCREEN_DIALOG")
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:SetWidth(WIDTH)
    frame:SetHeight(HEIGHT)
    if frame.EnableKeyboard then
        frame:EnableKeyboard(true)
    end
    frame:SetScript("OnKeyDown", Frame_OnKeyDown)
    if frame.EnableMouseWheel then
        frame:EnableMouseWheel(true)
    end
    frame:SetScript("OnMouseWheel", Frame_OnMouseWheel)
    self.frame = frame

    -- Everywhere outside the dialog: a click there closes it.
    local catcher = CreateFrame("Frame", nil, UIParent)
    catcher:Hide()
    catcher:SetFrameStrata("FULLSCREEN_DIALOG")
    catcher:SetAllPoints(UIParent)
    catcher:EnableMouse(true)
    if catcher.EnableMouseWheel then
        catcher:EnableMouseWheel(true)
    end
    catcher:SetScript("OnMouseDown", Catcher_OnMouseDown)
    catcher:SetScript("OnMouseWheel", Catcher_OnMouseWheel)
    self.catcher = catcher

    Theme.CreatePopupLook(self, frame, "Mute lines")

    -- Texts on a frame of their own, raised with the other children: on the
    -- base frame they would sit under the panel and its background.
    local texts = CreateFrame("Frame", nil, frame)
    texts:SetAllPoints(frame)
    self.texts = texts

    -- The mode, between the guide's page arrows.
    self.prevButton = createArrow(frame, "guide-prev", PAD, -1)
    self.nextButton = createArrow(frame, "guide-next", WIDTH - PAD - ARROW, 1)
    local modeText = texts:CreateFontString(nil, "OVERLAY", "QuintessenceFontNormalLarge")
    modeText:SetTextColor(unpack(Theme.colors.ink))
    modeText:SetPoint("CENTER", frame, "TOP", 0, -(MODE_TOP + ARROW / 2))
    self.modeText = modeText

    -- The rows lie in a well.
    local well = CreateFrame("Frame", nil, frame)
    well:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -WELL_TOP)
    well:SetWidth(WIDTH - 2 * PAD)
    well:SetHeight(WELL_H)
    Theme.CreatePanel(well)
    self.well = well

    self.rows = {}
    for slot = 1, ROWS do
        local row = createRow(frame)
        row:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD + MARGIN + 3, -(LIST_TOP + (slot - 1) * ROW_H))
        self.rows[slot] = row
    end

    local empty = texts:CreateFontString(nil, "OVERLAY", "QuintessenceFontHighlight")
    empty:SetWidth(WIDTH - 2 * PAD)
    empty:SetJustifyH("LEFT")
    empty:SetTextColor(unpack(Theme.colors.dim))
    empty:Hide()
    self.emptyText = empty

    local note = texts:CreateFontString(nil, "OVERLAY", "QuintessenceFontHighlightSmall")
    note:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -NOTE_TOP)
    note:SetWidth(WIDTH - 2 * PAD)
    note:SetJustifyH("LEFT")
    note:SetTextColor(unpack(Theme.colors.dim))
    self.noteText = note

    -- Themed scrollbar, one row per step (built like the icon picker's).
    local bar = CreateFrame("Slider", "WMCMuteDialogScrollBar", frame, "UIPanelScrollBarTemplate")
    -- The template's own OnValueChanged scrolls its parent (SetVerticalScroll),
    -- which only a ScrollFrame has. Drop it before SetValue fires it.
    bar:SetScript("OnValueChanged", nil)
    bar:SetMinMaxValues(0, 0)
    bar:SetValueStep(1)
    bar:SetValue(0)
    bar:Hide()
    bar:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -PAD - BAR_INSET, -(WELL_TOP + BAR_INSET + BAR_ARROW))
    bar:SetPoint("BOTTOMRIGHT", frame, "TOPRIGHT", -PAD - BAR_INSET, -(WELL_TOP + WELL_H - BAR_INSET - BAR_ARROW))
    local upButton, downButton = Theme.ScrollBarButtons(bar)
    Theme.SkinScrollBar(bar, upButton, downButton)
    if upButton then
        upButton:SetScript("OnClick", UpButton_OnClick)
    end
    if downButton then
        downButton:SetScript("OnClick", DownButton_OnClick)
    end
    bar:SetScript("OnValueChanged", Bar_OnValueChanged)
    self.scrollbar, self.upButton, self.downButton = bar, upButton, downButton

    local close = AceGUI:Create("WMC-Button")
    close.frame:SetParent(frame)
    close:SetStyle("normal")
    close:SetText(CLOSE or "Close")
    close:SetWidth(BUTTON_WIDTH)
    close:SetHeight(BUTTON_HEIGHT)
    close.frame:ClearAllPoints()
    close:SetCallback("OnClick", function() MuteDialog:Cancel() end)
    close.frame:Show()
    self.closeButton = close
end

--[[ State ]]

function MuteDialog:IsShown()
    return self.frame ~= nil and self.frame:IsShown() and self.isOpen == true
end

-- The template's base (unless it starts with a #MODE), then its modes, one
-- per name (a name's segments joined), in source order.
local function readModes(source)
    local modes, byName = {}, {}
    for _, segment in ipairs(addon.Compiler.SplitModes(source or "")) do
        if segment.kind == "BASE" and segment.text:find("%S") then
            table.insert(modes, { name = addon.Compiler.BASE_MUTES, parts = { segment.text } })
        elseif segment.kind == "MODE" and segment.name ~= "?" then
            local mode = byName[segment.name]
            if not mode then
                mode = { name = segment.name, parts = {} }
                byName[segment.name] = mode
                table.insert(modes, mode)
            end
            table.insert(mode.parts, segment.text)
        end
    end
    for _, mode in ipairs(modes) do
        mode.text = table.concat(mode.parts, "\n")
        mode.parts = nil
    end
    return modes
end

local function sameKey(a, b)
    local keyA, keyB = addon.Compiler.MuteKey(a), addon.Compiler.MuteKey(b)
    return keyA and keyB and keyA.command == keyB.command and keyA.argument == keyB.argument or false
end

-- The current mode's rows: its lines' entries, then its other mutes.
local function buildList(mode)
    local list = {}
    if not mode then
        return list
    end
    local stored = addon.State and addon.State:Mutes()[mode.name] or {}
    local used = {}
    for _, entry in ipairs(addon.Compiler.MuteCandidates(mode.text)) do
        local row = { entry = entry }
        for index, existing in ipairs(stored) do
            if not used[index] and sameKey(entry, existing) then
                row.muted, used[index] = existing, true
                break
            end
        end
        table.insert(list, row)
    end
    for index, existing in ipairs(stored) do
        if not used[index] then
            table.insert(list, { entry = existing, muted = existing, extra = true })
        end
    end
    return list
end

local function maxOffset(self)
    return math.max(0, #self.list - ROWS)
end

function MuteDialog:PaintRow(row)
    local item = row.index and self.list[row.index]
    if not item then
        return
    end
    if item.muted then row.check:Show() else row.check:Hide() end
    if row.hovered then
        row.text:SetTextColor(unpack(Theme.colors.label))
    elseif item.extra then
        row.text:SetTextColor(unpack(Theme.colors.dim))
    else
        row.text:SetTextColor(unpack(Theme.colors.text))
    end
end

-- Full (a mode's list) or compact (an empty template: the message and Close).
function MuteDialog:Layout(compact)
    if self.compact == compact then
        return
    end
    self.compact = compact
    local frame = self.frame
    local height = compact and COMPACT_HEIGHT or HEIGHT
    frame:SetHeight(height)
    self.emptyText:ClearAllPoints()
    self.emptyText:SetPoint("TOPLEFT", frame, "TOPLEFT", compact and PAD or PAD + MARGIN + 4,
        -(compact and MODE_TOP or (LIST_TOP + 5)))
    local close = self.closeButton.frame
    close:ClearAllPoints()
    close:SetPoint("TOPLEFT", frame, "TOPLEFT", WIDTH - PAD - BUTTON_WIDTH,
        -(compact and COMPACT_BUTTONS_TOP or BUTTONS_TOP))
    if compact then self.well:Hide() else self.well:Show() end
end

-- Relabels the row slots for the current offset.
function MuteDialog:Refresh()
    for slot, row in ipairs(self.rows) do
        local index = self.offset + slot
        local item = self.list[index]
        if item then
            row.index = index
            row.text:SetText(item.extra and (item.entry .. "  (no line here)") or item.entry)
            self:PaintRow(row)
            row:Show()
        else
            row.index, row.hovered = nil, false
            row:Hide()
        end
    end
    local mode = self.modes[self.mode]
    self:Layout(mode == nil)
    if not mode then
        self.emptyText:SetText("This template is empty.")
        self.emptyText:Show()
    elseif #self.list == 0 then
        self.emptyText:SetText("No macro lines to mute in " .. mode.name .. ".")
        self.emptyText:Show()
    else
        self.emptyText:Hide()
    end
    self.modeText:SetText(mode and mode.name or "")
    self.noteText:SetText(mode and ("Ticked lines are left out of " .. mode.name
        .. " in every template, on this character.") or "")
    local several = #self.modes > 1
    for _, button in ipairs({ self.prevButton, self.nextButton }) do
        if several then button:Enable() else button:Disable() end
        if mode then button:Show() else button:Hide() end
    end
    local top = maxOffset(self)
    if self.upButton then
        if self.offset > 0 then self.upButton:Enable() else self.upButton:Disable() end
    end
    if self.downButton then
        if self.offset < top then self.downButton:Enable() else self.downButton:Disable() end
    end
end

function MuteDialog:UpdateBar()
    local top = maxOffset(self)
    local bar = self.scrollbar
    if top > 0 then
        Theme.SetThumbShare(bar, ROWS / #self.list)
        bar:SetMinMaxValues(0, top)
        bar:SetValue(self.offset)
        bar:Show()
    else
        bar:Hide()
        bar:SetMinMaxValues(0, 0)
    end
end

-- Re-reads the rows (after a mute change, keeping the scroll position).
function MuteDialog:Reload()
    self.list = buildList(self.modes[self.mode])
    self.offset = math.min(self.offset, maxOffset(self))
    self:UpdateBar()
    self:Refresh()
end

function MuteDialog:SetMode(index)
    if not self.modes[index] then
        return
    end
    self.mode = index
    self.lastMode = self.modes[index].name
    self.offset = 0
    self:Reload()
end

-- The next (delta 1) or previous (-1) mode, wrapping round.
function MuteDialog:NextMode(delta)
    local count = #self.modes
    if count < 2 then
        return
    end
    if PlaySound then
        PlaySound("igMainMenuOptionCheckBoxOn")
    end
    self:SetMode((self.mode - 1 + (delta or 1)) % count + 1)
end

function MuteDialog:SetOffset(value)
    value = math.floor((tonumber(value) or 0) + 0.5)
    value = math.max(0, math.min(maxOffset(self), value))
    if value == self.offset then
        return
    end
    self.offset = value
    self:Refresh()
    if self.scrollbar then
        self.scrollbar:SetValue(value)
    end
end

function MuteDialog:Scroll(delta)
    self:SetOffset(self.offset + (delta or 0))
end

-- Ticks / unticks row `index`: /qmc mute or unmute, then the rows again.
function MuteDialog:Toggle(index)
    local item = self.list[index]
    local mode = self.modes[self.mode]
    if not (self:IsShown() and item and mode) then
        return
    end
    if PlaySound then
        PlaySound(item.muted and "igMainMenuOptionCheckBoxOff" or "igMainMenuOptionCheckBoxOn")
    end
    if item.muted then
        addon:UnmuteCommand(mode.name .. " " .. item.muted)
    else
        addon:MuteCommand(mode.name .. " " .. item.entry)
    end
    self:Reload()
end

function MuteDialog:Open(source, anchor)
    self:Build()
    self:Cancel()
    local Dialog = addon.Dialog
    Dialog:Cancel()
    addon.IconPicker:Cancel()
    addon.Menu:Close()
    Dialog.ReleaseKeyboard()
    self.isOpen = true

    self.modes = readModes(source)
    local index = 1
    for position, mode in ipairs(self.modes) do
        if mode.name == self.lastMode then
            index = position
        end
    end
    self.mode = index
    self.offset = 0
    self.list = buildList(self.modes[index])

    -- Levels as the dialog's: above the window, its art and the export
    -- window; a menu would still go above it.
    local owner = anchor or Dialog.mainOwner
    local level = Dialog.OwnerLevel(owner)
    if owner then
        if not self.veil or self.veil:GetParent() ~= owner then
            self.veil = Dialog.CreateVeil(owner)
        end
        self.veil:SetFrameLevel(level + Dialog.LEVEL_VEIL)
        self.veil:Show()
    end
    local frame = self.frame
    Theme.ScalePopup(frame) -- the windows' scale (Theme.lua)
    frame:SetFrameStrata("FULLSCREEN_DIALOG")
    frame:SetFrameLevel(level + Dialog.LEVEL_DIALOG)
    self.catcher:SetFrameLevel(level + Dialog.LEVEL_DIALOG - 1)
    self.catcher:Show()
    -- Child levels don't follow a later change of the parent's: set each.
    self.body:SetFrameLevel(level + Dialog.LEVEL_DIALOG + 1)
    local childLevel = level + Dialog.LEVEL_DIALOG + 3
    self.well:SetFrameLevel(childLevel - 1)
    for _, child in ipairs({ self.texts, self.prevButton, self.nextButton, self.scrollbar }) do
        child:SetFrameLevel(childLevel)
    end
    for _, row in ipairs(self.rows) do
        row:SetFrameLevel(childLevel)
    end
    for _, button in ipairs({ self.upButton, self.downButton }) do
        if button then
            button:SetFrameLevel(childLevel + 1)
        end
    end
    -- Created on UIParent by AceGUI: set the strata, don't inherit it.
    self.closeButton.frame:SetFrameStrata(frame:GetFrameStrata())
    self.closeButton.frame:SetFrameLevel(childLevel)

    frame:ClearAllPoints()
    if owner and owner.IsShown and owner:IsShown() then
        frame:SetPoint("CENTER", owner, "CENTER", 0, 20)
    else
        frame:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
    end
    frame:Show()
    self:UpdateBar()
    self:Refresh()
    if PlaySound then
        PlaySound("igMainMenuOpen")
    end
end

function MuteDialog:Close()
    self.isOpen = nil
    if self.frame then
        self.frame:Hide()
    end
    if self.veil then
        self.veil:Hide()
    end
    if self.catcher then
        self.catcher:Hide()
    end
    addon.Tooltip:Hide()
end

function MuteDialog:Cancel()
    if not self:IsShown() then
        return
    end
    self:Close()
    if PlaySound then
        PlaySound("igMainMenuClose")
    end
end
