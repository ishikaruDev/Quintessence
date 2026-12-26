local addon = WMacroCompiler
local Keys = addon.Keys

--[[-----------------------------------------------------------------------------
KeyProfiles (addon.KeyProfiles): named copies of the player's own key
bindings, for the whole account. The only part of Quintessence that writes
the player's bindings. Its row on the Keys page is ProfileRow.lua's.

WMacroCompilerDB.keyProfiles = {
    profiles = { [name] = { [command] = { key, ... } } },
    characters = { ["Name-Realm"] = {
        inUse  = the profile applied or saved last here,
        applied = the keys as that apply left them, when the client didn't
                 take some of the profile's (nil: it took them all),
        before = { commands = as a profile, time = when }: the keys this
                 character had before the first change made here } } }
A command's keys keep the client's order: the first is the one a button shows.

What the client tells is read from three sides: its list (GetBinding); every
key with every modifier, for what is bound past the list (a spell); and, by
name, the commands no list declares: ElvUI's bars', and any in a profile, such
as an absent addon's. A key that only another addon's override runs is no
binding of the player's: a profile can't hold it.

Applying sets only the keys that differ, and saves them as this character's
own (SaveBindings(2)): the account's set, which other characters may use, is
never written.

  id: a profile's name, or KeyProfiles.BEFORE, this character's older keys
  KeyProfiles:Read()         -> { [command] = { key, ... } }, and the keys
                                that can't be saved
  KeyProfiles:Names(), :InUse(), :Before(), :Commands(id)
  KeyProfiles:State(id)      -> "none" (id nil), "other" (not in use),
                                "inuse", "changed" (in use, but the keys were
                                changed since)
  KeyProfiles:Changes(id)    -> { { key, now, saved } ... }: the keys that
                                differ, their commands (nil: none)
  KeyProfiles:IsUnsaved()    whether applying would lose the keys as they are
  KeyProfiles:Create(name), :Save(name), :Rename(name, new), :Delete(name),
  :Apply(id)                 -> true (Create, Rename: the name); or nil and why
  KeyProfiles:Import(name, commands)  a profile from another account; the
                                keys in use stay -> the name it has here (one
                                with the same keys: that one's); or nil and why
  KeyProfiles:SetKey(command, key)  one more key for a command -> true and
                                the command it was taken from; or nil and why
  KeyProfiles:ClearKeys(command)  all of a command's keys off -> the same
  KeyProfiles.pending        the id to apply when the fight ends
  KeyProfiles.chosen         the one shown on the page; nil: the keys in use
  KeyProfiles:Viewed()       -> its commands when it isn't the one in use
-------------------------------------------------------------------------------]]
local KeyProfiles = { BEFORE = "|before" } -- no name has the sign
addon.KeyProfiles = KeyProfiles

local CHARACTER_SET = 2
local ACCOUNT_SET = 1
KeyProfiles.NAME_LETTERS = 24

local function db()
    if not addon.db then
        return { profiles = {}, characters = {} }
    end
    addon.db.keyProfiles = addon.db.keyProfiles or {}
    local saved = addon.db.keyProfiles
    saved.profiles = saved.profiles or {}
    saved.characters = saved.characters or {}
    return saved
end

local function character()
    local characters, name = db().characters, addon.Bank.CharacterKey()
    characters[name] = characters[name] or {}
    return characters[name]
end

--[[ Reading ]]

local function boundTo(key, override)
    local command = GetBindingAction(key, override)
    return command ~= "" and command or nil
end

-- Every command to ask for by name.
local function undeclared()
    local commands = {}
    for _, command in ipairs(addon.GameKeys.ElvUICommands()) do
        commands[command] = true
    end
    local function addAll(profile)
        for command in pairs(profile) do
            commands[command] = true
        end
    end
    for _, profile in pairs(db().profiles) do
        addAll(profile)
    end
    for _, other in pairs(db().characters) do
        if other.before then
            addAll(other.before.commands)
        end
    end
    return commands
end

function KeyProfiles:Read()
    local commands, taken, unsure = {}, {}, {}
    local function add(key, command)
        if not taken[key] then
            taken[key] = true
            commands[command] = commands[command] or {}
            table.insert(commands[command], key)
        end
    end
    -- A command's keys as the client lists them; an override's is not one.
    local function ask(command)
        for _, key in ipairs({ GetBindingKey(command) }) do
            local bound = boundTo(key)
            if bound == command or (not bound and boundTo(key, true) ~= command) then
                add(key, command)
            elseif bound then
                unsure[#unsure + 1] = key
            end
        end
    end
    for index = 1, GetNumBindings() do
        local command = GetBinding(index)
        if command and not command:find("^HEADER_") then
            ask(command)
        end
    end
    local overridden = {}
    for _, name in ipairs(addon.Keyboard:KeyNames()) do
        for _, modifier in ipairs(Keys.COMBINATIONS) do
            local key = modifier .. name
            local command = not taken[key] and boundTo(key)
            if command then
                add(key, command)
            elseif not taken[key] then
                local running = boundTo(key, true)
                if running and not Keys.IsOwn(running) then
                    overridden[#overridden + 1] = key
                end
            end
        end
    end
    for _, key in ipairs(unsure) do
        add(key, boundTo(key))
    end
    for command in pairs(undeclared()) do
        ask(command)
    end
    local unsaved = {}
    for _, key in ipairs(overridden) do
        if not taken[key] then
            unsaved[#unsaved + 1] = key
        end
    end
    return commands, unsaved
end

-- { [command] = keys } -> { [key] = command }
function KeyProfiles.ByKey(commands)
    local byKey = {}
    for command, keys in pairs(commands) do
        for _, key in ipairs(keys) do
            byKey[key] = command
        end
    end
    return byKey
end

-- The keys two sets of commands differ in, sorted.
local function difference(one, other)
    local first, second = KeyProfiles.ByKey(one), KeyProfiles.ByKey(other)
    local keys = {}
    for key, command in pairs(first) do
        if second[key] ~= command then
            keys[#keys + 1] = key
        end
    end
    for key in pairs(second) do
        if not first[key] then
            keys[#keys + 1] = key
        end
    end
    table.sort(keys)
    return keys
end

local function same(one, other)
    return #difference(one, other) == 0
end

--[[ What there is ]]

function KeyProfiles:Names()
    local names = {}
    for name in pairs(db().profiles) do
        names[#names + 1] = name
    end
    table.sort(names, function(a, b)
        if a:lower() ~= b:lower() then
            return a:lower() < b:lower()
        end
        return a < b
    end)
    return names
end

function KeyProfiles:Before()
    return character().before
end

function KeyProfiles:Commands(id)
    if id == self.BEFORE then
        local before = self:Before()
        return before and before.commands
    end
    return id and db().profiles[id]
end

function KeyProfiles:InUse()
    local id = character().inUse
    return self:Commands(id) and id or nil
end

function KeyProfiles:State(id)
    if not id then
        return "none"
    elseif id ~= self:InUse() then
        return "other"
    end
    return same(self:Read(), self:Commands(id)) and "inuse" or "changed"
end

function KeyProfiles:Changes(id)
    local now, saved = self:Read(), self:Commands(id)
    local nowByKey, savedByKey = self.ByKey(now), self.ByKey(saved)
    local changes = {}
    for index, key in ipairs(difference(now, saved)) do
        changes[index] = { key = key, now = nowByKey[key], saved = savedByKey[key] }
    end
    return changes
end

-- The first change keeps them in the copy from before.
function KeyProfiles:IsUnsaved()
    local before = self:Before()
    if not before then
        return false
    end
    local now = self:Read()
    if same(now, before.commands) then
        return false
    end
    for _, profile in pairs(db().profiles) do
        if same(now, profile) then
            return false
        end
    end
    local applied = character().applied
    return not (applied and same(now, applied))
end

function KeyProfiles:OnAccountKeys()
    return GetCurrentBindingSet() == ACCOUNT_SET
end

function KeyProfiles:Viewed()
    if self.chosen and self.chosen ~= self:InUse() then
        return self:Commands(self.chosen)
    end
    return nil
end

--[[ Changing them ]]

local function keyNames(keys)
    local names = {}
    for index, key in ipairs(keys) do
        names[index] = Keys.ListText(key)
    end
    return table.concat(names, ", ")
end

local function changed()
    if addon.KeyList:IsShown() then
        addon.KeyList:Reload()
    end
    addon.LoadoutsPage:Refresh()
end

-- A name as typed -> as saved; or nil and why not. `except`: the profile
-- being renamed.
local function nameFor(text, except)
    local name = (text or ""):gsub("|", ""):match("^%s*(.-)%s*$")
    if name == "" then
        return nil, "A profile needs a name."
    end
    for other in pairs(db().profiles) do
        if other ~= except and other:lower() == name:lower() then
            return nil, "There is a profile named '" .. other .. "' already."
        end
    end
    return name
end

local function store(name)
    local commands, unsaved = KeyProfiles:Read()
    db().profiles[name] = commands
    character().inUse = name
    KeyProfiles.chosen = name
    KeyProfiles.pending = nil
    if #unsaved > 0 then
        addon:Print("Key profile '" .. name .. "': another addon sets these keys itself, so they are not in it: "
            .. keyNames(unsaved) .. ".")
    end
    changed()
end

function KeyProfiles:Create(text)
    local name, why = nameFor(text)
    if not name then
        return nil, why
    end
    store(name)
    return name
end

function KeyProfiles:Save(name)
    if not db().profiles[name] then
        return nil, "That profile no longer exists."
    end
    store(name)
    return true
end

function KeyProfiles:Rename(old, text)
    local profiles = db().profiles
    if not profiles[old] then
        return nil, "That profile no longer exists."
    end
    local name, why = nameFor(text, old)
    if not name then
        return nil, why
    end
    if name ~= old then
        profiles[name], profiles[old] = profiles[old], nil
        for _, other in pairs(db().characters) do
            if other.inUse == old then
                other.inUse = name
            end
        end
        addon.Loadouts:ProfileRenamed(old, name)
        self.chosen = self.chosen == old and name or self.chosen
        self.pending = self.pending == old and name or self.pending
    end
    changed()
    return name
end

-- The keys stay as they are, on the characters that use it too; the
-- loadouts that name it leave them alone from then on.
function KeyProfiles:Delete(name)
    db().profiles[name] = nil
    for _, other in pairs(db().characters) do
        if other.inUse == name then
            other.inUse = nil
        end
    end
    addon.Loadouts:ProfileRenamed(name, nil)
    if self.chosen == name then
        self.chosen = self:InUse()
    end
    if self.pending == name then
        self.pending = nil
    end
    changed()
    return true
end

local SETTERS = { SPELL = "SetBindingSpell", ITEM = "SetBindingItem", MACRO = "SetBindingMacro" }

local function bind(key, command)
    local kind, what = command:match("^(%u+) (.+)$")
    if SETTERS[kind] then
        _G[SETTERS[kind]](key, what)
    else
        SetBinding(key, command)
    end
end

-- This character's keys before the first change made here, kept once.
local function keepBefore(now)
    local own = character()
    if not own.before then
        own.before = { commands = now, time = time() }
    end
end

-- The game's menu must stay in reach: from it, and Escape, come the rest.
local MENU = "TOGGLEGAMEMENU"
local LAST_MENU_KEY = "That is the last key that opens the game's menu."
local IN_COMBAT = "Keys can't be bound in a fight."

-- One with no key for the game's menu is refused: applied, it would leave no
-- way back.
function KeyProfiles:Import(text, commands)
    if not (commands[MENU] and commands[MENU][1]) then
        return nil, "it has no key for the game's menu."
    end
    local base = (text or ""):gsub("|", ""):match("^%s*(.-)%s*$")
    base = base ~= "" and base or "Imported"
    local wanted, count = base, 1
    local name = nameFor(wanted)
    while not name do
        for other, profile in pairs(db().profiles) do
            if other:lower() == wanted:lower() and same(profile, commands) then
                return other
            end
        end
        count = count + 1
        local suffix = " (" .. count .. ")"
        local cut = base
        if #cut > self.NAME_LETTERS - #suffix then -- (whole letters only)
            cut = cut:sub(1, self.NAME_LETTERS - #suffix):gsub("[\194-\244]?[\128-\191]*$", ""):gsub("%s+$", "")
        end
        wanted = cut .. suffix
        name = nameFor(wanted)
    end
    db().profiles[name] = commands
    changed()
    return name
end

function KeyProfiles:SetKey(command, key)
    if addon:IsInCombat() then
        return nil, IN_COMBAT
    end
    local now = self:Read()
    local taken = self.ByKey(now)[key]
    if taken == command then
        return nil, Keys.KeyText(key) .. " is its key already."
    elseif taken == MENU and #now[MENU] == 1 then
        return nil, LAST_MENU_KEY
    end
    keepBefore(now)
    bind(key, command)
    SaveBindings(CHARACTER_SET)
    local set = self.ByKey((self:Read()))[key] == command
    changed()
    if not set then
        return nil, "The game didn't take " .. Keys.KeyText(key) .. "."
    end
    return true, taken
end

function KeyProfiles:ClearKeys(command)
    if addon:IsInCombat() then
        return nil, IN_COMBAT
    elseif command == MENU then
        return nil, LAST_MENU_KEY
    end
    local now = self:Read()
    if not now[command] then
        return nil, "Another addon set that key: change it there."
    end
    keepBefore(now)
    for _, key in ipairs(now[command]) do
        SetBinding(key)
    end
    SaveBindings(CHARACTER_SET)
    changed()
    return true
end

function KeyProfiles:Apply(id)
    local commands = self:Commands(id)
    if not commands then
        return nil, "That profile no longer exists."
    end
    if addon:IsInCombat() then
        self.pending = id
        changed()
        return nil, "Your keys change when the fight ends."
    end
    self.pending = nil
    local now = self:Read()
    keepBefore(now)
    local bound, wanted = self.ByKey(now), self.ByKey(commands)
    for key in pairs(bound) do
        if not wanted[key] then
            SetBinding(key)
        end
    end
    for command, keys in pairs(commands) do
        for _, key in ipairs(keys) do
            if bound[key] ~= command then
                bind(key, command)
            end
        end
    end
    SaveBindings(CHARACTER_SET)
    character().inUse = id
    self.chosen = id
    local set = self:Read()
    local missed = difference(set, commands)
    character().applied = #missed > 0 and set or nil
    if #missed > 0 then
        addon:Print("These keys could not be set as the profile has them: " .. keyNames(missed) .. ".")
    end
    changed()
    return true
end

function KeyProfiles:CombatEnded()
    if self.pending then
        self:Apply(self.pending)
    end
end
