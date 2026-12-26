local addon = WMacroCompiler
local AceGUI = LibStub("AceGUI-3.0")
local Theme = addon.Theme
local Notify = addon.Notify
local Settings = addon.Settings

--[[-----------------------------------------------------------------------------
NotifyWindow (addon.NotifyWindow, §5.20): the alerts' and cast bars'
display settings, a topic of the Settings page:

  Alerts ------------------------   Cast bars ---------------------
  Font          [Friz Quadrata  v]  Width      [======|========] 220
  Text size     [====|==========] 22  Height   [===|===========] 20
  Duration      [==|============] 3 s Font     [Friz Quadrata  v]
  Shown at once [3              v]  Texture    [Blizzard       v]
  New alerts    [On top         v]  [x] Icon  [x] Time left  [x] Caster
  (what each is for)
  Place on the screen --------------------------------------------
  Alerts                            X [0   ]   Y [180 ]
  Cast bars     [Stack          v]  X [0   ]   Y [80  ]
  [Unlock] [Centre] [Reset]
  Try them -------------------------------------------------------
  [Test]

The fonts and the bar texture are LibSharedMedia-3.0's (SharedMedia) and
the game's own, listed when the topic is shown.

Opened from the Settings page, by the Alerts page's Settings button and by
/qmc notify. The settings are account-wide, in settings.notify (Notify.lua);
each choice applies at once.

X and Y take whole numbers, applied on Enter or on leaving the field;
Centre sets both areas' X to 0, Reset puts both back where they start.

Unlock hides the window and turns the alert area and the bar area into
handles: a panel over each to drag, its X and Y above it (the alert area as
tall as the alerts it can show, the bar area showing a sample bar); under the
alert area Lock, Test, Centre and Reset. A drop within SNAP of the centre
line, or of where the drag started on either axis, stays on that line, so a
drag up or down keeps X. Lock, or opening these settings again, puts the
handles away; Lock brings the window back. Being unlocked is not saved.

  NotifyWindow:Open(), :IsShown(), :Refresh(), :Unlock(), :Lock(),
  :IsUnlocked(), :Test(), :Centre(), :Reset()
  Fields: sliders and dropdowns and checks (by setting key), xBox, yBox,
  barXBox, barYBox, barPlaceDropdown, unlockButton, testButton,
  centreButton, resetButton; handle, handleLabel, barHandleLabel,
  lockButton, handleTestButton, handleCentreButton, handleResetButton
  (while unlocked).
-------------------------------------------------------------------------------]]
local NotifyWindow = {}
addon.NotifyWindow = NotifyWindow

local ROW_H = 36
local BUTTON_H = 26
-- Two columns, each a label and its field.
local BARS_X = 324
local COLUMN_W, FIELD_X, FIELD_W = 304, 104, 200
local FIRST_HEADING, FIRST_ROW = 9, 37
local NOTE_TOP = 222
local PLACE_HEADING, PLACE_ROW = 267, 295
local X_X, Y_X, BOX_GAP, BOX_W = 330, 446, 16, 80
local PLACE_BUTTONS, PLACE_W, PLACE_STEP = 367, 92, 100
local PLACE_NOTE = 401
local TRY_HEADING, TRY_ROW = 433, 461
local HANDLE_W = 80          -- the handles' buttons
local SNAP = 10              -- a drop this close to a line stays on it
local HANDLE_ROOM = 5        -- a handle stands this far outside its area
local HANDLE_GAP = 14        -- the handle's buttons under the area

local function counts()
    local list, order = {}, {}
    for count = 1, 6 do
        list[count] = tostring(count)
        order[#order + 1] = count
    end
    return list, order
end

-- SharedMedia's names and the game's own (Notify.MediaList).
local function media(kind)
    return function()
        local list, order = {}, {}
        for _, name in ipairs(Notify.MediaList(kind)) do
            list[name] = name
            order[#order + 1] = name
        end
        return list, order
    end
end

local function grows()
    return { down = "On top", up = "At bottom" }, { "down", "up" }
end

-- The settings of each section, in their order: settings.notify's key, its
-- label, and a slider's range (min, max, step) and text or a dropdown's
-- choices.
local ALERT_ROWS = {
    { key = "font", label = "Font", choices = media("font") },
    { key = "fontSize", label = "Text size", slider = { 14, 36, 2 } },
    { key = "duration", label = "Duration", slider = { 1, 20, 1 }, format = function(value)
        return value .. " s"
    end },
    { key = "maxShown", label = "Shown at once", choices = counts },
    { key = "grow", label = "New alerts", choices = grows },
}
local BAR_ROWS = {
    { key = "barWidth", label = "Width", slider = { 100, 400, 10 } },
    { key = "barHeight", label = "Height", slider = { 12, 40, 1 } },
    { key = "barFont", label = "Font", choices = media("font") },
    { key = "barTexture", label = "Texture", choices = media("statusbar") },
}
local BAR_CHECKS = {
    { key = "barIcon", label = "Icon", x = 0, width = 90 },
    { key = "barTime", label = "Time left", x = 96, width = 110 },
    { key = "barName", label = "Caster", x = 212, width = 92 },
}

-- The X and Y rows: the alert area's, and the cast bars' (the stack's, or
-- the detached unit picked above them).
local PLACES = {
    { area = "alerts", label = "Alerts", x = "xBox", y = "yBox" },
    { area = "barPlace", label = "Cast bars", x = "barXBox", y = "barYBox" },
}

--[[ Building ]]

-- Child levels don't follow the widget's into its new parent in every
-- client: the thumb goes over its track.
local function raiseThumb(slider)
    local level = slider.frame:GetFrameLevel()
    slider.track:SetFrameLevel(level + 1)
    slider.slider:SetFrameLevel(level + 2)
end

function NotifyWindow:Build(frame)
    self.sliders, self.dropdowns, self.checks = {}, {}, {}
    local function rows(list, x)
        local y = FIRST_ROW
        for _, row in ipairs(list) do
            Settings.Label(frame, row.label, x, y)
            local widget
            if row.slider then
                widget = AceGUI:Create("WMC-Slider")
                widget:SetSliderValues(row.slider[1], row.slider[2], row.slider[3])
                widget:SetFormatter(row.format)
                self.sliders[row.key] = widget
            else
                widget = AceGUI:Create("WMC-Dropdown")
                widget:SetLabel("")
                widget:SetList(row.choices())
                self.dropdowns[row.key] = widget
            end
            widget:SetWidth(FIELD_W)
            widget:SetCallback("OnValueChanged", function(_, _, value)
                self:Set(row.key, value)
            end)
            Settings.Put(widget, frame, x + FIELD_X, y + (row.slider and 1 or 0))
            if row.slider then
                raiseThumb(widget)
            end
            y = y + ROW_H
        end
        return y
    end

    Settings.Heading(frame, "Text alerts", FIRST_HEADING, 0, COLUMN_W)
    rows(ALERT_ROWS, 0)
    Settings.Note(frame, "Duration is for an alert without a DURATION of its own.", 0, NOTE_TOP, COLUMN_W)

    Settings.Heading(frame, "Cast bars", FIRST_HEADING, BARS_X)
    local y = rows(BAR_ROWS, BARS_X)
    for _, check in ipairs(BAR_CHECKS) do
        self.checks[check.key] = Settings.Put(Settings.Check(frame, check.label, check.width, function(on)
            self:Set(check.key, on)
        end), frame, BARS_X + check.x, y + 1)
    end
    Settings.Note(frame, "A bar takes the caster's class colour; a #CASTBAR's COLOR and NOICON change its own bars.",
        BARS_X, NOTE_TOP, COLUMN_W)

    Settings.Heading(frame, "Place on the screen", PLACE_HEADING)
    self.barPlace = "bars"
    for index, place in ipairs(PLACES) do
        y = PLACE_ROW + (index - 1) * ROW_H
        Settings.Label(frame, place.label, 0, y)
        for axis, x in pairs({ x = X_X, y = Y_X }) do
            Settings.Label(frame, string.upper(axis), x, y)
            local box = AceGUI:Create("WMC-EditBox")
            box:SetLabel("")
            box:SetWidth(BOX_W)
            box:SetMaxLetters(6)
            local function area()
                return place.area == "barPlace" and self.barPlace or place.area
            end
            box:SetCallback("OnEnterPressed", function()
                self:SetAxis(area(), axis, box)
                box:ClearFocus()
            end)
            box.editbox:HookScript("OnEditFocusLost", function() self:SetAxis(area(), axis, box) end)
            self[place[axis]] = Settings.Put(box, frame, x + BOX_GAP, y)
        end
    end
    local dropdown = AceGUI:Create("WMC-Dropdown")
    dropdown:SetLabel("")
    dropdown:SetWidth(FIELD_W)
    dropdown:SetCallback("OnValueChanged", function(_, _, value)
        self.barPlace = value
        self:Refresh()
    end)
    self.barPlaceDropdown = Settings.Put(dropdown, frame, FIELD_X, PLACE_ROW + ROW_H)
    local function button(text, x, top, onClick)
        return Settings.Put(Settings.Button(frame, text, PLACE_W, onClick), frame, x, top)
    end
    self.unlockButton = button("Unlock", 0, PLACE_BUTTONS, function() self:Unlock() end)
    self.centreButton = button("Centre", PLACE_STEP, PLACE_BUTTONS, function() self:Centre() end)
    self.resetButton = button("Reset", 2 * PLACE_STEP, PLACE_BUTTONS, function() self:Reset() end)
    Settings.Note(frame, "Unlock hides the window and shows both to drag.", 3 * PLACE_STEP + 12, PLACE_BUTTONS + 6)
    Settings.Note(frame, "X and Y run from the screen's centre to the newest alert's edge and the first bar's top.",
        0, PLACE_NOTE)

    Settings.Heading(frame, "Try them", TRY_HEADING)
    self.testButton = button("Test", 0, TRY_ROW, function() self:Test() end)
    Settings.Note(frame, "Shows a sample alert and a sample cast bar.", PLACE_STEP + 4, TRY_ROW + 6)
end

--[[ Showing ]]

function NotifyWindow:IsShown()
    return Settings:IsShown("alerts")
end

function NotifyWindow:Refresh()
    local saved = Notify.Settings()
    for key, slider in pairs(self.sliders) do
        slider:SetValue(saved[key])
    end
    local rows = { unpack(ALERT_ROWS) }
    for _, row in ipairs(BAR_ROWS) do
        rows[#rows + 1] = row
    end
    for _, row in ipairs(rows) do
        local dropdown = self.dropdowns[row.key]
        if dropdown then
            local list, order = row.choices()
            -- a value set by hand outside the list still shows
            if not list[saved[row.key]] then
                list[saved[row.key]] = tostring(saved[row.key])
                table.insert(order, saved[row.key])
            end
            dropdown:SetList(list, order)
            dropdown:SetValue(saved[row.key])
        end
    end
    for key, box in pairs(self.checks) do
        box:SetValue(saved[key])
    end
    local list, order = { bars = "Stack" }, { "bars" }
    for _, address in ipairs(Notify:Detached()) do
        list[address] = Notify.PlaceName(address) .. " bar"
        order[#order + 1] = address
    end
    if not list[self.barPlace] then
        self.barPlace = "bars"
    end
    self.barPlaceDropdown:SetList(list, order)
    self.barPlaceDropdown:SetValue(self.barPlace)
    for _, place in ipairs(PLACES) do
        local x, y = Notify:GetPlace(place.area == "barPlace" and self.barPlace or place.area)
        self[place.x]:SetText(tostring(x))
        self[place.y]:SetText(tostring(y))
    end
end

function NotifyWindow:Open()
    Settings:Open("alerts")
end

Settings:Register("alerts", {
    text = "Alerts",
    sign = "alerts",
    Build = function(frame) NotifyWindow:Build(frame) end,
    Refresh = function() NotifyWindow:Refresh() end,
    Shown = function() NotifyWindow:Lock(true) end,
})

-- A setting chosen: saved and applied.
function NotifyWindow:Set(key, value)
    Notify.Settings()[key] = value
    Notify:ApplySettings()
    if self:IsUnlocked() then
        self:PlaceHandle()
    end
end

-- A number typed in an X or Y field: the area moves there; anything else
-- puts the saved value back.
function NotifyWindow:SetAxis(area, axis, box)
    local value = tonumber(box:GetText())
    if value then
        if axis == "x" then
            Notify:SetPlace(value, nil, area)
        else
            Notify:SetPlace(nil, value, area)
        end
        if self:IsUnlocked() then
            self:PlaceHandle()
        end
    end
    local x, y = Notify:GetPlace(area)
    box:SetText(tostring(axis == "x" and x or y))
end

-- After an area moved: the fields and the handles follow.
function NotifyWindow:Moved()
    if self:IsShown() then
        self:Refresh()
    end
    if self:IsUnlocked() then
        self:PlaceHandle()
    end
end

-- Every area: the alerts, the stack and each detached unit's place.
local function areas()
    local list = { "alerts", "bars" }
    for _, address in ipairs(Notify:Detached()) do
        list[#list + 1] = address
    end
    return list
end

local function areaFrame(area)
    if area == "alerts" then
        return Notify.frame
    elseif area == "bars" then
        return Notify.barArea
    end
    return Notify:UnitArea(area)
end

function NotifyWindow:Centre()
    for _, area in ipairs(areas()) do
        Notify:SetPlace(0, nil, area)
    end
    self:Moved()
end

function NotifyWindow:Reset()
    for _, area in ipairs(areas()) do
        Notify:ResetPlace(area)
    end
    self:Moved()
end

-- A sample alert and a sample cast bar with the current settings.
function NotifyWindow:Test()
    Notify:Show("Test alert " .. (Notify.count + 1), { r = 1, g = 1, b = 1 })
    Notify:TestBar()
end

--[[ The handles (unlocked) ]]

function NotifyWindow:IsUnlocked()
    return self.handle ~= nil and self.handle:IsShown()
end

local function Area_OnDragStart(frame)
    local x, y = Notify:GetPlace(frame.notifyArea)
    frame.dragFrom = { x = x, y = y }
    frame:StartMoving()
end

-- A dropped value near the centre line or near where the drag started
-- stays on that line.
local function snap(value, from)
    if math.abs(value) < SNAP then
        return 0
    elseif from and math.abs(value - from) < SNAP then
        return from
    end
    return value
end

-- An area's anchor (Notify:Place) from where it was dropped, as an offset
-- from the screen centre; the areas keep UIParent's scale. The alert area's
-- is its top edge growing down, its bottom growing up; a bar area's is its
-- top.
local function Area_OnDragStop(frame)
    frame:StopMovingOrSizing()
    local area = frame.notifyArea
    local from = frame.dragFrom or {}
    frame.dragFrom = nil
    local x, y = frame:GetCenter()
    if x and y then
        local half = (frame:GetHeight() or 0) / 2
        local up = area == "alerts" and Notify.Settings().grow == "up"
        local edge = up and y - half or y + half
        Notify:SetPlace(snap(x - (UIParent:GetWidth() or 0) / 2, from.x),
            snap(edge - (UIParent:GetHeight() or 0) / 2, from.y), area)
    else
        Notify:Place()
    end
    NotifyWindow:Moved()
end

-- A handle's look on an area: a dark fill and a brass line round what it
-- shows, a label above it.
local function handleParts(area)
    area:SetMovable(true)
    area:SetClampedToScreen(true)
    area:RegisterForDrag("LeftButton")
    area:SetScript("OnDragStart", Area_OnDragStart)
    area:SetScript("OnDragStop", Area_OnDragStop)
    local fill = area:CreateTexture(nil, "BACKGROUND")
    fill:SetPoint("TOPLEFT", area, "TOPLEFT", -HANDLE_ROOM + 1, HANDLE_ROOM - 1)
    fill:SetPoint("BOTTOMRIGHT", area, "BOTTOMRIGHT", HANDLE_ROOM - 1, -HANDLE_ROOM + 1)
    fill:SetTexture(0, 0, 0, 0.55)
    local panel = Theme.CreateSlice(area, "BORDER")
    panel:SetHollow(true)
    panel:SetOutset(HANDLE_ROOM, HANDLE_ROOM, HANDLE_ROOM, HANDLE_ROOM)
    panel:SetPiece("handle")
    local label = area:CreateFontString(nil, "ARTWORK", "QuintessenceFontNormal")
    label:SetPoint("BOTTOM", area, "TOP", 0, HANDLE_ROOM + 4)
    local parts = { fill = fill, panel = panel, label = label }
    function parts:Show(on)
        for _, part in ipairs({ self.fill, self.panel, self.label }) do
            if on then
                part:Show()
            else
                part:Hide()
            end
        end
    end
    parts:Show(false)
    return parts
end

-- An area's handle, made the first time it is unlocked.
function NotifyWindow:AreaHandle(area)
    local handle = self.areaHandles[area]
    if not handle then
        handle = handleParts(areaFrame(area))
        self.areaHandles[area] = handle
        self.handleLabels[area] = handle.label
    end
    return handle
end

function NotifyWindow:BuildHandle()
    if self.handle then
        return
    end
    Notify:Build()
    local area = Notify.frame
    -- On the alert area itself, under the alerts' text.
    local handle = CreateFrame("Frame", nil, area)
    handle:Hide()
    handle:SetAllPoints(area)
    self.handle = handle
    self.areaHandles, self.handleLabels = {}, {}
    self.handleLabel = self:AreaHandle("alerts").label
    self.barHandleLabel = self:AreaHandle("bars").label

    local function button(text, onClick)
        local widget = Settings.Button(UIParent, text, HANDLE_W, onClick)
        widget.frame:Hide()
        return widget
    end
    self.lockButton = button("Lock", function() self:Lock() end)
    self.handleTestButton = button("Test", function() self:Test() end)
    self.handleCentreButton = button("Centre", function() self:Centre() end)
    self.handleResetButton = button("Reset", function() self:Reset() end)
    self.handleButtons = { self.lockButton, self.handleTestButton, self.handleCentreButton,
        self.handleResetButton }
end

-- The handle's buttons in a row under the alert area, and each area's X
-- and Y above it.
function NotifyWindow:PlaceHandle()
    local alerts = Notify.frame
    local left = -(#self.handleButtons * (HANDLE_W + 6) - 6) / 2
    for index, button in ipairs(self.handleButtons) do
        button.frame:ClearAllPoints()
        button.frame:SetPoint("TOPLEFT", alerts, "BOTTOM", left + (index - 1) * (HANDLE_W + 6), -HANDLE_GAP)
    end
    for _, area in ipairs(areas()) do
        local name = area == "alerts" and "Alerts" or area == "bars" and "Cast bars"
            or (Notify.PlaceName(area) .. " bar")
        local x, y = Notify:GetPlace(area)
        self:AreaHandle(area).label:SetText(string.format("%s: drag to move   X %d, Y %d", name, x, y))
    end
end

-- Hides the window and shows every area to drag, each bar area with a
-- sample bar, above the window should it be opened meanwhile.
function NotifyWindow:Unlock()
    self:BuildHandle()
    local window = addon.UI.window
    local Dialog = addon.Dialog
    local level = Dialog.OwnerLevel(window.frame) + Dialog.LEVEL_DIALOG
    window:Hide()
    self.unlocked = areas()
    for _, area in ipairs(self.unlocked) do
        local frame = areaFrame(area)
        frame:SetFrameStrata("FULLSCREEN_DIALOG")
        frame:SetFrameLevel(level)
        frame:EnableMouse(true)
        self:AreaHandle(area):Show(true)
    end
    Notify:ShowSample(true)
    Notify:ApplySettings()
    for _, widget in ipairs(self.handleButtons) do
        widget.frame:SetFrameStrata("FULLSCREEN_DIALOG")
        widget.frame:SetFrameLevel(level + 1)
        widget.frame:Show()
    end
    self.handle:Show()
    self:PlaceHandle()
end

-- Puts the handles away; the settings come back unless `quiet`.
function NotifyWindow:Lock(quiet)
    if not self:IsUnlocked() then
        return
    end
    for _, area in ipairs(self.unlocked or {}) do
        local frame = areaFrame(area)
        frame:StopMovingOrSizing()
        frame:EnableMouse(false)
        frame:SetFrameStrata("HIGH")
        self:AreaHandle(area):Show(false)
    end
    self.unlocked = nil
    Notify:ShowSample(false)
    self.handle:Hide()
    for _, button in ipairs(self.handleButtons) do
        button.frame:Hide()
    end
    if not quiet then
        self:Open()
    end
end
