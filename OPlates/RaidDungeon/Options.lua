local _, addon = ...
local RD = addon.RaidDungeon
local T = addon.UITheme

-- Raid & Dungeon window. Three gold-trimmed cards: the instance list (newest
-- first, grouped by expansion), the encounters of the chosen instance (final
-- boss first), and every ability that encounter can put on a player.
local WIN_W, WIN_H = 800, 600
local PAD = 14
local LIST_W, BOSS_W, ABIL_W = 170, 184, 398
local CARD_TOP, CARD_H = -100, 486
local HEAD_H = 34
local INST_ROW_H, BOSS_ROW_H, ABIL_ROW_H = 34, 30, 40

local ART = "Interface\\AddOns\\OPlates\\Art\\"
local CHECK = "Interface\\Buttons\\UI-CheckBox-Check"
local ARROW_UP = "Interface\\ChatFrame\\UI-ChatIcon-ScrollUp-Up"
local ARROW_DOWN = "Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up"
local FLAT = "Interface\\ChatFrame\\ChatFrameBackground"

local win
local C = RD.COLORS

local function color(cat)
    local c = C[cat] or C.debuff
    return c[1], c[2], c[3]
end

local function catText(cat)
    return RD:CategoryLabel(cat)
end

local function roundIcon(parent, size)
    local b = CreateFrame("Button", nil, parent)
    b:SetWidth(size); b:SetHeight(size)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints(b)
    b.ring = T.Ring(b, b.icon, size, T.GOLD, 1)
    return b
end

local function checkbox(parent, size, onToggle)
    local b = CreateFrame("Button", nil, parent)
    b:SetWidth(size); b:SetHeight(size)
    b.box = b:CreateTexture(nil, "BACKGROUND")
    b.box:SetAllPoints(b)
    b.box:SetTexture(FLAT)
    b.box:SetVertexColor(0.06, 0.06, 0.07, 0.95)
    b.border = b:CreateTexture(nil, "BORDER")
    b.border:SetPoint("TOPLEFT", -1, 1)
    b.border:SetPoint("BOTTOMRIGHT", 1, -1)
    b.border:SetTexture(FLAT)
    b.border:SetVertexColor(0.42, 0.35, 0.10, 0.9)
    b.check = b:CreateTexture(nil, "ARTWORK")
    b.check:SetPoint("CENTER")
    b.check:SetWidth(size - 2); b.check:SetHeight(size - 2)
    b.check:SetTexture(CHECK)
    b:SetScript("OnClick", function(self)
        if self.locked then return end
        self.value = not self.value
        self.check:SetShown(self.value)
        if onToggle then onToggle(self.value) end
    end)
    b:SetScript("OnEnter", function(self)
        if self.locked then return end
        self.border:SetVertexColor(1, 0.82, 0, 1)
    end)
    b:SetScript("OnLeave", function(self)
        if self.locked then return end
        self.border:SetVertexColor(0.42, 0.35, 0.10, 0.9)
    end)
    function b:SetValue(v)
        self.value = v and true or false
        self.check:SetShown(self.value)
    end
    function b:SetLocked(on)
        self.locked = on and true or false
        self.box:SetVertexColor(0.04, 0.04, 0.05, on and 0.55 or 0.95)
        self.border:SetVertexColor(on and 0.20 or 0.42, on and 0.18 or 0.35,
            on and 0.12 or 0.10, on and 0.45 or 0.9)
        self.check:SetAlpha(on and 0.25 or 1)
    end
    return b
end

local function smallButton(parent, text, width)
    local b = CreateFrame("Button", nil, parent)
    b:SetWidth(width or 34); b:SetHeight(16)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints(b)
    b.bg:SetTexture(FLAT)
    b.bg:SetVertexColor(0.10, 0.10, 0.11, 0.9)
    b.label = T.Text(b, 9, T.TEXT_DIM)
    b.label:SetPoint("CENTER")
    b.label:SetText(text)
    b:SetScript("OnEnter", function(self)
        self.bg:SetVertexColor(0.30, 0.24, 0.06, 0.95)
        self.label:SetTextColor(T.unpack(T.GOLD))
    end)
    b:SetScript("OnLeave", function(self)
        self.bg:SetVertexColor(0.10, 0.10, 0.11, 0.9)
        self.label:SetTextColor(T.unpack(T.TEXT_DIM))
    end)
    return b
end

-- Rows are rebuilt on every selection. Frames are orphaned so they collect;
-- fonts and textures cannot have a nil parent on this client, so they are only
-- hidden (the few header regions are pooled and never rebuilt anyway).
local function releaseRows(list)
    for _, r in ipairs(list or {}) do
        r:Hide()
        if r.ClearAllPoints then r:ClearAllPoints() end
        local kind = r.GetObjectType and r:GetObjectType()
        if r.SetParent and (kind == "Frame" or kind == "Button" or kind == "ScrollFrame" or kind == "EditBox") then
            r:SetParent(nil)
        end
    end
end

local function cardTitle(card, text, rightText)
    local tick = card:CreateTexture(nil, "ARTWORK")
    tick:SetTexture(T.GOLD[1], T.GOLD[2], T.GOLD[3], 0.9)
    tick:SetWidth(3); tick:SetHeight(12)
    tick:SetPoint("TOPLEFT", card, "TOPLEFT", 8, -11)
    local label = T.Text(card, 9, T.GOLD_DIM, "OUTLINE")
    label:SetPoint("LEFT", tick, "RIGHT", 6, 0)
    label:SetText(text)
    if rightText then
        local count = T.Text(card, 9, T.TEXT_MUTE)
        count:SetPoint("TOPRIGHT", card, "TOPRIGHT", -24, -12)
        count:SetText(rightText)
        return label, count
    end
    return label
end

-- A card with a 34 px header strip and a thin gold divider under it.
local function makeCard(parent, x, w)
    local card = CreateFrame("Frame", nil, parent)
    card:SetPoint("TOPLEFT", parent, "TOPLEFT", x, CARD_TOP)
    card:SetWidth(w); card:SetHeight(CARD_H)
    card:SetBackdrop(T.CARD_BACKDROP)
    card:SetBackdropColor(0.055, 0.055, 0.065, 0.92)
    card:SetBackdropBorderColor(0.42, 0.35, 0.10, 0.9)
    local line = T.Divider(card)
    line:SetPoint("TOPLEFT", card, "TOPLEFT", 8, -HEAD_H)
    line:SetPoint("TOPRIGHT", card, "TOPRIGHT", -8, -HEAD_H)
    return card
end

-- Scroll frame + a slim gold scrollbar of our own: arrows at both ends, a
-- thin track and a small thumb, all inside the card's right gutter. When the
-- list fits, the bar disappears and the rows grow into the freed gutter, so a
-- short list is flush with the card edge instead of leaving a dead strip.
local function makeScroll(card, name, onWidth)
    local scroll = CreateFrame("ScrollFrame", name, card)
    scroll:SetPoint("TOPLEFT", card, "TOPLEFT", 6, -(HEAD_H + 5))
    scroll:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -18, 7)
    local child = CreateFrame("Frame", nil, scroll)
    child:SetWidth(card:GetWidth() - 26)
    child:SetHeight(1)
    scroll:SetScrollChild(child)
    scroll._gutter = 18

    local bar = CreateFrame("Slider", name .. "Bar", card)
    bar:SetOrientation("VERTICAL")
    bar:SetWidth(10)
    bar:SetPoint("TOPRIGHT", card, "TOPRIGHT", -4, -(HEAD_H + 16))
    bar:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -4, 20)
    bar:SetThumbTexture(FLAT)
    local thumb = bar:GetThumbTexture()
    thumb:SetWidth(9); thumb:SetHeight(24)
    thumb:SetVertexColor(1, 0.82, 0, 0.75)
    bar:SetMinMaxValues(0, 0)
    bar:SetValueStep(1)

    local track = card:CreateTexture(nil, "BACKGROUND")
    track:SetTexture(FLAT)
    track:SetVertexColor(1, 0.82, 0, 0.13)
    track:SetWidth(2)
    track:SetPoint("TOP", bar, "TOP", 0, -7)
    track:SetPoint("BOTTOM", bar, "BOTTOM", 0, 7)

    local up = CreateFrame("Button", nil, card)
    up:SetWidth(12); up:SetHeight(10)
    up:SetPoint("BOTTOM", bar, "TOP", 0, 0)
    up:SetNormalTexture(ARROW_UP)
    up:GetNormalTexture():SetVertexColor(1, 0.82, 0, 0.9)

    local down = CreateFrame("Button", nil, card)
    down:SetWidth(12); down:SetHeight(10)
    down:SetPoint("TOP", bar, "BOTTOM", 0, 0)
    down:SetNormalTexture(ARROW_DOWN)
    down:GetNormalTexture():SetVertexColor(1, 0.82, 0, 0.9)

    local function maxScroll()
        return math.max(0, (child:GetHeight() or 0) - (scroll:GetHeight() or 0))
    end
    local function sync()
        local maxV = maxScroll()
        local show = maxV > 1
        bar:SetShown(show); up:SetShown(show); down:SetShown(show); track:SetShown(show)
        local gutter = show and 18 or 5
        if scroll._gutter ~= gutter then
            scroll._gutter = gutter
            scroll:ClearAllPoints()
            scroll:SetPoint("TOPLEFT", card, "TOPLEFT", 6, -(HEAD_H + 5))
            scroll:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -gutter, 7)
            local w = card:GetWidth() - gutter - 8
            child:SetWidth(w)
            if onWidth then onWidth(w) end
            maxV = maxScroll()
        end
        local v = math.min(scroll:GetVerticalScroll() or 0, maxV)
        if v ~= (scroll:GetVerticalScroll() or 0) then scroll:SetVerticalScroll(v) end
        bar._sync = true
        bar:SetMinMaxValues(0, maxV)
        bar:SetValue(v)
        bar._sync = nil
    end
    local function step(delta)
        local maxV = maxScroll()
        local v = (scroll:GetVerticalScroll() or 0) + delta
        if v < 0 then v = 0 elseif v > maxV then v = maxV end
        scroll:SetVerticalScroll(v)
        bar:SetValue(v)
    end
    bar:SetScript("OnValueChanged", function(self, v)
        if self._sync then return end
        scroll:SetVerticalScroll(v)
    end)
    up:SetScript("OnClick", function() step(-48) end)
    down:SetScript("OnClick", function() step(48) end)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(_, delta) step(-delta * 48) end)
    return scroll, child, sync
end

-------------------------------------------------------------------------------
-- Rows
-------------------------------------------------------------------------------
local function abilityTooltip(row)
    local a = row.ability
    if not a then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    local r, g, b = color(a.cat)
    GameTooltip:SetText(a.name, r, g, b)
    -- one line of air between the title and the details
    GameTooltip:AddLine(" ")

    -- header: type, owner, availability, who can remove it
    -- labelled lines instead of one compact string: the category and the
    -- school are often the same word, so each fact gets its own line and the
    -- duplicate is simply not printed.
    local rawCat = catText(a.cat)
    local typeValue = rawCat
    if a.disp and a.disp ~= "" and a.disp:lower() ~= rawCat:lower() then
        typeValue = rawCat .. " (" .. a.disp .. ")"
    end
    local typeLabel = (a.kind == "debuff") and "Debuff type: " or "Type: "
    GameTooltip:AddLine(typeLabel .. RD:Colorize(typeValue), 0.85, 0.85, 0.85)
    if a.dur and a.dur > 0 then
        GameTooltip:AddLine("Duration: " .. a.dur .. " sec", 0.85, 0.85, 0.85)
    end
    if a.school and a.school ~= "" and a.school ~= "Physical"
        and a.school:lower() ~= rawCat:lower() then
        GameTooltip:AddLine("School: " .. a.school, 0.85, 0.85, 0.85)
    end
    local inst = a.instance
    local isTrash = a.boss and a.boss.isTrash
    GameTooltip:AddLine((isTrash and "Mob: " or "Boss: ")
        .. (a.boss and a.boss.name or ""), 1, 0.82, 0)
    if inst and inst.name then
        GameTooltip:AddLine(((inst.kind == "raid") and "Raid: " or "Dungeon: ")
            .. inst.name, 0.85, 0.85, 0.85)
    end
    if a.diff and a.diff ~= "" then
        GameTooltip:AddLine("Available in: " .. a.diff, 0.62, 0.72, 0.85)
    end
    local remove
    if a.kind == "buff" and a.disp == "Magic" then
        remove = "Stealable  ·  Purgeable"
    elseif a.kind == "debuff" and a.disp ~= "" then
        -- the type line already names the dispel school, so do not repeat it
        remove = "Dispellable"
    elseif a.mech == "Enrage" or a.disp == "Enrage" then
        remove = "Sootheable"
    end
    if remove then
        GameTooltip:AddLine(remove, 0.55, 0.85, 0.60)
    end

    -- 1. the client's own spell text
    if a.desc and a.desc ~= "" then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(RD:Colorize(a.desc), 1, 1, 1, true)
    end

    -- 2. our own summary
    if a.note and a.note ~= "" then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(RD:Colorize(a.note), 1, 0.82, 0.35, true)
    end

    -- 3. the hint
    if a.hint and a.hint ~= "" then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("|cff40ff40HINT:|r " .. RD:Colorize(a.hint), 1, 1, 1, true)
    end

    if RD:IsLocked(a) then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Locked - not shown on player plates", 1, 0.55, 0.25)
        if a.why and a.why ~= "" then
            GameTooltip:AddLine(a.why, 0.85, 0.70, 0.55, true)
        end
    end
    GameTooltip:Show()
end

-- dim a row whose ability is switched off
function RD:PaintRow(row, a)
    local on = RD:IsOn(a)
    local r, g, b = color(a.cat)
    if RD:IsLocked(a) then
        -- a locked row is still a real ability: keep the icon, the ring, the
        -- text and the border at full strength. Only the LOCK tag and the dead
        -- checkbox say it cannot be drawn.
        row.icon.icon:SetAlpha(1)
        if row.icon.icon.SetDesaturated then row.icon.icon:SetDesaturated(false) end
        row.icon.ring:SetAlpha(1)
        row.name:SetTextColor(T.unpack(T.TEXT))
        row.sub:SetAlpha(1)
        row:SetBackdropColor(r * 0.10, g * 0.10, b * 0.10, 0.85)
        row:SetBackdropBorderColor(r, g, b, 0.55)
        return
    end
    row.icon.icon:SetAlpha(on and 1 or 0.35)
    if row.icon.icon.SetDesaturated then row.icon.icon:SetDesaturated(not on) end
    row.icon.ring:SetAlpha(on and 1 or 0.30)
    row.name:SetTextColor(T.unpack(on and T.TEXT or T.TEXT_MUTE))
    row.sub:SetAlpha(on and 1 or 0.45)
    row:SetBackdropColor(r * 0.10, g * 0.10, b * 0.10, on and 0.85 or 0.40)
    row:SetBackdropBorderColor(r, g, b, on and 0.55 or 0.18)
end

local function buildAbilityRow(parent, a, index, total, list)
    local row = CreateFrame("Button", nil, parent)
    row:SetWidth(parent:GetWidth())
    row:SetHeight(ABIL_ROW_H)
    row.ability = a
    local r, g, b = color(a.cat)

    row:SetBackdrop(T.FIELD_BACKDROP)
    row:SetBackdropColor(r * 0.10, g * 0.10, b * 0.10, 0.85)
    row:SetBackdropBorderColor(r, g, b, 0.55)
    T.HoverTex(row, T.ACCENT)

    local icon = roundIcon(row, 28)
    icon:SetPoint("LEFT", row, "LEFT", 7, 0)
    icon:EnableMouse(false)
    addon.SetCircularTexture(icon.icon, a.icon)
    icon.ring:SetVertexColor(r, g, b, 1)
    row.icon = icon

    row.name = T.Text(row, 11, T.TEXT)
    row.name:SetPoint("TOPLEFT", row, "TOPLEFT", 43, -5)
    row.name:SetWidth(ABIL_W - 140)
    row.name:SetJustifyH("LEFT")
    row.name:SetText(a.name)

    row.sub = T.Text(row, 9, T.TEXT_DIM)
    row.sub:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -3)
    row.sub:SetWidth(ABIL_W - 140)
    row.sub:SetJustifyH("LEFT")
    -- same de-duplication as the tooltip: category, duration, dispel and
    -- school are often the same word ("Magic · 30s · Magic"), so each fact is
    -- added once and the school is only shown when it is a different word
    local bits, seen = {}, {}
    local function sadd(t)
        local k = tostring(t):lower()
        if k ~= "" and not seen[k] then
            seen[k] = true
            bits[#bits + 1] = t
        end
    end
    local raw = catText(a.cat)
    sadd(raw)
    if a.dur and a.dur > 0 then sadd(a.dur .. "s") end
    if a.disp and a.disp ~= "" and a.disp:lower() ~= raw:lower() then sadd(a.disp) end
    if a.school and a.school ~= "" and a.school ~= "Physical"
        and a.school:lower() ~= raw:lower()
        and a.school:lower() ~= tostring(a.disp or ""):lower() then
        sadd(a.school)
    end
    row.sub:SetText(table.concat(bits, "  ·  "))
    row.sub:SetTextColor(r * 0.80 + 0.20, g * 0.80 + 0.20, b * 0.80 + 0.20)

    row.prio = T.Text(row, 9, T.TEXT_MUTE)
    row.prio:SetPoint("RIGHT", row, "RIGHT", -48, 0)
    row.prio:SetJustifyH("RIGHT")
    if RD:IsLocked(a) then
        row.prio:SetText("LOCK")
        row.prio:SetTextColor(0.72, 0.45, 0.25)
    else
        row.prio:SetText(tostring(RD:Priority(a)))
    end

    local up = CreateFrame("Button", nil, row)
    up:SetWidth(12); up:SetHeight(9)
    up:SetPoint("RIGHT", row, "RIGHT", -28, 7)
    up.tex = up:CreateTexture(nil, "ARTWORK")
    up.tex:SetAllPoints(up)
    up.tex:SetTexture(ARROW_UP)
    up.tex:SetVertexColor(1, 0.82, 0, (index > 1 and not RD:IsLocked(a)) and 0.95 or 0.30)
    up:SetScript("OnClick", function()
        if index > 1 then RD:MoveAbility(a, -1, list) end
    end)
    up:SetScript("OnEnter", function(self)
        if RD:IsLocked(a) then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Higher Priority", 1, 0.82, 0)
        GameTooltip:AddLine("Click: Move up one.", 1, 1, 1)
        GameTooltip:AddLine("Drag the row to move it freely.", 1, 1, 1)
        GameTooltip:Show()
    end)
    up:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local down = CreateFrame("Button", nil, row)
    down:SetWidth(12); down:SetHeight(9)
    down:SetPoint("RIGHT", row, "RIGHT", -28, -7)
    down.tex = down:CreateTexture(nil, "ARTWORK")
    down.tex:SetAllPoints(down)
    down.tex:SetTexture(ARROW_DOWN)
    down.tex:SetVertexColor(1, 0.82, 0, (index < total and not RD:IsLocked(a)) and 0.95 or 0.30)
    down:SetScript("OnClick", function()
        if index < total then RD:MoveAbility(a, 1, list) end
    end)
    down:SetScript("OnEnter", function(self)
        if RD:IsLocked(a) then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Lower Priority", 1, 0.82, 0)
        GameTooltip:AddLine("Click: Move down one.", 1, 1, 1)
        GameTooltip:AddLine("Drag the row to move it freely.", 1, 1, 1)
        GameTooltip:Show()
    end)
    down:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local toggle = checkbox(row, 15, function(v)
        RD:SetOn(a, v)
        RD:PaintRow(row, a)
        if win then win:RefreshAbilities() end
    end)
    toggle:SetPoint("RIGHT", row, "RIGHT", -7, 0)
    toggle:SetValue(RD:IsOn(a))
    if RD:IsLocked(a) then toggle:SetLocked(true) end
    row.toggle = toggle
    row.up, row.down = up, down

    row:SetScript("OnEnter", function(self) abilityTooltip(self) end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row:SetScript("OnClick", function(self)
        -- a drag ends with a click on the same row; that must not toggle it
        if self._dragged then self._dragged = nil return end
        if RD:IsLocked(a) then return end
        local v = not RD:IsOn(a)
        RD:SetOn(a, v)
        self.toggle:SetValue(v)
        RD:PaintRow(self, a)
        if win then win:RefreshAbilities() end
    end)
    if not RD:IsLocked(a) then
        row:RegisterForDrag("LeftButton")
        row:SetScript("OnDragStart", function(self)
            if win and win.StartAbilityDrag then win:StartAbilityDrag(self) end
        end)
    end
    row:SetScript("OnDragStop", function(self)
        if win and win.FinishAbilityDrag then win:FinishAbilityDrag(self) end
    end)

    RD:PaintRow(row, a)
    return row
end

-------------------------------------------------------------------------------
-- Window
-------------------------------------------------------------------------------
local function buildWindow()
    local f = CreateFrame("Frame", "OPlatesRaidDungeonWindow", UIParent)
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    f:SetWidth(WIN_W); f:SetHeight(WIN_H)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetBackdrop(T.WINDOW_BACKDROP)
    f:SetBackdropColor(0, 0, 0, 0.97)
    if UISpecialFrames then tinsert(UISpecialFrames, "OPlatesRaidDungeonWindow") end

    f.kind = "raid"
    f.group = "bosses"

    -- header
    f.logo = f:CreateTexture(nil, "ARTWORK")
    -- 42 px of art inside the 46 px ring: the ring's band starts at ~83% of its
    -- radius, so the icon's edge (and its silver frame) hides under the band
    f.logo:SetWidth(42); f.logo:SetHeight(42)
    f.logo:SetPoint("TOPLEFT", f, "TOPLEFT", 15.65, -11.65)
    T.SetIcon(f.logo, "Interface\\Icons\\INV_Misc_Head_Dragon_01")
    f.logoRing = T.Ring(f, f.logo, 40.7, T.RING.RAID, 1)
    f.title = T.Text(f, 20, T.GOLD, "OUTLINE")
    f.title:SetPoint("TOPLEFT", f.logo, "TOPRIGHT", 7.65, -3.35)
    f.title:SetText("Raid & Dungeon")
    f.subtitle = T.Text(f, 10, T.TEXT_DIM)
    f.subtitle:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 1, -2)
    f.subtitle:SetText("Boss mechanics on the affected player's icon")
    f.status = T.Text(f, 10, T.TEXT_DIM)
    f.status:SetPoint("TOPRIGHT", f, "TOPRIGHT", -42, -18)
    f.status:SetJustifyH("RIGHT")
    f.close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    f.close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -6)
    -- closing this window goes back to the settings window, not to nothing
    f.close:SetScript("OnClick", function()
        f:Hide()
        if addon.UISettings and addon.UISettings.Open then
            addon.UISettings.Open({ "home" })   -- always the Home page
        end
    end)
    local div = T.Divider(f)
    div:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -58)
    div:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, -58)

    -- toolbar
    local function kindTab(label, kind, x)
        local b = CreateFrame("Button", nil, f)
        b:SetWidth(112); b:SetHeight(26)
        b:SetPoint("TOPLEFT", f, "TOPLEFT", x, -64)
        b:SetBackdrop(T.FIELD_BACKDROP)
        b:SetBackdropColor(0.05, 0.05, 0.06, 0.9)
        b:SetBackdropBorderColor(0.30, 0.27, 0.15, 0.8)
        b.label = T.Text(b, 11, T.TEXT_DIM)
        b.label:SetPoint("CENTER", b, "CENTER", 6, 0)
        b.label:SetText(label)
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetWidth(17); b.icon:SetHeight(17)
        b.icon:SetPoint("LEFT", b, "LEFT", 9, 0)
        -- both from the client's own achievement art: the raid meta-achievement
        -- crest and the Utgarde Keep dungeon crest
        T.SetIcon(b.icon, kind == "raid"
            and "Interface\\Icons\\Achievement_Dungeon_GloryoftheRaider"
            or "Interface\\Icons\\Achievement_Dungeon_UtgardeKeep")
        -- the same ring language as the rail: orange for raids, the instance
        -- list's sky blue for dungeons
        b.ring = T.Ring(b, b.icon, 17,
            kind == "raid" and T.RING.RAID or T.RING.SHARE, 1)
        b.kind = kind
        b:SetScript("OnClick", function()
            f.kind = kind
            f.instKey = nil
            f.bossKey = nil
            if f.search and f.search.box then f.search.box:SetText("") end
            f.filter = ""
            f:Refresh()
        end)
        b:SetScript("OnEnter", function(self)
            if f.kind ~= kind then self.label:SetTextColor(T.unpack(T.TEXT)) end
        end)
        b:SetScript("OnLeave", function(self)
            if f.kind ~= kind then self.label:SetTextColor(T.unpack(T.TEXT_DIM)) end
        end)
        return b
    end
    f.tabRaid = kindTab("Raids", "raid", 14)
    f.tabDungeon = kindTab("Dungeons", "dungeon", 132)

    local search = CreateFrame("Frame", nil, f)
    search:SetWidth(176); search:SetHeight(24)
    search:SetPoint("TOPLEFT", f, "TOPLEFT", 258, -65)
    search:SetBackdrop(T.FIELD_BACKDROP)
    search:SetBackdropColor(0.03, 0.03, 0.04, 0.9)
    search:SetBackdropBorderColor(0.30, 0.27, 0.15, 0.8)
    search.icon = search:CreateTexture(nil, "ARTWORK")
    search.icon:SetWidth(11); search.icon:SetHeight(11)
    search.icon:SetPoint("LEFT", search, "LEFT", 7, 0)
    search.icon:SetTexture("Interface\\Common\\UI-Searchbox-Icon")
    search.icon:SetVertexColor(0.6, 0.6, 0.6, 0.8)
    local box = CreateFrame("EditBox", nil, search)
    box:SetPoint("LEFT", search, "LEFT", 23, 0)
    box:SetPoint("RIGHT", search, "RIGHT", -6, 0)
    box:SetHeight(18)
    box:SetAutoFocus(false)
    box:SetFont(T.FONT, 10, "")
    box:SetTextColor(T.unpack(T.TEXT))
    box:SetTextInsets(0, 0, 0, 0)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    local placeholder = T.Text(search, 10, T.TEXT_MUTE)
    placeholder:SetPoint("LEFT", box, "LEFT", 0, 0)
    placeholder:SetText("Search everything")
    box:SetScript("OnEditFocusGained", function() placeholder:Hide() end)
    box:SetScript("OnEditFocusLost", function(self)
        if self:GetText() == "" then placeholder:Show() end
    end)
    box:SetScript("OnTextChanged", function(self)
        local text = self:GetText()
        if text == "" then placeholder:Show() else placeholder:Hide() end
        f.filter = text
        f:Refresh()                  -- one query, all three cards
    end)
    search.box = box
    f.search = search

    f.masterLabel = T.Text(f, 10, T.TEXT)
    f.masterLabel:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, -70)
    f.masterLabel:SetText("Show on plates")
    local master = checkbox(f, 17, function(v)
        RD:SetEnabled(v)
        f:RefreshStatus()
    end)
    master:SetPoint("RIGHT", f.masterLabel, "LEFT", -7, 0)
    f.master = master

    -- "Minimal": the recommended raid/dungeon look. It hides the class, spec
    -- and pet icons on friendly plates so the plates stay readable, while tank
    -- and healer icons, boss mechanics, crowd control and flags keep drawing.
    -- It only ever writes those three toggles, and its own state is read back
    -- from them, so the user can still change any of them in Friendly Plates
    -- and this follows.
    local minimal = smallButton(f, "Minimal", 60)
    minimal:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, -40)
    f.minimal = minimal
    function minimal:Refresh()
        local cfg = OPlates.db.profile.nameplates
        self.on = addon.MinimalIconsOn(cfg)
        self.bg:SetVertexColor(self.on and 0.30 or 0.10, self.on and 0.24 or 0.10,
            self.on and 0.06 or 0.11, 0.95)
        self.label:SetTextColor(T.unpack(self.on and T.GOLD or T.TEXT_DIM))
    end
    minimal:SetScript("OnClick", function(self)
        local cfg = OPlates.db.profile.nameplates
        -- flip the mode: on -> the three come back, off -> all three go off
        addon.SetMinimalIcons(cfg, not self.on)
        cfg.lastModified = GetTime()
        if OPlates.RefreshNameplateOverlays then OPlates:RefreshNameplateOverlays() end
        if OPlates.NotifyOptions then OPlates:NotifyOptions() end
        self:Refresh()
    end)
    minimal:SetScript("OnEnter", function(self)
        self.bg:SetVertexColor(0.34, 0.27, 0.07, 0.98)
        self.label:SetTextColor(T.unpack(T.GOLD))
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Minimal", 1, 0.82, 0)
        GameTooltip:AddLine("Hides the class, spec and pet icons on friendly plates so a raid or dungeon stays readable.", 1, 1, 1, true)
        GameTooltip:AddLine("Tank and healer icons, boss mechanics, crowd control and flags still show.", 1, 1, 1, true)
        GameTooltip:AddLine("Turn any of the three back on in Friendly Plates to switch this off.", 0.70, 0.70, 0.70, true)
        GameTooltip:Show()
    end)
    minimal:SetScript("OnLeave", function(self)
        self:Refresh()
        GameTooltip:Hide()
    end)
    minimal:Refresh()

    -- three cards
    local card1 = makeCard(f, PAD, LIST_W)
    local card2 = makeCard(f, PAD + LIST_W + 10, BOSS_W)
    local card3 = makeCard(f, PAD + LIST_W + BOSS_W + 20, ABIL_W)

    f.instLabel, f.instCount = cardTitle(card1, "INSTANCES", "")
    local tick2 = card2:CreateTexture(nil, "ARTWORK")
    tick2:SetTexture(T.GOLD[1], T.GOLD[2], T.GOLD[3], 0.9)
    tick2:SetWidth(3); tick2:SetHeight(12)
    tick2:SetPoint("TOPLEFT", card2, "TOPLEFT", 5, -11)

    -- card 2: the two group tabs live in its header
    local function groupTab(text, key, x, w)
        local b = CreateFrame("Button", nil, card2)
        b:SetWidth(w); b:SetHeight(20)
        b:SetPoint("TOPLEFT", card2, "TOPLEFT", x, -7)
        b.label = T.Text(b, 10, T.TEXT_DIM)
        b.label:SetPoint("CENTER")
        b.label:SetText(text)
        b.underline = b:CreateTexture(nil, "ARTWORK")
        b.underline:SetHeight(2)
        b.underline:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 2, 0)
        b.underline:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -2, 0)
        b.underline:SetTexture(T.GOLD[1], T.GOLD[2], T.GOLD[3], 0.9)
        b.underline:Hide()
        b.key = key
        b:SetScript("OnClick", function()
            f.group = key
            f.bossKey = nil
            f:Refresh()
        end)
        return b
    end
    f.tabBosses = groupTab("Bosses", "bosses", 12, 56)
    f.tabTrash = groupTab("Mobs & Trash", "trash", BOSS_W - 100, 86)

    -- card 3: boss name + counts, All / None
    local tick3 = card3:CreateTexture(nil, "ARTWORK")
    tick3:SetTexture(T.GOLD[1], T.GOLD[2], T.GOLD[3], 0.9)
    tick3:SetWidth(3); tick3:SetHeight(22)
    tick3:SetPoint("TOPLEFT", card3, "TOPLEFT", 8, -6)
    f.abilTitle = T.Text(card3, 12, T.GOLD, "OUTLINE")
    f.abilTitle:SetPoint("TOPLEFT", card3, "TOPLEFT", 16, -4)
    f.abilSub = T.Text(card3, 9, T.TEXT_DIM)
    f.abilSub:SetPoint("TOPLEFT", f.abilTitle, "BOTTOMLEFT", 0, -2)
    f.abilSub:SetWidth(ABIL_W - 150)
    f.abilSub:SetJustifyH("LEFT")
    -- the header reads "Default | None | All"
    f.allDefault = smallButton(card3, "Default", 44)
    f.allDefault:SetPoint("TOPRIGHT", card3, "TOPRIGHT", -88, -9)
    f.allDefault:SetScript("OnClick", function() f:ResetAbilities() end)
    f.allDefault:SetScript("OnEnter", function(self)
        self.bg:SetVertexColor(0.30, 0.24, 0.06, 0.95)
        self.label:SetTextColor(T.unpack(T.GOLD))
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Reset to default", 1, 0.82, 0)
        GameTooltip:AddLine("Puts this encounter's abilities back to their shipped order and on/off state.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    f.allDefault:SetScript("OnLeave", function(self)
        self.bg:SetVertexColor(0.10, 0.10, 0.11, 0.9)
        self.label:SetTextColor(T.unpack(T.TEXT_DIM))
        GameTooltip:Hide()
    end)
    f.allOff = smallButton(card3, "None", 34)
    f.allOff:SetPoint("TOPRIGHT", card3, "TOPRIGHT", -46, -9)
    f.allOff:SetScript("OnClick", function() f:SetAllAbilities(false) end)
    f.allOn = smallButton(card3, "All", 30)
    f.allOn:SetPoint("TOPRIGHT", card3, "TOPRIGHT", -8, -9)
    f.allOn:SetScript("OnClick", function() f:SetAllAbilities(true) end)

    -- rows are rebuilt on every refresh, so the resize callback must read the
    -- live list instead of capturing the table
    local function fitRows(w, rows)
        for _, r in ipairs(rows or {}) do r:SetWidth(w) end
    end
    f.instScroll, f.instChild, f.instSync = makeScroll(card1, "OPlatesRDInstancesScroll",
        function(w) fitRows(w, f.instRows) end)
    f.bossScroll, f.bossChild, f.bossSync = makeScroll(card2, "OPlatesRDBossesScroll",
        function(w)
            -- the scrollbar appearing narrows the row by 13 px: the name box
            -- and the font have to be recomputed, not just the row width
            fitRows(w, f.bossRows)
            if f.FitBossRows then f:FitBossRows() end
        end)
    f.abilScroll, f.abilChild, f.abilSync = makeScroll(card3, "OPlatesRDAbilitiesScroll",
        function(w) fitRows(w, f.abilRows) end)

    -- pooled expansion headers and empty states (fonts cannot be orphaned)
    f.instHeaders = {}
    local function headerFor(exp)
        local h = f.instHeaders[exp]
        if not h then
            h = { text = T.Text(f.instChild, 8, T.GOLD_DIM, "OUTLINE"), line = T.Divider(f.instChild) }
            h.line:SetPoint("LEFT", h.text, "RIGHT", 5, 0)
            h.line:SetPoint("RIGHT", f.instChild, "RIGHT", -2, 0)
            f.instHeaders[exp] = h
        end
        return h
    end

    f:SetScript("OnHide", function() GameTooltip:Hide() end)
    -- the scroll frames only know their real height once the window is laid
    -- out, so re-check the scrollbars on the first frames after a show
    f:SetScript("OnShow", function(self)
        self._syncPending = 2
        if self._syncTicker then return end
        self._syncTicker = true
        self:SetScript("OnUpdate", function(self2, elapsed)
            self2._syncAcc = (self2._syncAcc or 0) + elapsed
            if self2._syncAcc < 0.05 then return end
            self2._syncAcc = 0
            self2._syncPending = (self2._syncPending or 1) - 1
            if self2.instSync then self2.instSync() end
            if self2.bossSync then self2.bossSync() end
            if self2.abilSync then self2.abilSync() end
            if self2._syncPending <= 0 then
                self2:SetScript("OnUpdate", nil)
                self2._syncTicker = nil
            end
        end)
    end)

    -- Drag an ability row up or down to set its priority. The rows swap
    -- places live under the cursor; the priorities are written once, on drop,
    -- so a drag is a single change instead of one per crossed row.
    local DRAG_STEP = ABIL_ROW_H + 3
    local SLIDE_TIME = 0.14          -- seconds for a row to slide one slot

    -- y is the slot offset; a lifted row (being dragged) is drawn a couple of
    -- pixels higher and taller so it grows evenly around its centre
    local function anchorRow(row, y)
        row._y = y
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", f.abilChild, "TOPLEFT", 0, -(y - (row._lift or 0)))
    end

    local function updateSlides(_, elapsed)
        local moving = false
        for _, r in ipairs(f.abilRows or {}) do
            local target = r._targetY
            if target then
                moving = true
                r._slideT = (r._slideT or 0) + elapsed
                local p = r._slideT / SLIDE_TIME
                if p >= 1 then
                    r._targetY = nil
                    anchorRow(r, target)
                else
                    local eased = 1 - (1 - p) * (1 - p)   -- ease out
                    anchorRow(r, r._slideFrom + (target - r._slideFrom) * eased)
                end
            end
        end
        if not moving then f.abilChild:SetScript("OnUpdate", nil) end
    end

    local function slideRow(row, y, instant)
        if instant or not row._y then
            row._targetY = nil
            anchorRow(row, y)
            return
        end
        if (row._targetY or row._y) == y then return end
        row._slideFrom = row._y
        row._slideT = 0
        row._targetY = y
        f.abilChild:SetScript("OnUpdate", updateSlides)
    end

    function f:SwapAbilityRows(i, j)
        local a, b = self.abilRows[i], self.abilRows[j]
        if not a or not b then return end
        -- locked rows live in their own block at the bottom: nothing may be
        -- swapped into it or out of it
        if RD:IsLocked(a.ability) or RD:IsLocked(b.ability) then return end
        self.abilRows[i], self.abilRows[j] = b, a
        -- the row in the hand follows the cursor exactly; the one it pushes
        -- aside glides into the freed slot
        slideRow(a, (j - 1) * DRAG_STEP, a._dragged)
        slideRow(b, (i - 1) * DRAG_STEP, b._dragged)
    end

    function f:StartAbilityDrag(row)
        local idx
        for i, r in ipairs(self.abilRows or {}) do
            if r == row then idx = i break end
        end
        if not idx or #self.abilRows < 2 then return end
        local unlocked = 0
        for _, r in ipairs(self.abilRows) do
            if not RD:IsLocked(r.ability) then unlocked = unlocked + 1 end
        end
        if unlocked < 2 then return end
        self._dragLimit = unlocked
        row._dragged = true
        -- picked up: a touch taller, glassy-lighter, full-strength border
        row._lift = 2
        row:SetHeight(ABIL_ROW_H + 4)
        anchorRow(row, row._y)
        row:SetAlpha(0.97)
        local cr, cg, cb = color(row.ability.cat)
        row:SetBackdropColor(cr * 0.22, cg * 0.22, cb * 0.22, 0.95)
        row:SetBackdropBorderColor(cr, cg, cb, 1)
        if row.GetFrameLevel and row.SetFrameLevel then
            row:SetFrameLevel((row:GetFrameLevel() or 1) + 30)
        end
        GameTooltip:Hide()
        local values = {}
        for _, r in ipairs(self.abilRows) do values[#values + 1] = RD:Priority(r.ability) end
        table.sort(values, function(x, y) return x > y end)
        self._dragValues = values
        row:SetScript("OnUpdate", function()
            local _, cy = GetCursorPosition()
            local scale = row:GetEffectiveScale() or 1
            if scale > 0 then cy = cy / scale end
            local top = self.abilChild:GetTop()
            if not top then return end
            local want = math.floor((top - cy) / DRAG_STEP) + 1
            local limit = self._dragLimit or #self.abilRows
            if want < 1 then want = 1 elseif want > limit then want = limit end
            local cur
            for i, r in ipairs(self.abilRows) do
                if r == row then cur = i break end
            end
            if not cur or cur == want then return end
            while cur < want do self:SwapAbilityRows(cur, cur + 1); cur = cur + 1 end
            while cur > want do self:SwapAbilityRows(cur, cur - 1); cur = cur - 1 end
        end)
    end

    function f:FinishAbilityDrag(row)
        row:SetScript("OnUpdate", nil)
        row:SetAlpha(1)
        row._lift = nil
        row:SetHeight(ABIL_ROW_H)
        row._targetY = nil
        local values = self._dragValues
        self._dragValues = nil
        if values then
            local rd = RD:DB()
            if rd then
                for i, r in ipairs(self.abilRows or {}) do
                    local a = r.ability
                    if a and values[i] then rd.priority[a.ids[1]] = values[i] end
                end
                -- the list is drawn from boss.abilities, so sort that too
                local inst = self.instKey and RD.byKey[self.instKey]
                if inst then
                    for _, b in ipairs(inst[self.group] or {}) do
                        if b.key == self.bossKey then
                            table.sort(b.abilities, function(x, y)
                                return RD:Priority(x) > RD:Priority(y)
                            end)
                            break
                        end
                    end
                end
                RD:Invalidate()
                RD:RefreshPlates()
            end
        end
        self:RefreshAbilities()
    end

    f.RefreshInstances = function(self)
        local child = self.instChild
        releaseRows(self.instRows)
        self.instRows = {}
        for _, h in pairs(self.instHeaders) do
            h.text:Hide()
            h.line:Hide()
        end
        if self.instEmpty then self.instEmpty:Hide() end

        local y, lastExp, shown = 0, nil, 0
        local q = RD:Query(self.filter)
        local match = (q ~= "") and (self._match or RD:MatchSet(q)) or nil
        self._match = match
        for _, inst in ipairs(RD.order) do
            if inst.kind == self.kind then
                local show = (q == "") or (match and match[inst.key] == true)
                if show then
                    if inst.exp ~= lastExp then
                        lastExp = inst.exp
                        local h = headerFor(inst.exp)
                        h.text:ClearAllPoints()
                        h.text:SetPoint("TOPLEFT", child, "TOPLEFT", 2, -y - 3)
                        h.text:SetText(inst.exp == "WOTLK" and "WRATH OF THE LICH KING"
                            or inst.exp == "TBC" and "THE BURNING CRUSADE" or "CLASSIC")
                        h.text:Show()
                        h.line:Show()
                        y = y + 17
                    end
                    local row = CreateFrame("Button", nil, child)
                    row:SetWidth(child:GetWidth())
                    row:SetHeight(INST_ROW_H)
                    row:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)
                    row:SetBackdrop(T.FIELD_BACKDROP)
                    row:SetBackdropColor(0.30, 0.50, 1.00, 0)
                    row:SetBackdropBorderColor(0.30, 0.50, 1.00, 0)
                    row.bar = row:CreateTexture(nil, "ARTWORK")
                    row.bar:SetWidth(2)
                    row.bar:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -4)
                    row.bar:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 4)
                    row.bar:SetTexture(FLAT)
                    local br, bgc, bb = T.unpack(inst.kind == "raid" and T.RING.RAID or T.RING.SHARE)
                    row.bar:SetVertexColor(br, bgc, bb, 0.9)
                    T.HoverTex(row, T.ACCENT)
                    row.name = T.Text(row, 11, T.TEXT)
                    row.name:SetPoint("TOPLEFT", row, "TOPLEFT", 10, -4)
                    row.name:SetWidth(LIST_W - 28)
                    row.name:SetJustifyH("LEFT")
                    row.name:SetText(inst.name)
                    row.sub = T.Text(row, 8, T.TEXT_DIM)
                    row.sub:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -2)
                    row.sub:SetText(#inst.bosses .. " bosses  ·  " .. inst.abilityCount .. " abilities")
                    row.inst = inst
                    row:SetScript("OnClick", function()
                        self.instKey = inst.key
                        self.bossKey = nil
                        self:Refresh()
                    end)
                    self.instRows[#self.instRows + 1] = row
                    y = y + INST_ROW_H
                    shown = shown + 1
                end
            end
        end
        if shown == 0 then
            local e = self.instEmpty
            if not e then
                e = T.Text(child, 10, T.TEXT_MUTE)
                e:SetPoint("TOPLEFT", child, "TOPLEFT", 4, -6)
                self.instEmpty = e
            end
            e:SetText("Nothing matches that search.")
            e:Show()
            y = 30
        end
        self.instCount:SetText(tostring(shown))
        child:SetHeight(math.max(y, 1))
        self.instSync()
    end

    -- Fit every name in the middle list against the same width.
    --
    -- This used to be done inline while the row was built, from
    -- row:GetWidth() - which is the width the row had *before* the scrollbar
    -- appeared. The gutter flip then narrowed the row by 13 px while the name
    -- box and font kept their old values, so the count slid left into the text
    -- ("Shadowmoon Technician 1/3") until the next rebuild re-measured it. The
    -- two passes disagreed, which is also why "Shadowmoon Summoner" (19 chars)
    -- could come out a step smaller than "Shadowmoon Warlock" (18).
    --
    -- One pass over the list, one width for every row, and it runs again when
    -- the gutter changes.
    f.FitBossRows = function(self)
        local rows = self.bossRows or {}
        if #rows == 0 then return end
        local rowW = self.bossChild and self.bossChild:GetWidth() or 0
        if not rowW or rowW < 60 then rowW = BOSS_W - 26 end

        for _, r in ipairs(rows) do
            local cw = r.count.GetStringWidth and r.count:GetStringWidth() or 0
            if not cw or cw <= 0 then
                -- metrics not ready: a 9 px digit is about 6 px wide
                cw = #(r.count:GetText() or "") * 6
            end
            -- 7 px left inset, the count's 6 px right inset, and 5 px of air
            -- between the last letter and the number
            local avail = rowW - 7 - cw - 11
            if avail < 40 then avail = 40 end
            r.name:SetWidth(avail)

            local size = 10
            r.name:SetFont(T.FONT, size, "")
            local w = r.name.GetStringWidth and r.name:GetStringWidth() or 0
            if not w or w <= 0 then w = #(r.name:GetText() or "") * 5.4 end
            while size > 7 and w > avail do
                size = size - 1
                r.name:SetFont(T.FONT, size, "")
                w = r.name:GetStringWidth() or 0
            end
            if w > avail + 0.5 then
                -- last resort, and only ever below 7 px: trim the tail
                local text = r.name:GetText() or ""
                while #text > 6 and w > avail do
                    text = text:sub(1, #text - 1)
                    r.name:SetText(text .. "...")
                    w = r.name:GetStringWidth() or 0
                end
            end
        end
    end

    f.RefreshBosses = function(self)
        local child = self.bossChild
        releaseRows(self.bossRows)
        self.bossRows = {}
        if self.bossEmpty then self.bossEmpty:Hide() end
        local inst = self.instKey and RD.byKey[self.instKey]
        if not inst then
            child:SetHeight(1)
            self.bossSync()
            return
        end
        local q = self._q or ""
        local whole = q ~= "" and RD.TextMatches(inst.name, q)
        local group = {}
        for _, b in ipairs(inst[self.group] or {}) do
            if q == "" or whole or RD:BossMatches(b, q) then group[#group + 1] = b end
        end
        local y = 0
        for _, boss in ipairs(group) do
            local row = CreateFrame("Button", nil, child)
            row:SetWidth(child:GetWidth())
            row:SetHeight(BOSS_ROW_H)
            row:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)
            row:SetBackdrop(T.FIELD_BACKDROP)
            row:SetBackdropColor(0.30, 0.50, 1.00, 0)
            row:SetBackdropBorderColor(0.30, 0.50, 1.00, 0)
            T.HoverTex(row, T.ACCENT)
            row.name = T.Text(row, 10, T.TEXT)
            -- both the name and the count are centred on the row, so the
            -- number always sits on the same line as the name
            row.name:SetPoint("LEFT", row, "LEFT", 7, 0)
            row.name:SetJustifyH("LEFT")
            row.name:SetWordWrap(false)
            row.name:SetNonSpaceWrap(false)
            row.name:SetText(boss.name)
            row.count = T.Text(row, 9, T.TEXT_MUTE)
            row.count:SetPoint("RIGHT", row, "RIGHT", -6, 0)
            -- shown/total, not the bare total: "3/8" says at a glance how much
            -- of this encounter is on the plates. Under a search it reads
            -- hits/total instead, which is what the filtered list means.
            local total = #boss.abilities
            local num
            if q ~= "" then
                num = #RD:BossAbilities(boss, q, whole or RD.TextMatches(boss.name, q))
            else
                num = 0
                for _, a in ipairs(boss.abilities) do
                    if RD:IsOn(a) then num = num + 1 end
                end
            end
            row.count:SetText(num .. "/" .. total)
            row.boss = boss
            row:SetScript("OnClick", function()
                self.bossKey = boss.key
                self:Refresh()
            end)
            self.bossRows[#self.bossRows + 1] = row
            y = y + BOSS_ROW_H
        end
        if #self.bossRows > 0 then self:FitBossRows() end
        if #group == 0 then
            local e = self.bossEmpty
            if not e then
                e = T.Text(child, 9, T.TEXT_MUTE)
                e:SetPoint("TOPLEFT", child, "TOPLEFT", 4, -6)
                e:SetWidth(BOSS_W - 30)
                e:SetJustifyH("LEFT")
                self.bossEmpty = e
            end
            if q ~= "" then
                e:SetText("No encounter matches that search.")
            else
                e:SetText(self.group == "trash"
                    and "No tracked trash abilities for this instance yet."
                    or "No encounters recorded for this instance yet.")
            end
            e:Show()
            y = 40
        end
        child:SetHeight(math.max(y, 1))
        self.bossSync()
    end

    f.RefreshAbilities = function(self)
        local child = self.abilChild
        releaseRows(self.abilRows)
        self.abilRows = {}
        if self.abilEmpty then self.abilEmpty:Hide() end
        local inst = self.instKey and RD.byKey[self.instKey]
        local boss
        if inst then
            for _, b in ipairs(inst[self.group] or {}) do
                if b.key == self.bossKey then boss = b break end
            end
        end
        local q = self._q or ""
        if not boss then
            self.abilTitle:SetText("")
            if q ~= "" then
                self.abilSub:SetText("Nothing matches that search.")
            else
                self.abilSub:SetText(inst and "Pick an encounter on the left."
                    or "Pick an instance on the left.")
            end
            child:SetHeight(1)
            self.abilSync()
            return
        end
        -- a hit on the instance or the encounter keeps the whole kit; a hit on
        -- an ability narrows the list to the matches
        local whole = q ~= "" and (RD.TextMatches(inst.name, q)
            or RD.TextMatches(boss.name, q))
        local list = RD:BossAbilities(boss, q, whole)
        self.abilTitle:SetText(boss.name)
        if q ~= "" then
            self.abilSub:SetText(string.format("%d of %d abilities  ·  %s",
                #list, #boss.abilities, inst.name))
        else
            local on, locked = 0, 0
            for _, a in ipairs(boss.abilities) do
                if RD:IsLocked(a) then locked = locked + 1
                elseif RD:IsOn(a) then on = on + 1 end
            end
            if locked > 0 then
                -- the instance is already selected on the left, so the locked
                -- count is the more useful third number here
                self.abilSub:SetText(string.format("%d abilities  ·  %d shown  ·  %d locked",
                    #boss.abilities, on, locked))
            else
                self.abilSub:SetText(string.format("%d abilities  ·  %d shown  ·  %s",
                    #boss.abilities, on, inst.name))
            end
        end
        if #list == 0 then
            local e = self.abilEmpty
            if not e then
                e = T.Text(child, 10, T.TEXT_MUTE)
                e:SetPoint("TOPLEFT", child, "TOPLEFT", 4, -8)
                e:SetWidth(ABIL_W - 30)
                e:SetJustifyH("LEFT")
                self.abilEmpty = e
            end
            e:SetText(#boss.abilities == 0
                and "No aura is tracked for this encounter yet. Nothing will be drawn for it."
                or "No ability matches that search.")
            e:Show()
            child:SetHeight(40)
            self.abilSync()
            return
        end
        local y = 0
        for i, a in ipairs(list) do
            local row = buildAbilityRow(child, a, i, #list, list)
            anchorRow(row, y)
            self.abilRows[#self.abilRows + 1] = row
            y = y + ABIL_ROW_H + 3
        end
        child:SetHeight(math.max(y, 1))
        self.abilSync()
    end

    f.RefreshTabs = function(self)
        for _, t in ipairs({ self.tabRaid, self.tabDungeon }) do
            local on = t.kind == self.kind
            t:SetBackdropBorderColor(on and 1 or 0.30, on and 0.82 or 0.27, on and 0 or 0.15, 0.9)
            t:SetBackdropColor(on and 0.14 or 0.05, on and 0.11 or 0.05, on and 0.02 or 0.06, 0.95)
            t.label:SetTextColor(T.unpack(on and T.GOLD or T.TEXT_DIM))
            t.icon:SetAlpha(on and 1 or 0.55)
        end
        for _, t in ipairs({ self.tabBosses, self.tabTrash }) do
            local on = t.key == self.group
            t.label:SetTextColor(T.unpack(on and T.GOLD or T.TEXT_DIM))
            if on then t.underline:Show() else t.underline:Hide() end
        end
    end

    f.RefreshSelection = function(self)
        for _, row in ipairs(self.instRows or {}) do
            if row.inst then
                local on = row.inst.key == self.instKey
                row:SetBackdropColor(0.30, 0.50, 1.00, on and 0.13 or 0)
                row:SetBackdropBorderColor(0.30, 0.50, 1.00, on and 0.45 or 0)
                row.name:SetTextColor(T.unpack(on and T.GOLD or T.TEXT))
            end
        end
        for _, row in ipairs(self.bossRows or {}) do
            if row.boss then
                local on = row.boss.key == self.bossKey
                row:SetBackdropColor(0.30, 0.50, 1.00, on and 0.13 or 0)
                row:SetBackdropBorderColor(0.30, 0.50, 1.00, on and 0.45 or 0)
                row.name:SetTextColor(T.unpack(on and T.GOLD or T.TEXT))
            end
        end
    end

    f.RefreshStatus = function(self)
        -- the Minimal shortcut's state is derived from the three friendly
        -- toggles, so it re-reads them whenever this window refreshes
        if self.minimal then self.minimal:Refresh() end
        local db = RD:DB()
        self.master:SetValue(db and db.enabled ~= false)
        local inst = RD:CurrentInstance()
        if not (db and db.enabled ~= false) then
            self.status:SetText("|cffff5757Off|r")
        elseif inst then
            self.status:SetText("|cff4dff6bActive|r in " .. inst.name)
        else
            self.status:SetText("|cff9a9a9aWaiting for a raid or dungeon|r")
        end
    end

    function f:CurrentBoss()
        local inst = self.instKey and RD.byKey[self.instKey]
        if not inst then return nil end
        for _, b in ipairs(inst[self.group] or {}) do
            if b.key == self.bossKey then return b end
        end
    end

    -- Put this encounter back to the dataset: no saved on/off, no saved
    -- priority, and the original order. Only this encounter's spells are
    -- touched; other lists that share a spell keep their own saved value.
    f.ResetAbilities = function(self)
        local boss = self:CurrentBoss()
        if not boss then return end
        local rd = RD:DB()
        if rd then
            for _, a in ipairs(boss.abilities) do
                for _, id in ipairs(a.ids) do
                    rd.abilities[id] = nil
                    rd.priority[id] = nil
                end
            end
        end
        table.sort(boss.abilities, function(a, b) return RD:Priority(a) > RD:Priority(b) end)
        RD:Invalidate()
        RD:RefreshPlates()
        self:RefreshAbilities()
    end

    f.SetAllAbilities = function(self, on)
        local inst = self.instKey and RD.byKey[self.instKey]
        local boss
        if inst then
            for _, b in ipairs(inst[self.group] or {}) do
                if b.key == self.bossKey then boss = b break end
            end
        end
        if not boss then return end
        local q = self._q or ""
        local whole = q ~= "" and (RD.TextMatches(inst.name, q)
            or RD.TextMatches(boss.name, q))
        for _, a in ipairs(RD:BossAbilities(boss, q, whole)) do
            if not RD:IsLocked(a) then RD:SetOn(a, on) end
        end
        self:RefreshAbilities()
    end

    f.Refresh = function(self)
        self:RefreshStatus()
        local q = RD:Query(self.filter)
        -- the tabs only follow a *new* query: once the user clicks a tab during
        -- a search, that choice sticks
        local queryChanged = (self._lastQuery ~= q)
        self._lastQuery = q
        self._q = q
        local match = RD:MatchSet(q)
        self._match = match

        -- the search follows its results: when this tab has nothing and the
        -- other one does, switch tabs instead of showing an empty list
        if q ~= "" and queryChanged then
            local function anyOf(kind)
                for _, i in ipairs(RD.order) do
                    if i.kind == kind and match[i.key] then return true end
                end
            end
            if not anyOf(self.kind) then
                local other = self.kind == "raid" and "dungeon" or "raid"
                if anyOf(other) then
                    self.kind = other
                    self.instKey, self.bossKey = nil, nil
                end
            end
        end

        self:RefreshInstances()

        local inst = self.instKey and RD.byKey[self.instKey]
        if q ~= "" and inst and not (match and match[inst.key]) then
            inst, self.instKey = nil, nil
        end
        if not inst then
            for _, i in ipairs(RD.order) do
                if i.kind == self.kind and (q == "" or (match and match[i.key])) then
                    self.instKey = i.key
                    inst = i
                    break
                end
            end
        end

        if inst then
            -- and the same between Bosses and Mobs & Trash
            if q ~= "" and queryChanged and not RD:GroupMatches(inst, self.group, q) then
                local other = self.group == "bosses" and "trash" or "bosses"
                if RD:GroupMatches(inst, other, q) then
                    self.group = other
                    self.bossKey = nil
                end
            end
            local whole = RD.TextMatches(inst.name, q)
            local list = {}
            for _, b in ipairs(inst[self.group] or {}) do
                if q == "" or whole or RD:BossMatches(b, q) then
                    list[#list + 1] = b
                end
            end
            local found = false
            for _, b in ipairs(list) do
                if b.key == self.bossKey then found = true break end
            end
            if not found then
                -- final-boss-first order, but open on the first encounter that
                -- has something to show for this query
                local pick
                for _, b in ipairs(list) do
                    if #RD:BossAbilities(b, q, whole or RD.TextMatches(b.name, q)) > 0 then
                        pick = b
                        break
                    end
                end
                pick = pick or list[1]
                self.bossKey = pick and pick.key or nil
            end
        else
            self.bossKey = nil
        end

        self:RefreshBosses()
        self:RefreshSelection()
        self:RefreshAbilities()
        self:RefreshTabs()

        -- a new query or a new selection starts at the top; toggling a
        -- checkbox must not move the view
        local filterMoved = (self._lastFilter ~= q) or (self._lastKind ~= self.kind)
        local moved = filterMoved or (self._lastInst ~= self.instKey)
            or (self._lastBoss ~= self.bossKey) or (self._lastGroup ~= self.group)
        self._lastFilter, self._lastKind = q, self.kind
        self._lastInst, self._lastBoss, self._lastGroup = self.instKey, self.bossKey, self.group
        if filterMoved then
            self.instScroll:SetVerticalScroll(0)
            self.instSync()
        end
        if moved then
            self.bossScroll:SetVerticalScroll(0)
            self.abilScroll:SetVerticalScroll(0)
            self.bossSync()
            self.abilSync()
        end
    end

    return f
end

function RD:Open()
    if not T then return end
    if addon.UISettings and addon.UISettings.Hide then addon.UISettings.Hide() end
    if not win then
        win = buildWindow()
        self.window = win
    end
    win:Show()
    win:Raise()
    win:Refresh()
end

function RD:Close()
    if win then win:Hide() end
end

function RD:IsShown()
    return win and win:IsShown() and true or false
end
