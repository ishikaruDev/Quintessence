local addon = WMacroCompiler
local Macros = addon.Macros
local Bank = addon.Bank
local Loadouts = addon.Loadouts

--[[-----------------------------------------------------------------------------
Exchange (addon.Exchange): the Macro Bank's export and import text, to take
macros, categories and whole loadouts (with their bars and keys) to another
account. No frames; the text window is the compiler's (UI:ShowTextWindow),
opened from Bank/UI.lua and Bank/Settings.lua.

The text is readable, in the compiler's style: a header line per block,
then the block's lines. Header values are fields (below), so a name with
spaces stays one word.

  !QMB:1 CATEGORY section=DRUID name=Feral%20PvP
  !QMB:1 MACRO ref=#1 section=DRUID category=Feral%20PvP name=Shred icon=...
  <its text, verbatim>
  !QMB:1 LOADOUT class=DRUID name=Feral%20PvP
  place general DRUID Feral%20PvP
  place character DRUID ~               (~: Unsorted)
  rule FERAL_COMBAT ~                   (tree, talent; ~: none)
  bars 1 NightElf FERAL_COMBAT          (talent group, whose race, the spec:
                                        left out when not known)
  1 ref #1                              (slot, then the entry)
  2 spell Maul Rank%2010
  3 empty
  keys Druid%20PvP                      (the key profile it sets)
  key JUMP SPACE NUMPAD0                (a command, its keys)
  !WMC:1 DRUID cat icon=...             (a template a macro clicks: the
  <its source>                          compiler's own export block)

Fields: a string with %, blanks, =, # and ~ as %XX; a number as #<n>; ~ for
nothing. A bar entry is a loadout record's (Loadouts.lua) as fields: its
kind, then its values; one of the loadout's macros is "ref", the export's
own number for it (MACRO's ref), since bank ids are the account's own.

A macro's text goes as it runs, a long one whole (never its /click QMB<id>).
A template it clicks (/click WMC_<name>, also its _RESET button, and the
ones those templates click) goes with it: a macro of a class section
finds its class's or General's, one of the General section every class's.

Importing never overwrites:
  templates   the same name and source already there: used as it is; the
              name taken: the next free one (the compiler's import), and
              the macros' /click WMC_ lines follow the new name
  categories  (a category or loadout export) one of that name with the same
              macros (names and texts): used as it is, nothing added; an
              empty one: filled; else "name (2)"...
  macros      into their category (a lone macro's: made when missing); one
              with the same name and text already there is used as it is;
              a lone macro whose name the section has gets "name 2"...
              (Bank:FreeName, as a received one)
  loadout     into its class's loadouts, "name (2)"... when taken; its
              rules unless the class has the same condition; its bars kept
              for the class's characters to start from (Loadouts.lua),
              unless the import leaves them out; one of that name loading
              the same categories: used as it is, but for the keys if it
              sets none
  key profile one of that name with the same keys: used as it is; the name
              taken: "name (2)"...; none of the character's keys change
A section this version doesn't know goes to General.

  Exchange:ExportMacros(ids)  -> the text
  Exchange:ExportCategory(section, category) -> the text (category nil:
                              the section's Unsorted)
  Exchange:ExportLoadout(name) -> the text (this class's loadout)
  Exchange:Import(text, without) -> the report (below); or nil and the
                              error. without.bars, .keys: a loadout's are
                              left out (its characters keep their own)
  Exchange.Extras(text)       -> { name, bars, keys }: a loadout in it, and
                              whether it carries them; nil: neither
  Exchange.Summary(report)    -> what was imported, in a line or two
Report: { macros, reused, categories = { { section, name, from } },
loadout, loadoutFrom, loadoutClass, loadoutKnown, rulesAdded, rulesSkipped,
bars, barsLeftOut, keys (the profile's name here), keysLeftOut, templates,
templatesReused, renamed = { "from -> to" }, errors = { text }, section }.
-------------------------------------------------------------------------------]]
local Exchange = {}
addon.Exchange = Exchange

local VERSION = 1

--[[ Fields ]]

local function encode(value)
    if value == nil then
        return "~"
    elseif type(value) == "number" then
        return "#" .. value
    end
    value = tostring(value)
    if value == "" then
        return "~"
    end
    return (value:gsub("[%%%s=#~]", function(char)
        return string.format("%%%02X", char:byte())
    end))
end

local function decode(field)
    if field == nil or field == "~" or field == "" then
        return nil
    end
    local number = field:match("^#(%-?[%d%.]+)$")
    if number then
        return tonumber(number)
    end
    return (field:gsub("%%(%x%x)", function(hex)
        return string.char(tonumber(hex, 16))
    end))
end

local function fields(line)
    local list = {}
    for field in line:gmatch("%S+") do
        list[#list + 1] = field
    end
    return list
end

local function header(kind, values)
    local parts = { "!QMB:" .. VERSION, kind }
    for _, pair in ipairs(values) do
        if pair[2] ~= nil then
            parts[#parts + 1] = pair[1] .. "=" .. encode(pair[2])
        end
    end
    return table.concat(parts, " ")
end

local function cleanText(text)
    return ((text or ""):gsub("\r\n", "\n"):gsub("\r", "\n"):gsub("%s+$", ""))
end

local function isSection(section)
    for _, known in ipairs(Bank.SECTIONS) do
        if known == section then
            return true
        end
    end
    return false
end

--[[ Templates a macro clicks ]]

-- The names a text clicks as WMC_<name> buttons ("cat_RESET" stays as it
-- is: the lookup tries "cat" too).
local function clickedNames(text)
    local names = {}
    for name in (text or ""):gmatch("%f[%w_]WMC_([%w_]+)") do
        names[#names + 1] = name
    end
    return names
end

-- The scopes holding template `name` for a macro of `section`.
local function scopesOf(name, section)
    local templates = addon.db and addon.db.templates or {}
    if templates.GENERAL and templates.GENERAL[name] then
        return { "GENERAL" }
    end
    if section ~= "GENERAL" then
        return templates[section] and templates[section][name] and { section } or {}
    end
    local scopes = {}
    for scope, byName in pairs(templates) do
        if scope ~= "GENERAL" and type(byName) == "table" and byName[name] then
            scopes[#scopes + 1] = scope
        end
    end
    table.sort(scopes)
    return scopes
end

-- Every template the macros click, and those they click: { scope, name }.
local function templatesOf(records)
    local entries, seen, queue = {}, {}, {}
    for _, record in ipairs(records) do
        for _, name in ipairs(clickedNames(record.text)) do
            queue[#queue + 1] = { name = name, section = record.section }
        end
    end
    local index = 1
    while queue[index] do
        local wanted = queue[index]
        index = index + 1
        local scopes = scopesOf(wanted.name, wanted.section)
        local name = wanted.name
        if #scopes == 0 and name:match("_RESET$") then
            name = name:sub(1, -7)
            scopes = scopesOf(name, wanted.section)
        end
        for _, scope in ipairs(scopes) do
            local key = scope .. "\0" .. name
            if not seen[key] then
                seen[key] = true
                entries[#entries + 1] = { scope = scope, name = name }
                local record = addon.db.templates[scope][name]
                for _, clicked in ipairs(clickedNames(record.source)) do
                    queue[#queue + 1] = { name = clicked, section = scope }
                end
            end
        end
    end
    return entries
end

--[[ Export ]]

-- blocks: the text so far; refs[id] = the export's number for it.
local function addMacros(blocks, ids, refs)
    local records = {}
    for _, id in ipairs(ids) do
        local record = Bank:Get(id)
        if record and not refs[id] then
            refs.count = (refs.count or 0) + 1
            refs[id] = refs.count
            records[#records + 1] = record
            local block = header("MACRO", { { "ref", refs.count }, { "section", record.section },
                { "category", record.category }, { "name", record.name }, { "icon", record.icon } })
            local text = cleanText(record.text)
            blocks[#blocks + 1] = text ~= "" and (block .. "\n" .. text) or block
        end
    end
    return records
end

local function finish(blocks, records)
    local templates = templatesOf(records)
    if #templates > 0 then
        blocks[#blocks + 1] = addon:ExportTemplates(templates)
    end
    return table.concat(blocks, "\n")
end

function Exchange:ExportMacros(ids)
    local blocks = {}
    local records = addMacros(blocks, ids, {})
    return finish(blocks, records)
end

local function addCategory(blocks, section, category)
    if category then
        blocks[#blocks + 1] = header("CATEGORY", { { "section", section }, { "name", category } })
    end
end

function Exchange:ExportCategory(section, category)
    local blocks = {}
    addCategory(blocks, section, category)
    local records = addMacros(blocks, Bank:CategoryIds(section, category), {})
    return finish(blocks, records)
end

-- One bar entry as fields: nil when it can't travel (another account's id).
local function barLine(slot, entry, refs)
    if entry == false then
        return slot .. " empty"
    elseif type(entry) == "number" then
        return refs[entry] and (slot .. " ref " .. encode(refs[entry])) or nil
    elseif type(entry) ~= "table" or type(entry[1]) ~= "string" then
        return nil
    end
    local parts = { tostring(slot), encode(entry[1]) }
    local last = 1
    for index in pairs(entry) do
        if type(index) == "number" and index > last then
            last = index
        end
    end
    for index = 2, last do
        parts[#parts + 1] = encode(entry[index])
    end
    return table.concat(parts, " ")
end

function Exchange:ExportLoadout(name)
    local loadout = Loadouts:Get(name)
    if not loadout then
        return nil, "Loadout not found."
    end
    local blocks, refs, records, seen = {}, {}, {}, {}
    for _, tab in ipairs(Macros.TABS) do
        for _, where in ipairs(loadout[tab] or {}) do
            local key = where.section .. "\0" .. (where.category or "")
            if not seen[key] then
                seen[key] = true
                addCategory(blocks, where.section, where.category)
                for _, record in ipairs(addMacros(blocks, Bank:CategoryIds(where.section, where.category), refs)) do
                    records[#records + 1] = record
                end
            end
        end
    end
    local _, class = UnitClass("player")
    local lines = { header("LOADOUT", { { "class", class }, { "name", name } }) }
    for _, tab in ipairs(Macros.TABS) do
        for _, where in ipairs(loadout[tab] or {}) do
            lines[#lines + 1] = "place " .. tab .. " " .. encode(where.section) .. " " .. encode(where.category)
        end
    end
    for _, rule in ipairs(Loadouts:Rules()) do
        if rule.loadout == name then
            lines[#lines + 1] = "rule " .. encode(rule.tree) .. " " .. encode(rule.talent)
        end
    end
    local bars = Loadouts:ExportBars(name)
    for group = 1, 2 do
        local set = bars[group]
        if set then
            lines[#lines + 1] = "bars " .. group .. " " .. encode(set.race)
                .. (set.spec and " " .. encode(set.spec) or "")
            for slot = 1, 120 do
                local line = set.buttons[slot] ~= nil and barLine(slot, set.buttons[slot], refs)
                if line then
                    lines[#lines + 1] = line
                end
            end
        end
    end
    local profile = Loadouts:Keys(name)
    local commands = addon.KeyProfiles:Commands(profile)
    if commands then
        lines[#lines + 1] = "keys " .. encode(profile)
        local sorted = {}
        for command in pairs(commands) do
            sorted[#sorted + 1] = command
        end
        table.sort(sorted)
        for _, command in ipairs(sorted) do
            local parts = { "key", encode(command) }
            for _, bound in ipairs(commands[command]) do
                parts[#parts + 1] = encode(bound)
            end
            lines[#lines + 1] = table.concat(parts, " ")
        end
    end
    blocks[#blocks + 1] = table.concat(lines, "\n")
    return finish(blocks, records)
end

--[[ Import ]]

-- The text as blocks: { prefix = "QMB" | "WMC", kind, values, lines, raw }.
local function parse(text)
    text = (text or ""):gsub("\r\n", "\n"):gsub("\r", "\n")
    local blocks, current = {}, nil
    local lineNumber = 0
    for line in (text .. "\n"):gmatch("(.-)\n") do
        lineNumber = lineNumber + 1
        local prefix, version, rest = line:match("^%s*!(%u%u%u):(%d+)%s+(.-)%s*$")
        if prefix == "QMB" then
            if tonumber(version) > VERSION then
                return nil, "Line " .. lineNumber .. ": exported by a newer version of Quintessence."
            end
            local kind = rest:match("^(%u+)")
            current = { prefix = prefix, kind = kind, values = {}, lines = {} }
            for key, value in rest:gmatch("(%w+)=(%S*)") do
                current.values[key] = decode(value)
            end
            blocks[#blocks + 1] = current
        elseif prefix == "WMC" then
            current = { prefix = prefix, lines = {}, raw = { line } }
            blocks[#blocks + 1] = current
        elseif current then
            current.lines[#current.lines + 1] = line
            if current.raw then
                current.raw[#current.raw + 1] = line
            end
        elseif line:match("%S") then
            return nil, "Not a Quintessence export (expected a line starting with !QMB: or !WMC:)."
        end
    end
    if #blocks == 0 then
        return nil, "Not a Quintessence export (expected a line starting with !QMB: or !WMC:)."
    end
    return blocks
end

-- Templates first, so the macros can follow a renamed one: renamed[scope][old] = new.
local function importTemplates(blocks, report)
    local renamed = {}
    for _, block in ipairs(blocks) do
        if block.prefix == "WMC" then
            local raw = table.concat(block.raw, "\n")
            local entries, parseError = addon:ParseExport(raw)
            local entry = entries and entries[1]
            local existing = entry and not entry.kind and addon.db.templates[entry.scope]
                and addon.db.templates[entry.scope][entry.name]
            if not entry then
                report.errors[#report.errors + 1] = parseError
            elseif existing and cleanText(existing.source) == cleanText(entry.source) then
                report.templatesReused = report.templatesReused + 1
            else
                local results, importError = addon:ImportTemplates(raw)
                local result = results and results[1]
                if not result or result.error then
                    report.errors[#report.errors + 1] = "template " .. entry.name .. ": "
                        .. tostring(importError or (result and result.error) or "not imported")
                else
                    report.templates = report.templates + 1
                    if result.name ~= entry.name then
                        renamed[entry.scope] = renamed[entry.scope] or {}
                        renamed[entry.scope][entry.name] = result.name
                        report.renamed[#report.renamed + 1] = "template " .. entry.name .. " -> " .. result.name
                    end
                end
            end
        end
    end
    return renamed
end

-- A text's /click WMC_<name> lines, after the templates' renames.
local function followRenames(text, section, renamed)
    if not next(renamed) then
        return text
    end
    local function lookup(name)
        local found = renamed[section] and renamed[section][name] or renamed.GENERAL and renamed.GENERAL[name]
        if not found then
            for _, byName in pairs(renamed) do
                found = found or byName[name]
            end
        end
        return found
    end
    return (text:gsub("%f[%w_](WMC_)([%w_]+)", function(prefix, name)
        local new = lookup(name)
        if new then
            return prefix .. new
        end
        local base = name:match("^(.+)_RESET$")
        new = base and lookup(base)
        return new and (prefix .. new .. "_RESET") or nil
    end))
end

local function key(name, text)
    return name .. "\0" .. cleanText(text)
end

-- The ids of a category's macros by name and text: { [key] = { id... } }.
local function heldBy(section, category)
    local held = {}
    for _, id in ipairs(Bank:CategoryIds(section, category)) do
        local record = Bank:Get(id)
        local k = key(record.name, record.text)
        held[k] = held[k] or {}
        table.insert(held[k], id)
    end
    return held
end

local function sameMacros(held, incoming)
    local counts = {}
    for k, ids in pairs(held) do
        counts[k] = #ids
    end
    for _, macro in ipairs(incoming) do
        local k = key(macro.name, macro.text)
        if not counts[k] or counts[k] == 0 then
            return false
        end
        counts[k] = counts[k] - 1
    end
    for _, count in pairs(counts) do
        if count ~= 0 then
            return false
        end
    end
    return true
end

-- "name", else "name (2)"... that the section doesn't have.
local function freeCategoryName(section, name)
    local candidate, count = name, 1
    while Bank:FindCategory(section, candidate) do
        count = count + 1
        local suffix = " (" .. count .. ")"
        candidate = name:sub(1, 40 - #suffix):gsub("%s+$", "") .. suffix
    end
    return candidate
end

-- Where a CATEGORY block's macros go: the category's name here, and
-- whether it already holds them all (nothing to add).
local function placeCategory(section, name, incoming, report)
    local existing = Bank:FindCategory(section, name)
    if existing then
        local held = heldBy(section, existing)
        if sameMacros(held, incoming) then
            return existing, true
        end
        if not next(held) then
            return existing, false
        end
    end
    local target = existing and freeCategoryName(section, name) or name
    local created, createError = Bank:CreateCategory(section, target)
    if not created then
        report.errors[#report.errors + 1] = "category " .. name .. ": " .. tostring(createError)
        return nil, false
    end
    report.categories[#report.categories + 1] = { section = section, name = created, from = name }
    if created ~= name then
        report.renamed[#report.renamed + 1] = "category " .. name .. " -> " .. created
    end
    return created, false
end

local function macroOf(block, renamed)
    local values = block.values
    local section = isSection(values.section) and values.section or "GENERAL"
    local lines = {}
    for _, line in ipairs(block.lines) do
        lines[#lines + 1] = line
    end
    local text = cleanText(table.concat(lines, "\n"))
    return {
        ref = values.ref, section = section, category = values.category, from = values.section,
        name = values.name or "", icon = values.icon, text = followRenames(text, section, renamed),
    }
end

-- One bar line back into a record's entry (refs: the export's numbers to
-- this account's ids). nil: nothing to put there.
local function barEntry(list, refs)
    local kind = decode(list[2])
    if kind == "empty" then
        return false
    elseif kind == "ref" then
        return refs[decode(list[3])]
    elseif not kind then
        return nil
    end
    local entry = { kind }
    for index = 3, #list do
        entry[index - 1] = decode(list[index])
    end
    return entry
end

-- The key profile a loadout came with, for the one it is here. One that is
-- here already and sets keys keeps them.
local function importKeys(loadout, from, commands, report)
    if loadout.keys then
        return
    end
    local name, why = addon.KeyProfiles:Import(from, commands)
    if not name then
        report.errors[#report.errors + 1] = "key profile " .. from .. ": " .. why
        return
    end
    loadout.keys, report.keys = name, name
    if name ~= from then
        report.renamed[#report.renamed + 1] = "key profile " .. from .. " -> " .. name
    end
end

local function importLoadout(block, refs, places, report, without)
    local class = block.values.class
    if not (class and class ~= "GENERAL" and isSection(class)) then
        report.errors[#report.errors + 1] = "loadout " .. tostring(block.values.name) .. ": unknown class "
            .. tostring(class)
        return
    end
    local tabs, rules, bars, group = { general = {}, character = {} }, {}, {}, nil
    local profile, commands = nil, {}
    for _, line in ipairs(block.lines) do
        local list = fields(line)
        local word = list[1]
        if word == "place" and tabs[list[2]] then
            local section, category = decode(list[3]), decode(list[4])
            section = isSection(section) and section or "GENERAL"
            category = category and places[section .. "\0" .. category] or category
            table.insert(tabs[list[2]], { section = section, category = category })
        elseif word == "rule" then
            rules[#rules + 1] = { tree = decode(list[2]), talent = decode(list[3]) }
        elseif word == "bars" then
            group = tonumber(list[2])
            if group == 1 or group == 2 then
                bars[group] = { race = decode(list[3]), spec = decode(list[4]), buttons = {} }
            else
                group = nil
            end
        elseif word == "keys" then
            profile = decode(list[2])
        elseif word == "key" and decode(list[2]) then
            local keys = {}
            for index = 3, #list do
                keys[#keys + 1] = tostring(decode(list[index]) or "")
            end
            commands[tostring(decode(list[2]))] = keys
        elseif group and tonumber(word) then
            local slot = tonumber(word)
            local entry = barEntry(list, refs)
            if entry ~= nil and slot >= 1 and slot <= 120 then
                bars[group].buttons[slot] = entry
            end
        end
    end
    if without.bars and next(bars) then
        bars, report.barsLeftOut = {}, true
    end
    local from = block.values.name or ""
    local name, added, skipped, known = Loadouts:Import(class, from, tabs.general, tabs.character, rules, bars)
    report.loadout, report.loadoutFrom, report.loadoutClass = name, from, class
    report.rulesAdded, report.rulesSkipped, report.loadoutKnown = added, skipped, known
    report.bars = not known and ((bars[1] and 1 or 0) + (bars[2] and 1 or 0)) or 0
    if profile and without.keys then
        report.keysLeftOut = true
    elseif profile then
        importKeys(Macros.db.loadouts[class][name], profile, commands, report)
    end
    if name ~= from then
        report.renamed[#report.renamed + 1] = "loadout " .. from .. " -> " .. name
    end
end

function Exchange.Extras(text)
    local blocks = parse(text)
    local extras = {}
    for _, block in ipairs(blocks or {}) do
        if block.prefix == "QMB" and block.kind == "LOADOUT" then
            for _, line in ipairs(block.lines) do
                local word = line:match("^%s*(%a+)%s")
                if word == "bars" or word == "keys" then
                    extras.name, extras[word] = block.values.name or "", true
                end
            end
        end
    end
    return extras.name and extras or nil
end

function Exchange:Import(text, without)
    if not Macros.db then
        return nil, "The bank isn't loaded yet."
    end
    local blocks, parseError = parse(text)
    if not blocks then
        return nil, parseError
    end
    local report = { macros = 0, reused = 0, categories = {}, templates = 0, templatesReused = 0, renamed = {},
        errors = {}, rulesAdded = 0, rulesSkipped = 0, bars = 0 }
    local renamed = importTemplates(blocks, report)

    -- The macros, by the category they came from.
    local macros, byPlace = {}, {}
    for _, block in ipairs(blocks) do
        if block.prefix == "QMB" and block.kind == "MACRO" then
            local macro = macroOf(block, renamed)
            macros[#macros + 1] = macro
            local where = macro.section .. "\0" .. (macro.category or "")
            byPlace[where] = byPlace[where] or {}
            table.insert(byPlace[where], macro)
        end
    end

    -- Categories that came whole: places[section \0 name] = the name here.
    local places, whole = {}, {}
    for _, block in ipairs(blocks) do
        if block.prefix == "QMB" and block.kind == "CATEGORY" and block.values.name then
            local section = isSection(block.values.section) and block.values.section or "GENERAL"
            local name = block.values.name
            local where = section .. "\0" .. name
            if not places[where] then
                local target, same = placeCategory(section, name, byPlace[where] or {}, report)
                places[where] = target
                whole[where] = { same = same }
            end
        end
    end

    -- What each destination held before: an incoming macro matches one of
    -- those once.
    local refs, heldCache = {}, {}
    for _, macro in ipairs(macros) do
        local where = macro.section .. "\0" .. (macro.category or "")
        local category = macro.category
        local lone = not whole[where]
        if not lone then
            category = places[where]
        elseif category then
            category = Bank:FindCategory(macro.section, category) or Bank:CreateCategory(macro.section, category)
        end
        -- (a category that couldn't be made: Unsorted)
        local destination = macro.section .. "\0" .. (category or "")
        heldCache[destination] = heldCache[destination] or heldBy(macro.section, category)
        local held = heldCache[destination][key(macro.name, macro.text)]
        local id, addError
        if held and #held > 0 then
            id = table.remove(held, 1)
            report.reused = report.reused + 1
        else
            local name = macro.name
            if lone then
                name = Bank:FreeName(macro.section, name)
                if name ~= macro.name then
                    report.renamed[#report.renamed + 1] = "macro " .. macro.name .. " -> " .. name
                end
            end
            id, addError = Bank:Add(macro.section, category, name, macro.icon, macro.text)
            if id then
                report.macros = report.macros + 1
            else
                report.errors[#report.errors + 1] = "macro " .. macro.name .. ": " .. tostring(addError)
            end
        end
        if id and macro.ref then
            refs[macro.ref] = id
        end
        report.section = report.section or macro.section
    end

    for _, block in ipairs(blocks) do
        if block.prefix == "QMB" and block.kind == "LOADOUT" then
            importLoadout(block, refs, places, report, without or {})
        end
    end
    return report
end

local function plural(count, one, many)
    return count .. " " .. (count == 1 and one or many)
end

function Exchange.Summary(report)
    local parts = {}
    if report.macros > 0 or report.reused == 0 then
        parts[#parts + 1] = plural(report.macros, "macro", "macros")
    end
    if report.reused > 0 then
        parts[#parts + 1] = plural(report.reused, "macro", "macros") .. " already here"
    end
    if #report.categories > 0 then
        parts[#parts + 1] = plural(#report.categories, "category", "categories")
    end
    if report.templates > 0 then
        parts[#parts + 1] = plural(report.templates, "template", "templates")
    end
    if report.templatesReused > 0 then
        parts[#parts + 1] = plural(report.templatesReused, "template", "templates") .. " already here"
    end
    local text = "Imported " .. table.concat(parts, ", ")
    if report.loadoutKnown then
        text = text .. "; the " .. Bank.SectionName(report.loadoutClass) .. " loadout '" .. report.loadout
            .. "' is here already" .. (report.keys and ", now with its keys" or "")
    elseif report.loadout then
        text = text .. "; the " .. Bank.SectionName(report.loadoutClass) .. " loadout '" .. report.loadout .. "'"
        local with, left = {}, {}
        with[1] = report.bars > 0 and "bars" or nil
        with[#with + 1] = report.keys and "keys" or nil
        left[1] = report.barsLeftOut and "bars" or nil
        left[#left + 1] = report.keysLeftOut and "keys" or nil
        text = text .. (#with > 0 and " with its " .. table.concat(with, " and ") or "")
            .. (#with > 0 and #left > 0 and "," or "")
            .. (#left > 0 and " without its " .. table.concat(left, " and ") or "")
        if report.rulesAdded > 0 then
            text = text .. ", " .. plural(report.rulesAdded, "talent rule", "talent rules")
        end
        if report.rulesSkipped > 0 then
            text = text .. " (" .. plural(report.rulesSkipped, "rule", "rules") .. " skipped: "
                .. (report.rulesSkipped == 1 and "its condition picks" or "their conditions pick")
                .. " a loadout here already)"
        end
    end
    text = text .. "."
    if #report.renamed > 0 then
        text = text .. " Renamed (the name was taken): " .. table.concat(report.renamed, ", ") .. "."
    end
    if #report.errors > 0 then
        text = text .. " Not imported: " .. table.concat(report.errors, "; ") .. "."
    end
    return text
end
