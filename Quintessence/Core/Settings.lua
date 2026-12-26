local addon = WMacroCompiler
local AceGUI = LibStub("AceGUI-3.0")
local Theme = addon.Theme

--[[-----------------------------------------------------------------------------
Settings (addon.Settings): the window's Settings page: its topics in the
column, the one shown beside them, under a plate with its name:

  MACROS ----------- | [sign  Loadouts                               ]
    Macro bank       |
   [Loadouts       ] |  what the topic builds
  QUINTESSENCE ----- |
    Window           |
    ...              |  (a line for what went wrong)

A topic belongs to the file that has its settings, which registers it:

  Settings:Register(value, {
      text = , sign = ,       its name; its art ("settings-<sign>")
      Build = function(frame) its parts, on a frame WIDTH x HEIGHT, made the
                              first time it is shown
      Refresh = function()    puts what is saved in them
      Shown = function()      it came on screen (nil: nothing more to do)
      Hidden = function() })  it left the screen (nil: likewise)

GROUPS has their order.

  Settings:Open(topic)        topic nil: the one last shown
  :IsShown(topic)             the page is on screen (at that topic)
  :Refresh(), :SetStatus(text, color)
  Fields: page, topic, topics (by value), rows (by value), status

The parts topics are made of, in units from the frame's top left:
  .Heading(frame, text, y, x, width), .Label(frame, text, x, y),
  .Note(frame, text, x, y, width), .Button(frame, text, width, onClick),
  .Check(frame, text, width, onChange), .Put(widget, frame, x, y),
  .CreateBand(page, x, y)     the plate at a page's head, WIDTH x BAND_HEIGHT:
                              .title, :SetSign(sign)
A row is ROW_HEIGHT tall; a label's y is its row's top.
-------------------------------------------------------------------------------]]
local Settings = { topics = {}, rows = {} }
addon.Settings = Settings

local GROUPS = {
    { text = "Templates", "alerts", "rival" },
    { text = "Macros", "bank", "loadouts" },
    { text = "Quintessence", "window", "keys", "import" },
}

-- The page, from its top left.
local COLUMN_WIDTH = 258
local LIST_X, LIST_WIDTH, LIST_TOP = 13, 232, 6
local GROUP_STEP, GROUP_GAP = 23, 7
local TOPIC_HEIGHT, TOPIC_STEP, TOPIC_TEXT_X = 28, 30, 16
local LEFT, TOP, HEADER_HEIGHT = 270, 10, 40
local SIGN_X, TITLE_X = 25, 72
local STATUS_TOP, STATUS_HEIGHT = 616, 16
local ROW_HEIGHT = 26

Settings.WIDTH = 628
Settings.HEIGHT = STATUS_TOP - TOP - HEADER_HEIGHT
Settings.ROW_HEIGHT = ROW_HEIGHT
Settings.BAND_HEIGHT = HEADER_HEIGHT
Settings.BAND_TITLE_X = TITLE_X

--[[ Parts ]]

function Settings.Put(widget, frame, x, y)
    widget.frame:SetParent(frame)
    widget.frame:ClearAllPoints()
    widget.frame:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -y)
    widget.frame:Show()
    return widget
end

-- With a line on to `width` (nil: the frame's right edge).
function Settings.Heading(frame, text, y, x, width)
    x = x or 0
    local heading = Theme.CreateHeading(frame, true)
    heading:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -y)
    heading:SetWidth(width or Settings.WIDTH - x)
    heading:SetText(text)
    return heading
end

function Settings.Label(frame, text, x, y)
    local label = frame:CreateFontString(nil, "OVERLAY", "QuintessenceFontNormal")
    label:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -y + Theme.LabelY(label, ROW_HEIGHT))
    label:SetJustifyH("LEFT")
    label:SetText(text)
    return label
end

function Settings.Note(frame, text, x, y, width)
    local note = frame:CreateFontString(nil, "OVERLAY", "QuintessenceFontNote")
    note:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -y)
    note:SetWidth(width or Settings.WIDTH - x)
    note:SetJustifyH("LEFT")
    note:SetJustifyV("TOP")
    note:SetText(text)
    return note
end

function Settings.Button(frame, text, width, onClick)
    local button = AceGUI:Create("WMC-Button")
    button.frame:SetParent(frame)
    button:SetText(text)
    button:SetWidth(width)
    button:SetCallback("OnClick", onClick)
    return button
end

function Settings.Check(frame, text, width, onChange)
    local box = AceGUI:Create("WMC-CheckBox")
    box.frame:SetParent(frame)
    box:SetLabel(text)
    box:SetWidth(width)
    box:SetCallback("OnValueChanged", function(_, _, checked)
        onChange(checked and true or false)
    end)
    return box
end

function Settings.CreateBand(page, x, y)
    local band = CreateFrame("Frame", nil, page)
    band:SetPoint("TOPLEFT", page, "TOPLEFT", x, -y)
    band:SetWidth(Settings.WIDTH)
    band:SetHeight(HEADER_HEIGHT)
    Theme.CreateSlice(band, "BACKGROUND"):SetPiece("settings-header")
    local sign = band:CreateTexture(nil, "ARTWORK")
    local width, height = Theme.PieceSize("settings-window")
    sign:SetWidth(width)
    sign:SetHeight(height)
    sign:SetPoint("TOPLEFT", band, "TOPLEFT", SIGN_X - width / 2, -(HEADER_HEIGHT - width) / 2)
    band.title = band:CreateFontString(nil, "OVERLAY", "QuintessenceFontHeader")
    band.title:SetPoint("TOPLEFT", band, "TOPLEFT", TITLE_X, Theme.LabelY(band.title, HEADER_HEIGHT))
    function band:SetSign(name)
        Theme.SetPiece(sign, "settings-" .. name)
    end
    return band
end

--[[ The page ]]

function Settings:Register(value, topic)
    self.topics[value] = topic
end

local function Row_Paint(row)
    local chosen = row.value == Settings.topic
    if chosen or row.hovered then
        row.plate:SetPiece(chosen and "settings-topic-on" or "key-row-hover")
        row.plate:Show()
    else
        row.plate:Hide()
    end
    row.text:SetTextColor(unpack(chosen and Theme.colors.ink or Theme.colors.text))
end

local function createRow(page, value, y)
    local row = CreateFrame("Button", nil, page)
    row.value = value
    row:SetPoint("TOPLEFT", page, "TOPLEFT", LIST_X, -y)
    row:SetWidth(LIST_WIDTH)
    row:SetHeight(TOPIC_HEIGHT)
    row.plate = Theme.CreateSlice(row, "BACKGROUND")
    row.text = row:CreateFontString(nil, "OVERLAY", "QuintessenceFontHighlight")
    row.text:SetPoint("TOPLEFT", row, "TOPLEFT", TOPIC_TEXT_X, Theme.LabelY(row.text, TOPIC_HEIGHT))
    row.text:SetText(Settings.topics[value].text)
    row:SetScript("OnEnter", function()
        row.hovered = true
        Row_Paint(row)
    end)
    row:SetScript("OnLeave", function()
        row.hovered = false
        Row_Paint(row)
    end)
    row:SetScript("OnClick", function()
        if PlaySound then
            PlaySound("igMainMenuOption")
        end
        Settings:ShowTopic(value)
    end)
    Row_Paint(row)
    return row
end

-- Nil before PLAYER_LOGIN.
function Settings:BuildPage()
    if self.page or not (addon.db and addon.Macros.db) then
        return self.page
    end
    local page = addon.UI:CreatePage()
    self.page = page
    Theme.CreateColumn(page, COLUMN_WIDTH)
    local y = LIST_TOP
    for _, group in ipairs(GROUPS) do
        local name = Theme.CreateHeading(page, true, true)
        name:SetPoint("TOPLEFT", page, "TOPLEFT", LIST_X, -y)
        name:SetWidth(LIST_WIDTH)
        name:SetText(group.text)
        y = y + GROUP_STEP
        for _, value in ipairs(group) do
            self.rows[value] = createRow(page, value, y)
            self.topic = self.topic or value
            y = y + TOPIC_STEP
        end
        y = y + GROUP_GAP
    end

    self.header = Settings.CreateBand(page, LEFT, TOP)
    self.title = self.header.title

    local status = page:CreateFontString(nil, "OVERLAY", "QuintessenceFontHighlight")
    status:SetPoint("TOPLEFT", page, "TOPLEFT", LEFT, -STATUS_TOP)
    status:SetWidth(self.WIDTH)
    status:SetHeight(STATUS_HEIGHT) -- one line; a longer one is cut
    status:SetJustifyH("LEFT")
    self.status = status
    return page
end

function Settings:IsShown(topic)
    return addon.UI:IsPageShown("settings") and (topic == nil or topic == self.topic)
end

function Settings:Open(topic)
    addon.UI:OpenPage("settings", function()
        self:ShowTopic(topic or self.topic)
    end)
end

-- The topic on screen changed: the one before is told, then the new one.
local function leave(self)
    local shown = self.shownTopic
    self.shownTopic = nil
    if shown and shown.Hidden then
        shown.Hidden()
    end
end

function Settings:ShowTopic(value)
    local topic = self.topics[value]
    self.topic = value
    if self.shownTopic ~= topic then
        addon.Menu:Close()
        AceGUI:ClearFocus()
        leave(self)
        self:SetStatus("")
        self.shownTopic = topic
        if self.topicFrame then
            self.topicFrame:Hide()
        end
        if not topic.frame then
            local frame = CreateFrame("Frame", nil, self.page)
            frame:SetPoint("TOPLEFT", self.page, "TOPLEFT", LEFT, -(TOP + HEADER_HEIGHT))
            frame:SetWidth(self.WIDTH)
            frame:SetHeight(self.HEIGHT)
            topic.frame = frame
            topic.Build(frame)
        end
        self.topicFrame = topic.frame
        topic.frame:Show()
        self.title:SetText(topic.text)
        self.header:SetSign(topic.sign)
        for _, row in pairs(self.rows) do
            Row_Paint(row)
        end
        if topic.Shown then
            topic.Shown()
        end
    end
    topic.Refresh()
end

function Settings:PageShown()
    self:ShowTopic(self.topic)
end

function Settings:PageHidden()
    leave(self)
    addon.Tooltip:Hide()
end

function Settings:WindowClosed()
    self:PageHidden()
end

-- What is saved changed, by a command or another window.
function Settings:Refresh()
    if self:IsShown() and self.shownTopic then
        self.shownTopic.Refresh()
    end
end

-- A line at the page's foot (color: a code; nil: none).
function Settings:SetStatus(text, color)
    if self.status then
        self.status:SetText(text and text ~= "" and (color or "") .. text .. (color and "|r" or "") or "")
    end
end

--[[ Rival ]]

do
    local Rival = {}
    Settings.Rival = Rival

    Settings:Register("rival", {
        text = "Rival",
        sign = "rival",
        Build = function(frame)
            Settings.Heading(frame, "In arenas", 9)
            Rival.arenaBox = Settings.Check(frame, "Automatic rival in arenas", Settings.WIDTH, function(on)
                addon:SetArenaRival(on)
            end)
            Settings.Put(Rival.arenaBox, frame, 0, 37)
            Settings.Note(frame, "The last opponent left alive becomes your rival, and your duel macros follow them."
                .. " Off: no rival in arenas.", 26, 64)
        end,
        Refresh = function()
            Rival.arenaBox:SetValue(addon.State:ArenaRivalOn())
        end,
    })
end

--[[ Window ]]

do
    local SIZES = { { "smaller", "Smaller" }, { "normal", "Normal" }, { "larger", "Larger" } }
    local FIELD_X, CHOICE_WIDTH, CHOICE_STEP = 130, 98, 104
    local Window = {}
    Settings.Window = Window

    Settings:Register("window", {
        text = "Window",
        sign = "window",
        Build = function(frame)
            Settings.Heading(frame, "Size", 9)
            Settings.Label(frame, "Window size", 0, 39)
            Window.sizes = {}
            for index, size in ipairs(SIZES) do
                local button
                button = Settings.Button(frame, size[2], CHOICE_WIDTH, function()
                    addon.UI:SetWindowSize(size[1], button.frame)
                end)
                Settings.Put(button, frame, FIELD_X + (index - 1) * CHOICE_STEP, 39)
                Window.sizes[size[1]] = button
            end
            Settings.Note(frame, "Normal is the sharpest.", FIELD_X, 73)

            Settings.Heading(frame, "Saving", 109)
            Window.saveBox = Settings.Check(frame, "Save edits on leaving a macro or template", Settings.WIDTH, function(on)
                addon.Macros.db.settings.saveOnLeave = on
            end)
            Settings.Put(Window.saveBox, frame, 0, 137)
            Settings.Note(frame, "On the Macros page and in the Compiler, and on closing the window. Off: ask.", 26, 164)

            Settings.Heading(frame, "On the screen", 202)
            Window.minimapBox = Settings.Check(frame, "Minimap button", 200, function(on)
                addon.MinimapButton:SetShown(on)
            end)
            Settings.Put(Window.minimapBox, frame, 0, 231)
        end,
        Refresh = function()
            local size = addon.db.settings.windowSize or "normal"
            for value, button in pairs(Window.sizes) do
                button:SetStyle(value == size and "choiceon" or "choice")
            end
            Window.saveBox:SetValue(addon.Macros.db.settings.saveOnLeave ~= false)
            Window.minimapBox:SetValue(addon.MinimapButton:IsShown())
        end,
    })
end
