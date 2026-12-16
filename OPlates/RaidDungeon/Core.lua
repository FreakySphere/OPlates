local _, addon = ...

-- OPlates Raid & Dungeon.
--
-- Reads the auras that the current instance's bosses put on your raid, picks
-- the one the player cares about most (their own priority order), and hands it
-- to the nameplate overlay so it replaces the class/spec icon while it lasts.
--
-- Everything here is a read of the group unit tokens: in a raid or a dungeon
-- UnitDebuff gives the exact spell ID, stack count, duration and expiry, so no
-- combat-log estimate is involved and nothing is guessed.
local RD = {}
addon.RaidDungeon = RD

RD.DATA = addon.RaidDungeonData or {}

-- The "Minimal" shortcut in the window header.
--
-- A shortcut, not a lock: it writes the same three toggles the Friendly Plates
-- page owns (class icon, spec icon, pet icons) and nothing else - not the
-- master switch, not the healer or tank icons, not any other option. Its own
-- state is DERIVED from those three, so turning any one of them back on in
-- Friendly Plates switches the shortcut off by itself.
function addon.MinimalIconsOn(cfg)
    if not cfg then return false end
    return cfg.showClassIcon == false and cfg.showSpec == false and cfg.petIconsEnabled == false
end

-- on = "Minimal mode is on", which means the three icons are OFF. Turning the
-- mode off puts all three back on, so the shortcut is reversible in one click.
function addon.SetMinimalIcons(cfg, on)
    if not cfg then return end
    local v = not on
    cfg.showClassIcon, cfg.showSpec, cfg.petIconsEnabled = v, v, v
end

-- Border colours per kind of aura. CC is the alarm red the plates already use;
-- everything else follows the school / dispel colour players know from the
-- default raid frames.
RD.COLORS = {
    cc       = { 1.00, 0.24, 0.20 },
    magic    = { 0.30, 0.66, 1.00 },
    curse    = { 0.72, 0.36, 1.00 },
    disease  = { 0.80, 0.50, 1.00 },
    poison   = { 0.36, 0.92, 0.36 },
    bleed    = { 0.92, 0.18, 0.34 },
    fire     = { 1.00, 0.48, 0.16 },
    frost    = { 0.56, 0.86, 1.00 },
    shadow   = { 0.64, 0.42, 1.00 },
    nature   = { 0.56, 0.90, 0.36 },
    physical = { 0.80, 0.83, 0.90 },
    dot      = { 0.98, 0.66, 0.24 },
    cast     = { 0.62, 0.66, 0.74 },
    buff     = { 0.24, 0.92, 0.50 },
    debuff   = { 0.74, 0.78, 0.86 },
}

RD.LABEL = {
    cc = "Crowd control", magic = "Magic", curse = "Curse", disease = "Disease",
    poison = "Poison", bleed = "Bleed", fire = "Fire", frost = "Frost",
    shadow = "Shadow", nature = "Nature", physical = "Physical", dot = "Damage over time",
    buff = "Buff", debuff = "Debuff", cast = "Ability",
}

-------------------------------------------------------------------------------
-- Icon priority
-------------------------------------------------------------------------------
-- The one order every icon on a plate is chosen in. Lower wins. The plate
-- renders exactly one icon, so this table is the whole decision.
--
--   1  CC from a player            A
--   2  whitelisted debuff, player  B
--   3  whitelisted buff, player    C
--   4  CC from a player's pet      D
--   5  whitelisted debuff, pet     E
--   6  whitelisted buff, pet       F
--   7  boss CC                     G
--   8  boss debuff                 H
--   9  boss buff                   I
--  10  flag carrier                J
--  11  pet paw                     (between J and K; the list has no letter)
--  12  healer / tank               K
--  13  spec                        L
--  14  class                       M
--  15  unknown                     N
--
-- A pet paw icon is the only source the written order did not name. It sits
-- above the role icon because it is the only thing a pet plate can ever show,
-- and below the flag because a flag carrier is a player.
RD.TIER = addon.ICON_TIER
RD.TIER_LABEL = addon.ICON_TIER_LABEL

-- The tier of a boss mechanic. A crowd control aura is always a CC whatever
-- the dataset filed it under, because the client's category is what a player
-- reacts to.
function RD:TierOf(entry)
    if not entry then return nil end
    if entry.cat == "cc" or entry.kind == "cc" then return self.TIER.CC_BOSS end
    if entry.kind == "buff" then return self.TIER.BUFF_BOSS end
    return self.TIER.DEBUFF_BOSS
end

function RD:TierLabel(tier)
    return self.TIER_LABEL[tier] or ("tier " .. tostring(tier))
end

-- DB() is a local declared further down, so this reads the profile directly.
function RD:IsEnabled()
    local db = OPlates and OPlates.db and OPlates.db.profile
    local rd = db and db.raidDungeon
    return not rd or rd.enabled ~= false
end

local function DB()
    local db = OPlates and OPlates.db and OPlates.db.profile
    if not db then return nil end
    local rd = db.raidDungeon
    if type(rd) ~= "table" then
        rd = {}
        db.raidDungeon = rd
    end
    if rd.enabled == nil then rd.enabled = true end
    if type(rd.abilities) ~= "table" then rd.abilities = {} end
    if type(rd.priority) ~= "table" then rd.priority = {} end
    return rd
end
RD.DB = DB

-------------------------------------------------------------------------------
-- Dataset index
-------------------------------------------------------------------------------
RD.byKey, RD.byMap, RD.order, RD.abilityByID = {}, {}, {}, {}

local function indexAbility(inst, boss, raw, pos, count)
    local a = {
        ids = raw[1], name = raw[2], icon = raw[3], dur = raw[4] or 0,
        cat = raw[5] or "debuff", kind = raw[6] or "debuff",
        mech = raw[7] or "", disp = raw[8] or "", school = raw[9] or "",
        desc = raw[10] or "", note = raw[11] or "",
        -- 12 shipped rank, 13 shipped on/off, 14 locked, 15 why, 16 difficulty
        prio = raw[12], on = raw[13], lock = raw[14],
        why = raw[15] or "", diff = raw[16] or "", hint = raw[17] or "",
        boss = boss, instance = inst,
        def = raw[12] or (count - pos + 1) * 10,
    }
    boss.abilities[#boss.abilities + 1] = a
    inst.byID = inst.byID or {}
    for i = 1, #a.ids do inst.byID[a.ids[i]] = a end
    -- every rank, not just the first: /op auras looks a spell up here, and
    -- indexing ids[1] alone made Icy Blast (69238/69628/69232) and Permafrost
    -- (68786/70336/70326) report "row=none" while the plate was drawing them
    for i = 1, #a.ids do RD.abilityByID[a.ids[i]] = a end
    if a.kind == "buff" then inst.hasBuffs = true end
    return a
end

function RD:BuildIndex()
    if self.built then return end
    self.built = true
    local rd = DB()
    local saved = rd and rd.priority
    local function prio(a)
        local v = saved and saved[a.ids[1]]
        if type(v) == "number" then return v end
        return a.def or 0
    end
    for _, inst in ipairs(self.DATA) do
        inst.bosses = inst.bosses or {}
        inst.trash = inst.trash or {}
        inst.byID = {}
        inst.abilityCount = 0
        for gi, group in ipairs({ inst.bosses, inst.trash }) do
            for _, boss in ipairs(group) do
                boss.isTrash = (gi == 2)
                local raw = boss.raw or boss.abilities or {}
                boss.raw = raw
                boss.abilities = {}
                boss.instance = inst
                for pos, entry in ipairs(raw) do
                    indexAbility(inst, boss, entry, pos, #raw)
                end
                -- the saved order wins over the dataset order, so a priority
                -- set in the window is still there after a reload
                table.sort(boss.abilities, function(a, b)
                    return prio(a) > prio(b)
                end)
            end
        end
        for _, boss in ipairs(inst.bosses) do inst.abilityCount = inst.abilityCount + #boss.abilities end
        for _, boss in ipairs(inst.trash) do inst.abilityCount = inst.abilityCount + #boss.abilities end
        self.byKey[inst.key] = inst
        if inst.mapID and inst.mapID > 0 then self.byMap[inst.mapID] = inst end
        self.order[#self.order + 1] = inst
    end
    table.sort(self.order, function(a, b)
        if a.kind ~= b.kind then return a.kind == "raid" end
        return (a.order or 99) < (b.order or 99)
    end)
end

-------------------------------------------------------------------------------
-- Settings
-------------------------------------------------------------------------------
function RD:Setup()
    DB()
end

-- A locked row describes something that can never sit on a player: a boss
-- self-buff, a direct hit, a script helper. It stays in the list (the dataset
-- is meant to be complete) but it cannot be switched on or reordered.
function RD:IsLocked(ability)
    return ability ~= nil and ability.lock == true
end

function RD:IsOn(ability)
    if self:IsLocked(ability) then return false end
    local rd = DB()
    local v = rd and rd.abilities[ability.ids[1]]
    if v ~= nil then return v and true or false end
    -- the dataset carries a tuned default per ability: trivial effects and
    -- boss self-buffs are off, everything that lands on a player is on
    if ability.on ~= nil then return ability.on and true or false end
    return ability.kind ~= "buff"
end

-- ask the overlay to redraw the visible plates now, so a switch takes effect
-- without waiting for the next aura or target event.
function RD:RefreshPlates()
    if addon.RequestRefreshNameplateOverlays then
        addon:RequestRefreshNameplateOverlays()
    elseif addon.RefreshNameplateOverlays then
        addon:RefreshNameplateOverlays()
    end
end

function RD:SetEnabled(on)
    local rd = DB()
    if rd then rd.enabled = on and true or false end
    self:Invalidate()
    self:RefreshPlates()
    -- Size & Position and Names on the Friendly and Enemy pages unlock only
    -- while this switch is on (NameplateOptionLocked), so they must re-evaluate
    -- the moment it changes.
    if OPlates and OPlates.NotifyOptions then OPlates:NotifyOptions() end
end

function RD:SetOn(ability, on)
    if self:IsLocked(ability) then return end
    local rd = DB()
    if not rd then return end
    for i = 1, #ability.ids do
        rd.abilities[ability.ids[i]] = on and true or false
    end
    self:Invalidate()
    self:RefreshPlates()
end



function RD:Priority(ability)
    local rd = DB()
    local v = rd and rd.priority[ability.ids[1]]
    if type(v) == "number" then return v end
    return ability.prio or ability.def or 0
end

function RD:SetPriority(ability, value)
    local rd = DB()
    if not rd then return end
    rd.priority[ability.ids[1]] = value
    self:Invalidate()
    self:RefreshPlates()
end

-------------------------------------------------------------------------------
-- Current instance
-------------------------------------------------------------------------------
-- The display names are shortened so the instance card stays narrow; the
-- client still reports the full zone name, so keep the mapping.
local ZONE_KEY = {
    ["The Battle for Mount Hyjal"] = "HYJAL",
    ["Mount Hyjal"] = "HYJAL",
    ["Ahn'kahet: The Old Kingdom"] = "OK",
    ["Ahn'kahet"] = "OK",
}

function RD:CurrentInstance()
    local rd = DB()
    if not rd or rd.enabled == false then return nil end
    local now = GetTime()
    if self._instAt and now - self._instAt < 1.0 then return self._inst end
    self._instAt, self._inst = now, nil
    local inInstance, kind = IsInInstance()
    if not inInstance then return nil end
    if kind ~= "party" and kind ~= "raid" then return nil end
    local mapID
    if GetInstanceInfo then
        local _, _, _, _, _, _, _, id = GetInstanceInfo()
        mapID = id
    end
    if mapID and self.byMap[mapID] then
        self._inst = self.byMap[mapID]
        return self._inst
    end
    -- a client that does not report the map id: match the zone name instead.
    -- Two instances are listed under a shorter display name than the zone the
    -- client reports, so they need an explicit alias here.
    local zone = GetRealZoneText and GetRealZoneText()
    if zone then
        local alias = ZONE_KEY[zone]
        if alias and self.byKey[alias] then
            self._inst = self.byKey[alias]
            return self._inst
        end
        for _, inst in ipairs(self.DATA) do
            if inst.name == zone then
                self._inst = inst
                return inst
            end
        end
    end
    return nil
end

-------------------------------------------------------------------------------
-- Unit lookup and the aura scan
-------------------------------------------------------------------------------
local unitCache = { at = 0, byGUID = {}, byName = {} }

local function rebuildUnitCache()
    local byGUID, byName, nameGUID = {}, {}, {}
    local function add(u, petToken)
        local g = UnitGUID and UnitGUID(u)
        if g and byGUID[g] then return end        -- "player" and "raid1" are one unit
        if g then byGUID[g] = u end
        -- a pet name is not unique ("Wolf"), so it must never enter the
        -- name map that a GUID-less plate uses to find its player
        local n = not petToken and UnitName and UnitName(u)
        if n then
            -- two different players with one name: refuse the name, never guess
            if nameGUID[n] == nil then
                nameGUID[n] = g or true
                byName[n] = u
            elseif nameGUID[n] ~= g then
                byName[n] = false
            end
        end
    end
    add("player")
    local n = GetNumRaidMembers and GetNumRaidMembers() or 0
    if n > 0 then
        for i = 1, n do add("raid" .. i) end
        -- boss auras on a group member's pet: the pet token is the only unit
        -- whose auras the client will hand over for it
        for i = 1, n do add("raidpet" .. i, true) end
    else
        local p = GetNumPartyMembers and GetNumPartyMembers() or 0
        for i = 1, p do add("party" .. i) end
        for i = 1, p do add("partypet" .. i, true) end
    end
    unitCache.at = GetTime()
    unitCache.byGUID = byGUID
    unitCache.byName = byName
end

function RD:UnitForGUID(guid)
    if not guid then return nil end
    local now = GetTime()
    if unitCache.at == 0 or now - unitCache.at > 1.0 then rebuildUnitCache() end
    local u = unitCache.byGUID[guid]
    if u and UnitExists(u) then return u end
    return nil
end

-- A friendly nameplate does not always have a GUID on a stock client. The
-- plate's name is enough while that name is unique in the group.
function RD:UnitForName(name)
    if not name then return nil end
    local now = GetTime()
    if unitCache.at == 0 or now - unitCache.at > 1.0 then rebuildUnitCache() end
    local u = unitCache.byName[name]
    if u and UnitExists(u) then return u end
    return nil
end

local cache = {}

function RD:Invalidate(guid)
    if guid then
        cache[guid] = nil
    else
        cache = {}
        unitCache.at = 0
        self._instAt = nil
    end
end

-- UnitAura is the only 3.3.5a reader that returns the spell ID (11 values).
-- UnitDebuff/UnitBuff stop at isStealable (9), so a scan built on them would
-- silently never match anything on a real client.
local function readAura(unit, i, wantBuff)
    return UnitAura(unit, i, wantBuff and "HELPFUL" or "HARMFUL")
end

function RD:Scan(unit, inst)
    local best, bestPrio
    -- one settings read for the whole scan: this runs for every visible plate
    local rd = DB()
    local off = rd and rd.abilities
    local savedPrio = rd and rd.priority
    local function enabled(a)
        -- a locked row can never sit on a player: never draw it, whatever the
        -- saved state says
        if a.lock then return false end
        local v = off and off[a.ids[1]]
        if v ~= nil then return v and true or false end
        if a.on ~= nil then return a.on and true or false end
        return a.kind ~= "buff"
    end
    local function prio(a)
        local v = savedPrio and savedPrio[a.ids[1]]
        if type(v) == "number" then return v end
        return a.prio or a.def or 0
    end
    -- both lists are read: an encounter aura can be filed as a buff by the
    -- client even when it is a debuff, and the other way round. The scan is
    -- what decides, not the dataset label.
    for pass = 1, 2 do
        local wantBuff = pass == 2
        for i = 1, 40 do
            local name, _, icon, count, disp, dur, exp, caster, _, _, spellID = readAura(unit, i, wantBuff)
            if not spellID then break end
            local a = inst.byID[spellID]
            if a and enabled(a) then
                local p = prio(a)
                if not best or p > bestPrio then
                    bestPrio = p
                    best = {
                        -- the row's own icon wins over the live one: the rows are
                        -- generated with a repaired 64x64 texture, and a plate
                        -- must look exactly like the row it came from. (The live
                        -- texture for Overlord's Brand is the one 256x256 icon
                        -- in this client and renders corrupted.)
                        ability = a, spellID = spellID, name = name, icon = a.icon or addon.FixIcon(icon),
                        count = count, disp = disp, duration = dur or 0,
                        expires = exp, caster = caster,
                        start = (exp and dur and dur > 0) and (exp - dur) or nil,
                        cat = a.cat, prio = p,
                    }
                end
            end
        end
    end
    if best and best.expires and best.duration and best.duration > 0 then
        -- the application time, not "now": an aura that has been ticking for
        -- five seconds must show five seconds less, not a full bar.
        best.start = best.expires - best.duration
    end
    return best
end

-- The overlay calls this for a plate. A 0.10 s cache keeps a busy raid from
-- rescanning the same unit on every redraw while still following the auras
-- closely enough that the icon swaps the moment the top one ends.
function RD:GetDisplay(guid, unit, name, wantPet)
    local rd = DB()
    local key = guid or (name and ("name:" .. name))
    if not rd or rd.enabled == false then
        -- The gate is the point of the window's switch, so a capture has to be
        -- able to PROVE it fired. This used to return before logging anything,
        -- which left "the icon vanished" indistinguishable from "the aura was
        -- never there". One line per key per change, same throttle as below.
        if addon._debugEnabled and key and self._lastLog[key] ~= "off" then
            self._lastLog[key] = "off"
            addon:DebugLog("RD", "key=%s unit=%s inst=- spell=- cat=- prio=- tier=- why=Show on plates is off",
                tostring(key), tostring(unit or "-"))
        end
        return nil
    end
    local inst = self:CurrentInstance()
    if not inst then return nil end
    local now = GetTime()
    local c = key and cache[key]
    if c and now - c.at < 0.10 then return c.entry end
    -- Prefer the group token. It is the only token whose auras this client
    -- reliably exposes: when a group member is mind-controlled he turns
    -- hostile, his plate hands the overlay a "nameplateN" token, and UnitAura
    -- on that token reads nothing on a stock client. The raid/party token
    -- still reads his real auras, which is what keeps his icons alive.
    local u
    if guid then u = self:UnitForGUID(guid) end
    if (not u or not UnitExists(u)) and unit and UnitExists(unit) then u = unit end
    -- a pet is never matched by name: pet names repeat, and a pet called
    -- "Wolf" must not inherit a player's aura
    -- TODO(KI-2, OPlates_v2.00_KNOWN_ISSUES.md): a pet plate that has lost its
    -- GUID therefore draws no boss aura until it gets one back (3 misses in a
    -- 186 s capture). The planned fix is a SEPARATE unique-pet-name map built
    -- from partypetN/raidpetN/pet - never this player map - refusing any name
    -- two group pets share. Do not simply allow the player lookup here.
    if (not u or not UnitExists(u)) and name and not wantPet then u = self:UnitForName(name) end
    local entry
    if u and UnitExists(u) and (UnitIsPlayer(u) or wantPet) then
        entry = self:Scan(u, inst)
    end
    if key then cache[key] = { at = now, entry = entry } end
    if addon._debugEnabled and key then
        -- one line per change, not per scan: a 25-man raid rescans constantly
        local sig = entry and entry.spellID or "none"
        if self._lastLog[key] ~= sig then
            self._lastLog[key] = sig
            local why = entry and "drawn"
                or (u and (UnitIsPlayer(u) and "no enabled aura matched" or "not a player")
                    or "no group unit token")
            addon:DebugLog("RD", "key=%s unit=%s inst=%s spell=%s cat=%s prio=%s tier=%s why=%s",
                tostring(key), tostring(u or "-"), tostring(inst.key),
                tostring(entry and entry.spellID or "-"),
                tostring(entry and entry.cat or "-"), tostring(entry and entry.prio or "-"),
                tostring(entry and self:TierLabel(self:TierOf(entry)) or "-"), why)
        end
    end
    return entry
end

-------------------------------------------------------------------------------
-- Debug: why an icon did or did not draw
-------------------------------------------------------------------------------
-- One line per change per plate, straight into the single /op debug stream.
-- _lastLog keeps a busy raid from printing the same decision every scan.
RD._lastLog = {}

-- Every aura on the unit, matched against this instance's rows, with the
-- reason each one does or does not count. This is the answer to "why is my
-- icon missing".
function RD:Explain(unit, guid, name, noHeader)
    local out = {}
    local function add(fmt, ...) out[#out + 1] = string.format(fmt, ...) end
    local rd = DB()
    if not noHeader then
        add("Show on plates: %s", (rd and rd.enabled ~= false) and "ON" or "OFF")
    end
    local inst = self:CurrentInstance()
    if not noHeader then
        add("Instance: %s", inst and (inst.name .. " (" .. tostring(inst.key) .. ")") or "not a raid/dungeon")
    end
    if not inst then return out end
    local u = unit
    if (not u or not UnitExists(u)) and guid then u = self:UnitForGUID(guid) end
    if (not u or not UnitExists(u)) and name then u = self:UnitForName(name) end
    add("Unit: %s   guid=%s   name=%s", tostring(u), tostring(guid), tostring(name))
    if not u then
        add("  no group unit token for that player: nothing can be read")
        return out
    end
    add("UnitIsPlayer: %s", tostring(UnitIsPlayer(u)))
    add("")
    add("  spellID  aura                          row                           on    lock  prio  tier")
    local n = 0
    for pass = 1, 2 do
        for i = 1, 40 do
            local aname, _, _, _, _, _, _, _, _, _, spellID = UnitAura(u, i, pass == 2 and "HELPFUL" or "HARMFUL")
            if not spellID then break end
            n = n + 1
            local a = inst.byID[spellID]
            if a then
                add("  %-7d  %-28s  %-28s  %-5s %-5s %-5d %s", spellID,
                    tostring(aname):sub(1, 28), tostring(a.name):sub(1, 28),
                    tostring(self:IsOn(a)), tostring(a.lock or false), self:Priority(a),
                    self:TierLabel(self:TierOf(a)))
            else
                add("  %-7d  %-28s  (no row for this instance)", spellID, tostring(aname):sub(1, 28))
            end
        end
    end
    if n == 0 then add("  (the unit has no auras)") end
    add("")
    local best = self:Scan(u, inst)
    if best then
        add("WINNER: %s  spell=%d  tier=%s  prio=%d", tostring(best.name), best.spellID,
            self:TierLabel(self:TierOf(best)), best.prio)
    else
        add("WINNER: none (no enabled row matched an aura on this unit)")
    end
    return out
end

function RD:TierLines()
    local out = {}
    for i = 1, 15 do out[#out + 1] = string.format("  %2d  %s", i, self.TIER_LABEL[i] or "?") end
    return out
end


-------------------------------------------------------------------------------
-- Rendering helpers used by the overlay
-------------------------------------------------------------------------------
-- There is deliberately no PaintBorder here. A plate ring is the class colour
-- of the unit it belongs to and nothing else; the aura category is already
-- carried by the icon, and a red "boss" ring made the same spell look like two
-- different things depending on which path drew it. COLORS stays: the window
-- uses it for the category legend and the row swatches.
function RD:CategoryLabel(cat) return self.LABEL[cat] or "Debuff" end
function RD:CategoryColor(cat) return self.COLORS[cat] or self.COLORS.debuff end

-------------------------------------------------------------------------------
-- Search: one query, three levels. A hit at a higher level keeps everything
-- below it, so "ulduar" shows the whole instance and "General" shows the one
-- encounter with all of its abilities.
-------------------------------------------------------------------------------
local function contains(text, q)
    return text and text ~= "" and text:lower():find(q, 1, true) ~= nil
end

-- Every word that describes an ability: its name, its mechanic (Fear, Stun,
-- Silence...), its dispel type, its category, the client's own description and
-- the curated note. Built once per ability and cached, so a keystroke costs
-- one find per ability instead of six.
function RD:Haystack(a)
    local h = a.hay
    if not h then
        h = ((a.name or "") .. "\n" .. (a.mech or "") .. "\n" .. (a.disp or "")
            .. "\n" .. (a.desc or "") .. "\n" .. (a.note or "")
            .. "\n" .. self:CategoryLabel(a.cat)):lower()
        a.hay = h
    end
    return h
end

function RD:AbilityMatches(a, q)
    return self:Haystack(a):find(q, 1, true) ~= nil
end

function RD:BossMatches(boss, q)
    if contains(boss.name, q) then return true end
    for _, a in ipairs(boss.abilities) do
        if self:AbilityMatches(a, q) then return true end
    end
    return false
end

function RD:InstanceMatches(inst, q)
    if contains(inst.name, q) then return true end
    for _, group in ipairs({ inst.bosses, inst.trash }) do
        for _, b in ipairs(group) do
            if self:BossMatches(b, q) then return true end
        end
    end
    return false
end

function RD:GroupMatches(inst, group, q)
    if contains(inst.name, q) then return true end
    for _, b in ipairs(inst[group] or {}) do
        if self:BossMatches(b, q) then return true end
    end
    return false
end

-- The abilities to draw for one encounter: everything when the query matched
-- the instance or the encounter itself, only the hits otherwise.
function RD:BossAbilities(boss, q, wholeBoss)
    if q == "" or wholeBoss then return boss.abilities end
    local out = {}
    for _, a in ipairs(boss.abilities) do
        if self:AbilityMatches(a, q) then out[#out + 1] = a end
    end
    return out
end

-- One pass over the dataset per keystroke instead of one per frame.
function RD:MatchSet(q)
    if q == "" then return nil end
    local set = {}
    for _, inst in ipairs(self.order) do
        if self:InstanceMatches(inst, q) then set[inst.key] = true end
    end
    return set
end

RD.TextMatches = contains

-------------------------------------------------------------------------------
-- Keyword colouring for tooltips: every damage school, dispel type and CC word
-- gets its own colour, so a long client description can be read at a glance.
-- Whole words are coloured (the keyword may be a stem: "fear" -> "fearing").
-------------------------------------------------------------------------------
local KEYWORDS = {
    { "shadow", "b48cff" }, { "holy", "ffd966" }, { "nature", "7bd44a" },
    { "fire", "ff7a3c" }, { "flame", "ff7a3c" }, { "frost", "7fd4ff" },
    { "freeze", "9fe4ff" }, { "arcane", "e87bff" }, { "physical", "c9c9c9" },
    { "bleed", "d94a4a" }, { "disease", "a06fd6" }, { "plague", "9ecb5a" },
    { "poison", "6fd44a" }, { "curse", "b06fff" }, { "magic", "6fb8ff" },
    { "enrage", "ff6b3c" },
    { "stun", "ff5a5a" }, { "fear", "ff5a5a" }, { "frighten", "ff5a5a" },
    { "silenc", "ff5a5a" }, { "disarm", "ff5a5a" }, { "root", "ff5a5a" },
    { "immobil", "ff5a5a" }, { "polymorph", "ff5a5a" }, { "sleep", "ff5a5a" },
    { "charm", "ff5a5a" }, { "incapacit", "ff5a5a" }, { "horrif", "ff5a5a" },
    { "banish", "ff5a5a" }, { "taunt", "ff5a5a" },
    { "heal", "4dff6b" }, { "damage", "ff6b5a" }, { "dps", "ff6b5a" },
    { "aoe", "ffaa33" }, { "area", "ffaa33" }, { "speed", "ffd24a" },
    { "slow", "ffd24a" }, { "haste", "ffd24a" }, { "mana", "4aa8ff" },
    { "energy", "ffd24a" }, { "threat", "ffc04a" }, { "stack", "ffd24a" },
    { "absorb", "ffe08a" }, { "shield", "ffe08a" }, { "immune", "c9c9c9" },
}

local function colorForWord(word)
    for i = 1, #KEYWORDS do
        if word:find(KEYWORDS[i][1], 1, true) then return KEYWORDS[i][2] end
    end
end

function RD:Colorize(text)
    if not text or text == "" then return text end
    local lower = text:lower()
    local out, i, n = {}, 1, #text
    while i <= n do
        local s = lower:find("%a", i)
        if not s then
            out[#out + 1] = text:sub(i)
            break
        end
        if s > i then out[#out + 1] = text:sub(i, s - 1) end
        local e = lower:find("%A", s) or (n + 1)
        local word = lower:sub(s, e - 1)
        local color = colorForWord(word)
        if color then
            out[#out + 1] = "|cff" .. color .. text:sub(s, e - 1) .. "|r"
        else
            out[#out + 1] = text:sub(s, e - 1)
        end
        i = e
    end
    return table.concat(out)
end

function RD:Query(text)
    text = (text or ""):lower()
    return (text:gsub("^%s+", ""):gsub("%s+$", ""))
end


-- Move an ability one step up (-1) or down (1) inside its boss list. The
-- priority is stored per spell ID, so it survives a reload and applies to
-- every instance the spell appears in.
function RD:MoveAbility(ability, delta, list)
    if self:IsLocked(ability) then return end
    local boss = ability.boss
    if not boss then return end
    list = list or boss.abilities
    local idx
    for i, a in ipairs(list) do
        if a == ability then idx = i break end
    end
    if not idx then return end
    local other = list[idx + delta]
    if not other then return end
    -- never step into the locked block at the bottom
    if self:IsLocked(other) then return end
    local p1, p2 = self:Priority(ability), self:Priority(other)
    if p1 == p2 then p1, p2 = p1 + 1, p2 - 1 end
    self:SetPriority(ability, p2)
    self:SetPriority(other, p1)
    table.sort(boss.abilities, function(a, b) return self:Priority(a) > self:Priority(b) end)
    local w = self.window
    if w and w:IsShown() and w.RefreshAbilities then w:RefreshAbilities() end
end

-------------------------------------------------------------------------------
-- Lifecycle
-------------------------------------------------------------------------------
local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:RegisterEvent("PLAYER_ENTERING_WORLD")
f:RegisterEvent("ZONE_CHANGED_NEW_AREA")
f:RegisterEvent("PLAYER_REGEN_ENABLED")
f:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        RD:BuildIndex()
        RD:Setup()
        return
    end
    RD:Invalidate()
end)
