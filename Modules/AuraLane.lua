local addon, ns = ...
local TUI = ns.TUI
local E, L, V, P, G = unpack(ElvUI)
local LSM = E.Libs and E.Libs.LSM

local A = {}
ns.AuraLane = A

local lanes = {}
local pendingSync = false
local Teardown

local FLOW_UP, FLOW_DOWN, FLOW_LEFT, FLOW_RIGHT
local AXIS_V, AXIS_H

local function Ready()
    if not C_AddOns.IsAddOnLoaded("Blizzard_AuraContainer") then
        C_AddOns.LoadAddOn("Blizzard_AuraContainer")
    end
    if not (AnchorUtil and AnchorUtil.FlowLayoutAxis and AnchorUtil.FlowDirection) then return false end
    FLOW_UP, FLOW_DOWN = AnchorUtil.FlowDirection.Up, AnchorUtil.FlowDirection.Down
    FLOW_LEFT, FLOW_RIGHT = AnchorUtil.FlowDirection.Left, AnchorUtil.FlowDirection.Right
    AXIS_V, AXIS_H = AnchorUtil.FlowLayoutAxis.Vertical, AnchorUtil.FlowLayoutAxis.Horizontal
    return true
end

A.Ready = Ready

function A.DB(group)
    group.auras = group.auras or {}
    return group.auras
end

function A.SpellList(def)
    local out = {}
    for id in pairs((def and def.spells) or {}) do
        local n = tonumber(id)
        if n then out[#out + 1] = n end
    end
    table.sort(out)
    return out
end

function A.SpellListUnique(def)
    local out, seen = {}, {}
    for _, id in ipairs(A.SpellList(def)) do
        local nm = (C_Spell.GetSpellName and C_Spell.GetSpellName(id)) or id
        if not seen[nm] then
            seen[nm] = true
            out[#out + 1] = id
        end
    end
    return out
end

-- an Auto Aura Icon takes the side the CDM showed its aura on, so it keeps one cell in a group
local unresolved = setmetatable({}, { __mode = "k" })

function A.LearnedKind(idb)
    if idb._auraSideFor == idb.spellID then return idb._auraSide end
end

local function LearnSide(c)
    if not next(unresolved) then return end
    local CI = ns.CDMIcons
    local side = CI.ActiveSide(c)
    if not side then return end
    local learned
    for idb, ids in pairs(unresolved) do
        if CI.ChildMatches(c, ids) then
            idb._auraSide, idb._auraSideFor = side, idb.spellID
            unresolved[idb] = nil
            learned = true
        end
    end
    if not learned then return end
    if InCombatLockdown() then
        pendingSync = true
    elseif ns.CustomGroups and ns.CustomGroups.QueueLayout then
        ns.CustomGroups.QueueLayout()
    end
end

local sideHooked, watchedAt
local function WatchSides()
    local CI = ns.CDMIcons
    if not (next(unresolved) and CI and CI.WatchBuffFrames) then return end
    -- every group's Sync lands here in the same frame: one walk over the CDM covers them all
    local now = GetTime()
    if watchedAt == now then return end
    watchedAt = now
    if not sideHooked then
        sideHooked = true
        CI.OnAuraState(LearnSide)
    end
    local all = {}
    for _, ids in pairs(unresolved) do
        for id in pairs(ids) do all[id] = true end
    end
    CI.WatchBuffFrames(all)
end

local SCOPE_ORDER = { "global", "class", "spec" }

local function ByRank(x, y)
    if x.rank ~= y.rank then return x.rank < y.rank end
    return x.key < y.key
end

-- a group's Aura Icons as key, db pairs: the layout pass's index, else a walk over all of them
local function HeldIcons(group, SB, out)
    local held = ns.CustomGroups.PassIcons and ns.CustomGroups.PassIcons(group.id)
    if held then return held end
    for i = 1, SB.GetIconCount() do
        local key = "icon" .. i
        local idb = SB.GetIconDB(key)
        if idb and idb.customGroup == group.id then
            out[#out + 1] = key
            out[#out + 1] = idb
        end
    end
    return out
end

-- read-only: one layout pass shares it between Sync, ShownSets and previews
function A.Entries(group)
    if not group then return {} end
    local memo = ns.CustomGroups.PassEntries and ns.CustomGroups.PassEntries()
    if memo and memo[group.id] then return memo[group.id] end
    local out = {}

    local order = group.scopeOrder or SCOPE_ORDER
    for si, scope in ipairs(order) do
        local root = ns.CustomGroups.GetScopeRoot(group, scope, nil, false)
        local AC = ns.AuraCollections
        for uid, raw in pairs((root and root.auras) or {}) do
            local eff = AC and AC.Effective(uid, raw) or raw
            local defs = AC and AC.Expand(eff) or { eff }
            for di, def in ipairs(defs) do
                if def.enabled ~= false and (next(def.spells or {}) or def.filterToken) then
                    local key = ("TUIAura%d_%s_%s"):format(group.id or 0, scope, (tostring(uid):gsub("[^%w]", "")))
                    if def.filterToken then key = key .. "_" .. def.filterToken end
                    out[#out + 1] = {
                        key = key,
                        def = def,
                        rank = si * 100000 + (def.layoutIndex or 999) + di * 0.01,
                    }
                end
            end
        end
    end

    local SB = ns.SpecialBars
    if SB and SB.GetIconCount and SB.GetIconDB then
        local siSpec = 3
        for i, s in ipairs(order) do
            if s == "spec" then siSpec = i break end
        end
        local held = HeldIcons(group, SB, {})
        for h = 1, #held, 2 do
            local ikey, idb = held[h], held[h + 1]
            if idb and idb.enabled and idb.spellID and idb.customGroup == group.id and not idb.totemTimer
                and not idb.showMissing then
                local spells = (ns.SpecialAura and ns.SpecialAura.ExpandSpellIDs
                    and ns.SpecialAura.ExpandSpellIDs(idb.spellID)) or { [idb.spellID] = true }
                local rank = siSpec * 100000 + (idb.customGroupOrder or 20000)
                -- nil = both sides: a buff on you and your debuff on the target
                local kind = idb.auraKind or A.LearnedKind(idb)
                if not kind then unresolved[idb] = spells else unresolved[idb] = nil end
                -- Always: drawn on its own grid slot, not in the flow
                local pin = idb.groupAlways and idb.spellID or nil
                if kind ~= "HARMFUL" then
                    out[#out + 1] = {
                        key = ("TUIAura%d_si_%s"):format(group.id or 0, ikey),
                        def = { spells = spells, max = 1, iconDB = idb, pin = pin, previewSkip = pin and true or nil },
                        rank = rank,
                    }
                end
                if kind ~= "HELPFUL" then
                    out[#out + 1] = {
                        key = ("TUIAura%d_siT_%s"):format(group.id or 0, ikey),
                        def = { spells = spells, max = 1, iconDB = idb, kind = "HARMFUL", unit = "target",
                            pin = pin, previewSkip = (pin or kind ~= "HARMFUL") and true or nil },
                        rank = rank + 1,
                    }
                end
            end
        end
    end

    table.sort(out, ByRank)
    if memo then memo[group.id] = out end
    return out
end

-- the walk of Entries without building anything: stops at the first thing to show
function A.HasSets(group)
    if not group then return false end
    local AC = ns.AuraCollections
    for _, scope in ipairs(group.scopeOrder or SCOPE_ORDER) do
        local root = ns.CustomGroups.GetScopeRoot(group, scope, nil, false)
        for uid, raw in pairs((root and root.auras) or {}) do
            local eff = AC and AC.Effective(uid, raw) or raw
            for _, def in ipairs(AC and AC.Expand(eff) or { eff }) do
                if def.enabled ~= false and (next(def.spells or {}) or def.filterToken) then return true end
            end
        end
    end
    local SB = ns.SpecialBars
    if SB and SB.GetIconCount and SB.GetIconDB then
        local held = HeldIcons(group, SB, {})
        for h = 2, #held, 2 do
            local idb = held[h]
            if idb and idb.enabled and idb.spellID and idb.customGroup == group.id and not idb.totemTimer
                and not idb.showMissing then
                return true
            end
        end
    end
    return false
end

local playerAssistOK = true

function A.PlayerAssistOK()
    return playerAssistOK
end

local function SideVisOK(unit, pureHarm, hasHarm)
    if unit == "player" then
        return pureHarm or playerAssistOK
    end

    local assist = (UnitExists(unit) and UnitCanAssist("player", unit)) and true or false
    if not pureHarm and not assist then return false end
    if hasHarm and assist then return false end
    return true
end

local function LaneVisOK(lane)
    return SideVisOK(lane.unit or "player", lane.pureHarmful, lane.hasHarmful)
end

local function LaneVisOKT(lane)
    if not lane.unitT then return false end
    return SideVisOK(lane.unitT, lane.pureHarmfulT, lane.hasHarmfulT)
end

local function PinsVis(lane, off)
    if not lane.pins then return end
    for _, p in pairs(lane.pins) do
        p.c:SetShown((not off and p.on and SideVisOK(p.unit, p.harm, p.harm)) and true or false)
    end
end

local durFormatter
local function Formatter()
    if durFormatter then return durFormatter end
    if not (C_StringUtil and C_StringUtil.CreateNumericRuleFormatter) then return nil end
    durFormatter = C_StringUtil.CreateNumericRuleFormatter()
    durFormatter:SetBreakpoints({
        {
            threshold = 60,
            rounding = Enum.NumericRuleFormatRounding.Down,
            format = "%dm",
            components = { { div = 60, step = 1, rounding = Enum.NumericRuleFormatRounding.Down } },
        },
        { threshold = 0, step = 1, rounding = Enum.NumericRuleFormatRounding.Up, format = "%d" },
    })
    return durFormatter
end

A.DurFormatter = Formatter

-- the time turns c below sec seconds, n above: the engine colors it, so secret auras work
local colourCache = {}
function A.ThresholdTextColor(sec, c, n)
    sec = math.min(math.max(tonumber(sec) or 3, 0.1), 59.9)
    c = c or { r = 1, g = 0.3, b = 0.3 }
    n = n or { r = 1, g = 1, b = 1 }
    local key = ("%.1f:%.2f,%.2f,%.2f:%.2f,%.2f,%.2f")
        :format(sec, c.r or 1, c.g or 1, c.b or 1, n.r or 1, n.g or 1, n.b or 1)
    local hit = colourCache[key]
    if hit then return hit end
    if not (C_CurveUtil and C_CurveUtil.CreateColorCurve) then return nil end
    local curve = C_CurveUtil.CreateColorCurve()
    curve:SetType(Enum.LuaCurveType.Step)
    curve:AddPoint(0, CreateColor(c.r or 1, c.g or 1, c.b or 1, 1))
    curve:AddPoint(sec, CreateColor(n.r or 1, n.g or 1, n.b or 1, 1))
    hit = { curve = curve, property = Enum.DurationTextBindingProperty.RemainingDuration }
    colourCache[key] = hit
    return hit
end

-- SetDurationText options for a db with colorThreshold / thresholdSeconds / thresholdColor
function A.DurationTextOpts(db, normal)
    return {
        textFormatter = Formatter(),
        textColor = (db and db.colorThreshold) and A.ThresholdTextColor(db.thresholdSeconds, db.thresholdColor, normal) or nil,
    }
end

local function ThresholdColour(group)
    local t = group.auras or {}
    if t.colorThreshold == false then return nil end
    return A.ThresholdTextColor(t.thresholdSeconds, t.thresholdColor, group.text and group.text.cooldownColor)
end

-- an Aura Icon in a group that overrides the group's text, in group-text shape
function A.IconOverrideText(idb)
    if not (idb and idb.overrideGroupText) then return nil end
    return {
        showCooldown = idb.showDuration ~= false,
        cooldownFont = idb.durationFont,
        cooldownFontSize = idb.durationFontSize,
        cooldownFontOutline = idb.durationFontOutline,
        cooldownColor = idb.durationColor,
        cooldownPoint = idb.durationPoint,
        cooldownXOffset = idb.durationXOffset,
        cooldownYOffset = idb.durationYOffset,
        showStacks = idb.showStacks and true or false,
        stacksFont = idb.stackFont,
        stacksFontSize = idb.stackFontSize,
        stacksFontOutline = idb.stackFontOutline,
        stacksColor = idb.stackColor,
        stacksPoint = idb.stackPoint,
        stacksXOffset = idb.stackXOffset,
        stacksYOffset = idb.stackYOffset,
    }
end

-- a custom icon gets a texture of its own over the aura's: the engine keeps
-- re-stamping the icon it owns. r.fixed is made with r.icon (creation window)
function A.ShowFixedIcon(r, icon, crop)
    local f = r.fixed
    if not (f and r.icon) then return end
    if icon then
        f:SetTexture(icon)
        if crop then f:SetTexCoord(crop[1], crop[2], crop[3], crop[4]) else f:SetTexCoord(0, 1, 0, 1) end
        f:Show()
        r.icon:SetAlpha(0)
        r.fixedOn = true
    -- our own flag: getters on an aura button's regions answer with secrets
    elseif r.fixedOn then
        f:Hide()
        r.icon:SetAlpha(1)
        r.fixedOn = nil
    end
end

function A.MakeFixedIcon(parent, r)
    r.fixed = parent:CreateTexture(nil, "ARTWORK", nil, 1)
    r.fixed:SetAllPoints(r.icon)
    r.fixed:Hide()
end

local sourceOK
function A.CanShowSource(button)
    if sourceOK == nil and button then
        sourceOK = type(button.SetCasterName) == "function"
            and type(button.ClearCasterName) == "function"
    end
    return sourceOK == true
end

function A.SourceProbed()
    return sourceOK ~= nil
end

local pandemicOK
function A.CanPandemic(button)
    if pandemicOK == nil and button then
        pandemicOK = type(button.AddPandemicRegion) == "function"
    end
    return pandemicOK == true
end


local BORDER_BLACK = {}
local function Font(name, size, outline)
    local path = (LSM and LSM:Fetch("font", name or "Expressway")) or STANDARD_TEXT_FONT
    return path, size, outline
end

-- an Aura Icon in a group draws its own border only when it overrides the group's
function A.OwnBorder(idb)
    return (idb and idb.overrideGroupBorder == true) and true or false
end

-- an entry's border: the group's, inside the icon (a style picked for an entry gives its glow,
-- not its border), or its Aura Icon's own (outside, CDM-sized) when that overrides the group
local function LaneBorder(group, idb, def)
    local bShow, bSize, bInset, bColor = group.showBorder,
        group.borderSize or 1, group.borderInset or 0, group.borderColor
    local bStroke = group.borderStroke
    local gau = group.auras
    if bShow and gau and gau.sortGlow and gau.sortGlowBorderStroke and (gau.sortMode or "manual") ~= "manual"
        and (gau.sortGlowStyle or "pulse") == "pixel" then
        bSize = gau.sortGlowThickness or bSize
    end
    if A.OwnBorder(idb) then
        bShow, bSize, bInset, bColor = idb.showBorder and true or false,
            idb.borderSize or 1, idb.borderInset or 0, idb.borderColor
        bStroke = idb.borderStroke
        if idb.glowBorderStroke and idb.showGlow and A.MapGlowStyle(idb.glowType) == "pixel" then bSize = idb.glowThickness or bSize end
        bInset = bInset - bSize
    end
    return bShow, bSize, bInset, bColor, bStroke
end
A.LaneBorder = LaneBorder

-- Preview Pandemic for a group entry: where the group's first aura sits, with its look
-- (lookSrc: the settings being edited, else the entry's)
function A.PreviewGroupPandemic(group, def, lookSrc)
    local frame = group and _G["TUI_CustomGroup" .. group.id]
    local S = frame and frame._tuiSlot
    if not S then return false end
    local pt, x, y = ns.CustomGroups.SlotPoint(frame, S.n)
    local idb = def and def.iconDB
    local bShow, bSize, bInset, bColor, bStroke = LaneBorder(group, idb, def)
    local id = (idb and idb.spellID) or A.SpellList(def)[1]
    local tex = (idb and idb.customIcon) or (id and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(id))
    return A.PreviewPandemic(frame, A.PandemicLook({ pandemicInset = bShow and bInset or 0 }, lookSrc or idb or def), {
        point = pt, x = x, y = y, w = S.iw, h = S.ih, tex = tex, crop = S.crop, skin = S.skin,
        border = bShow and { size = bSize, inset = bInset, color = bColor, stroke = bStroke } or nil,
    }, 5)
end

local function StyleButton(button, group, lane)
    if button:IsForbidden() then return end
    local S = lane.slot
    if not S then return end
    ns.Pixel.SetSizeScaled(button, lane.container, S.iw, S.ih)

    local r = lane.regions[button]
    if not r then
        r = {}
        r.icon = button:CreateTexture(nil, "ARTWORK")
        A.NoSnap(r.icon)
        r.icon:SetAllPoints(button)
        button:SetIcon(r.icon)
        A.MakeFixedIcon(button, r)
        r.overlay = CreateFrame("Frame", nil, button)
        r.overlay:SetAllPoints(button)
        lane.regions[button] = r
    end
    r.overlay:SetFrameLevel(button:GetFrameLevel() + 5)
    ns.CustomGroups.ApplyIconSkin(button, r.icon, S.crop, S.skin)

    local key = lane.keyByButton[button]
    local def = key and lane.defByKey[key]

    local idb = def and def.iconDB
    local au = group.auras or {}
    A.ShowFixedIcon(r, idb and idb.customIcon, S.crop)

    local t = A.IconOverrideText(idb) or S.text or group.text or {}

    local bShow, bSize, bInset, bColor, bStroke = LaneBorder(group, idb, def)

    if bShow then
        if not r.border then
            r.border = {}
            for i = 1, 4 do r.border[i] = button:CreateTexture(nil, "OVERLAY") end
        end
        A.EdgeRing(button, r.border, bSize, bInset, bColor or BORDER_BLACK)
        A.StrokeRing(button, r, bSize, bInset, bStroke)
    else
        if r.border then
            for _, tex in ipairs(r.border) do tex:Hide() end
        end
        A.StrokeRing(button, r, 0, 0, false)
    end
    if r.borderIn then
        for i = 1, 4 do r.borderIn[i]:Hide() r.borderOut[i]:Hide() end
    end

    if t.showCooldown ~= false then
        r.duration = r.duration or r.overlay:CreateFontString(nil, "OVERLAY")
        r.duration:ClearAllPoints()
        r.duration:SetPoint(t.cooldownPoint or "CENTER", button, t.cooldownPoint or "CENTER",
            t.cooldownXOffset or 0, t.cooldownYOffset or 0)
        E:SetFont(r.duration, Font(t.cooldownFont, t.cooldownFontSize or 16, t.cooldownFontOutline or "OUTLINE"))
        local cc = t.cooldownColor or {}
        r.duration:SetTextColor(cc.r or 1, cc.g or 1, cc.b or 1)
        r.duration:Show()
        button:SetDurationText(r.duration, { textFormatter = Formatter(), textColor = ThresholdColour(group) })
    else
        button:ClearDurationText()
        if r.duration then r.duration:SetText("") r.duration:Hide() end
    end

    if t.showStacks ~= false then
        r.count = r.count or r.overlay:CreateFontString(nil, "OVERLAY")
        r.count:ClearAllPoints()
        r.count:SetPoint(t.stacksPoint or "TOP", button, t.stacksPoint or "TOP",
            t.stacksXOffset or 0, t.stacksYOffset or 7)
        E:SetFont(r.count, Font(t.stacksFont, t.stacksFontSize or 11, t.stacksFontOutline or "OUTLINE"))
        local nc = t.stacksColor or {}
        r.count:SetTextColor(nc.r or 0, nc.g or 1, nc.b or 0)
        r.count:Show()
        button:SetApplicationCount(r.count, {})
    else
        button:ClearApplicationCount()
        if r.count then r.count:SetText("") r.count:Hide() end
    end

    local swipeOn = au.swipe ~= false
    local swipeRev = au.swipeInverse and true or false

    if swipeOn then
        if not r.cd then
            r.cd = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
            r.cd:SetAllPoints(r.icon)
            r.cd:SetFrameLevel(button:GetFrameLevel() + 1)
            r.cd:SetDrawEdge(false)
            r.cd:SetHideCountdownNumbers(true)
        end
        r.cd:SetReverse(swipeRev)
        r.cd:Show()
        button:SetDurationCooldown(r.cd)
    else
        button:ClearDurationCooldown()
        if r.cd then r.cd:Hide() end
    end

    local fx = A.GlowOptsFor(group, def) or {}
    fx.w, fx.h = S.iw, S.ih
    fx.anchor = r.icon
    fx.pandemic = (idb and idb.showPandemic) or (def and def.showPandemic) or false
    fx.pandemicInset = bShow and bInset or 0
    A.PandemicLook(fx, idb or def)
    A.ApplyButtonFX(button, r, fx)

    if def and def.showSource and A.CanShowSource(button) then
        r.source = r.source or r.overlay:CreateFontString(nil, "OVERLAY")
        r.source:ClearAllPoints()
        r.source:SetPoint(def.sourcePoint or "TOP", button, def.sourcePoint or "TOP",
            def.sourceXOffset or 0, def.sourceYOffset or 10)
        E:SetFont(r.source, Font(t.countFont, def.sourceFontSize or t.countFontSize or 12,
            t.countFontOutline or "OUTLINE"))
        local sc = def.sourceColor or {}
        r.source:SetTextColor(sc.r or 1, sc.g or 1, sc.b or 1)
        r.source:Show()
        button:SetCasterName(r.source, { useClassColors = def.sourceClassColor ~= false })
    else
        if A.CanShowSource(button) then button:ClearCasterName() end
        if r.source then r.source:SetText("") r.source:Hide() end
    end

    button:SetMouseMotionEnabled(au.tooltips and true or false)
end

local function LaneFor(group, frame)
    local lane = lanes[group.id]
    if lane then
        if lane.frame ~= frame then
            lane.tail:SetParent(frame)
            lane.container:SetParent(frame)
            if lane.containerT then lane.containerT:SetParent(frame) end
            if lane.ghost then lane.ghost:SetParent(frame) end
            lane.frame = frame
        end
        return lane
    end
    local tail = CreateFrame("Frame", "TUI_CustomGroup" .. group.id .. "_AuraTail", frame)
    local container = CreateFrame("AuraContainer", nil, frame, "CustomAuraContainerTemplate")
    lane = { frame = frame, tail = tail, container = container,
             regions = {}, keys = {}, gkeys = {}, defByKey = {}, keyByButton = {} }
    lanes[group.id] = lane
    return lane
end

local function FlowFor(S)
    if S.horizontal then
        return AXIS_H,
            (S.alongSign == 1) and FLOW_RIGHT or FLOW_LEFT,
            (S.crossSign == 1) and FLOW_UP or FLOW_DOWN
    end
    return AXIS_V,
        (S.crossSign == 1) and FLOW_RIGHT or FLOW_LEFT,
        (S.alongSign == 1) and FLOW_UP or FLOW_DOWN
end

local function ApplyFlowTo(container, S, entries, anchor, hDir, vDir)
    local total = 0
    for _, e in ipairs(entries) do total = total + math.max(1, e.def.max or 1) end
    local perLine = (S.perLine > 0) and S.perLine or math.max(total, 1)

    container:SetFlowLayoutAxis(S.horizontal and AXIS_H or AXIS_V)
    container:SetFlowLayoutAnchorPoint(anchor)
    container:SetFlowLayoutGrowthDirection(hDir, vDir)
    container:SetFlowLayoutMaximumLineSize(perLine * S.alongDim + (perLine - 1) * S.sp)

    if container.SetFlowLayoutPadding then
        container:SetFlowLayoutPadding(0, 0, 0, 0)
    end
end

local function ApplyFlow(lane, group, entries)
    local S = lane.slot
    local _, hDir, vDir = FlowFor(S)

    local anchor = S.pt
    if S.center then
        anchor = ((vDir == FLOW_UP) and "BOTTOM" or "TOP")
            .. ((hDir == FLOW_LEFT) and "RIGHT" or "LEFT")
    end

    ApplyFlowTo(lane.container, S, entries, anchor, hDir, vDir)
    return hDir, vDir
end

local function AttachSideFor(group, S)
    local side = group.attachSide
    if side and side ~= "AUTO" then return side end
    if S.horizontal then
        return (S.alongSign == 1) and "RIGHT" or "LEFT"
    end
    return (S.alongSign == 1) and "TOP" or "BOTTOM"
end

local function AttachLayout(side, sp, hDir, vDir, centered, horizontal)
    local tH, tV = hDir, vDir
    local h = (hDir == FLOW_LEFT) and "RIGHT" or "LEFT"
    local v = (vDir == FLOW_UP) and "BOTTOM" or "TOP"
    -- along the growth the pair is centered by the ghost; across it each row centers on its own
    local along = (side == "LEFT" or side == "RIGHT") == (horizontal and true or false)
    local mid = centered and not along
    local tPt, cPt, ox, oy
    if side == "TOP" then
        tV = FLOW_UP
        tPt, cPt, ox, oy = "BOTTOM", "TOP", 0, sp
        if not mid then tPt, cPt = tPt .. h, cPt .. h end
    elseif side == "BOTTOM" then
        tV = FLOW_DOWN
        tPt, cPt, ox, oy = "TOP", "BOTTOM", 0, -sp
        if not mid then tPt, cPt = tPt .. h, cPt .. h end
    elseif side == "LEFT" then
        tH = FLOW_LEFT
        tPt, cPt, ox, oy = "RIGHT", "LEFT", -sp, 0
        if not mid then tPt, cPt = v .. tPt, v .. cPt end
    else
        tH = FLOW_RIGHT
        tPt, cPt, ox, oy = "LEFT", "RIGHT", sp, 0
        if not mid then tPt, cPt = v .. tPt, v .. cPt end
    end
    local flowAnchor = tPt
    if centered then
        flowAnchor = ((tV == FLOW_UP) and "BOTTOM" or "TOP")
            .. ((tH == FLOW_LEFT) and "RIGHT" or "LEFT")
    end
    return tPt, cPt, ox, oy, tH, tV, flowAnchor, along
end

-- where the main container pins to the ghost: its far edge, half a gap further out
local function GhostPin(S, side)
    local half = S.sp / 2
    if S.horizontal then
        if side == "RIGHT" then return S.pt .. "LEFT", -half, 0 end
        return S.pt .. "RIGHT", half, 0
    end
    if side == "BOTTOM" then return "TOP" .. S.pt, 0, half end
    return "BOTTOM" .. S.pt, 0, -half
end

local function GhostInit(button)
    button:SetMouseMotionEnabled(false)
end

local function GhostOff(lane)
    local g = lane.ghost
    if not g then return end
    for key in pairs(lane.gkeys) do ns.SetAuraGroupCap(g, key, 0) end
    wipe(lane.gkeys)
    g:Hide()
    lane.unitG = nil
end

local function SortFor(def)
    local SM, SD = _G.AuraContainerSortMethod, _G.AuraContainerSortDirection
    if not (SM and SD) then return nil, nil end
    local mode = def.sort or "instance"
    if mode == "short" then return SM.ExpirationOnly, SD.Normal end
    if mode == "long" then return SM.ExpirationOnly, SD.Reverse end
    if mode == "new" then return SM.AuraInstanceIDOnly, SD.Reverse end
    return SM.AuraInstanceIDOnly, SD.Normal
end

A.SortFor = SortFor

-- filter string + C-side candidate filters of one entry (Groups - Icons and Bars)
function A.FilterFor(def)
    local filter
    if def.kind == "HARMFUL" then
        filter = "HARMFUL|PLAYER"
    else
        filter = def.onlyMine and "HELPFUL|PLAYER" or "HELPFUL"
    end
    if def.filterToken then filter = filter .. "|" .. def.filterToken end
    -- Forever: a listed spell brings its other ranks
    local SA = ns.SpecialAura
    local function Add(m, n)
        m[n] = true
        for _, r in ipairs(ns.SpellRanks(n) or {}) do m[r] = true end
        -- a CDM entry's ID brings the aura it tracks (Nightfall 1260279 -> 264571)
        for x in pairs((SA and SA.ExpandSpellIDs and SA.ExpandSpellIDs(n)) or {}) do m[x] = true end
    end
    local map
    for id in pairs(def.spells or {}) do
        local n = tonumber(id)
        if n then map = map or {}; Add(map, n) end
    end
    local cf
    -- listed spells count even when flagged personal-nameplate only
    if map then cf = { includeSpellIDs = map }; filter = filter .. "|INCLUDE_NAME_PLATE_ONLY" end
    if def.exclude and next(def.exclude) then
        cf = cf or {}
        local ex = def.exclude
        if ns.FOREVER then
            ex = {}
            for id in pairs(def.exclude) do
                local n = tonumber(id)
                if n then Add(ex, n) end
            end
        end
        cf.excludeSpellIDs = ex
    end
    return filter, cf
end

local function ApplyEntry(lane, group, entry, ord, c, ghost)
    c = c or lane.container
    local key, def = entry.key, entry.def
    local keys = ghost and lane.gkeys or lane.keys
    local prev = keys[key]
    if prev and prev ~= true and prev ~= c then ns.SetAuraGroupCap(prev, key, 0) end
    local filter, cf = A.FilterFor(def)

    local layout = {
        elementWidth = lane.slot.iw,
        elementHeight = lane.slot.ih,
        elementSpacing = lane.slot.sp,
        lineSpacing = lane.slot.sp,
        layoutIndex = ord,
    }
    local sortMethod, sortDir = SortFor(def)
    local maxCount = math.max(1, def.max or 1)

    if not ghost then lane.defByKey[key] = def end
    if c:HasAuraGroup(key) then
        ns.SetAuraGroupCap(c, key, maxCount)
        c:SetAuraGroupFilterString(key, filter)
        c:SetAuraGroupCandidateFilters(key, cf)
        c:SetAuraGroupLayout(key, layout)
        if sortMethod then c:SetAuraGroupSortMethod(key, sortMethod, sortDir) end
    else
        c:AddAuraGroup(key, filter, {
            maxFrameCount = maxCount,
            sortMethod = sortMethod,
            sortDirection = sortDir,
            candidateFilters = cf,
            layout = layout,
            initializeFrame = ghost and GhostInit or function(button)
                lane.keyByButton[button] = key
                StyleButton(button, lane.group or group, lane)
            end,
        })
    end
    keys[key] = c
end

function Teardown(groupID)
    local lane = lanes[groupID]
    if not lane then return end
    if InCombatLockdown() then pendingSync = true return end
    for key, owner in pairs(lane.keys) do
        if owner == true then owner = lane.container end
        ns.SetAuraGroupCap(owner, key, 0)
    end
    lane.container:Hide()
    if lane.containerT then lane.containerT:Hide() end
    GhostOff(lane)
    PinsVis(lane, true)
    lane.tail:Hide()
    lane._syncSig = nil
end

local function DefSig(def)
    local keys = {}
    for k, v in pairs(def) do
        local tv = type(v)
        if tv == "string" or tv == "number" or tv == "boolean" then
            keys[#keys + 1] = k .. "=" .. tostring(v)
        elseif tv == "table" and k ~= "spells" then
            local sub = {}
            for k2, v2 in pairs(v) do
                local t2 = type(v2)
                if t2 == "string" or t2 == "number" or t2 == "boolean" then sub[#sub + 1] = k2 .. "=" .. tostring(v2) end
            end
            table.sort(sub)
            keys[#keys + 1] = k .. "{" .. table.concat(sub, ",") .. "}"
        end
    end
    table.sort(keys)
    local sp = {}
    for id in pairs(def.spells or {}) do sp[#sp + 1] = tostring(id) end
    table.sort(sp)
    return table.concat(keys, ";") .. "#" .. table.concat(sp, ",")
end

function A.Sync(group, frame)
    if not (group and frame and frame._tuiSlot) then return end
    if ns.CustomGroups.testMode then
        local lane = lanes[group.id]
        if lane then
            lane.container:Hide()
            if lane.containerT then lane.containerT:Hide() end
            if lane.ghost then lane.ghost:Hide() end
            PinsVis(lane, true)
            lane._syncSig = nil
        end
        return
    end
    if InCombatLockdown() then
        -- the grid grew or shrank in combat (a totem came): move the pin the containers hang
        -- on (our own frame), the containers themselves wait for combat to end
        local lane = lanes[group.id]
        if lane and lane.tail then
            local pt, tx, ty = ns.CustomGroups.SlotPoint(frame, ns.CustomGroups.NextFreeSlot(group, frame))
            if pt then
                lane.tail:ClearAllPoints()
                ns.Pixel.SetPoint(lane.tail, pt, frame, pt, tx, ty)
            end
        end
        if lanes[group.id] or A.HasSets(group) then pendingSync = true end
        return
    end

    local all = A.Entries(group)
    WatchSides()
    local entries, pins = {}, nil
    for i = #all, 1, -1 do
        if all[i].def.pin then
            pins = pins or {}
            pins[#pins + 1] = all[i]
        end
    end
    for i = 1, #all do
        if not all[i].def.pin then entries[#entries + 1] = all[i] end
    end
    if #entries == 0 and not pins then
        local lane = lanes[group.id]
        if lane then
            for key, owner in pairs(lane.keys) do
                if owner == true then owner = lane.container end
                ns.SetAuraGroupCap(owner, key, 0)
            end
            lane.container:Hide()
            if lane.containerT then lane.containerT:Hide() end
            GhostOff(lane)
            PinsVis(lane, true)
            lane._syncSig = nil
        end
        return
    end
    if not Ready() then return end

    local au0 = group.auras or {}
    local sortMode = au0.sortMode or "manual"
    if sortMode ~= "manual" then
        local altU
        for _, e in ipairs(entries) do
            local u = e.def.unit
            if u and u ~= "player" then altU = altU or u break end
        end
        local buckets = {
            { tag = "H",  kind = nil,       unit = nil,  spells = {}, any = false },
            { tag = "D",  kind = "HARMFUL", unit = nil,  spells = {}, any = false },
            { tag = "HT", kind = nil,       unit = altU, spells = {}, any = false },
            { tag = "DT", kind = "HARMFUL", unit = altU, spells = {}, any = false },
        }
        local fbuckets = {}
        for _, e in ipairs(entries) do
            local d = e.def
            local isAlt = altU ~= nil and d.unit == altU
            local b
            if d.kind == "HARMFUL" then b = isAlt and buckets[4] or buckets[2]
            else b = isAlt and buckets[3] or buckets[1] end
            if d.filterToken then
                local tag = b.tag .. d.filterToken
                local fb
                for _, x in ipairs(fbuckets) do if x.tag == tag then fb = x break end end
                if not fb then
                    fb = { tag = tag, kind = b.kind, unit = b.unit, token = d.filterToken, exclude = {} }
                    fbuckets[#fbuckets + 1] = fb
                end
                for id in pairs(d.exclude or {}) do fb.exclude[id] = true end
            else
                b.any = true
                for id in pairs(d.spells or {}) do b.spells[id] = true end
            end
        end
        local cap = tonumber(group.maxIcons) or 0
        local maxN = (cap > 0) and cap or 40
        local merged = {}
        for i, b in ipairs(buckets) do
            if b.any then
                merged[#merged + 1] = {
                    key = ("TUIAura%d_merged%s"):format(group.id or 0, b.tag),
                    def = { spells = b.spells, max = maxN, sort = sortMode, kind = b.kind, unit = b.unit },
                    rank = i,
                }
            end
        end
        for j, fb in ipairs(fbuckets) do
            merged[#merged + 1] = {
                key = ("TUIAura%d_merged%s"):format(group.id or 0, fb.tag),
                def = { spells = {}, filterToken = fb.token, exclude = fb.exclude, max = maxN,
                    sort = sortMode, kind = fb.kind, unit = fb.unit },
                rank = 10 + j,
            }
        end
        if au0.sortStyle then
            -- one style for the whole sorted group: border and glow from it
            for _, m in ipairs(merged) do m.def.styleName = au0.sortStyle end
        elseif au0.sortGlow then
            for _, m in ipairs(merged) do
                m.def.showGlow = true
                m.def.glowStyle = au0.sortGlowStyle or "pulse"
                m.def.glowColor = au0.sortGlowColor
                m.def.glowThickness = au0.sortGlowThickness
                m.def.glowLines = au0.sortGlowLines
                m.def.glowLength = au0.sortGlowLength
                m.def.glowOffset = au0.sortGlowOffset
                m.def.glowSpeed = au0.sortGlowSpeed
                m.def.glowBorderStroke = au0.sortGlowBorderStroke
            end
        end
        entries = merged
    end

    local lane = LaneFor(group, frame)
    lane.group = group
    lane.slot = frame._tuiSlot
    local S = lane.slot

    local slotIndex = ns.CustomGroups.NextFreeSlot(group, frame)
    local pt, tx, ty = ns.CustomGroups.SlotPoint(frame, slotIndex)
    local sigParts = { tostring(slotIndex), tostring(pt), tostring(tx), tostring(ty),
        tostring(S.iw), tostring(S.ih), tostring(S.sp), tostring(S.pt), tostring(S.perLine),
        tostring(S.center), tostring(S.horizontal), tostring(S.alongSign), tostring(S.crossSign),
        tostring(group.maxIcons), tostring(sortMode), tostring(frame:GetFrameStrata()) }
    for _, e in ipairs(entries) do sigParts[#sigParts + 1] = e.key .. ":" .. DefSig(e.def) end
    for _, e in ipairs(pins or {}) do
        sigParts[#sigParts + 1] = e.key .. ":" .. DefSig(e.def)
            .. (ns.CustomGroups.PinButton(group.id, e.def.pin) and "+" or "-")
    end
    local syncSig = table.concat(sigParts, "|")
    if lane._syncSig == syncSig then
        lane.container:SetShown(LaneVisOK(lane))
        if lane.containerT then lane.containerT:SetShown(LaneVisOKT(lane)) end
        PinsVis(lane)
        return
    end
    lane._syncSig = syncSig

    lane.tail:ClearAllPoints()
    ns.Pixel.SetSize(lane.tail, S.iw, S.ih)
    ns.Pixel.SetPoint(lane.tail, pt, frame, pt, tx, ty)
    lane.tail:Show()

    local mainEntries, altEntries, altUnit = {}, {}, nil
    for _, e in ipairs(entries) do
        local u = e.def.unit
        if u and u ~= "player" then altUnit = altUnit or u end
    end
    for _, e in ipairs(entries) do
        if altUnit and e.def.unit == altUnit then
            altEntries[#altEntries + 1] = e
        else
            mainEntries[#mainEntries + 1] = e
        end
    end
    local split = #mainEntries > 0 and #altEntries > 0
    if not split then
        mainEntries, altEntries, altUnit = entries, {}, nil
    end

    local unit = "player"
    local hasPlayerSide = false
    for _, e in ipairs(mainEntries) do
        local u = e.def.unit
        if not u or u == "player" then hasPlayerSide = true break end
    end
    if not hasPlayerSide then
        for _, e in ipairs(mainEntries) do
            if e.def.unit then unit = e.def.unit break end
        end
    end

    lane.container:ClearAllPoints()
    lane.container:SetSize(S.iw, S.ih)
    lane.container:SetPoint(S.pt, lane.tail, S.pt, 0, 0)
    lane.container:SetFrameStrata(frame:GetFrameStrata() or "MEDIUM")

    local hDir, vDir = ApplyFlow(lane, group, mainEntries)

    if split and not lane.containerT then
        lane.containerT = CreateFrame("AuraContainer", nil, frame, "CustomAuraContainerTemplate")
    end
    local cT = lane.containerT
    local g
    if split then
        local side = AttachSideFor(group, S)
        local tPt, cPt, ox, oy, tH, tV, tAnchor, along = AttachLayout(side, S.sp, hDir, vDir, S.center, S.horizontal)
        if S.center and along then
            -- an unseen copy of the debuff side, centered on the pin, shifts the buffs by half its size
            g = lane.ghost
            if not g then
                g = CreateFrame("AuraContainer", nil, frame, "CustomAuraContainerTemplate")
                g:SetAlpha(0)
                lane.ghost = g
            end
            g:ClearAllPoints()
            g:SetSize(S.iw, S.ih)
            g:SetPoint(S.pt, lane.tail, S.pt, 0, 0)
            g:SetFrameStrata(frame:GetFrameStrata() or "MEDIUM")
            ApplyFlowTo(g, S, altEntries, tAnchor, tH, tV)
            local gPt, gx, gy = GhostPin(S, side)
            lane.container:ClearAllPoints()
            if not pcall(lane.container.SetPoint, lane.container, S.pt, g, gPt, gx, gy) then
                lane.container:SetPoint(S.pt, lane.tail, S.pt, 0, 0)
            end
        end
        cT:ClearAllPoints()
        cT:SetSize(S.iw, S.ih)
        local anchored = pcall(cT.SetPoint, cT, tPt, lane.container, cPt, ox, oy)
        if not anchored then
            local totalMain = 0
            for _, e in ipairs(mainEntries) do totalMain = totalMain + math.max(1, e.def.max or 1) end
            local perLine = (S.perLine > 0) and S.perLine or math.max(totalMain, 1)
            local lineLen = math.min(perLine, math.max(totalMain, 1))
            local lines = math.max(1, math.ceil(math.max(totalMain, 1) / perLine))
            local alongExt = lineLen * S.alongDim + (lineLen - 1) * S.sp
            local crossExt = lines * S.crossDim + (lines - 1) * S.sp
            local spanX = S.horizontal and ((S.alongSign == 1) and alongExt or -alongExt)
                or ((S.crossSign == 1) and crossExt or -crossExt)
            local spanY = S.horizontal and ((S.crossSign == 1) and crossExt or -crossExt)
                or ((S.alongSign == 1) and alongExt or -alongExt)
            local minX, maxX = math.min(0, spanX), math.max(0, spanX)
            local minY, maxY = math.min(0, spanY), math.max(0, spanY)
            local cx
            if cPt:find("LEFT") then cx = minX elseif cPt:find("RIGHT") then cx = maxX else cx = (minX + maxX) / 2 end
            local cy
            if cPt:find("TOP") then cy = maxY elseif cPt:find("BOTTOM") then cy = minY else cy = (minY + maxY) / 2 end
            cT:ClearAllPoints()
            cT:SetPoint(tPt, lane.tail, S.pt, cx + ox, cy + oy)
        end
        cT:SetFrameStrata(frame:GetFrameStrata() or "MEDIUM")
        ApplyFlowTo(cT, S, altEntries, tAnchor, tH, tV)
    end

    local wanted = {}
    for i, entry in ipairs(mainEntries) do
        ApplyEntry(lane, group, entry, i, lane.container)
        wanted[entry.key] = true
    end
    for i, entry in ipairs(altEntries) do
        ApplyEntry(lane, group, entry, i, cT)
        wanted[entry.key] = true
    end
    if lane.pins then for _, p in pairs(lane.pins) do p.on = nil end end
    for _, entry in ipairs(pins or {}) do
        local btn = ns.CustomGroups.PinButton(group.id, entry.def.pin)
        if btn then
            lane.pins = lane.pins or {}
            local p = lane.pins[entry.key]
            if not p then
                p = { c = CreateFrame("AuraContainer", nil, btn, "CustomAuraContainerTemplate") }
                lane.pins[entry.key] = p
            end
            local c = p.c
            c:SetParent(btn)
            c:ClearAllPoints()
            c:SetSize(S.iw, S.ih)
            c:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)
            c:SetFrameStrata(btn:GetFrameStrata() or "MEDIUM")
            c:SetFrameLevel(btn:GetFrameLevel() + 12)
            ApplyFlowTo(c, S, { entry }, "TOPLEFT", FLOW_RIGHT, FLOW_DOWN)
            ApplyEntry(lane, group, entry, 1, c)
            local u = entry.def.unit or "player"
            if p.unit ~= u then
                c:SetUnit(u)
                p.unit = u
                if c.UpdateAllAuras then c:UpdateAllAuras() end
            end
            p.harm = entry.def.kind == "HARMFUL"
            p.on = true
            wanted[entry.key] = true
        end
    end
    for key, owner in pairs(lane.keys) do
        if not wanted[key] then
            if owner == true then owner = lane.container end
            ns.SetAuraGroupCap(owner, key, 0)
        end
    end
    if g then
        local gWanted = {}
        for i, entry in ipairs(altEntries) do
            ApplyEntry(lane, group, entry, i, g, true)
            gWanted[entry.key] = true
        end
        for key in pairs(lane.gkeys) do
            if not gWanted[key] then ns.SetAuraGroupCap(g, key, 0); lane.gkeys[key] = nil end
        end
        if lane.unitG ~= altUnit then
            g:SetUnit(altUnit)
            lane.unitG = altUnit
            if g.UpdateAllAuras then g:UpdateAllAuras() end
        end
        g:Show()
    else
        GhostOff(lane)
    end

    if lane.unit ~= unit then
        lane.container:SetUnit(unit)
        lane.unit = unit
        if lane.container.UpdateAllAuras then lane.container:UpdateAllAuras() end
    end
    if split and lane.unitT ~= altUnit then
        cT:SetUnit(altUnit)
        lane.unitT = altUnit
        if cT.UpdateAllAuras then cT:UpdateAllAuras() end
    end
    if not split then lane.unitT = nil end

    local function Flags(list)
        local pure, has = true, false
        for _, entry in ipairs(list) do
            if entry.def.kind == "HARMFUL" then has = true else pure = false end
        end
        return pure, has
    end
    lane.pureHarmful, lane.hasHarmful = Flags(mainEntries)
    lane.pureHarmfulT, lane.hasHarmfulT = Flags(altEntries)

    -- a button showing a secret aura refuses restyles: redo the whole sync after combat
    local blocked = false
    for button in pairs(lane.regions) do
        if not pcall(StyleButton, button, group, lane) then blocked = true end
    end
    if blocked then pendingSync = true; lane._syncSig = nil end
    lane.container:SetShown(LaneVisOK(lane))
    if cT then cT:SetShown(split and LaneVisOKT(lane) or false) end
    PinsVis(lane)
end

function A.Release(groupID)
    Teardown(groupID)
end

function A.ReparseAll()
    for _, lane in pairs(lanes) do
        if lane.container.UpdateAllAuras then lane.container:UpdateAllAuras() end
        if lane.containerT and lane.containerT.UpdateAllAuras then lane.containerT:UpdateAllAuras() end
        if lane.unitG and lane.ghost.UpdateAllAuras then lane.ghost:UpdateAllAuras() end
        for _, p in pairs(lane.pins or {}) do
            if p.on and p.c.UpdateAllAuras then p.c:UpdateAllAuras() end
        end
    end
end

local function RefreshHelpfulVis()
    if not (ns.CustomGroups and ns.CustomGroups.testMode) then
        for _, lane in pairs(lanes) do
            lane.container:SetShown(LaneVisOK(lane))
            if lane.containerT then lane.containerT:SetShown(LaneVisOKT(lane)) end
            PinsVis(lane)
        end
    end
    if ns.SpecialAura and ns.SpecialAura.RefreshVisibility then ns.SpecialAura.RefreshVisibility() end
    if ns.CustomBars and ns.CustomBars.RefreshVisibility then ns.CustomBars.RefreshVisibility() end
end

local function ReparseEverything()
    A.ReparseAll()
    if ns.SpecialAura and ns.SpecialAura.ReparseAll then ns.SpecialAura.ReparseAll() end
    if ns.CustomBars and ns.CustomBars.ReparseAll then ns.CustomBars.ReparseAll() end
    if ns.ComboBars and ns.ComboBars.ReparseAll then ns.ComboBars.ReparseAll() end
end

local assistTicker
local function CheckPlayerAssist()
    local ok = not not UnitCanAssist("player", "player")
    if ok ~= playerAssistOK then
        playerAssistOK = ok
        RefreshHelpfulVis()
        if ok then ReparseEverything() end
    end
    if not ok then
        if not assistTicker then assistTicker = C_Timer.NewTicker(1, CheckPlayerAssist) end
    elseif assistTicker then
        assistTicker:Cancel()
        assistTicker = nil
    end
end

local function ReparseSoon()
    local function sweep()
        CheckPlayerAssist()
        A.ReparseAll()
    end
    C_Timer.After(0.1, sweep)
    C_Timer.After(2, sweep)
    C_Timer.After(5, sweep)
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
ev:RegisterEvent("PLAYER_TARGET_CHANGED")
ev:RegisterEvent("PLAYER_FOCUS_CHANGED")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("CINEMATIC_STOP")
ev:RegisterEvent("STOP_MOVIE")
ev:RegisterUnitEvent("UNIT_PET", "player")
ev:RegisterUnitEvent("UNIT_ENTERED_VEHICLE", "player")
ev:RegisterUnitEvent("UNIT_EXITED_VEHICLE", "player")
ev:RegisterUnitEvent("UNIT_FLAGS", "player")
ev:RegisterEvent("PLAYER_CONTROL_LOST")
ev:RegisterEvent("PLAYER_CONTROL_GAINED")
ev:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_ENTERING_WORLD" or event == "CINEMATIC_STOP" or event == "STOP_MOVIE" then
        ReparseSoon()
        return
    end
    if event == "UNIT_EXITED_VEHICLE" or event == "PLAYER_CONTROL_GAINED" then
        CheckPlayerAssist()
        C_Timer.After(0.5, ReparseEverything)
        return
    end
    if event == "UNIT_ENTERED_VEHICLE" or event == "PLAYER_CONTROL_LOST" or event == "UNIT_FLAGS" then
        CheckPlayerAssist()
        return
    end
    if event == "PLAYER_REGEN_ENABLED" then
        if not pendingSync then return end
        pendingSync = false
        if TUI and TUI.UpdateCustomGroups then TUI:UpdateCustomGroups() end
        return
    end

    local want = (event == "PLAYER_FOCUS_CHANGED") and "focus"
        or (event == "UNIT_PET") and "pet" or "target"
    for _, lane in pairs(lanes) do
        if lane.unit == want then
            if not (ns.CustomGroups and ns.CustomGroups.testMode) then
                lane.container:SetShown(LaneVisOK(lane))
            end
            lane.container:SetUnit(want)
            if lane.container.UpdateAllAuras then lane.container:UpdateAllAuras() end
        end
        if lane.unitT == want and lane.containerT then
            if not (ns.CustomGroups and ns.CustomGroups.testMode) then
                lane.containerT:SetShown(LaneVisOKT(lane))
            end
            lane.containerT:SetUnit(want)
            if lane.containerT.UpdateAllAuras then lane.containerT:UpdateAllAuras() end
        end
        if lane.unitG == want then
            lane.ghost:SetUnit(want)
            if lane.ghost.UpdateAllAuras then lane.ghost:UpdateAllAuras() end
        end
        for _, p in pairs(lane.pins or {}) do
            if p.unit == want then
                if not (ns.CustomGroups and ns.CustomGroups.testMode) then
                    p.c:SetShown((p.on and SideVisOK(p.unit, p.harm, p.harm)) and true or false)
                end
                p.c:SetUnit(want)
                if p.c.UpdateAllAuras then p.c:UpdateAllAuras() end
            end
        end
    end
end)

local function DumpVal(v)
    if issecretvalue and issecretvalue(v) then return "secret" end
    return tostring(v)
end

ns.SlashCommand("lane", function()
    local CG = ns.CustomGroups
    print(("|cFF8080FFtuilane|r testMode=%s pendingSync=%s assistOK=%s combat=%s"):format(
        tostring(CG and CG.testMode or false), tostring(pendingSync),
        tostring(playerAssistOK), tostring(InCombatLockdown())))
    if not (CG and CG.GetGroups) then print("  no CustomGroups") return end
    for _, g in ipairs(CG.GetGroups()) do
        local frame = _G["TUI_CustomGroup" .. g.id]
        local lane = lanes[g.id]
        local entries = A.Entries(g)
        local si = 0
        for _, e in ipairs(entries) do if e.def.iconDB then si = si + 1 end end
        local keys = 0
        if lane then for _ in pairs(lane.keys) do keys = keys + 1 end end
        print(("  g%d '%s' en=%s entries=%d(si=%d) frameShown=%s growth=%s"):format(
            g.id, tostring(g.name), tostring(g.enabled),
            #entries, si, tostring(frame and frame:IsShown()), tostring(g.growth)))
        -- the grid in front of the lane: spells, items, timers, totems, missing slots
        local grid = {}
        for _, e in ipairs((CG.GridEntries and CG.GridEntries(g.id)) or {}) do
            local t = e.kind == "timer" and ns.Timers and ns.Timers.GetByID and ns.Timers.GetByID(e.id)
            local nm = (t and ("timer " .. tostring(t.spellID and C_Spell.GetSpellName(t.spellID) or t.itemID or t.kind)))
                or (e.kind == "item" and C_Item.GetItemNameByID and C_Item.GetItemNameByID(e.id))
                or (type(e.id) == "number" and C_Spell.GetSpellName(e.id)) or ""
            grid[#grid + 1] = ("%s:%s %s"):format(e.kind, tostring(e.id), nm)
        end
        if #grid > 0 then print("    grid: " .. table.concat(grid, ", ")) end
        if lane then
            print(("    lane keys=%d unit=%s shown=%s visOK=%s pureH=%s hasH=%s tShown=%s tVisOK=%s"):format(
                keys, tostring(lane.unit),
                DumpVal(lane.container and lane.container:IsShown()),
                tostring(LaneVisOK(lane)),
                tostring(lane.pureHarmful), tostring(lane.hasHarmful),
                DumpVal(lane.containerT and lane.containerT:IsShown()),
                tostring(LaneVisOKT(lane))))
        elseif si > 0 or #entries > 0 then
            print("    NO LANE (never synced)")
        end
        -- what each entry matches; * = that aura is on you right now
        for _, e in ipairs(entries) do
            local ids = {}
            for id in pairs(e.def.spells or {}) do
                -- restricted auras make the lookup throw in combat
                local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, id)
                ids[#ids + 1] = ("%d %s%s"):format(id, C_Spell.GetSpellName(id) or "?", (ok and aura) and "*" or "")
            end
            table.sort(ids)
            print(("    %s %s@%s%s: %s"):format(e.key, e.def.kind or "HELPFUL", e.def.unit or "player",
                e.def.filterToken and ("|" .. e.def.filterToken) or "", table.concat(ids, ", ")))
        end
    end
end)
