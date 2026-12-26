local addon = WMacroCompiler

--[[-----------------------------------------------------------------------------
Notifications (addon.Notify, §5.20): notification templates and their
alerts.

A notification template drives no button. Each #IF with a #NOTIFY line is a
rule of its own: it fires when the branch starts matching, again after it
stopped matching and matches again, and when the unit or spell it matched on
changes while it keeps matching. Every matching branch fires; #IF[n] only
orders alerts that show at the same moment. A WAIT delays the alert, which
is dropped if the branch stops matching (or matches on another unit or
spell) before the wait is over. When a template becomes active (login,
save, enable) the branches already matching are noted without firing.

Checked on every state change the template watches, in combat too
(addon:HandleStateChange).

Saved (account-wide): WMacroCompilerDB.notify[scope][name] = { name, scope,
source, enabled, kind = "notify" }, apart from the macro templates, so a
name is unique among notification templates only; settings.notify holds the
display settings.

Display: one alert area, at most settings.notify.maxShown alerts; the
newest sits at the area's anchor and the older ones move away from it, down
(grow = "down", the default) or up. Each alert fades out at the end of its
DURATION. The settings (NotifyWindow.lua) set these and move
the area.

Cast bars (#CASTBAR): a bar per matching branch, for the unit whose cast
made it match (the branch's first CAST or SCHOOL term), shown while the
branch matches and the cast runs, in a bar area of their own under its
anchor (barX, barY: the first bar's top edge), the newest first. A bar has
no WAIT and fires nothing: one already matching when the template becomes
active shows too. Its times come from UnitCastingInfo / UnitChannelInfo
while the unit has a token, else from State's CASTEND:<ADDRESS> (start:
when the bar appeared); with neither it shows full, without a time.

A unit with a permanent bar, a #CASTBAR branch reading CAST:<ADDRESS>=ANY
for one fixed unit (not COMP:) in an active template, is detached: it has
a place of its own (settings.notify.places[ADDRESS], its bar's top edge)
and one bar there. Every bar for that unit goes to that place instead of
the stack; a branch naming the spell wins over an ANY one while both
match, so its COLOR and NOICON apply.
-------------------------------------------------------------------------------]]
local Notify = { active = {}, byId = {}, alerts = {}, waiting = {}, bars = {}, detached = {}, count = 0 }
addon.Notify = Notify

local DEFAULT_SECONDS = 3   -- an alert without a DURATION
local DEFAULT_FONT_SIZE = 22
local DEFAULT_MAX_SHOWN = 3 -- alerts shown at once; an older one goes early
local DEFAULT_Y = 180       -- the alert area, above the screen centre
local FADE_SECONDS = 0.5    -- the end of an alert's DURATION
local LINE_GAP = 4
local DEFAULT_FONT = "Friz Quadrata TT"
local DEFAULT_TEXTURE = "Blizzard"
local DEFAULT_BAR_WIDTH = 220
local DEFAULT_BAR_HEIGHT = 20
local DEFAULT_BAR_Y = 80    -- the bar area's top edge, above the screen centre
local MAX_BARS = 5          -- bars shown at once; the oldest goes
local BAR_GAP = 4

-- The units a permanent bar can detach, in order: their names, and their
-- places to start with, one under another below the stack.
local PLACE_ORDER = { "TARGET", "FOCUS" }
local PLACE_NAMES = { TARGET = "Target", FOCUS = "Focus", DUELOPPONENT = "Duel opponent", SUCCUBUS = "Succubus" }
for index = 1, 4 do
    PLACE_ORDER[#PLACE_ORDER + 1] = "PARTY" .. index
    PLACE_NAMES["PARTY" .. index] = "Party " .. index
end
for index = 1, 5 do
    PLACE_ORDER[#PLACE_ORDER + 1] = "ARENA" .. index
    PLACE_NAMES["ARENA" .. index] = "Arena " .. index
end
for index = 1, 5 do
    PLACE_ORDER[#PLACE_ORDER + 1] = "ARENAPET" .. index
    PLACE_NAMES["ARENAPET" .. index] = "Arena pet " .. index
end
PLACE_ORDER[#PLACE_ORDER + 1] = "DUELOPPONENT"
PLACE_ORDER[#PLACE_ORDER + 1] = "SUCCUBUS"
local PLACE_RANK = {}
for index, address in ipairs(PLACE_ORDER) do
    PLACE_RANK[address] = index
end
local PLACE_Y = -40   -- the first unit's place; each next one PLACE_STEP lower
local PLACE_STEP = 30

local function settings()
    local db = addon.db and addon.db.settings
    if not db then
        return { duration = DEFAULT_SECONDS, fontSize = DEFAULT_FONT_SIZE, maxShown = DEFAULT_MAX_SHOWN,
            grow = "down", x = 0, y = DEFAULT_Y, barWidth = DEFAULT_BAR_WIDTH, barHeight = DEFAULT_BAR_HEIGHT,
            barIcon = true, barTime = true, barName = true, barX = 0, barY = DEFAULT_BAR_Y,
            font = DEFAULT_FONT, barFont = DEFAULT_FONT, barTexture = DEFAULT_TEXTURE, places = {} }
    end
    db.notify = db.notify or {}
    local saved = db.notify
    saved.duration = saved.duration or DEFAULT_SECONDS
    saved.fontSize = saved.fontSize or DEFAULT_FONT_SIZE
    saved.maxShown = saved.maxShown or DEFAULT_MAX_SHOWN
    saved.grow = saved.grow == "up" and "up" or "down"
    saved.x = saved.x or 0
    saved.y = saved.y or DEFAULT_Y
    saved.barWidth = saved.barWidth or DEFAULT_BAR_WIDTH
    saved.barHeight = saved.barHeight or DEFAULT_BAR_HEIGHT
    saved.barIcon = saved.barIcon ~= false
    saved.barTime = saved.barTime ~= false
    saved.barName = saved.barName ~= false
    saved.barX = saved.barX or 0
    saved.barY = saved.barY or DEFAULT_BAR_Y
    saved.font = saved.font or DEFAULT_FONT
    saved.barFont = saved.barFont or DEFAULT_FONT
    saved.barTexture = saved.barTexture or DEFAULT_TEXTURE
    saved.places = saved.places or {}
    return saved
end
Notify.Settings = settings

--[[ Fonts and bar textures: LibSharedMedia-3.0's (loaded by SharedMedia
and many other addons) and the game's own, by name. A saved name no longer
registered draws as the default. ]]

local BUILTIN_MEDIA = {
    font = {
        ["Friz Quadrata TT"] = "Fonts\\FRIZQT__.TTF",
        ["Arial Narrow"] = "Fonts\\ARIALN.TTF",
        ["Morpheus"] = "Fonts\\MORPHEUS.TTF",
        ["Skurri"] = "Fonts\\skurri.ttf",
    },
    statusbar = {
        ["Blizzard"] = "Interface\\TargetingFrame\\UI-StatusBar",
        ["Flat"] = "Interface\\Buttons\\WHITE8X8",
    },
}
local MEDIA_DEFAULTS = { font = DEFAULT_FONT, statusbar = DEFAULT_TEXTURE }

local function sharedMedia()
    return LibStub and LibStub("LibSharedMedia-3.0", true)
end

-- The names of a kind ("font" or "statusbar"), sorted.
function Notify.MediaList(kind)
    local names, seen = {}, {}
    local lsm = sharedMedia()
    for _, name in ipairs(lsm and lsm:List(kind) or {}) do
        seen[name] = true
        names[#names + 1] = name
    end
    for name in pairs(BUILTIN_MEDIA[kind]) do
        if not seen[name] then
            names[#names + 1] = name
        end
    end
    table.sort(names)
    return names
end

-- A name's file, else the default's.
function Notify.MediaPath(kind, name)
    local lsm = sharedMedia()
    local path = lsm and name and lsm:Fetch(kind, name, true)
    return path or BUILTIN_MEDIA[kind][name] or BUILTIN_MEDIA[kind][MEDIA_DEFAULTS[kind]]
end

-- Media registered after the alerts were drawn (an addon loading later):
-- redrawn when it is one of the chosen names.
function Notify:WatchMedia()
    local lsm = sharedMedia()
    if self.watchingMedia or not (lsm and lsm.RegisterCallback) then
        return
    end
    self.watchingMedia = true
    lsm.RegisterCallback(self, "LibSharedMedia_Registered", function(_, kind, name)
        local saved = settings()
        if (kind == "font" and (name == saved.font or name == saved.barFont))
            or (kind == "statusbar" and name == saved.barTexture) then
            self:ApplySettings()
        end
    end)
end

local function trim(value)
    return (tostring(value or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

--[[ The store ]]

function Notify:Store(scope)
    local db = addon.db
    db.notify = db.notify or {}
    if scope then
        db.notify[scope] = db.notify[scope] or {}
        return db.notify[scope]
    end
    return db.notify
end

-- A notification template's name: letters, numbers and underscores, as a
-- button's (so it fits an export header), but none is reserved.
function Notify.ValidateName(name)
    name = trim(name)
    if name == "" then
        return nil, "A notification template needs a name."
    end
    if not name:match("^[A-Za-z0-9_]+$") then
        return nil, "A name may contain only letters, numbers, and underscores."
    end
    if #name > 40 then
        return nil, "That name is too long."
    end
    return name
end

-- Creates or overwrites a notification template; `oldName` renames. A new
-- one (`isNew`) never overwrites. Returns the record, or nil and a message;
-- a source that does not parse is saved, and its error is the second
-- return. Icon and category survive saves and renames, as a macro
-- template's.
function Notify:Save(scope, name, source, oldName, enabled, isNew)
    scope = addon:NormalizeScope(scope)
    if scope ~= "GENERAL" and not (RAID_CLASS_COLORS and RAID_CLASS_COLORS[scope]) then
        return nil, "Unknown template scope: " .. tostring(scope)
    end
    local nameError
    name, nameError = Notify.ValidateName(name)
    if not name then
        return nil, nameError
    end
    local store = self:Store(scope)
    if isNew and store[name] then
        return nil, "A notification template named " .. name .. " already exists in " .. scope .. "."
    end
    oldName = oldName or name
    if oldName ~= name and store[name] then
        return nil, "A notification template named " .. name .. " already exists in " .. scope .. "."
    end
    local previous = store[oldName]
    store[oldName] = nil
    local category = previous and previous.category
    local categories = addon:CategoryStore("notify")[scope]
    if category and not (categories and categories[category]) then
        category = nil
    end
    local record = {
        name = name,
        scope = scope,
        source = source or "",
        enabled = enabled ~= false,
        kind = "notify",
        icon = previous and previous.icon or nil,
        category = category,
    }
    store[name] = record
    local _, parseError = addon.Compiler.Parse(record.source, "notify")
    self:Rebuild()
    return record, parseError
end

-- A free name in `scope` from `base` (base, base_2, base_3, ...).
function Notify:UniqueName(scope, base)
    base = tostring(base or "alert"):gsub("[^%w_]", "_"):sub(1, 36)
    if base == "" then
        base = "alert"
    end
    local store = self:Store(addon:NormalizeScope(scope))
    local candidate, index = base, 1
    while store[candidate] do
        index = index + 1
        candidate = base .. "_" .. index
        if index > 999 then
            return nil
        end
    end
    return candidate
end

-- A copy under a free name, with the icon and category. Returns its name.
function Notify:Duplicate(scope, name)
    scope = addon:NormalizeScope(scope)
    local record = self:Store(scope)[name]
    if not record then
        return nil, "Notification template not found."
    end
    local newName = self:UniqueName(scope, name .. "_copy")
    if not newName then
        return nil, "Could not find a free name for the copy."
    end
    local copy, saveError = self:Save(scope, newName, record.source, nil, record.enabled ~= false, true)
    if not copy then
        return nil, saveError
    end
    copy.icon = record.icon
    local categories = addon:CategoryStore("notify")[scope]
    if record.category and categories and categories[record.category] then
        copy.category = record.category
    end
    return newName
end

-- Moves one to another scope under the same name, with its icon; its
-- category follows only when the target scope has one of that name.
function Notify:Move(scope, name, newScope)
    scope = addon:NormalizeScope(scope)
    newScope = addon:NormalizeScope(newScope)
    local record = self:Store(scope)[name]
    if not record then
        return nil, "Notification template not found."
    end
    if scope == newScope then
        return true
    end
    if newScope ~= "GENERAL" and not (RAID_CLASS_COLORS and RAID_CLASS_COLORS[newScope]) then
        return nil, "Unknown template scope: " .. tostring(newScope)
    end
    local target = self:Store(newScope)
    if target[name] then
        return nil, "A notification template named " .. name .. " already exists in " .. newScope .. "."
    end
    self:Store(scope)[name] = nil
    record.scope = newScope
    local categories = addon:CategoryStore("notify")[newScope]
    if record.category and not (categories and categories[record.category]) then
        record.category = nil
    end
    target[name] = record
    self:Rebuild()
    return true
end

function Notify:Delete(scope, name)
    scope = addon:NormalizeScope(scope)
    local store = self:Store(scope)
    if not store[name] then
        return nil, "Notification template not found."
    end
    store[name] = nil
    self:Rebuild()
    return true
end

function Notify:SetEnabled(scope, name, enabled)
    scope = addon:NormalizeScope(scope)
    local record = self:Store(scope)[name]
    if not record then
        return nil, "Notification template not found."
    end
    record.enabled = enabled and true or false
    self:Rebuild()
    return true
end

--[[ Active templates ]]

-- The GENERAL and the player's class templates that are enabled, each
-- noted against the current state without firing (its cast bars show). A
-- template whose source
-- no longer parses keeps its previous parse, as a macro template keeps its
-- last valid button. Waiting alerts are dropped.
function Notify:Rebuild()
    local previous = self.byId
    self.active, self.byId, self.waiting = {}, {}, {}
    self:DropBars(function(bar) return bar.template end)
    local _, playerClass = UnitClass("player")
    for _, scope in ipairs({ "GENERAL", playerClass }) do
        for name, record in pairs(addon.db.notify and addon.db.notify[scope] or {}) do
            if record.enabled ~= false then
                local id = addon:TemplateId(scope, name)
                local template = { id = id, name = name, scope = scope, kind = "notify", matched = {}, fired = {} }
                local parsed, parseError = addon.Compiler.Parse(record.source or "", "notify")
                if parsed then
                    template.parsed = parsed
                else
                    template.error = parseError
                    template.parsed = previous[id] and previous[id].parsed
                end
                template.watchSet = template.parsed and template.parsed.watchSet or {}
                table.insert(self.active, template)
                self.byId[id] = template
            end
        end
    end
    table.sort(self.active, function(a, b)
        return a.id < b.id
    end)
    self:FindDetached()
    for _, template in ipairs(self.active) do
        self:Evaluate(template, true)
    end
    if addon.RebuildConditionRegistries then
        addon:RebuildConditionRegistries()
    end
    if addon.UI then
        addon.UI:RequestRefresh(true)
    end
end

-- A state change (addon:HandleStateChange): re-checks the templates
-- watching one of `categories`.
function Notify:Check(categories)
    for _, template in ipairs(self.active) do
        for _, category in ipairs(categories) do
            if template.watchSet[category] then
                self:Evaluate(template)
                break
            end
        end
    end
end

-- The name a matched term stands for: the one the state knows (a duel
-- opponent, a succubus), otherwise its unit's.
local function termName(term)
    if term.name then
        return term.name
    end
    return term.unit and UnitName and UnitName(term.unit) or nil
end

-- The game's spelling of an upper-case spell or aura name (State keeps the
-- names it read); a name it never read is title-cased.
local function spelling(upper)
    if not upper then
        return nil
    end
    local known = addon.State and addon.State.spelling and addon.State.spelling[upper]
    if known then
        return known
    end
    return (string.lower(upper):gsub("(%a)([%w']*)", function(first, rest)
        return string.upper(first) .. rest
    end))
end

-- The icon of an upper-case spell or aura name as an inline texture, the
-- size of the text: the one State read, else the player's own spell's.
local function iconText(upper)
    if not upper then
        return nil
    end
    local icons = addon.State and addon.State.icons
    local texture = icons and icons[upper]
    if not texture and GetSpellInfo then
        texture = select(3, GetSpellInfo(spelling(upper)))
    end
    return texture and ("|T" .. texture .. ":0|t") or nil
end

local UNKNOWN_ICON = "|TInterface\\Icons\\INV_Misc_QuestionMark:0|t"

-- The alert's text with %unit, %spell and %icon filled in (empty when
-- nothing fills them).
local function alertText(text, name, spell, icon)
    return (text:gsub("%%(%a+)", function(token)
        local lower = string.lower(token)
        if lower == "unit" then
            return name or ""
        elseif lower == "spell" then
            return spell or ""
        elseif lower == "icon" then
            return icon or ""
        end
        return nil
    end))
end

-- Compares the template's matching #NOTIFY branches with what it noted
-- last; fires the new ones unless `silent`.
function Notify:Evaluate(template, silent)
    local parsed = template.parsed
    if not (parsed and parsed.notifies) then
        template.matched, template.fired = {}, {}
        self:DropBars(function(bar) return bar.template == template end)
        return
    end
    local matches = addon.Compiler.NotifyMatches(parsed, addon:CompileValuesFor(parsed))
    local now, due, casts = {}, {}, {}
    for index, match in ipairs(matches) do
        local term = match.term
        local name = termName(term)
        local key = (term.address or "") .. "|" .. (name or "") .. "|" .. (term.spell or "")
        now[match.form] = key
        if match.form.notify and not silent and template.matched[match.form] ~= key then
            table.insert(due, { form = match.form, key = key, name = name, spell = term.spell, order = index })
        end
        if match.form.castbar then
            casts[match.form] = match.castTerm
        end
    end
    self:MatchBars(template, casts)
    template.matched = now
    for form in pairs(template.fired) do
        if not now[form] then
            template.fired[form] = nil
        end
    end
    local waiting = self.waiting[template.id]
    if waiting then
        for form, entry in pairs(waiting) do
            if now[form] ~= entry.key then
                waiting[form] = nil
            end
        end
    end
    -- Higher #IF[n] first among alerts of the same moment (newest on top).
    table.sort(due, function(a, b)
        local pa, pb = a.form.priority or 0, b.form.priority or 0
        if pa ~= pb then
            return pa < pb
        end
        return a.order > b.order
    end)
    for _, entry in ipairs(due) do
        local alert = entry.form.notify
        local text = alertText(alert.text, entry.name, spelling(entry.spell), iconText(entry.spell))
        if alert.wait then
            self.waiting[template.id] = self.waiting[template.id] or {}
            self.waiting[template.id][entry.form] = {
                due = GetTime() + alert.wait, key = entry.key, alert = alert, text = text,
                template = template, form = entry.form,
            }
            self:Start()
        else
            template.fired[entry.form] = true
            self:Show(text, alert)
        end
    end
end

-- Where a branch of an active template stands, for the editor's Forms
-- block: "waiting" (its WAIT runs), "fired" (it showed its alert since it
-- started matching), "noted" (it was already matching when the template
-- became active) or nil (not matching).
function Notify:BranchState(template, form)
    if not template.matched[form] then
        return nil
    end
    local waiting = self.waiting[template.id]
    if waiting and waiting[form] then
        return "waiting"
    end
    return template.fired[form] and "fired" or "noted"
end

-- The editor's Test: shows a branch's alert now (no WAIT), with %unit,
-- %spell and %icon from `term` when the branch matches, else the tokens'
-- names and a question mark.
function Notify:Test(alert, term)
    local name, spell, icon = "<unit>", "<spell>", UNKNOWN_ICON
    if term then
        name, spell, icon = termName(term), spelling(term.spell), iconText(term.spell)
    end
    self:Show(alertText(alert.text, name, spell, icon), alert)
end

-- Shows the waiting alerts whose wait is over.
function Notify:Fire()
    local now = GetTime()
    local due = {}
    for id, forms in pairs(self.waiting) do
        for form, entry in pairs(forms) do
            if now >= entry.due then
                table.insert(due, entry)
                forms[form] = nil
            end
        end
        if not next(forms) then
            self.waiting[id] = nil
        end
    end
    table.sort(due, function(a, b)
        return a.due < b.due
    end)
    for _, entry in ipairs(due) do
        entry.template.fired[entry.form] = true
        self:Show(entry.text, entry.alert)
    end
    if #due > 0 and addon.UI then
        addon.UI:RequestRefresh()
    end
end

--[[ The alert area ]]

function Notify:Build()
    if self.frame then
        return
    end
    local frame = CreateFrame("Frame", "WMCNotify", UIParent)
    frame:SetFrameStrata("HIGH")
    frame:SetWidth(600)
    frame:SetHeight(1)
    frame:EnableMouse(false)
    frame.notifyArea = "alerts"
    self.frame = frame
    self.lines = {}
    local driver = CreateFrame("Frame")
    driver:Hide()
    driver:SetScript("OnUpdate", function()
        Notify:Fire()
        Notify:Update()
    end)
    self.driver = driver
    local barArea = CreateFrame("Frame", "WMCNotifyBars", UIParent)
    barArea:SetFrameStrata("HIGH")
    barArea:EnableMouse(false)
    barArea.notifyArea = "bars"
    self.barArea = barArea
    self.barFrames = {}
    self.unitAreas = {}
    self:WatchMedia()
    self:Place()
end

-- The area's anchor, x and y from the screen centre, is the newest
-- alert's top edge (grow down) or bottom edge (grow up). The area is as tall
-- as the alerts it can show, for the window's drag handle. The bar area's
-- anchor, barX and barY, is the first bar's top edge; it is one bar in
-- size.
function Notify:Place()
    if not self.frame then
        return
    end
    local saved = settings()
    local point = saved.grow == "up" and "BOTTOM" or "TOP"
    self.frame:SetHeight(self:AreaHeight())
    self.frame:ClearAllPoints()
    self.frame:SetPoint(point, UIParent, "CENTER", saved.x, saved.y)
    local width, height = self:BarSize()
    local snap = addon.Theme and addon.Theme.SnapToPixel
    self.barArea:SetWidth(width)
    self.barArea:SetHeight(height)
    self.barArea:ClearAllPoints()
    self.barArea:SetPoint("TOP", UIParent, "CENTER", snap and snap(self.barArea, saved.barX) or saved.barX,
        snap and snap(self.barArea, saved.barY) or saved.barY)
    for address, area in pairs(self.unitAreas) do
        if not self.detached[address] then
            area:Hide()
        end
    end
    for _, address in ipairs(self:Detached()) do
        local area = self:UnitArea(address)
        local x, y = self:GetPlace(address)
        area:SetWidth(width)
        area:SetHeight(height)
        area:ClearAllPoints()
        area:SetPoint("TOP", UIParent, "CENTER", snap and snap(area, x) or x, snap and snap(area, y) or y)
        area:Show()
    end
end

-- A detached unit's area: one bar in size, its own bar frame in it.
function Notify:UnitArea(address)
    local area = self.unitAreas[address]
    if not area then
        area = CreateFrame("Frame", "WMCNotifyBar" .. address, UIParent)
        area:SetFrameStrata(self.barArea:GetFrameStrata())
        area:EnableMouse(false)
        area.notifyArea = address
        self.unitAreas[address] = area
    end
    return area
end

-- The detached units, in PLACE_ORDER.
function Notify:Detached()
    local list = {}
    for address in pairs(self.detached) do
        list[#list + 1] = address
    end
    table.sort(list, function(a, b)
        return PLACE_RANK[a] < PLACE_RANK[b]
    end)
    return list
end

-- A place's name for the window: "Target", "Arena pet 2".
function Notify.PlaceName(address)
    return PLACE_NAMES[address] or address
end

-- Whether a #CASTBAR branch's groups read CAST:<one fixed unit>=ANY, and
-- which units: a #DECLARE reference's too; COMP: and placeholders not.
local function anyUnits(groups, found)
    for _, group in ipairs(groups) do
        for _, condition in ipairs(group) do
            local address = condition.field and condition.field:match("^CAST:(.+)$")
            if address and PLACE_RANK[address] and not condition.negated and not condition.measure
                and not condition.placeholder then
                for _, value in ipairs(condition.values or {}) do
                    if value == "ANY" then
                        found[address] = true
                    end
                end
            end
            if condition.declaredGroups and not condition.negated then
                anyUnits(condition.declaredGroups, found)
            end
        end
    end
    return found
end

-- The units the active templates give a permanent bar; the areas follow.
function Notify:FindDetached()
    local found = {}
    for _, template in ipairs(self.active) do
        for _, form in ipairs(template.parsed and template.parsed.forms or {}) do
            if form.castbar then
                anyUnits(form.groups, found)
            end
        end
    end
    self.detached = found
    if self.frame then
        self:Place()
    end
end

-- The settings keys of the alert area's and the stack's anchors.
local AXES = { alerts = { "x", "y" }, bars = { "barX", "barY" } }

local function defaultPlace(area)
    if area == "bars" then
        return 0, DEFAULT_BAR_Y
    elseif AXES[area or "alerts"] then
        return 0, DEFAULT_Y
    end
    return 0, PLACE_Y - ((PLACE_RANK[area] or 1) - 1) * PLACE_STEP
end

-- An area's anchor: "alerts" (the default), "bars" (the stack) or a
-- detached unit's address.
function Notify:GetPlace(area)
    local saved = settings()
    local keys = AXES[area or "alerts"]
    if keys then
        return saved[keys[1]], saved[keys[2]]
    end
    local place = saved.places[area]
    if place then
        return place.x, place.y
    end
    return defaultPlace(area)
end

-- Moves an area's anchor to x, y from the screen centre (nil: unchanged),
-- kept on the screen.
function Notify:SetPlace(x, y, area)
    local saved = settings()
    local halfWidth, halfHeight = (UIParent:GetWidth() or 0) / 2, (UIParent:GetHeight() or 0) / 2
    local oldX, oldY = self:GetPlace(area)
    x = x and math.max(-halfWidth, math.min(halfWidth, math.floor(x + 0.5))) or oldX
    y = y and math.max(-halfHeight, math.min(halfHeight, math.floor(y + 0.5))) or oldY
    local keys = AXES[area or "alerts"]
    if keys then
        saved[keys[1]], saved[keys[2]] = x, y
    else
        saved.places[area] = { x = x, y = y }
    end
    self:Build()
    self:Place()
end

-- Back to where an area starts.
function Notify:ResetPlace(area)
    local x, y = defaultPlace(area)
    self:SetPlace(x, y, area)
end

function Notify:AreaHeight()
    local saved = settings()
    return saved.maxShown * (saved.fontSize + LINE_GAP) - LINE_GAP
end

function Notify:Start()
    self:Build()
    self.driver:Show()
end

-- A new alert on top; beyond the most shown, the oldest goes.
function Notify:Show(text, alert)
    self:Build()
    self.count = self.count + 1
    local seconds = alert.seconds or settings().duration
    table.insert(self.alerts, 1, {
        id = self.count,
        text = text,
        r = alert.r, g = alert.g, b = alert.b,
        at = GetTime(),
        expires = GetTime() + seconds,
    })
    while #self.alerts > settings().maxShown do
        table.remove(self.alerts)
    end
    self:Start()
    self:Update()
end

-- After a display setting changed: the areas and what shows follow.
function Notify:ApplySettings()
    self:Build()
    while #self.alerts > settings().maxShown do
        table.remove(self.alerts)
    end
    for _, frame in ipairs(self.barFrames) do
        frame.laidOut = nil
    end
    for _, area in pairs(self.unitAreas) do
        if area.barFrame then
            area.barFrame.laidOut = nil
        end
    end
    self:Place()
    self:Update()
end

local function line(index)
    local lines = Notify.lines
    if not lines[index] then
        local font = Notify.frame:CreateFontString(nil, "OVERLAY")
        lines[index] = font
    end
    return lines[index]
end

-- Drops the alerts that are over and draws the rest, fading each over its
-- last FADE_SECONDS. The driver stops when nothing shows or waits.
function Notify:Update()
    local now = GetTime()
    for index = #self.alerts, 1, -1 do
        if now >= self.alerts[index].expires then
            table.remove(self.alerts, index)
        end
    end
    local size = settings().fontSize
    local fontFile = Notify.MediaPath("font", settings().font)
    local point = settings().grow == "up" and "BOTTOM" or "TOP"
    local step = point == "TOP" and -1 or 1
    local y = 0
    for index, alert in ipairs(self.alerts) do
        local font = line(index)
        font:SetFont(fontFile, size, "OUTLINE")
        font:SetTextColor(alert.r, alert.g, alert.b, 1)
        font:SetText(alert.text)
        font:SetAlpha(math.min(1, (alert.expires - now) / FADE_SECONDS))
        font:ClearAllPoints()
        font:SetPoint(point, self.frame, point, 0, step * y)
        font:Show()
        y = y + size + LINE_GAP
    end
    for index = #self.alerts + 1, #self.lines do
        self.lines[index]:Hide()
    end
    self:UpdateBars()
    if #self.alerts == 0 and not next(self.waiting) and #self.bars == 0 and not self.sample then
        self.driver:Hide()
    end
end

--[[ Cast bars ]]

local CAST_GOLD = { 1, 0.7, 0 }          -- a caster without a class
local BORDER = { 0.12, 0.12, 0.12, 1 }   -- the frame's middle line
local BACKDROP = { 0.05, 0.05, 0.05, 0.85 }
local TEST_SECONDS = 3
local TEST_ICON = "Interface\\Icons\\Spell_Frost_FrostBolt02"
local UNKNOWN_BAR_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"

-- A bar's width, height and the gap between bars on whole screen pixels,
-- so the frame's one-pixel lines stay one pixel each: the width an even
-- number of them, as the area is centred on its anchor.
function Notify:BarSize()
    local saved = settings()
    local Theme = addon.Theme
    if not (Theme and self.barArea) then
        return saved.barWidth, saved.barHeight, BAR_GAP
    end
    local area = self.barArea
    return 2 * Theme.SnapToPixel(area, saved.barWidth / 2), Theme.SnapToPixel(area, saved.barHeight),
        Theme.SnapToPixel(area, BAR_GAP)
end

local function barKey(term)
    return (term.address or "") .. "|" .. (term.spell or "")
end

-- Shows the template's bars for `casts` ({ [form] = castTerm }, its
-- matching #CASTBAR branches): a bar stays while its branch matches on the
-- same unit and spell, and goes when it stops.
function Notify:MatchBars(template, casts)
    local dropped = false
    for index = #self.bars, 1, -1 do
        local bar = self.bars[index]
        if bar.template == template then
            local term = casts[bar.form]
            if term and barKey(term) == bar.key then
                casts[bar.form] = nil
            else
                table.remove(self.bars, index)
                dropped = true
            end
        end
    end
    if dropped then
        self:UpdateBars()
    end
    local new = {}
    for form, term in pairs(casts) do
        table.insert(new, { form = form, term = term })
    end
    if #new == 0 then
        return
    end
    -- Source order: the last branch's bar ends up first.
    table.sort(new, function(a, b)
        return a.form.line < b.form.line
    end)
    for _, entry in ipairs(new) do
        self:AddBar(entry.form.castbar, entry.term, template, entry.form)
    end
end

-- A new bar first; beyond MAX_BARS the oldest goes. `seconds`: a test bar,
-- timed from now, not from a cast.
function Notify:AddBar(castbar, term, template, form, seconds)
    self:Build()
    term = term or {}
    local now = GetTime()
    table.insert(self.bars, 1, {
        castbar = castbar,
        template = template,
        form = form,
        key = barKey(term),
        address = term.address,
        unit = term.unit,
        prefix = term.prefix,
        any = term.any,
        name = termName(term),
        -- the cast's spell; an AURA term's is an aura, not what it casts
        spell = (term.prefix == "CAST" or term.prefix == "SCHOOL") and term.spell or nil,
        seen = now,
        test = seconds and { starts = now, ends = now + seconds },
    })
    while #self.bars > MAX_BARS do
        table.remove(self.bars)
    end
    self:Start()
    self:Update()
end

-- Drops the bars `filter` picks.
function Notify:DropBars(filter)
    for index = #self.bars, 1, -1 do
        if filter(self.bars[index]) then
            table.remove(self.bars, index)
        end
    end
end

-- Whether a branch of an active template shows a bar now.
function Notify:BarShowing(template, form)
    for _, bar in ipairs(self.bars) do
        if bar.template == template and bar.form == form then
            return bar.shown == true
        end
    end
    return false
end

-- The editor's and the window's Test: a bar for TEST_SECONDS, for `term`'s
-- unit and spell when given, else the player casting "<spell>".
function Notify:TestBar(castbar, term)
    if not (term and term.address) then
        term = { address = "SELF", unit = "player" }
    end
    self:AddBar(castbar or {}, term, nil, nil, TEST_SECONDS)
end

-- While the window's handles show: a still sample bar under the others,
-- the player's, three fifths done.
function Notify:ShowSample(on)
    self.sample = on and true or nil
    self:Build()
    if on then
        self:Start()
    end
    self:Update()
end

local function sampleBar(now)
    return {
        castbar = {}, address = "SELF", unit = "player", name = UnitName("player"),
        test = { starts = now - 1.8, ends = now + 1.2 },
    }
end

-- The unit token a bar reads: its term's, or for the duel opponent the
-- target or focus showing them.
local function barUnit(bar)
    if bar.unit then
        return bar.unit
    end
    if bar.address == "DUELOPPONENT" then
        local name = addon.State and addon.State.values.DUEL_NAME
        for _, unit in ipairs({ "target", "focus" }) do
            if name and UnitName(unit) == name then
                return unit
            end
        end
    end
    return nil
end

-- The cast a bar shows: starts, ends (GetTime seconds), channel, icon and
-- name; nil when no time is known, false when its unit can be read and is
-- not casting it (the combat log's start of an instant spell, say).
local function castTiming(bar)
    if bar.test then
        return bar.test.starts, bar.test.ends, false, nil, nil
    end
    local unit = barUnit(bar)
    if unit and UnitExists(unit) then
        local channel = false
        local name, _, _, icon, starts, ends = UnitCastingInfo(unit)
        if not name and UnitChannelInfo then
            name, _, _, icon, starts, ends = UnitChannelInfo(unit)
            channel = true
        end
        if name and starts and ends and (not bar.spell or string.upper(name) == bar.spell) then
            return starts / 1000, ends / 1000, channel, icon, name
        end
        return false
    end
    local ends = addon.State and bar.address and addon.State.values["CASTEND:" .. bar.address]
    if ends then
        return math.min(bar.seen, ends), ends, false, nil, nil
    end
    return nil
end

-- The caster's class token, nil for one without a class: a pet's is its
-- owner's.
local function casterClass(bar)
    local address = bar.address or ""
    if address == "SUCCUBUS" then
        return "WARLOCK"
    end
    local pet = address:match("^ARENAPET(%d)$")
    if pet then
        return select(2, UnitClass("arena" .. pet))
    end
    if address == "DUELOPPONENT" then
        return addon.State and addon.State.values.DUEL
    end
    if bar.unit and UnitIsPlayer(bar.unit) then
        return select(2, UnitClass(bar.unit))
    end
    return nil
end

local function barColor(bar)
    local castbar = bar.castbar
    if castbar.color then
        return castbar.r, castbar.g, castbar.b
    end
    local class = casterClass(bar)
    local color = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if color then
        return color.r, color.g, color.b
    end
    return CAST_GOLD[1], CAST_GOLD[2], CAST_GOLD[3]
end

-- The spell's icon: the cast's, the one State read, else the player's own
-- spell's.
local function barIcon(bar, icon)
    if icon then
        return icon
    end
    if bar.test and not bar.spell then
        return TEST_ICON
    end
    local icons = addon.State and addon.State.icons
    icon = bar.spell and icons and icons[bar.spell]
    if not icon and bar.spell and GetSpellInfo then
        icon = select(3, GetSpellInfo(spelling(bar.spell)))
    end
    return icon or UNKNOWN_BAR_ICON
end

local BLACK = { 0, 0, 0, 1 }
local LINES = { BLACK, BORDER, BLACK } -- the frame's lines, outside in

local function solid(frame, color)
    local texture = frame:CreateTexture(nil, "BACKGROUND")
    texture:SetTexture(color[1], color[2], color[3], color[4] or 1)
    return texture
end

local function place(texture, frame, fromPoint, left, top, toPoint, right, bottom)
    texture:ClearAllPoints()
    texture:SetPoint("TOPLEFT", frame, fromPoint, left, top)
    texture:SetPoint("BOTTOMRIGHT", frame, toPoint, right, bottom)
end

-- A bar's frame: a black line, a dark line and a black line round it, the
-- icon square at the left, set off by the same three lines, and a dark
-- backdrop under the bar; the spell (and caster) at the left of the bar,
-- the time left at its right. Every line is a strip of its own and none
-- overlaps another, so the draw order within the layer never matters.
local function makeBarFrame(parent)
    local frame = CreateFrame("Frame", nil, parent)
    frame.rings = {}
    for ring, color in ipairs(LINES) do
        frame.rings[ring] = { solid(frame, color), solid(frame, color), solid(frame, color), solid(frame, color) }
    end
    frame.split = {}
    for line, color in ipairs(LINES) do
        frame.split[line] = solid(frame, color)
    end
    frame.back = solid(frame, BACKDROP)
    frame.icon = frame:CreateTexture(nil, "ARTWORK")
    frame.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local bar = CreateFrame("StatusBar", nil, frame)
    bar:SetMinMaxValues(0, 1)
    frame.bar = bar
    frame.tint = bar:CreateTexture(nil, "BACKGROUND")
    frame.tint:SetAllPoints(bar)
    frame.tint:SetTexture(1, 1, 1, 1)
    frame.time = bar:CreateFontString(nil, "OVERLAY")
    frame.time:SetJustifyH("RIGHT")
    frame.text = bar:CreateFontString(nil, "OVERLAY")
    frame.text:SetJustifyH("LEFT")
    return frame
end

-- The stack's bar frames, made as needed.
local function barFrame(index)
    local frames = Notify.barFrames
    if not frames[index] then
        frames[index] = makeBarFrame(Notify.barArea)
    end
    return frames[index]
end

-- Sizes and places a bar frame's parts for the settings and whether it
-- shows an icon, in whole screen pixels.
local function layOut(frame, showIcon)
    local saved = settings()
    if frame.laidOut == showIcon then
        return
    end
    frame.laidOut = showIcon
    local width, height = Notify:BarSize()
    local px = addon.Theme and addon.Theme.PixelSize(frame) or 1
    local edge = #LINES * px
    frame:SetWidth(width)
    frame:SetHeight(height)
    -- Each ring: top and bottom the full width, the sides between them.
    for ring, strips in ipairs(frame.rings) do
        local a, b = (ring - 1) * px, ring * px
        place(strips[1], frame, "TOPLEFT", a, -a, "TOPRIGHT", -a, -b)
        place(strips[2], frame, "BOTTOMLEFT", a, b, "BOTTOMRIGHT", -a, a)
        place(strips[3], frame, "TOPLEFT", a, -b, "BOTTOMLEFT", b, b)
        place(strips[4], frame, "TOPRIGHT", -b, -b, "BOTTOMRIGHT", -a, b)
    end
    local bar = frame.bar
    local left = edge
    if showIcon then
        local size = height - 2 * edge
        place(frame.icon, frame, "TOPLEFT", edge, -edge, "BOTTOMLEFT", edge + size, edge)
        frame.icon:Show()
        for line, strip in ipairs(frame.split) do
            local x = edge + size + (line - 1) * px
            place(strip, frame, "TOPLEFT", x, -edge, "BOTTOMLEFT", x + px, edge)
            strip:Show()
        end
        left = edge + size + edge
    else
        frame.icon:Hide()
        for _, strip in ipairs(frame.split) do
            strip:Hide()
        end
    end
    place(frame.back, frame, "TOPLEFT", left, -edge, "BOTTOMRIGHT", -edge, edge)
    bar:ClearAllPoints()
    bar:SetPoint("TOPLEFT", frame, "TOPLEFT", left, -edge)
    bar:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -edge, edge)
    bar:SetStatusBarTexture(Notify.MediaPath("statusbar", saved.barTexture))
    local size = math.max(8, math.min(18, math.floor(saved.barHeight * 0.55 + 0.5)))
    local fontFile = Notify.MediaPath("font", saved.barFont)
    for _, text in ipairs({ frame.text, frame.time }) do
        text:SetFont(fontFile, size, "OUTLINE")
    end
    frame.time:ClearAllPoints()
    frame.time:SetPoint("RIGHT", bar, "RIGHT", -4, 0)
    frame.text:ClearAllPoints()
    frame.text:SetPoint("LEFT", bar, "LEFT", 4, 0)
    frame.text:SetPoint("RIGHT", frame.time, "LEFT", -4, 0)
end

-- Fills a bar frame for `bar`'s cast (starts, ends, channel, icon, name
-- as castTiming's; `running` when a time is known and not over).
local function drawBar(frame, bar, starts, ends, channel, icon, name, running, now)
    local saved = settings()
    local showIcon = saved.barIcon and not bar.castbar.noIcon
    layOut(frame, showIcon)
    local r, g, b = barColor(bar)
    frame.bar:SetStatusBarColor(r, g, b, 1)
    frame.tint:SetVertexColor(r * 0.25, g * 0.25, b * 0.25, 0.6)
    if showIcon then
        frame.icon:SetTexture(barIcon(bar, icon))
    end
    local spell = name or spelling(bar.spell) or "<spell>"
    local caster = bar.name
    frame.text:SetText(saved.barName and caster and (caster .. ": " .. spell) or spell)
    if running then
        local done = (now - starts) / math.max(0.001, ends - starts)
        frame.bar:SetValue(channel and 1 - done or done)
        frame.time:SetText(saved.barTime and string.format("%.1f", ends - now) or "")
    else
        frame.bar:SetValue(1)
        frame.time:SetText("")
    end
    frame:Show()
end

-- Draws the bars: a test bar goes when its time is over; a branch's bar
-- hides while its unit casts nothing (a branch that reads a cast shows full
-- when its unit cannot be read and no time is known) and shows again on the next cast. A detached
-- unit's bars draw as one, at its place: the newest naming the spell, else
-- the newest; the others in the stack, newest first. While the window's
-- handles show, each empty place and the stack show a still sample.
function Notify:UpdateBars()
    if not self.barArea then
        return
    end
    local _, barHeight, barGap = self:BarSize()
    local now = GetTime()
    for index = #self.bars, 1, -1 do
        local bar = self.bars[index]
        if bar.test and now >= bar.test.ends then
            table.remove(self.bars, index)
        end
    end
    local list = self.bars
    if self.sample then
        list = { unpack(self.bars) }
        table.insert(list, sampleBar(now))
        for _, address in ipairs(self:Detached()) do
            local sample = sampleBar(now)
            sample.address, sample.unit, sample.name, sample.place = address, nil, Notify.PlaceName(address), true
            table.insert(list, sample)
        end
    end
    local y = 0
    local used = 0
    local chosen = {}
    for _, bar in ipairs(list) do
        local starts, ends, channel, icon, name = castTiming(bar)
        local running = starts and now < ends
        local untimed = starts == nil and (bar.prefix == "CAST" or bar.prefix == "SCHOOL")
        bar.shown = (running or untimed) and true or false
        if bar.shown then
            local cast = { bar, starts, ends, channel, icon, name, running }
            local address = bar.address
            if address and self.detached[address] and not bar.place then
                local held = chosen[address]
                if not held or (held[1].any and not bar.any) then
                    chosen[address] = cast
                end
            elseif bar.place then
                chosen[bar.address] = chosen[bar.address] or cast
            else
                used = used + 1
                local frame = barFrame(used)
                frame:ClearAllPoints()
                frame:SetPoint("TOP", self.barArea, "TOP", 0, -y)
                drawBar(frame, bar, starts, ends, channel, icon, name, running, now)
                y = y + barHeight + barGap
            end
        end
    end
    for index = used + 1, #self.barFrames do
        self.barFrames[index]:Hide()
    end
    for address, area in pairs(self.unitAreas) do
        local cast = self.detached[address] and chosen[address]
        if cast then
            area.barFrame = area.barFrame or makeBarFrame(area)
            local frame = area.barFrame
            frame:ClearAllPoints()
            frame:SetPoint("TOP", area, "TOP", 0, 0)
            drawBar(frame, cast[1], cast[2], cast[3], cast[4], cast[5], cast[6], cast[7], now)
        elseif area.barFrame then
            area.barFrame:Hide()
        end
    end
end
