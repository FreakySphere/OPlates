local _, addon = ...

-- OFF at every login. Runtime flag only (never saved); /op debug on or
-- Misc > "Enable debug logging" turns it on for this session.
addon._debugEnabled = false
addon._debugSeq = 0
addon._debugSession = addon._debugSession or 0
addon._debugCompact = true

local function Safe(v)
    if v == nil then return "nil" end
    if type(v) == "boolean" then return v and "true" or "false" end
    return tostring(v)
end

-- Optional per-tag filter. nil means "every tag", which is what /op debug
-- turns on; /op debug rd,icon narrows it to those tags.
addon._debugTags = nil

function addon:DebugTagEnabled(tag)
    if not self._debugEnabled then return false end
    local only = self._debugTags
    return not only or only[tag] == true
end

function addon:DebugLog(tag, msg, ...)
    if not self._debugEnabled then return end
    if self._debugTags and not self._debugTags[tag] then return end
    self._debugSeq = (self._debugSeq or 0) + 1
    local ok, text = pcall(string.format, msg or "", ...)
    if not ok then text = tostring(msg) end
    local stamp = GetTime and string.format("%.3f", GetTime()) or "?"
    local line = string.format("[OPDBG #%04d t=%s %s] %s", self._debugSeq, stamp, Safe(tag), text)
    if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
        DEFAULT_CHAT_FRAME:AddMessage(line)
    elseif OPlates and OPlates.Print then
        -- Print is on the AceAddon object, never on this namespace table
        OPlates:Print(line)
    end
end

function addon:DebugReset(reason)
    self._debugSession = (self._debugSession or 0) + 1
    self._debugSeq = 0
    self:DebugLog("SESSION", "reset session=%d reason=%s", self._debugSession, tostring(reason or "manual"))
end

function addon:SetDebug(on, reason)
    on = on and true or false
    if on == (self._debugEnabled == true) then return end
    if on then
        self._debugEnabled = true
        -- a plain "on" means every tag, even after a filtered run
        self._debugTags = nil
        self:DebugReset(reason or "enabled")
        self:DebugLog("CMD", "Detailed OPlates debug logging ENABLED (%s, %s)", tostring(addon.addonTitle), tostring(addon.UIVersionText))
        -- the capture carries the configuration it was taken with
        self:DumpSettings("enabled")
    else
        self:DebugLog("CMD", "Detailed OPlates debug logging DISABLED")
        self._debugEnabled = false
    end
    if OPlates and OPlates.NotifyOptions then OPlates:NotifyOptions() end
    -- the [STATS] ticker only runs while logging is on (it is a hidden frame,
    -- so there is no per-frame cost for a normal player).
    if addon.OnDebugChanged then addon.OnDebugChanged(on) end
end

-- The client reports a blocked protected call as "Interface action failed
-- because of an AddOn." - a chat line that does not say WHICH addon. The event
-- carries the name, so name it in the debug stream instead of guessing. This is
-- a listener only: it never calls into the blocked path and never changes state,
-- and it costs nothing while debug logging is off.
do
    local f = CreateFrame("Frame")
    f:RegisterEvent("ADDON_ACTION_BLOCKED")
    f:RegisterEvent("ADDON_ACTION_FORBIDDEN")
    -- The client prints one "Interface action failed because of an AddOn." per
    -- burst and then stops, but the EVENT fires once per blocked call: one
    -- addon tainting the raid-frame rebuild produced 1,580 of them in five
    -- seconds. A chat line each is a stutter of our own making, and it would
    -- distort the capture it is meant to explain. Count per addon and report at
    -- most once a second; xN is the number of calls since the previous line.
    local count, first, at = {}, {}, {}
    f:SetScript("OnEvent", function(_, event, addonName, funcName)
        if not addon._debugEnabled then return end
        local key = tostring(addonName)
        count[key] = (count[key] or 0) + 1
        if not first[key] then first[key] = tostring(funcName) end
        local now = GetTime()
        if now - (at[key] or -1) < 1 then return end
        addon:DebugLog("TAINT", "%s addon=%s x%d first=%s",
            event == "ADDON_ACTION_FORBIDDEN" and "FORBIDDEN" or "BLOCKED",
            key, count[key], first[key])
        count[key], first[key], at[key] = 0, nil, now
    end)
end


-- Every saved option, once, at the top of a capture.
--
-- "The icon was wrong" cannot be answered after the fact without knowing which
-- toggles were on: display mode, side switch, filters, whitelists, delays and
-- the Raid & Dungeon switch all change what should have been drawn. One line per
-- group, keys sorted, so two captures diff cleanly.
local function FmtSetting(v)
    local t = type(v)
    if t == "boolean" then return v and "true" or "false" end
    if t == "number" then
        if v == math.floor(v) and math.abs(v) < 1e9 then return string.format("%d", v) end
        return string.format("%.2f", v)
    end
    if t == "string" then
        local one = v:gsub("%s+", " ")
        if #one > 60 then one = one:sub(1, 57) .. "..." end
        if one == "" then return '""' end
        return one
    end
    if t == "table" then
        local keys = {}
        for k in pairs(v) do keys[#keys + 1] = tostring(k) end
        table.sort(keys)
        local body = table.concat(keys, ",")
        if #body > 60 then body = body:sub(1, 57) .. "..." end
        return "{" .. #keys .. ":" .. body .. "}"
    end
    return tostring(v)
end

local SETTINGS_GROUPS = { "nameplates", "misc", "minimap", "raidDungeon" }

function addon:DumpSettings(reason)
    if not self._debugEnabled then return end
    local db = OPlates and OPlates.db
    local profile = db and db.profile
    if not profile then return end
    -- create the Raid & Dungeon table if it has not been touched yet, so its
    -- switch and overrides are in the dump
    if addon.RaidDungeon and addon.RaidDungeon.DB then pcall(addon.RaidDungeon.DB) end
    local profName = "?"
    if db.GetCurrentProfile then
        local ok, name = pcall(db.GetCurrentProfile, db)
        if ok and name then profName = tostring(name) end
    end
    -- a tag filter (/op debug rd,icon) must not hide the configuration: the
    -- dump is the context for every other line, so it always prints
    local savedTags = self._debugTags
    self._debugTags = nil
    self:DebugLog("SETTINGS", "begin reason=%s profile=%s", tostring(reason or "dump"), profName)
    for _, group in ipairs(SETTINGS_GROUPS) do
        local t = profile[group]
        if type(t) == "table" then
            local keys = {}
            for k in pairs(t) do
                if type(k) == "string" and k ~= "lastModified" then keys[#keys + 1] = k end
            end
            table.sort(keys)
            local line, n = "", 0
            for _, k in ipairs(keys) do
                local piece = k .. "=" .. FmtSetting(t[k])
                if #line + #piece + 1 > 170 then
                    n = n + 1
                    self:DebugLog("SETTINGS", "%s.%d %s", group, n, line)
                    line = piece
                elseif line == "" then
                    line = piece
                else
                    line = line .. " " .. piece
                end
            end
            if line ~= "" then
                n = n + 1
                self:DebugLog("SETTINGS", "%s.%d %s", group, n, line)
            end
        end
    end
    self:DebugLog("SETTINGS", "end")
    self._debugTags = savedTags
end
