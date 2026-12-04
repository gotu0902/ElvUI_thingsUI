local _, ns = ...
local TUI = ns.TUI
local E   = ns.E
local LSM = ns.LSM

ns.CustomGroups = ns.CustomGroups or {}
local M = ns.CustomGroups

local groupState = {}
local QueueLayout

local GetCurrentSpecID = ns.CurrentSpecID

local function GetCurrentClassFile()
    local _, cf = UnitClass("player")
    return cf or "PRIEST"
end

function M.VisibilityOK(group)
    return ns.Visibility.Shown(group and group.visibility)
end

function M.SlotPoint(frame, slotIndex)
    local S = frame and frame._tuiSlot
    if not S then return nil end
    if S.center then
        local tll = (S.perLine > 0) and S.perLine or math.max(S.n, 1)
        local rows = (S.n > 0) and math.ceil(S.n / tll) or 0
        local cross = (S.out or 0) + rows * (S.crossDim + S.sp)
        if S.horizontal then return S.pt, 0, cross * S.crossSign end
        return S.pt, cross * S.crossSign, 0
    end
    local tll = (S.perLine > 0) and S.perLine or (slotIndex + 1)
    local along = (S.out or 0) + (slotIndex % tll) * (S.alongDim + S.sp)
    local cross = (S.out or 0) + math.floor(slotIndex / tll) * (S.crossDim + S.sp)
    if S.horizontal then return S.pt, along * S.alongSign, cross * S.crossSign end
    return S.pt, cross * S.crossSign, along * S.alongSign
end

function M.NextFreeSlot(group, frame)
    local S = frame and frame._tuiSlot
    return (S and S.n) or 0
end

local function GetDB()
    return E.db.thingsUI and E.db.thingsUI.customGroups
end

local DefaultGroup = ns.Defaults.Group
M.DefaultGroup = DefaultGroup

local OLD_FLAT_KEYS = {
    "enabled", "iconSize", "spacing", "growth", "columns",
    "hideZeroCharges", "qualityBorder",
    "fleetingMarker", "fleetingBorderSize", "fleetingBorderInset", "fleetingBorderColor", "fleetingBorderStroke",
    "scopeOrder", "anchorFrame", "anchorPoint", "anchorRelativePoint", "anchorXOffset", "anchorYOffset",
    "text", "global", "classes", "specs",
}
local function CarryOldFlat(g, db)
    local any = false
    for _, k in ipairs(OLD_FLAT_KEYS) do
        local v = rawget(db, k)
        if v ~= nil then g[k] = v; any = true; db[k] = nil end
    end
    return any
end

local function EnsureDB()
    local db = GetDB()
    if not db then return nil end
    if not db.groups then db.groups = {} end
    if not db.nextID then db.nextID = 1 end
    if not db._migratedMulti then
        db._migratedMulti = true
        if #db.groups == 0 then
            local g = DefaultGroup(db.nextID, "Group 1")
            db.nextID = db.nextID + 1
            CarryOldFlat(g, db)
            db.groups[1] = g
        end
    end
    -- a group border sits inside the icon (as in WeakAuras); undo the short-lived outside move
    for _, g in ipairs(db.groups) do
        if g._borderOut then
            g._borderOut = nil
            if g.showBorder then g.borderInset = (g.borderInset or 0) - (g.borderSize or 1) end
        end
    end
    return db
end
M.EnsureDB = EnsureDB

local function GetGroups()
    local db = EnsureDB()
    return db and db.groups or {}
end
M.GetGroups = GetGroups

local function GroupByID(id)
    for _, g in ipairs(GetGroups()) do if g.id == id then return g end end
end
M.GroupByID = GroupByID

function M.GetScopeRoot(group, scope, key, create)
    if not group then return nil end
    local root
    if scope == "global" then
        if create then group.global = group.global or {} end
        root = group.global
    elseif scope == "class" then
        group.classes = group.classes or {}
        key = key or GetCurrentClassFile()
        if create then group.classes[key] = group.classes[key] or {} end
        root = group.classes[key]
    else
        group.specs = group.specs or {}
        if not key then local id = GetCurrentSpecID(); key = (id ~= 0) and id or 1 end
        key = tostring(key)
        if create then group.specs[key] = group.specs[key] or {} end
        root = group.specs[key]
    end
    if create and root then
        root.spells = root.spells or {}
        root.items  = root.items  or {}
        root.auras  = root.auras  or {}
    end
    return root
end

local H = ns.CDHelpers
local SetCooldown                 = H.SetCooldownFromDuration
local SetDesat                    = H.SetDesat
local UpdateSpellIconDesaturation = H.SpellDesat

local function UpdateSpellIcon(btn)
    local id = btn._id
    if not id then return end
    local charges = C_Spell.GetSpellCharges(id)
    if charges and (charges.maxCharges or 0) > 1 then
        if btn.count then btn.count:SetText(C_Spell.GetSpellDisplayCount and C_Spell.GetSpellDisplayCount(id) or charges.currentCharges) end
        SetCooldown(btn.cooldown, C_Spell.GetSpellChargeDuration and C_Spell.GetSpellChargeDuration(id))
    else
        if btn.count then btn.count:SetText("") end
        SetCooldown(btn.cooldown, C_Spell.GetSpellCooldownDuration and C_Spell.GetSpellCooldownDuration(id))
    end
    UpdateSpellIconDesaturation(btn, id)
    H.ApplyCastLook(btn, id)
end

-- Spell Editor > Show follows the spell into its group: out of the grid, the rest closes up
local function SpellShown(id)
    if M.testMode then return true end
    local CI = ns.CDMIcons
    local o = CI and CI.SpellRuleFor and CI.SpellRuleFor(id)
    if not o then return true end
    if o.visibility and not ns.Visibility.Shown(o.visibility) then return false end
    if o.cdState and CI.CDStateHides(id, o.cdState) then return false end
    return true
end

local function ResolveItemID(id)
    if id == 5512 or id == 224464 then
        local _, cf = UnitClass("player")
        if cf == "WARLOCK" then
            local knows = C_SpellBook and C_SpellBook.IsSpellKnown and C_SpellBook.IsSpellKnown(386689)
            return knows and 224464 or 5512
        end
    end
    return id
end

-- best first: Fleeting gold, gold, Fleeting silver, silver (where they exist)
local POTION_GROUPS = (ns.FV and ns.FV.POTION_GROUPS) or {
    { 245916, 241300, 245917, 241301 },  -- Lightfused Mana Potion
    { 245904, 241294, 245905, 241295 },  -- Potion of Devoured Dreams
    { 245902, 241288, 245903, 241289 },  -- Potion of Recklessness
    { 245898, 241308, 245897, 241309 },  -- Light's Potential
    { 271884, 271883 },                  -- Concentrated Silvermoon Health Potion (no Fleeting)
    { 245918, 241304, 245919, 241305 },  -- Silvermoon Health Potion
    { 245910, 241292, 245911, 241293 },  -- Draught of Rampant Abandon
    { 274764, 271887, 274763, 271886 },  -- Liquid Luster
    { 274765, 271890, 271889 },          -- Alluring Nostrum (no Fleeting silver)
    { 245901, 241296, 245900, 241297 },  -- Potion of Zealotry
}
-- the Fleeting versions by ID: not every potion has them, so never by position
local FLEETING_IDS = ns.FV and {} or {
    245916, 245917, 245904, 245905, 245902, 245903, 245898, 245897,
    245918, 245919, 245910, 245911, 274764, 274763, 274765, 245901, 245900,
}
local POTION_OF = {}
local FLEETING  = {}
for gi, grp in ipairs(POTION_GROUPS) do
    for _, id in ipairs(grp) do POTION_OF[id] = gi end
end
for _, id in ipairs(FLEETING_IDS) do FLEETING[id] = true end
M.POTION_OF = POTION_OF
M.FLEETING  = FLEETING
M.POTION_GROUPS = POTION_GROUPS

local function PickBestOwnedPotion(gi)
    local grp = POTION_GROUPS[gi]; if not grp then return nil end
    for _, id in ipairs(grp) do
        if (C_Item.GetItemCount(id) or 0) > 0 then return id end
    end
    return grp[1]
end

local function ParseQualityAtlasFromLink(link)
    if type(link) ~= "string" then return end
    return link:match("|A:(Professions%-[^:|]-Tier%d+):")
        or link:match("(Professions%-Icon%-Quality%-%d+%-Tier%d+)")
        or link:match("(Professions%-Icon%-Quality%-Tier%d+)")
end

local function ResolveItemQualityAtlas(id)
    if not id then return end
    local _, link = C_Item.GetItemInfo(id)
    local fromLink = ParseQualityAtlasFromLink(link)
    if fromLink then return fromLink end
    local rank
    if C_TradeSkillUI then
        local info = link or id
        if C_TradeSkillUI.GetItemCraftedQualityByItemInfo then
            rank = C_TradeSkillUI.GetItemCraftedQualityByItemInfo(info)
        end
        if not rank and C_TradeSkillUI.GetItemReagentQualityByItemInfo then
            rank = C_TradeSkillUI.GetItemReagentQualityByItemInfo(info)
        end
    end
    if not rank or rank <= 0 then return end
    local expansionID = select(15, C_Item.GetItemInfo(id))
    if expansionID == 11 then
        return "Professions-Icon-Quality-12-Tier" .. rank .. "-Small"
    end
    return "Professions-Icon-Quality-Tier" .. rank .. "-Small"
end

local function ApplyQualityAtlas(btn, id)
    local q = btn.QualityAtlas
    if not q then return end
    local g = btn._group
    if not (g and g.qualityBorder) then q:Hide(); return end
    local atlas = ResolveItemQualityAtlas(id)
    if not atlas then q:Hide(); return end
    local sz = math.max(6, math.floor((btn:GetWidth() or 36) * (g.qualityScale or 0.42)))
    local pt = g.qualityPoint or "TOPLEFT"
    q:ClearAllPoints()
    q:SetPoint(pt, btn, pt, g.qualityXOffset or 0, g.qualityYOffset or 0)
    q:SetSize(sz, sz)
    q:SetAtlas(atlas)
    if btn.QualityFrame then
        local L = btn:GetFrameLevel()
        if btn.cooldown then btn.cooldown:SetFrameLevel(L + 3) end
        btn.QualityFrame:SetFrameStrata(btn:GetFrameStrata() or "MEDIUM")
        btn.QualityFrame:SetFrameLevel((g.qualityLayer == "BEHIND") and (L + 1) or (L + 11))
    end
    q:Show()
end

local BLACK3 = { r = 0, g = 0, b = 0, a = 1 }
local function Ring3(f, anchor, sz, ins, c)
    if not f._tuiRing then
        f:SetBackdrop(nil)
        f._tuiRing = {}
        for i = 1, 4 do f._tuiRing[i] = f:CreateTexture(nil, "OVERLAY") end
    end
    f:ClearAllPoints()
    f:SetAllPoints(anchor)
    ns.AuraLane.EdgeRing(f, f._tuiRing, sz, ins, c)
    f:Show()
end
local function DrawStroke3(bd, inner, outer, anchor, size, inset, bc, stroke)
    if not (bd and ns.AuraLane and ns.AuraLane.EdgeRing) then return end
    Ring3(bd, anchor, size, inset, bc)
    if stroke then
        Ring3(inner, anchor, 1, inset + size, BLACK3)
        Ring3(outer, anchor, 1, inset - 1, BLACK3)
    elseif inner then
        inner:Hide(); outer:Hide()
    end
end

local function ApplyFleetingBorder(btn, id)
    local bd, inner, outer = btn.FleetingBorder, btn.FleetingBorderInner, btn.FleetingBorderOuter
    if not bd then return end
    local g = btn._group
    if not (g and g.fleetingMarker and FLEETING[id]) then
        bd:Hide(); inner:Hide(); outer:Hide(); return
    end
    DrawStroke3(bd, inner, outer, btn,
        g.fleetingBorderSize or 2, g.fleetingBorderInset or 0,
        g.fleetingBorderColor or { r = 0.2, g = 0.8, b = 1, a = 1 }, g.fleetingBorderStroke)
end

local function ApplyGroupBorder(btn)
    local bd, inner, outer = btn.tuiBorder, btn.tuiBorderInner, btn.tuiBorderOuter
    if not bd then return end
    local g = btn._group
    if not (g and g.showBorder) then
        bd:Hide(); inner:Hide(); outer:Hide(); return
    end
    DrawStroke3(bd, inner, outer, btn, g.borderSize or 1, g.borderInset or 0,
        g.borderColor or { r = 0, g = 0, b = 0, a = 1 }, g.borderStroke)
end

local USES_ITEMS = { [5512] = true, [224464] = true }  -- Healthstone / Demonic (Gluttony) Healthstone

local ItemCooldownChanged = H.ItemCooldownChanged
local ItemCooldown = H.ItemCooldown

local function UpdateItemIcon(btn, force)
    local id = btn._id
    if not id then return end
    if force or btn._styledItemID ~= id then
        local ready = true
        if btn.icon then
            local tex = select(10, C_Item.GetItemInfo(id))
            if tex then
                if btn._tex ~= tex then btn.icon:SetTexture(tex); btn._tex = tex end
            else
                ready = false
            end
        end
        ApplyQualityAtlas(btn, id)
        ApplyFleetingBorder(btn, id)
        btn._styledItemID = ready and id or nil
    end

    local usesItem = USES_ITEMS[id]
    local timer = ns.Timers and btn._group and ns.Timers.FindItemTimer(id, btn._group.id)
    local count = usesItem and C_Item.GetItemCount(id, false, true) or C_Item.GetItemCount(id)
    if btn.count then
        local show = usesItem and (count and count > 0) or (count and count > 1)
        if timer and ns.Timers.IsActive(timer) and not timer.showIdle then show = false end
        btn.count:SetText(show and tostring(count) or "")
    end
    local bStart, bDur
    if timer and ns.Timers.IsActive(timer) and timer.showCDTimer then bStart, bDur = ns.Timers.GetActiveBuff(timer, GetTime()) end

    local start, dur, active, real = ItemCooldown(id)
    if bStart then
        if ItemCooldownChanged(btn.cooldown, true, bStart, bDur) then btn.cooldown:SetCooldown(bStart, bDur) end
        if btn.icon and btn.icon.SetDesaturated then btn.icon:SetDesaturated(false) end
    elseif active and not (timer and ns.Timers.IsActive(timer) and timer.trackCooldown == false) then
        if ItemCooldownChanged(btn.cooldown, true, start, dur) then btn.cooldown:SetCooldown(start, dur) end
        if btn.icon and btn.icon.SetDesaturated then btn.icon:SetDesaturated(real) end
    else
        if ItemCooldownChanged(btn.cooldown, false, start, dur) then btn.cooldown:Clear() end
        if btn.icon and btn.icon.SetDesaturated then btn.icon:SetDesaturated(false) end
    end
    if btn.icon and btn.icon.SetVertexColor then
        if C_Item.IsUsableItem(id) then btn.icon:SetVertexColor(1, 1, 1) else btn.icon:SetVertexColor(0.5, 0.5, 0.5) end
    end
    if ns.TimersRender and ns.TimersRender.UpdateGlow then ns.TimersRender.UpdateGlow(btn, timer) end
end

local TimerActive = H.TimerActive
M.TimerActive = TimerActive

local function UpdateTimerGlow(btn, timer)
    if ns.TimersRender and ns.TimersRender.UpdateGlow then ns.TimersRender.UpdateGlow(btn, timer) end
end

local function UpdateTimerIcon(btn)
    local timer = ns.Timers and ns.Timers.GetByID(btn._id)
    if not timer then return end
    if btn.icon then
        local tex = ns.Timers.GetTexture(timer)
        if tex then btn.icon:SetTexture(tex) end
    end
    local now = GetTime()
    if btn.cooldown and btn.cooldown.SetReverse then
        btn.cooldown:SetReverse(false)
    end
    local bStart, bDur = ns.Timers.GetActiveBuff(timer, now)
    if bStart and timer.showCDTimer then
        if ItemCooldownChanged(btn.cooldown, true, bStart, bDur) then btn.cooldown:SetCooldown(bStart, bDur) end
        SetDesat(btn.icon, timer.desatRunning and 1 or 0)
    elseif timer.trackCooldown == false then
        if ItemCooldownChanged(btn.cooldown, false) then btn.cooldown:Clear() end
        SetDesat(btn.icon, 0)
    elseif timer.kind == "item" and timer.itemID then
        local start, dur, active, real = ItemCooldown(timer.itemID)
        if active then
            if ItemCooldownChanged(btn.cooldown, true, start, dur) then btn.cooldown:SetCooldown(start, dur) end
            SetDesat(btn.icon, real and 1 or 0)
        else
            if ItemCooldownChanged(btn.cooldown, false, start, dur) then btn.cooldown:Clear() end
            SetDesat(btn.icon, 0)
        end
    elseif timer.kind == "spell" and timer.spellID then
        SetCooldown(btn.cooldown, C_Spell.GetSpellCooldownDuration and C_Spell.GetSpellCooldownDuration(timer.spellID))
        UpdateSpellIconDesaturation(btn, timer.spellID)
    else
        btn.cooldown:Clear()
        SetDesat(btn.icon, 0)
    end
    if btn.count then btn.count:SetText("") end
    H.ApplyCastLook(btn, timer.kind == "spell" and timer.spellID)
    UpdateTimerGlow(btn, timer, now)
end

local function TrinketDestFor(slot)
    local db = E.db.thingsUI and E.db.thingsUI.cdmIcons
    local td = db and db.trinketDest
    return td and td[tostring(slot)]
end
M.TrinketDestFor = TrinketDestFor

local function UpdateTrinketIcon(btn)
    local itemID = GetInventoryItemID and GetInventoryItemID("player", btn._slot or 13)
    if btn._id ~= itemID then
        btn._id = itemID
        btn._styledItemID = nil
    end
    if not itemID then
        if btn.icon then btn.icon:SetTexture(134400) end
        if btn.cooldown then btn.cooldown:Clear() end
        if btn.count then btn.count:SetText("") end
        return
    end
    UpdateItemIcon(btn, false)
end

local function FindTotemIconDB(sid, groupID)
    local held = groupID and M.PassIcons(groupID)
    if held then
        for h = 2, #held, 2 do
            local idb = held[h]
            if idb.totemTimer and idb.spellID == sid then return idb end
        end
        return nil
    end
    local SBm = ns.SpecialBars
    if not (SBm and SBm.GetIconCount and SBm.GetIconDB) then return nil end
    for i = 1, SBm.GetIconCount() do
        local idb = SBm.GetIconDB("icon" .. i)
        if idb and idb.totemTimer and idb.spellID == sid and idb.customGroup == groupID then
            return idb
        end
    end
end

local function MissingMatch(d, sid, always)
    return d and d.spellID == sid and ((always and d.groupAlways) or (not always and d.showMissing)) and true or false
end

-- an Only When Missing or Always aura: just its icon (Always: grey, the aura draws on top)
local function UpdateMissingIcon(btn)
    local sid = btn._id
    local always = btn._type == "always"
    local idb
    local held = btn._group and M.PassIcons(btn._group.id)
    if held then
        for h = 2, #held, 2 do
            if MissingMatch(held[h], sid, always) then idb = held[h] break end
        end
    else
        local SBm = ns.SpecialBars
        for i = 1, ((SBm and SBm.GetIconCount and SBm.GetIconCount()) or 0) do
            local d = SBm.GetIconDB("icon" .. i)
            if MissingMatch(d, sid, always) then idb = d break end
        end
    end
    if btn.icon then
        local tex = (idb and idb.customIcon) or (C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(sid))
        if tex then btn.icon:SetTexture(tex) end
        btn.icon:SetDesaturated((not M.testMode and (always or (idb and idb.missingDesat))) and true or false)
    end
    if btn.cooldown then btn.cooldown:Clear() end
    if btn.count then btn.count:SetText("") end
end

local function UpdateTotemIcon(btn)
    local sid = btn._id
    local idb = FindTotemIconDB(sid, btn._group and btn._group.id)
    if btn.icon then
        local tex = C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(sid)
        if tex then btn.icon:SetTexture(tex) end
    end
    local start, dur
    if ns.Timers and ns.Timers.GetTotemState then start, dur = ns.Timers.GetTotemState(sid) end
    if not start and M.testMode then start, dur = GetTime() - 8, 30 end
    if btn.cooldown then
        -- a totem runs like an aura: the group's aura swipe settings
        local au = (btn._group and btn._group.auras) or {}
        if btn.cooldown.SetReverse then btn.cooldown:SetReverse(au.swipeInverse and true or false) end
        if btn.cooldown.SetDrawSwipe then btn.cooldown:SetDrawSwipe(au.swipe ~= false) end
        if btn.cooldown.SetHideCountdownNumbers then
            btn.cooldown:SetHideCountdownNumbers((idb and idb.showDuration == false) and true or false)
        end
        if start then btn.cooldown:SetCooldown(start, dur) else btn.cooldown:Clear() end
    end
    if btn.count then btn.count:SetText("") end
    local AL = ns.AuraLane
    if AL and AL.ApplyButtonFX then
        local r = btn._tuiFX
        if not r then r = {}; btn._tuiFX = r end
        local fx = (idb and AL.GlowOptsFor and AL.GlowOptsFor(nil, { iconDB = idb })) or {}
        fx.w = btn:GetWidth() or 36
        fx.h = btn:GetHeight() or 36
        AL.ApplyButtonFX(btn, r, fx)
    end
end

local function UpdateIcon(btn)
    if btn._type == "item" then UpdateItemIcon(btn, true)
    elseif btn._type == "trinket" then UpdateTrinketIcon(btn)
    elseif btn._type == "timer" then UpdateTimerIcon(btn)
    elseif btn._type == "totem" then UpdateTotemIcon(btn)
    elseif btn._type == "missing" or btn._type == "always" then UpdateMissingIcon(btn)
    else UpdateSpellIcon(btn) end
    ApplyGroupBorder(btn)
end

local function StyleIcon(btn)
    local S = E.GetModule and E:GetModule("Skins", true)
    if S and S.HandleIcon and btn.icon then S:HandleIcon(btn.icon, true) end
end

local function CreateIcon(gs, group, kind, id)
    if kind == "trinket" then gs.trinketIcons = gs.trinketIcons or {} end
    if kind == "totem" then gs.totemIcons = gs.totemIcons or {} end
    if kind == "missing" then gs.missingIcons = gs.missingIcons or {} end
    if kind == "always" then gs.alwaysIcons = gs.alwaysIcons or {} end
    local pool = (kind == "item") and gs.itemIcons
              or (kind == "timer") and gs.timerIcons
              or (kind == "trinket") and gs.trinketIcons
              or (kind == "totem") and gs.totemIcons
              or (kind == "missing") and gs.missingIcons
              or (kind == "always") and gs.alwaysIcons
              or gs.spellIcons
    if pool[id] then pool[id]._group = group; return pool[id] end

    local name = "TUI_CustomGroup" .. group.id .. "_" .. kind .. id
    local btn = CreateFrame("Button", name, gs.container)
    btn._type, btn._id, btn._group = kind, id, group
    if kind == "trinket" then
        btn._slot = id
        btn._id = nil
    end
    btn:EnableMouse(false)

    local icon = btn:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints(btn)
    btn.icon = icon

    local cd = CreateFrame("Cooldown", name .. "CD", btn, "CooldownFrameTemplate")
    cd:SetAllPoints(btn)
    cd:EnableMouse(false)
    if cd.SetDrawEdge then cd:SetDrawEdge(false) end
    if cd.SetHideCountdownNumbers then cd:SetHideCountdownNumbers(false) end
    btn.cooldown = cd
    btn.Cooldown = cd
    if kind == "timer" then

        cd:SetScript("OnCooldownDone", function()
            local t = ns.Timers and ns.Timers.GetByID(btn._id)
            if t and t.showIdle then
                UpdateIcon(btn)
            elseif QueueLayout then
                QueueLayout(false)
            end
        end)
    else

        cd:SetScript("OnCooldownDone", function()
            local t = ns.Timers and btn._group and ns.Timers.FindItemTimer(btn._id, btn._group.id)
            if t and ns.Timers.IsActive(t) and not t.showIdle and QueueLayout then
                QueueLayout(false)
            else
                UpdateIcon(btn)
            end
        end)
    end

    local blvl = btn:GetFrameLevel()
    btn.tuiBorder      = CreateFrame("Frame", nil, btn, "BackdropTemplate")
    btn.tuiBorderInner = CreateFrame("Frame", nil, btn, "BackdropTemplate")
    btn.tuiBorderOuter = CreateFrame("Frame", nil, btn, "BackdropTemplate")
    btn.tuiBorder:SetFrameLevel(blvl + 7)
    btn.tuiBorderInner:SetFrameLevel(blvl + 8)
    btn.tuiBorderOuter:SetFrameLevel(blvl + 8)
    btn.tuiBorder:Hide(); btn.tuiBorderInner:Hide(); btn.tuiBorderOuter:Hide()

    local hi = CreateFrame("Frame", nil, btn)
    hi:SetAllPoints(btn)
    hi:SetFrameLevel(btn:GetFrameLevel() + 10)
    btn.count = hi:CreateFontString(nil, "OVERLAY")
    btn.count:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -1, 1)
    btn.count:SetFont(STANDARD_TEXT_FONT, 12, "OUTLINE")

    if kind == "item" or kind == "trinket" then
        if kind == "item" then
            icon:SetTexture(select(10, C_Item.GetItemInfo(id)) or 134400)
        end

        btn.QualityFrame = CreateFrame("Frame", nil, btn)
        btn.QualityFrame:SetFrameLevel(btn:GetFrameLevel() + 11)
        btn.QualityAtlas = btn.QualityFrame:CreateTexture(nil, "OVERLAY")
        btn.QualityAtlas:Hide()
        local lvl = btn:GetFrameLevel()
        btn.FleetingBorder      = CreateFrame("Frame", nil, btn, "BackdropTemplate")
        btn.FleetingBorderInner = CreateFrame("Frame", nil, btn, "BackdropTemplate")
        btn.FleetingBorderOuter = CreateFrame("Frame", nil, btn, "BackdropTemplate")
        btn.FleetingBorder:SetFrameLevel(lvl + 5)
        btn.FleetingBorderInner:SetFrameLevel(lvl + 6)
        btn.FleetingBorderOuter:SetFrameLevel(lvl + 6)
        btn.FleetingBorder:Hide(); btn.FleetingBorderInner:Hide(); btn.FleetingBorderOuter:Hide()
    elseif kind == "timer" then
        local timer = ns.Timers and ns.Timers.GetByID(id)
        icon:SetTexture((timer and ns.Timers.GetTexture(timer)) or 134400)
    else
        icon:SetTexture((C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(id)) or 134400)
    end

    StyleIcon(btn)
    pool[id] = btn
    return btn
end

-- the grid button of an Always aura, while it has a slot
function M.PinButton(id, sid)
    local gs = groupState[id]
    if not (gs and gs.alwaysIcons) then return nil end
    for _, e in ipairs(gs.shown) do
        if e.kind == "always" and e.id == sid then return gs.alwaysIcons[sid] end
    end
end

-- /tui lane: what a group's grid holds right now ({ kind, id })
function M.GridEntries(id)
    local gs = groupState[id]
    return gs and gs.shown or {}
end

local function EnsureContainer(group)
    local gs = groupState[group.id]
    if gs and gs.container then return gs end
    gs = gs or { spellIcons = {}, itemIcons = {}, timerIcons = {}, shown = {} }
    groupState[group.id] = gs

    local cname = "TUI_CustomGroup" .. group.id
    local container = CreateFrame("Frame", cname, _G.UIParent)
    container:SetSize(80, 36)
    container:SetPoint("CENTER", _G.UIParent, "CENTER", 0, 0)
    gs.container = container

    -- ids repeat across profiles: the mover looks its group up by id, never keeps the table
    local id = group.id
    local ms = ns.MoverSync
    if ms and ms.CreateManaged then
        ms.CreateManaged(container, "TUI_CustomGroupMover" .. id, group.name or ("Custom Group " .. id), {
            configString  = "thingsUI,modulesTab,customGroups",
            shouldDisable = function() local g = GroupByID(id); return not (g and g.enabled) end,
            onSave = function(point, relPoint, x, y)
                local g = GroupByID(id)
                if not g then return end
                g.anchorPoint = point
                g.anchorRelativePoint = relPoint
                g.anchorXOffset = x
                g.anchorYOffset = y
                if QueueLayout then QueueLayout() end
                ns.NotifyChange()
            end,
            onNudge = function(dx, dy)
                ms.ShiftOffsets(GroupByID(id), dx, dy)
                if QueueLayout then QueueLayout() end
                ns.NotifyChange()
            end,
        })
    end
    return gs
end

local function HideGroupIcons(gs)
    for _, b in pairs(gs.spellIcons) do b:Hide() end
    for _, b in pairs(gs.itemIcons) do b:Hide() end
    if gs.timerIcons then for _, b in pairs(gs.timerIcons) do b:Hide() end end
    if gs.trinketIcons then for _, b in pairs(gs.trinketIcons) do b:Hide() end end
    if gs.totemIcons then for _, b in pairs(gs.totemIcons) do b:Hide() end end
    if gs.missingIcons then for _, b in pairs(gs.missingIcons) do b:Hide() end end
    if gs.alwaysIcons then for _, b in pairs(gs.alwaysIcons) do b:Hide() end end
    if gs.testIcons then for _, b in pairs(gs.testIcons) do b:Hide() end end
end

function M.ApplyIconSkin(btn, icon, crop, px)
    if not icon then return end
    if crop then icon:SetTexCoord(crop[1], crop[2], crop[3], crop[4])
    else icon:SetTexCoord(0, 1, 0, 1) end
    icon:ClearAllPoints()
    icon:SetAllPoints(btn)
    if btn._tuiSkinBg then btn._tuiSkinBg:Hide() end
    if px then
        if not icon.backdrop and icon.CreateBackdrop then icon:CreateBackdrop() end
        if icon.backdrop then icon.backdrop:Show() end
    elseif icon.backdrop then
        icon.backdrop:Hide()
    end
end

function M.SetTestMode(on)
    on = on and true or nil
    if M.testMode == on then return end
    M.testMode = on
    QueueLayout()
    if TUI.UpdateSpecialBars then TUI:UpdateSpecialBars() end
    if TUI.UpdateCustomBars then TUI:UpdateCustomBars() end
    if TUI.UpdateComboBars then TUI:UpdateComboBars() end
    if ns.CDMText and ns.CDMText.SetPreview then ns.CDMText.SetPreview(on) end
    if ns.CDMGlow and ns.CDMGlow.SetPreview then ns.CDMGlow.SetPreview(on) end
end

-- previews stay on while anything wants them: an options section, Blizzard's Cooldown Settings
local testReasons = {}
function M.SetTestReason(reason, on)
    testReasons[reason] = on and true or nil
    M.SetTestMode(next(testReasons) ~= nil)
end

-- the settings dialog, never the viewers: hooking those taints
local cvsHooked = false
local function HookCooldownSettings()
    local cvs = _G.CooldownViewerSettings
    if cvsHooked or not cvs then return end
    cvsHooked = true
    -- next frame: never do our work inside Blizzard's ShowUIPanel call
    cvs:HookScript("OnShow", function()
        C_Timer.After(0, function()
            if cvs:IsShown() and not InCombatLockdown() then M.SetTestReason("cdm", true) end
        end)
    end)
    cvs:HookScript("OnHide", function()
        C_Timer.After(0, function()
            if not cvs:IsShown() then M.SetTestReason("cdm", false) end
        end)
    end)
    if cvs:IsShown() and not InCombatLockdown() then M.SetTestReason("cdm", true) end
end
local cvsEv = CreateFrame("Frame")
cvsEv:RegisterEvent("PLAYER_ENTERING_WORLD")
cvsEv:RegisterEvent("ADDON_LOADED")
cvsEv:SetScript("OnEvent", function(self)
    HookCooldownSettings()
    if cvsHooked then self:UnregisterAllEvents() end
end)

local function RenderTestLane(gs, group, frame)
    local pool = gs.testIcons
    if not M.testMode then
        if pool then
            for _, f in ipairs(pool) do
                f:Hide()
                -- a hidden frame's animations keep running: stop the preview glow
                if f.fxr and f.fxr.on then ns.AuraLane.ApplyButtonFX(f, f.fxr, {}); f.fxr.on = nil end
            end
        end
        return
    end
    gs.testIcons = gs.testIcons or {}
    pool = gs.testIcons
    local S = frame._tuiSlot
    if not (S and ns.AuraLane) then return end

    local entries = ns.AuraLane.Entries(group)
    local sorted = ((group.auras and group.auras.sortMode) or "manual") ~= "manual"
    local sortedGlow = sorted and ns.AuraLane.SortGlowOptsFor
        and ns.AuraLane.SortGlowOptsFor(group) or nil
    local cap = tonumber(group.maxIcons) or 0
    local remaining = (sorted and cap > 0) and cap or nil
    local counts, lists, total = {}, {}, 0
    for ei, entry in ipairs(entries) do
        local sl = ns.AuraLane.SpellListUnique(entry.def)
        -- a filter collection has no list: its sample stands in
        if #sl == 0 and entry.def.preview then sl = { entry.def.preview } end
        lists[ei] = sl
        local n = entry.def.previewSkip and 0 or math.max(1, entry.def.max or 1)
        if #sl > 1 then n = math.min(n, #sl) end
        if remaining then
            n = math.min(n, remaining)
            remaining = remaining - n
        end
        counts[ei] = n
        total = total + n
    end

    local idx, slot = 0, M.NextFreeSlot(group, frame)
    for ei, entry in ipairs(entries) do
        local spells = lists[ei]
        for k = 1, counts[ei] do
            idx = idx + 1
            local f = pool[idx]
            if not f then
                f = CreateFrame("Frame", nil, frame)
                f.tex = f:CreateTexture(nil, "ARTWORK")
                if ns.AuraLane.NoSnap then ns.AuraLane.NoSnap(f.tex) end
                f.tex:SetAllPoints(f)
                pool[idx] = f
            end
            local sid = spells[((k - 1) % math.max(1, #spells)) + 1]
            local cidb = entry.def and entry.def.iconDB
            f.tex:SetTexture((cidb and cidb.customIcon) or (sid and C_Spell.GetSpellTexture(sid)) or 134400)
            f.tex:SetAlpha(0.9)
            M.ApplyIconSkin(f, f.tex, S.crop, S.skin)

            local AL = ns.AuraLane
            local idb = entry.def and entry.def.iconDB
            -- the same border the live aura gets (an Aura Icon's own sits outside, with its stroke)
            local bShow, bs, bi, bc, bstk = AL.LaneBorder(group, idb, entry.def)
            if bShow then
                if not f.border then
                    f.border = {}
                    for j = 1, 4 do f.border[j] = f:CreateTexture(nil, "OVERLAY") end
                end
                AL.EdgeRing(f, f.border, bs, bi, bc or { a = 1 })
                AL.StrokeRing(f, f, bs, bi, bstk)
            else
                if f.border then for j = 1, 4 do f.border[j]:Hide() end end
                AL.StrokeRing(f, f, 0, 0, false)
            end

            -- fake numbers
            local tc = AL.IconOverrideText(idb) or S.text or group.text or {}
            if not f.txtHost then
                f.txtHost = CreateFrame("Frame", nil, f)
                f.txtHost:SetAllPoints(f)
            end
            f.txtHost:SetFrameLevel(f:GetFrameLevel() + 10)
            local function stamp(key, shown, fontN, size, outline, col, point, xo, yo, txt)
                local fs = f[key]
                if fs and fs:GetParent() ~= f.txtHost then
                    fs:Hide()
                    fs = nil
                    f[key] = nil
                end
                if shown == false then
                    if fs then fs:Hide() end
                    return
                end
                if not fs then fs = f.txtHost:CreateFontString(nil, "OVERLAY"); f[key] = fs end
                local fontPath = (LSM and LSM:Fetch("font", fontN or "Expressway")) or STANDARD_TEXT_FONT
                E:SetFont(fs, fontPath, size or 12, outline or "OUTLINE")
                local c = col or {}
                fs:SetTextColor(c.r or 1, c.g or 1, c.b or 1)
                fs:ClearAllPoints()
                fs:SetPoint(point or "CENTER", f, point or "CENTER", xo or 0, yo or 0)
                fs:SetText(txt)
                fs:Show()
            end
            stamp("cdText", tc.showCooldown ~= false, tc.cooldownFont, tc.cooldownFontSize or 16,
                tc.cooldownFontOutline, tc.cooldownColor, tc.cooldownPoint or "CENTER",
                tc.cooldownXOffset, tc.cooldownYOffset, "12")
            if f.cntText then f.cntText:Hide() end
            stamp("stkText", tc.showStacks ~= false, tc.stacksFont, tc.stacksFontSize or 11,
                tc.stacksFontOutline, tc.stacksColor, tc.stacksPoint or "TOP",
                tc.stacksXOffset, tc.stacksYOffset, "3")

            local fx = sortedGlow
            if not fx and not sorted and AL.GlowOptsFor then
                fx = AL.GlowOptsFor(group, entry.def)
            end
            fx = fx or {}
            fx.w, fx.h = S.iw, S.ih
            fx.anchor = f.tex
            f.fxr = f.fxr or {}
            AL.ApplyButtonFX(f, f.fxr, fx)
            f.fxr.on = fx.style and true or nil

            ns.Pixel.SetSize(f, S.iw, S.ih)
            f:ClearAllPoints()
            if S.center then
                local tll = (S.perLine > 0) and S.perLine or math.max(total, 1)
                local baseTll = (S.perLine > 0) and S.perLine or math.max(S.n, 1)
                local baseRows = (S.n > 0) and math.ceil(S.n / baseTll) or 0
                local row = math.floor((idx - 1) / tll)
                local col = (idx - 1) % tll
                local widest = math.min(tll, total)
                local c = (col - (widest - 1) / 2) * (S.alongDim + S.sp)
                local cr = (baseRows + row) * (S.crossDim + S.sp) * S.crossSign
                local x, y
                if S.horizontal then x, y = c, cr else x, y = cr, -c end
                ns.Pixel.SetPoint(f, S.pt, frame, S.pt, x, y)
            else
                local pt, x, y = M.SlotPoint(frame, slot)
                ns.Pixel.SetPoint(f, pt, frame, pt, x, y)
            end
            f:Show()
            slot = slot + 1
        end
    end
    for k = idx + 1, #pool do
        local f = pool[k]
        f:Hide()
        if f.fxr and f.fxr.on then ns.AuraLane.ApplyButtonFX(f, f.fxr, {}); f.fxr.on = nil end
    end
end

local function PlayerHasRacial(id)
    if IsPlayerSpell(id) then return true end
    if id == 202719 then local _, race = UnitRace("player"); return race == "BloodElf" end
    return false
end
M.PlayerHasRacial = PlayerHasRacial

local function PlayerKnowsSpell(id)
    if IsPlayerSpell(id) then return true end
    local base = C_Spell.GetBaseSpell and C_Spell.GetBaseSpell(id)
    return (base and base ~= 0 and base ~= id and IsPlayerSpell(base)) or false
end

-- one ApplyAll pass reads the Aura Icons once: per group, its icons as key, db pairs
local passAt, passIcons, passEntries
local NO_ICONS = {}
-- a totem Aura Icon sits in a group (the last pass saw one): totem changes re-lay the groups
local groupsHoldTotems = false
local function BeginPass()
    passAt, passIcons, passEntries = GetTime(), {}, {}
    groupsHoldTotems = false
    local SB = ns.SpecialBars
    if not (SB and SB.GetIconCount and SB.GetIconDB) then return end
    for i = 1, SB.GetIconCount() do
        local key = "icon" .. i
        local idb = SB.GetIconDB(key)
        local g = idb and idb.customGroup
        if g ~= nil then
            local list = passIcons[g]
            if not list then list = {}; passIcons[g] = list end
            list[#list + 1] = key
            list[#list + 1] = idb
            if idb.totemTimer and idb.enabled then groupsHoldTotems = true end
        end
    end
end
local function EndPass() passAt, passIcons, passEntries = nil, nil, nil end

-- inside a pass (same frame): a group's Aura Icons, and a memo for its aura entries; nil outside
function M.PassIcons(gid)
    if not passIcons or passAt ~= GetTime() then return nil end
    return passIcons[gid] or NO_ICONS
end
function M.PassEntries()
    if not passEntries or passAt ~= GetTime() then return nil end
    return passEntries
end

local function ByLayoutIndex(a, b)
    if a.li == b.li then return tostring(a.id) < tostring(b.id) end
    return a.li < b.li
end

local _seen = {}
local function TimerInScope(t, scope)
    local s = t.groupScope or "global"
    if scope == "global" then return s == "global" end
    if scope == "spec"   then return type(s) == "number" and s == GetCurrentSpecID() end
    local _, cf = UnitClass("player")
    return s == cf
end

local function CollectScopeInto(group, scope, root, shown)
    local hideZero = group.hideZeroCharges
    local list = {}
    if root then
        for id, d in pairs(root.spells or {}) do
            local isRacial = ns.RacialSet and ns.RacialSet[id]
            local known = isRacial and PlayerHasRacial(id) or (not isRacial and PlayerKnowsSpell(id))
            if d and d.enabled ~= false and not _seen["s" .. id] and known and C_Spell.GetSpellInfo(id)
                and SpellShown(id) then
                _seen["s" .. id] = true
                list[#list + 1] = { kind = "spell", id = id, li = d.layoutIndex or 999 }
            end
        end
        local groupBest = {}
        for id, d in pairs(root.items or {}) do
            if d and d.enabled ~= false then
                local eid = ResolveItemID(id)
                local gi = POTION_OF[eid]
                if gi then
                    local li = d.layoutIndex or 999
                    local g = groupBest[gi]
                    if not g then groupBest[gi] = { li = li } elseif li < g.li then g.li = li end
                elseif not _seen["i" .. eid] and C_Item.GetItemInfo(eid)
                       and not (hideZero and (C_Item.GetItemCount(eid) or 0) <= 0)
                       and not (ns.Timers and ns.Timers.FindItemTimer and ns.Timers.FindItemTimer(eid, group.id)) then
                    _seen["i" .. eid] = true
                    list[#list + 1] = { kind = "item", id = eid, li = d.layoutIndex or 999 }
                end
            end
        end
        for gi, g in pairs(groupBest) do
            if not _seen["g" .. gi] then
                local repId = PickBestOwnedPotion(gi)
                if repId and C_Item.GetItemInfo(repId)
                   and not (hideZero and (C_Item.GetItemCount(repId) or 0) <= 0)
                   and not (ns.Timers and ns.Timers.FindItemTimer and ns.Timers.FindItemTimer(repId, group.id)) then
                    _seen["g" .. gi] = true
                    list[#list + 1] = { kind = "item", id = repId, li = g.li }
                end
            end
        end
    end
    if ns.Timers then
        local now = GetTime()
        for _, t in ipairs(ns.Timers.GetTimers()) do
            if ns.Timers.IsActive(t) and t.destination == group.id and TimerInScope(t, scope)
               and (t.showIdle or TimerActive(t, now) or M.testMode) then
                local li = t.groupOrder or 10000
                if t.kind == "item" and t.itemID then
                    if not _seen["i" .. t.itemID] then
                        _seen["i" .. t.itemID] = true
                        list[#list + 1] = { kind = "item", id = t.itemID, li = li }
                    end
                else
                    list[#list + 1] = { kind = "timer", id = t.id, li = li }
                end
            end
        end
    end

    if scope == "spec" and ns.SpecialBars and ns.SpecialBars.GetIconCount and ns.SpecialBars.GetIconDB then
        local SBm = ns.SpecialBars
        local held = M.PassIcons(group.id)
        local n = held and #held / 2 or SBm.GetIconCount()
        for i = 1, n do
            local idb
            if held then idb = held[i * 2] else idb = SBm.GetIconDB("icon" .. i) end
            if idb and idb.enabled and idb.spellID and idb.customGroup == group.id and idb.totemTimer then
                if ns.Timers and ns.Timers.RegisterTotemSpell then ns.Timers.RegisterTotemSpell(idb.spellID) end
                local active = ns.Timers and ns.Timers.GetTotemState and ns.Timers.GetTotemState(idb.spellID)
                if (active or M.testMode) and not _seen["t" .. idb.spellID] then
                    _seen["t" .. idb.spellID] = true
                    list[#list + 1] = { kind = "totem", id = idb.spellID, li = idb.customGroupOrder or 20000 }
                end
            elseif idb and idb.enabled and idb.spellID and idb.customGroup == group.id and idb.groupAlways
                and not idb.showMissing and SBm.SpellLearned(idb.spellID) then
                -- Always: a slot that stays, its aura draws on top of it
                local vis
                if M.testMode then vis = ns.Visibility.PreviewShown(idb.visibility)
                else vis = ns.Visibility.Shown(idb.visibility) end
                if vis and not _seen["m" .. idb.spellID] then
                    _seen["m" .. idb.spellID] = true
                    list[#list + 1] = { kind = "always", id = idb.spellID, li = idb.customGroupOrder or 20000 }
                end
            elseif idb and idb.enabled and idb.spellID and idb.customGroup == group.id and idb.showMissing
                and SBm.SpellLearned(idb.spellID) then
                -- Only When Missing: a slot of its own while the aura is down
                -- its own Visibility rules decide too (it's our button, so in combat as well)
                if ((M.testMode and ns.Visibility.PreviewShown(idb.visibility))
                    or (not SBm.MissingUp(idb) and ns.Visibility.Shown(idb.visibility)))
                    and not _seen["m" .. idb.spellID] then
                    _seen["m" .. idb.spellID] = true
                    list[#list + 1] = { kind = "missing", id = idb.spellID, li = idb.customGroupOrder or 20000 }
                end
            end
        end
    end

    if scope == "global" then
        for _, slot in ipairs({ 13, 14 }) do
            local d = TrinketDestFor(slot)
            local hidden = ns.CDMIcons and ns.CDMIcons.TrinketHidden and ns.CDMIcons.TrinketHidden(slot)
            if d and d.group == group.id and not hidden then
                list[#list + 1] = { kind = "trinket", id = slot, li = d.order or 15000 }
            end
        end
    end
    table.sort(list, ByLayoutIndex)
    for _, e in ipairs(list) do
        shown[#shown + 1] = { kind = e.kind, id = e.id }
    end
end

local function CollectEntries(group, shown)
    for i = #shown, 1, -1 do shown[i] = nil end
    wipe(_seen)
    local order = group.scopeOrder or { "global", "class", "spec" }
    for _, scope in ipairs(order) do
        CollectScopeInto(group, scope, M.GetScopeRoot(group, scope, nil, false), shown)
    end
end

local function ApplyGroup(group, force)
    local gs = EnsureContainer(group)
    if ns.MoverSync and ns.MoverSync.SetManagedLabel then
        ns.MoverSync.SetManagedLabel("TUI_CustomGroupMover" .. group.id, group.name or ("Custom Group " .. group.id))
    end
    local frame = gs.container
    ns.STRATA.Apply(frame, group.frameStrata, group.frameLevel)

    if not group.enabled then
        gs._applied = false
        HideGroupIcons(gs)
        if ns.AuraLane then ns.AuraLane.Release(group.id) end
        frame:Hide()
        return
    end

    local CDM_KEY = {
        EssentialCooldownViewer = "essential",
        UtilityCooldownViewer   = "utility",
        BuffIconCooldownViewer  = "buffIcon",
    }
    local mscale, m_iw, m_ih, m_sp = 1
    local m_zoom, m_lock, m_text
    if group.matchAnchorIcons then
        local af0 = group.anchorFrame or ""
        local vname = af0:match("^CDMTAIL_(.+)") or (CDM_KEY[af0] and af0)
        local proxy = vname and ns.CDMIcons and ns.CDMIcons.ProxyForName
            and ns.CDMIcons.ProxyForName(vname)
        if proxy then
            local cdm = E.db.thingsUI and E.db.thingsUI.cdmIcons
            local vdb = cdm and cdm[CDM_KEY[vname]]
            mscale = proxy:GetScale() or 1

            local pad = ns.CDM_SPACING_INSET or 2
            m_iw = proxy._tuiLastIconW or (vdb and vdb.overrideSize and vdb.iconWidth) or nil
            m_ih = proxy._tuiLastIconH or (vdb and vdb.overrideSize and vdb.iconHeight) or m_iw
            if m_iw then
                m_ih = m_ih or m_iw
                m_sp = ((vdb and vdb.spacing) or 0) + pad
                m_zoom = tonumber(vdb and vdb.iconZoom) or 0
                m_lock = (vdb and vdb.iconLockAspectRatio) ~= false
                m_text = vdb and vdb.text or nil
            end
        end
    end
    if math.abs((frame:GetScale() or 1) - mscale) > 0.001 then
        frame:SetScale(mscale)
        if frame.mover then frame.mover:SetScale(mscale) end
    end

    local iw = m_iw or group.iconWidth or group.iconSize or 36
    local ih = m_ih or ((group.squareIcon ~= false) and iw or (group.iconHeight or iw))
    -- the border sits inside the icon; pushed out (negative Inset) it gets room, so Spacing
    -- always counts from border to border
    local out = 0
    if group.showBorder and not m_iw then
        out = math.max(0, -(group.borderInset or 0))
    end
    local sp     = (m_sp or group.spacing or 2) + 2 * out
    local growth = group.growth or "RIGHT"
    local perLine = math.max(0, math.floor(group.columns or 0))
    local crop, skinPx
    do
        local zoom, lockA
        if m_iw then
            zoom, lockA = m_zoom or 0, m_lock
            skinPx = ns.Pixel.Size(frame)
        else
            zoom, lockA = tonumber(group.iconZoom) or 0, true
        end
        if zoom > 0 or (lockA and iw ~= ih) then
            local base = 1 - zoom * 2
            local xC, yC = base, base
            if lockA and iw > 0 and ih > 0 then
                local ratio = iw / ih
                if ratio > 1 then yC = xC / ratio elseif ratio < 1 then xC = yC * ratio end
            end
            local l, t = (1 - xC) / 2, (1 - yC) / 2
            crop = { l, 1 - l, t, 1 - t }
        end
    end

    CollectEntries(group, gs.shown)

    local cap = tonumber(group.maxIcons) or 0
    if cap > 0 then
        for i = #gs.shown, cap + 1, -1 do
            gs.shown[i] = nil
        end
    end

    local parts = {}
    for i, e in ipairs(gs.shown) do parts[i] = e.kind .. e.id end
    local sig = table.concat(parts, ",") .. "|" .. table.concat({
        iw, ih, sp, growth, perLine, tostring(group.wrapDir), mscale,
        tostring(m_zoom), tostring(m_lock), tostring(group.iconZoom),
        tostring(group.anchorFrame), tostring(group.anchorFrameCustom),
        tostring(group.anchorPoint), tostring(group.anchorRelativePoint),
        tostring(group.anchorXOffset), tostring(group.anchorYOffset),
    }, "|")
    if not force and not M.testMode and gs._applied and gs._applySig == sig then
        for _, e in ipairs(gs.shown) do UpdateIcon(CreateIcon(gs, group, e.kind, e.id)) end
        local visible = M.VisibilityOK(group)
        local lane = ns.AuraLane and ns.AuraLane.HasSets(group)
        frame:SetShown((visible and (#gs.shown > 0 or lane)) and true or false)
        return
    end

    HideGroupIcons(gs)
    local btns = {}
    for _, e in ipairs(gs.shown) do
        local btn = CreateIcon(gs, group, e.kind, e.id)
        local t = m_text or group.text or {}
        local cc = t.countColor or {}
        local ssig = table.concat({ tostring(iw), tostring(ih), tostring(skinPx),
            crop and (crop[1] .. "," .. crop[3]) or "", tostring(frame:GetFrameStrata()),
            tostring(t.countFont), tostring(t.countFontSize), tostring(t.countFontOutline),
            tostring(t.countPoint), tostring(t.countXOffset), tostring(t.countYOffset),
            tostring(t.showCount), tostring(cc.r), tostring(cc.g), tostring(cc.b) }, "|")
        if btn._tuiStyleSig ~= ssig or btn:GetParent() ~= frame then
            btn._tuiStyleSig = ssig
            if btn:GetParent() ~= frame then btn:SetParent(frame) end
            btn:SetFrameStrata(frame:GetFrameStrata() or "MEDIUM")
            ns.Pixel.SetSize(btn, iw, ih)
            M.ApplyIconSkin(btn, btn.icon, crop, skinPx)
            if btn.count then
                local font = (LSM and LSM:Fetch("font", t.countFont or "Expressway")) or STANDARD_TEXT_FONT
                E:SetFont(btn.count, font, t.countFontSize or 12, t.countFontOutline or "OUTLINE")
                btn.count:SetTextColor(cc.r or 1, cc.g or 1, cc.b or 1)
                local pt = t.countPoint or "BOTTOMRIGHT"
                btn.count:ClearAllPoints()
                btn.count:SetPoint(pt, btn, pt, t.countXOffset or 0, t.countYOffset or 0)
                btn.count:SetShown(t.showCount ~= false)
            end
        end
        UpdateIcon(btn)
        btns[#btns + 1] = btn
    end

    local n = #btns
    local lineLen = (perLine > 0) and perLine or n
    if lineLen < 1 then lineLen = 1 end
    local centered = (growth == "CENTERED_H" or growth == "CENTERED_V")
    local horizontal = (growth == "LEFT" or growth == "RIGHT" or growth == "CENTERED_H")
    local wrapDir = group.wrapDir or (horizontal and "DOWN" or "RIGHT")
    local pt, alongSign, crossSign
    if centered then
        if horizontal then
            alongSign = 1
            if wrapDir == "UP" then pt, crossSign = "BOTTOM", 1 else pt, crossSign = "TOP", -1 end
        else
            alongSign = -1
            if wrapDir == "LEFT" then pt, crossSign = "RIGHT", -1 else pt, crossSign = "LEFT", 1 end
        end
    elseif horizontal then
        local h = (growth == "LEFT") and "RIGHT" or "LEFT"
        alongSign = (growth == "LEFT") and -1 or 1
        if wrapDir == "UP" then pt, crossSign = "BOTTOM" .. h, 1 else pt, crossSign = "TOP" .. h, -1 end
    else
        local v = (growth == "UP") and "BOTTOM" or "TOP"
        alongSign = (growth == "UP") and 1 or -1
        if wrapDir == "LEFT" then pt, crossSign = v .. "RIGHT", -1 else pt, crossSign = v .. "LEFT", 1 end
    end

    local alongDim = horizontal and iw or ih
    local crossDim = horizontal and ih or iw
    for i, btn in ipairs(btns) do
        btn:ClearAllPoints()
        local idx = i - 1
        local x, y
        if centered then
            local row = math.floor(idx / lineLen)
            local col = idx % lineLen
            local rowN = math.min(lineLen, n - row * lineLen)
            local c = (col - (rowN - 1) / 2) * (alongDim + sp)
            local cr = (out + row * (crossDim + sp)) * crossSign
            if horizontal then x, y = c, cr else x, y = cr, -c end
        else
            local along = out + (idx % lineLen) * (alongDim + sp)
            local cross = out + math.floor(idx / lineLen) * (crossDim + sp)
            if horizontal then x, y = along * alongSign, cross * crossSign
            else               x, y = cross * crossSign, along * alongSign end
        end
        ns.Pixel.SetPoint(btn, pt, frame, pt, x, y)
        btn:Show()
    end

    frame._tuiSlot = {
        pt = pt, sp = sp, iw = iw, ih = ih, n = n, perLine = perLine,
        horizontal = horizontal, alongDim = alongDim, crossDim = crossDim,
        alongSign = alongSign, crossSign = crossSign, center = centered,
        crop = crop, skin = skinPx, text = m_text, out = out,
    }

    local lines = (n > 0) and math.ceil(n / lineLen) or 1
    local alongCount = math.min(lineLen, math.max(n, 1))
    local alongPx = alongCount * alongDim + math.max(0, alongCount - 1) * sp + 2 * out
    local crossPx = lines * crossDim + math.max(0, lines - 1) * sp + 2 * out
    if horizontal then
        ns.Pixel.SetSize(frame, alongPx, crossPx)
    else
        ns.Pixel.SetSize(frame, crossPx, alongPx)
    end

    local af = group.anchorFrame or "UIParent"
    if af == "CUSTOM" then af = group.anchorFrameCustom or "UIParent" end
    local SB = ns.SpecialBars
    local target = (af ~= "UIParent")
        and ((SB and SB.ResolveAnchorTarget and SB.ResolveAnchorTarget(af, frame)))
        or nil
    local ox, oy = group.anchorXOffset or 0, group.anchorYOffset or 0
    if m_iw then
        local onePx = ns.Pixel.Size(frame)
        ox, oy = ox - onePx, oy + onePx
    end
    frame:ClearAllPoints()
    ns.Pixel.SetPoint(frame, group.anchorPoint or "CENTER", target or _G.UIParent,
        group.anchorRelativePoint or "CENTER", ox, oy)
    do
        -- swipe rect must land on grid
        local one = ns.Pixel.Size(frame)
        if one and one > 0 then
            for _, btn in ipairs(btns) do
                local cd = btn.cooldown
                local bl, bb = btn:GetLeft(), btn:GetBottom()
                if cd and bl and bb then
                    local fx = (bl / one - math.floor(bl / one)) * one
                    local fy = (bb / one - math.floor(bb / one)) * one
                    cd:ClearAllPoints()
                    cd:SetPoint("TOPLEFT", btn, "TOPLEFT", -fx, -fy)
                    cd:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -fx, -fy)
                end
            end
        end
    end

    local visible = M.VisibilityOK(group)
        or (M.testMode and (M.previewFocusID == group.id or ns.Visibility.PreviewShown(group.visibility)))
    local lane = ns.AuraLane and ns.AuraLane.HasSets(group)
    frame:SetShown((visible and (n > 0 or lane or M.testMode)) and true or false)
    if ns.AuraLane then ns.AuraLane.Sync(group, frame) end
    RenderTestLane(gs, group, frame)

    local textCfg = m_text or group.text
    if ns.CDMText and ns.CDMText.StyleChild and textCfg then
        for _, btn in ipairs(btns) do ns.CDMText.StyleChild(btn, textCfg) end
    end
    gs._applySig = sig
    gs._applied = true
end

-- what the enabled groups show on this character: their CDM copies are duplicates
local shownCache
local function BuildShownSets(keepAuras)
    local spells, trinkets = {}, {}
    for _, gs in pairs(groupState) do
        if gs._applied and gs.shown then
            for _, e in ipairs(gs.shown) do
                if e.kind == "spell" then spells[e.id] = true
                elseif e.kind == "trinket" then trinkets[e.id] = true end
            end
        end
    end
    if keepAuras and shownCache then return spells, trinkets, shownCache.auras end
    local auras = {}
    local AL = ns.AuraLane
    if AL and AL.Entries then
        for _, g in ipairs(GetGroups()) do
            if g.enabled then
                for _, e in ipairs(AL.Entries(g)) do
                    for id in pairs(e.def.spells or {}) do
                        local n = tonumber(id)
                        if n then auras[n] = true end
                    end
                    if e.def.filterToken then auras[e.def.filterToken] = true end
                end
            end
        end
    end
    return spells, trinkets, auras
end

local function Copy(t)
    local o = {}
    for k, v in pairs(t) do o[k] = v end
    return o
end

-- the last layout pass's answer, copied: callers add their own to it
function M.ShownSets()
    if not shownCache then return BuildShownSets(false) end
    return Copy(shownCache.spells), Copy(shownCache.trinkets), Copy(shownCache.auras)
end

local lastShownSig
local function NotifyShownChanged(force)
    -- in combat no setting or spec can change unless forced: the aura half stays
    local spells, trinkets, auras = BuildShownSets(InCombatLockdown() and not force)
    shownCache = shownCache or {}
    shownCache.spells, shownCache.trinkets, shownCache.auras = spells, trinkets, auras
    local keys = {}
    for id in pairs(spells) do keys[#keys + 1] = "s" .. id end
    for slot in pairs(trinkets) do keys[#keys + 1] = "t" .. slot end
    for id in pairs(auras) do keys[#keys + 1] = "a" .. id end
    table.sort(keys)
    local sig = table.concat(keys, ",")
    if sig == lastShownSig then return end
    lastShownSig = sig
    if ns.CDMIcons and ns.CDMIcons.QueuePassiveRebuild then ns.CDMIcons.QueuePassiveRebuild() end
    if ns.RacialsCDM and ns.RacialsCDM.Refresh then ns.RacialsCDM.Refresh() end
end

local function ApplyAll(force)
    BeginPass()
    local groups = GetGroups()
    local live = {}
    for _, g in ipairs(groups) do live[g.id] = true end
    for id, gs in pairs(groupState) do
        if not live[id] and gs.container then
            gs._applied = false
            HideGroupIcons(gs)
            gs.container:Hide()
            if ns.AuraLane and ns.AuraLane.Release then ns.AuraLane.Release(id) end
        end
    end
    for _, g in ipairs(groups) do ApplyGroup(g, force) end
    NotifyShownChanged(force)
    EndPass()
    if ns.MoverSync and ns.MoverSync.Queue then ns.MoverSync.Queue() end
end

M.ApplyAll = ApplyAll
local queued, queuedForce = false, false
QueueLayout = function(force)
    if force == nil then force = true end
    queuedForce = queuedForce or force
    if queued then return end
    queued = true
    C_Timer.After(0, function()
        local f = queuedForce
        queued, queuedForce = false, false
        M.ApplyAll(f)
    end)
end
M.QueueLayout = QueueLayout
ns.Visibility.OnChange(function() QueueLayout(false) end)

-- a timer cast lays the groups out again only when a timer lands in one
local function GroupHostsTimer()
    for _, t in ipairs(ns.Timers.GetTimers()) do
        if type(t.destination) == "number" then return true end
    end
    return false
end

local hostedTimer = false
if ns.Timers and ns.Timers.AddHostRefresh then
    -- also once after the last one left, so its icon goes
    ns.Timers.AddHostRefresh(function()
        local hosts = GroupHostsTimer()
        if hosts or hostedTimer then QueueLayout(false) end
        hostedTimer = hosts
    end)
end

if ns.Timers and ns.Timers.AddHostRepaint then
    local function TimerRepaint()
        local T, R = ns.Timers, ns.TimersRender
        if not (T and R) then return end
        local now = GetTime()
        local restructure = false
        for _, gs in pairs(groupState) do
            if gs.timerIcons then
                for _, b in pairs(gs.timerIcons) do
                    local t = T.GetByID(b._id)
                    if t then
                        if b:IsShown() then
                            R.Update(b, t)
                        elseif R.TimerActive(t, now) then
                            restructure = true
                        end
                    end
                end
            end
        end
        if restructure then QueueLayout(false) end
    end
    ns.Timers.AddHostRepaint(TimerRepaint)
end

if ns.Timers and ns.Timers.AddTotemCallback then
    ns.Timers.AddTotemCallback(function() if groupsHoldTotems and QueueLayout then QueueLayout(false) end end)
end

if ns.TimersRender and ns.TimersRender.RegisterGlowHost then
    ns.TimersRender.RegisterGlowHost(function()
        local T = ns.Timers
        if not T then return end
        for _, gs in pairs(groupState) do
            if gs.timerIcons then
                for _, b in pairs(gs.timerIcons) do
                    if b:IsShown() then
                        local t = T.GetByID(b._id)
                        if t then ns.TimersRender.UpdateGlow(b, t) end
                    end
                end
            end
            if gs.itemIcons then
                for _, b in pairs(gs.itemIcons) do
                    if b:IsShown() and b._group then
                        local t = T.FindItemTimer(b._id, b._group.id)
                        if t then ns.TimersRender.UpdateGlow(b, t) end
                    end
                end
            end
        end
    end)
end

local function RefreshSpell(spellID)
    for _, gs in pairs(groupState) do
        for _, b in pairs(gs.spellIcons) do
            if b._id == spellID and b:IsShown() then UpdateSpellIcon(b) end
        end
    end
end
local function RefreshSpellsAll()
    for _, gs in pairs(groupState) do
        for _, b in pairs(gs.spellIcons) do if b:IsShown() then UpdateSpellIcon(b) end end
    end
end
H.OnCastChange(RefreshSpellsAll)
local function RefreshItemsAll()
    for _, gs in pairs(groupState) do
        for _, b in pairs(gs.itemIcons) do if b:IsShown() then UpdateItemIcon(b) end end
    end
end
local chargesQueued = false
local function QueueChargesRefresh()
    if chargesQueued then return end
    chargesQueued = true
    C_Timer.After(0.1, function() chargesQueued = false; RefreshSpellsAll() end)
end

local _pendingCD = {}
local _cdThrottled = false
local itemsQueued = false
local function QueueItemsRefresh()
    if itemsQueued then return end
    itemsQueued = true
    C_Timer.After(0.1, function() itemsQueued = false; RefreshItemsAll() end)
end

local function _cdThrottleTick()
    if not next(_pendingCD) then _cdThrottled = false; return end
    _cdThrottled = true
    C_Timer.After(0.1, _cdThrottleTick)
    for _, gs in pairs(groupState) do
        for _, b in pairs(gs.spellIcons) do
            if _pendingCD[b._id] and b:IsShown() then UpdateSpellIcon(b) end
        end
    end
    wipe(_pendingCD)
end
local function TracksSpell(spellID)
    for _, gs in pairs(groupState) do
        if gs.spellIcons[spellID] then return true end
    end
    return false
end
local function RefreshSpellThrottled(spellID)
    if not TracksSpell(spellID) then return end
    if _cdThrottled then
        _pendingCD[spellID] = true
        return
    end
    _cdThrottled = true
    C_Timer.After(0.1, _cdThrottleTick)
    RefreshSpell(spellID)
end


local function NextIndex(root)
    local mx = 0
    for _, d in pairs(root.spells or {}) do if (d.layoutIndex or 0) > mx then mx = d.layoutIndex end end
    for _, d in pairs(root.items  or {}) do if (d.layoutIndex or 0) > mx then mx = d.layoutIndex end end
    return mx + 1
end

function M.AddSpell(group, scope, key, spellID)
    spellID = tonumber(spellID)
    local root = M.GetScopeRoot(group, scope, key, true); if not (root and spellID) then return end
    if root.spells[spellID] then return end
    root.spells[spellID] = { enabled = true, layoutIndex = NextIndex(root) }
    QueueLayout()
end
function M.RemoveSpell(group, scope, key, spellID)
    spellID = tonumber(spellID)
    local root = M.GetScopeRoot(group, scope, key, false); if not (root and root.spells) then return end
    root.spells[spellID] = nil
    QueueLayout()
end

function M.AddAura(group, scope, key, spellID)
    spellID = tonumber(spellID)
    local root = M.GetScopeRoot(group, scope, key, true); if not (root and spellID) then return end
    local uid = "spell:" .. spellID
    if root.auras[uid] then return end
    root.auras[uid] = {
        enabled = true, layoutIndex = NextIndex(root),
        spells = { [spellID] = true },
        unit = "player", kind = "HELPFUL", max = 1, sort = "instance",
    }
    QueueLayout()
    return uid
end

function M.AddAuraCollection(group, scope, key, ckey)
    local AC = ns.AuraCollections
    local c = AC and AC.Get(ckey)
    local root = M.GetScopeRoot(group, scope, key, true); if not (root and c) then return end
    local uid = "col:" .. ckey
    if root.auras[uid] or root.auras["preset:" .. ckey] then return end
    root.auras[uid] = {
        enabled = true, layoutIndex = NextIndex(root), collection = ckey,
        unit = "player", kind = c.kind or "HELPFUL", max = c.max or 10, sort = "instance",
    }
    QueueLayout()
    return uid
end

function M.RemoveAura(group, scope, key, uid)
    local root = M.GetScopeRoot(group, scope, key, false); if not (root and root.auras) then return end
    root.auras[uid] = nil
    QueueLayout()
end

function M.AddItem(group, scope, key, itemID)
    itemID = tonumber(itemID)
    local root = M.GetScopeRoot(group, scope, key, true); if not (root and itemID) then return end
    if root.items[itemID] then return end
    root.items[itemID] = { enabled = true, layoutIndex = NextIndex(root) }
    QueueLayout()
end
function M.RemoveItem(group, scope, key, itemID)
    itemID = tonumber(itemID)
    local root = M.GetScopeRoot(group, scope, key, false); if not (root and root.items) then return end
    root.items[itemID] = nil
    QueueLayout()
end

function M.ResolveItemByName(text)
    if not text or text == "" then return nil end
    local id = C_Item.GetItemInfoInstant and C_Item.GetItemInfoInstant(text)
    if id then return id end
    local lower = text:lower()
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        local slots = C_Container and C_Container.GetContainerNumSlots(bag) or 0
        for slot = 1, slots do
            local iid = C_Container.GetContainerItemID(bag, slot)
            if iid then
                local nm = C_Item.GetItemInfo(iid)
                if nm and nm:lower():find(lower, 1, true) then return iid end
            end
        end
    end
    return nil
end
function M.AddItemByName(group, scope, key, text)
    local id = M.ResolveItemByName(text)
    if not id then return false end
    M.AddItem(group, scope, key, id)
    return true
end

function M.MoveEntry(group, scope, key, uid, dir)
    local list = {}
    local root = M.GetScopeRoot(group, scope, key, true)
    if root then
        for sid, d in pairs(root.spells or {}) do list[#list + 1] = { uid = "spell:" .. sid, ref = d, of = "layoutIndex", dflt = 999 } end
        for iid, d in pairs(root.items  or {}) do list[#list + 1] = { uid = "item:"  .. iid, ref = d, of = "layoutIndex", dflt = 999 } end
        for aid, d in pairs(root.auras  or {}) do list[#list + 1] = { uid = "aura:"  .. tostring(aid), ref = d, of = "layoutIndex", dflt = 999 } end
    end
    if ns.Timers then
        for _, t in ipairs(ns.Timers.GetTimers()) do
            if t.destination == group.id then
                local s = t.groupScope or "global"
                local inScope = (scope == "global" and s == "global")
                    or (scope == "spec"  and tostring(s) == tostring(key))
                    or (scope == "class" and s == key)
                if inScope then list[#list + 1] = { uid = "timer:" .. t.id, ref = t, of = "groupOrder", dflt = 10000 } end
            end
        end
    end
    if scope == "spec" and tostring(key) == tostring(GetCurrentSpecID()) and ns.SpecialBars then
        local SB = ns.SpecialBars
        for i = 1, (SB.GetIconCount and SB.GetIconCount() or 0) do
            local ikey = "icon" .. i
            local idb = SB.GetIconDB and SB.GetIconDB(ikey)
            if idb and idb.customGroup == group.id then list[#list + 1] = { uid = "si:" .. ikey, ref = idb, of = "customGroupOrder", dflt = 20000 } end
        end
    end
    if scope == "global" then
        for _, slot in ipairs({ 13, 14 }) do
            local d = TrinketDestFor(slot)
            if d and d.group == group.id then
                list[#list + 1] = { uid = "trinket:" .. slot, ref = d, of = "order", dflt = 15000 }
            end
        end
    end
    table.sort(list, function(a, b)
        local la, lb = a.ref[a.of] or a.dflt, b.ref[b.of] or b.dflt
        if la == lb then return a.uid < b.uid end
        return la < lb
    end)
    for i, e in ipairs(list) do e.ref[e.of] = i end
    local pos
    for i, e in ipairs(list) do if e.uid == uid then pos = i break end end
    if not pos then return end
    local swap = pos + dir
    if swap < 1 or swap > #list then return end
    local a, b = list[pos], list[swap]
    a.ref[a.of], b.ref[b.of] = b.ref[b.of], a.ref[a.of]
    QueueLayout()
end

function M.MoveScope(group, scope, dir)
    group.scopeOrder = group.scopeOrder or { "global", "class", "spec" }
    local ord = group.scopeOrder
    local pos
    for i, s in ipairs(ord) do if s == scope then pos = i break end end
    if not pos then return end
    local swap = pos + dir
    if swap < 1 or swap > #ord then return end
    ord[pos], ord[swap] = ord[swap], ord[pos]
    QueueLayout()
end

function M.AddGroup()
    local db = EnsureDB(); if not db then return end
    local g = DefaultGroup(db.nextID, "Group " .. db.nextID)
    g.enabled = true
    db.nextID = db.nextID + 1
    db.groups[#db.groups + 1] = g
    QueueLayout()
    return g
end
-- links pointing at a group (Aura Icons, timers, trinkets) stay with the original
function M.CopyGroup(index)
    local db = EnsureDB(); if not db then return end
    local src = db.groups[index]
    if not src then return end
    local g = ns.DeepCopy(src)
    g.id = db.nextID
    g.name = (src.name or ("Group " .. src.id)) .. " Copy"
    db.nextID = db.nextID + 1
    db.groups[#db.groups + 1] = g
    QueueLayout()
    return g, #db.groups
end
function M.RemoveGroup(index)
    local db = EnsureDB(); if not db then return end
    local g = db.groups[index]
    if not g then return end

    local gs = groupState[g.id]
    if gs then
        HideGroupIcons(gs)
        if gs.container then gs.container:Hide() end
    end
    if ns.AuraLane and ns.AuraLane.Release then ns.AuraLane.Release(g.id) end
    if ns.MoverSync and ns.MoverSync.RemoveManaged then
        ns.MoverSync.RemoveManaged("TUI_CustomGroupMover" .. g.id)
    end
    local SBS = ns.SpecialBars and ns.SpecialBars.Styles
    if SBS and SBS.EachSpecial then
        for _, kind in ipairs({ "icons", "bars" }) do
            SBS.EachSpecial(kind, function(d)
                if d.customGroup == g.id then d.customGroup = nil; d.customGroupOrder = nil end
            end)
        end
    end
    if ns.Timers and ns.Timers.GetTimers then
        for _, t in ipairs(ns.Timers.GetTimers()) do
            if t.destination == g.id then t.destination = nil end
        end
    end
    table.remove(db.groups, index)
    if TUI.UpdateSpecialBars then TUI:UpdateSpecialBars() end
    QueueLayout()
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterUnitEvent("PLAYER_SPECIALIZATION_CHANGED", "player")
ev:RegisterEvent("SPELLS_CHANGED")
ev:RegisterEvent("SPELL_UPDATE_COOLDOWN")
ev:RegisterEvent("SPELL_UPDATE_CHARGES")
ev:RegisterEvent("BAG_UPDATE_COOLDOWN")
ev:RegisterEvent("BAG_UPDATE_DELAYED")
ev:SetScript("OnEvent", function(_, event, arg1)
    if event == "PLAYER_ENTERING_WORLD" or event == "PLAYER_SPECIALIZATION_CHANGED" then
        QueueLayout()
    elseif event == "BAG_UPDATE_DELAYED" or event == "SPELLS_CHANGED" then
        QueueLayout(false)
    elseif event == "SPELL_UPDATE_COOLDOWN" then
        if arg1 then RefreshSpellThrottled(arg1) end
    elseif event == "SPELL_UPDATE_CHARGES" then
        QueueChargesRefresh()
    elseif event == "BAG_UPDATE_COOLDOWN" then
        QueueItemsRefresh()
    end
end)

ns.Visibility.OnChange(function()
    local CI = ns.CDMIcons
    if CI and CI.HasSpellRules and CI.HasSpellRules() and QueueLayout then QueueLayout(false) end
end)

function TUI:UpdateCustomGroups()
    QueueLayout()
end
