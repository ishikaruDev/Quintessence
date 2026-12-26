local addon = WMacroCompiler
local Keys = addon.Keys

--[[-----------------------------------------------------------------------------
GameKeys (addon.GameKeys): the keys that aren't Quintessence's, as the
client and the bar addons have them, or as a key profile does. Read only:
nothing here sets one.

Three sources, a command in the first that has it:
  the client's list   GetBinding, under its headings (HEADER_... commands),
                      the addons that declare theirs (Bartender) among them.
                      A heading without a name (HEADER_BLANK) only leaves
                      room in the client's window: the group goes on
  ElvUI's bars        its 6th to 10th are declared nowhere: asked for by
                      name, a group for each bar that exists, after the
                      game's own bars
  every other key     each key with each modifier, for what is bound past
                      the list: a spell, an addon's button; "Other keys"

  GameKeys:Read(viewed) -> groups, in order: { id, name, rows }; a row:
                        { command, name, keys (its keys, maybe none) }.
                        viewed: a profile's { [command] = keys } to show
                        instead of the keys in use; its rows: .viewed
  GameKeys.ElvUICommands() -> every command of ElvUI's bars 6 to 10
  GameKeys:Keys(groups) -> every key in them
  GameKeys.Content(row) -> what is on an action button's row now: a spell,
                        an item or a macro by name, or "empty"; nil: not an
                        action button's, or not known
-------------------------------------------------------------------------------]]
local GameKeys = {}
addon.GameKeys = GameKeys

local HEADER = "^HEADER_"
local BUTTONS = 12              -- a bar's
local ELVUI_BARS = 10
-- ElvUI's bars with commands of their own.
local ELVUI_COMMANDS = { [6] = "ELVUIBAR6BUTTON", [7] = "EXTRABAR7BUTTON", [8] = "EXTRABAR8BUTTON",
    [9] = "EXTRABAR9BUTTON", [10] = "EXTRABAR10BUTTON" }
-- The game's bars: a command's start, and its button's.
local GAME_BARS = {
    ACTIONBUTTON = "ActionButton",
    MULTIACTIONBAR1BUTTON = "MultiBarBottomLeftButton",
    MULTIACTIONBAR2BUTTON = "MultiBarBottomRightButton",
    MULTIACTIONBAR3BUTTON = "MultiBarRightButton",
    MULTIACTIONBAR4BUTTON = "MultiBarLeftButton",
}

--[[ Reading ]]

local function commandName(command)
    local name = GetBindingText and GetBindingText(command, "BINDING_NAME_")
    return (name and name ~= "") and name or command
end

-- Every key of a command: GetBinding has two at the most.
local function keysOf(state, command, ...)
    if state.viewed then
        return state.viewed[command] or {}
    end
    local keys = GetBindingKey and { GetBindingKey(command) } or {}
    if #keys > 0 then
        return keys
    end
    for index = 1, select("#", ...) do
        local key = select(index, ...)
        if key and key ~= "" then
            keys[#keys + 1] = key
        end
    end
    return keys
end

-- "Bartender4 Bar 2 Button 1" under "Bartender4 Bar 2" -> "Button 1".
local function underHeading(name, heading)
    if heading and #name > #heading + 1 and name:sub(1, #heading + 1) == heading .. " " then
        return name:sub(#heading + 2)
    end
    return name
end

local function readList(state)
    local group
    for index = 1, GetNumBindings and GetNumBindings() or 0 do
        local command, first, second = GetBinding(index)
        if command and command:find(HEADER) then
            local name = _G["BINDING_" .. command]
            if name and name ~= "" then
                group = { id = command, name = name, rows = {} }
                state.groups[#state.groups + 1] = group
            end
        elseif command then
            if not group then
                group = { id = "GAME", name = "The game", rows = {} }
                state.groups[#state.groups + 1] = group
            end
            state.commands[command] = true
            table.insert(group.rows, { command = command, name = underHeading(commandName(command), group.name),
                keys = keysOf(state, command, first, second), viewed = state.viewed ~= nil })
            if GAME_BARS[command:match("^(.-)%d+$") or ""] then
                state.barsEnd = #state.groups
            end
        end
    end
end

local function elvuiBar(number)
    return _G["ElvUI_Bar" .. number .. "Button1"] and ELVUI_COMMANDS[number]
end

local function readElvUI(state)
    local at = state.barsEnd or #state.groups
    for number = 1, ELVUI_BARS do
        local start = elvuiBar(number)
        if start and not state.commands[start .. 1] then
            local group = { id = start, name = "ElvUI Bar " .. number, rows = {} }
            for button = 1, BUTTONS do
                local command = start .. button
                state.commands[command] = true
                group.rows[button] = { command = command, name = "Button " .. button, keys = keysOf(state, command),
                    viewed = state.viewed ~= nil }
            end
            at = at + 1
            table.insert(state.groups, at, group)
        end
    end
end

function GameKeys.ElvUICommands()
    local commands = {}
    for number = 1, ELVUI_BARS do
        for button = 1, ELVUI_COMMANDS[number] and BUTTONS or 0 do
            commands[#commands + 1] = ELVUI_COMMANDS[number] .. button
        end
    end
    return commands
end

local function addOthers(state, rows)
    if #rows > 0 then
        table.sort(rows, function(a, b)
            if a.name ~= b.name then
                return a.name < b.name
            end
            return a.command < b.command
        end)
        table.insert(state.groups, { id = "OTHER", name = "Other keys", rows = rows })
    end
end

-- What is bound past the lists: a profile's other commands; or the player's
-- own binding on a key, else an override of another addon's.
local function readOthers(state)
    if state.viewed then
        local rows = {}
        for command, keys in pairs(state.viewed) do
            if not state.commands[command] then
                rows[#rows + 1] = { command = command, name = Keys.CommandText(command), keys = keys, viewed = true }
            end
        end
        addOthers(state, rows)
        return
    end
    local taken = {}
    for _, key in ipairs(GameKeys:Keys(state.groups)) do
        taken[key] = true
    end
    local rows, byCommand = {}, {}
    for _, name in ipairs(addon.Keyboard:KeyNames()) do
        for _, modifier in ipairs(Keys.COMBINATIONS) do
            local key = modifier .. name
            local command = not taken[key] and Keys.GameCommand(key)
            if command then
                taken[key] = true
                local row = byCommand[command]
                if not row then
                    row = { command = command, name = Keys.CommandText(command), keys = {} }
                    byCommand[command] = row
                    rows[#rows + 1] = row
                end
                table.insert(row.keys, key)
            end
        end
    end
    addOthers(state, rows)
end

function GameKeys:Read(viewed)
    local state = { groups = {}, commands = {}, viewed = viewed }
    readList(state)
    readElvUI(state)
    readOthers(state)
    return state.groups
end

function GameKeys:Keys(groups)
    local keys = {}
    for _, group in ipairs(groups) do
        for _, row in ipairs(group.rows) do
            for _, key in ipairs(row.keys) do
                keys[#keys + 1] = key
            end
        end
    end
    return keys
end

--[[ What is on a button ]]

local function clicked(command)
    return command and _G[command:match("^CLICK (.-):[^:]*$") or ""]
end

-- The button a row's command presses: the one an addon has put its key on,
-- the one it clicks itself, ElvUI's of that bar, else the game's. A profile's
-- keys, not in use, press something else now.
local function buttonOf(row)
    for _, key in ipairs(row.viewed and {} or row.keys) do
        local command = GetBindingAction and GetBindingAction(key, true)
        local button = clicked(command)
        if button and not Keys.IsOwn(command) then
            return button
        end
    end
    local button = clicked(row.command)
    if button then
        return button
    end
    local start, number = row.command:match("^(.-)(%d+)$")
    for bar = 1, ELVUI_BARS do
        local frame = _G["ElvUI_Bar" .. bar]
        local commands = type(frame) == "table" and frame.bindButtons or ELVUI_COMMANDS[bar]
        if start and commands == start then
            local elvui = _G["ElvUI_Bar" .. bar .. "Button" .. number]
            if elvui then
                return elvui
            end
        end
    end
    if start == "ACTIONBUTTON" and _G["BT4Button" .. number] then
        return _G["BT4Button" .. number]
    end
    -- The first bar's place is the bonus bar's in a stance or in stealth.
    if start == "ACTIONBUTTON" and BonusActionBarFrame and BonusActionBarFrame:IsShown() then
        return _G["BonusActionButton" .. number]
    end
    return GAME_BARS[start or ""] and _G[GAME_BARS[start] .. number]
end

-- The action slot a button shows now, or nil: not an action's.
local function slotOf(button)
    if type(button) ~= "table" then
        return nil
    end
    if type(button.GetAction) == "function" then
        local kind, action = button:GetAction()
        if kind then
            return kind == "action" and tonumber(action) or nil
        end
    end
    return tonumber(button.action) or tonumber(button.GetAttribute and button:GetAttribute("action"))
end

function GameKeys.Content(row)
    local slot = GetActionInfo and slotOf(buttonOf(row))
    if not slot then
        return nil
    end
    local kind, id, _, spell = GetActionInfo(slot)
    if not kind then
        return "empty"
    elseif kind == "spell" then
        return id and GetSpellName and (GetSpellName(id, BOOKTYPE_SPELL)) or nil
    elseif kind == "macro" then
        return id and (GetMacroInfo(id)) or nil
    elseif kind == "item" then
        return id and GetItemInfo and (GetItemInfo(id)) or nil
    elseif kind == "companion" then
        return spell and GetSpellInfo and (GetSpellInfo(spell)) or nil
    elseif kind == "equipmentset" then
        return id
    end
    return nil
end
