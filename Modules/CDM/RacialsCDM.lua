local _, ns = ...
local E = ns.E
local TUI = ns.TUI

ns.RacialsCDM = ns.RacialsCDM or {}
local M = ns.RacialsCDM

local ipairs, pairs, wipe, tconcat = ipairs, pairs, wipe, table.concat

local buttons   = {}
local synthetic = {}
local listFor   = { essential = {}, utility = {} }
local kids      = {}
local lastSig   = ""

local function DB() return E.db and E.db.thingsUI and E.db.thingsUI.racialsCDM end

local function EnsureButton(spellID)
    local btn = buttons[spellID]
    if not btn then
        btn = ns.TimersRender.CreateButton(_G.UIParent, "TUI_RacialCDM" .. spellID,
            function() M.RefreshCooldowns() end)
        buttons[spellID] = btn
    end
    return btn
end

local function SyntheticTimer(spellID)
    local t = synthetic[spellID]
    if not t then
        t = { id = "racial:" .. spellID, kind = "spell", spellID = spellID,
              showCDTimer = false, trackCooldown = true, showIdle = true }
        synthetic[spellID] = t
    end
    return t
end

local lastDynamic = "essential"
local function ResolveDynamic()
    -- the row frames take no calls while cooldowns are secret: keep the last answer
    if ns.CDHelpers.CDMLocked(false) then return lastDynamic end
    local ev = _G.EssentialCooldownViewer
    local hidden = ns.CDMIcons and ns.CDMIcons.IsPassiveHidden
    local count = 0
    if ev then
        for i = 1, ns.CDHelpers.ChildrenInto(ev, kids) do
            local c = kids[i]
            if c and c:IsShown() and c.GetCooldownID and not (hidden and hidden(c)) then
                count = count + 1
            end
        end
    end
    local threshold = (DB() and DB().dynamicThreshold) or 8
    lastDynamic = (count >= threshold) and "utility" or "essential"
    return lastDynamic
end

local function HasRacial(spellID)
    local CG = ns.CustomGroups
    if CG and CG.PlayerHasRacial then return CG.PlayerHasRacial(spellID) end
    return true
end

function M.FindRacialGroup(spellID)
    local cg = E.db and E.db.thingsUI and E.db.thingsUI.customGroups
    for _, g in ipairs(cg and cg.groups or {}) do
        if g.global and g.global.spells and g.global.spells[spellID] then return g.name end
        for _, r in pairs(g.classes or {}) do
            if r.spells and r.spells[spellID] then return g.name end
        end
        for _, r in pairs(g.specs or {}) do
            if r.spells and r.spells[spellID] then return g.name end
        end
    end
end

local racialSet
local function IsRacialSpell(sid)
    if not racialSet then
        racialSet = {}
        for _, id in ipairs(ns.Racials or {}) do racialSet[id] = true end
    end
    return sid and racialSet[sid] or false
end

function M.ShouldHideNativeSpell(sid)
    if not IsRacialSpell(sid) then return false end
    local db = DB()
    if not db then return false end
    if db.customGroupsOnly then return true end
    local d = db.dest and db.dest[sid]
    return (d and d ~= "off") and true or false
end

function M.RefreshCooldowns()
    if not ns.TimersRender then return end
    for spellID, btn in pairs(buttons) do
        if btn:IsShown() then ns.TimersRender.Update(btn, SyntheticTimer(spellID)) end
    end
end

function M.Refresh()
    if not (ns.TimersRender and DB()) then return end
    wipe(listFor.essential)
    wipe(listFor.utility)
    local db = DB()
    local dest = db.dest or {}
    local sig = {}

    -- a racial a custom group already shows gets no second copy here
    local CG = ns.CustomGroups
    local grouped = CG and CG.ShownSets and CG.ShownSets() or {}
    for _, spellID in ipairs(ns.Racials or {}) do
        local d = dest[spellID]
        if not db.customGroupsOnly and d and d ~= "off" and HasRacial(spellID) and not grouped[spellID] then
            local key = (d == "dynamic") and ResolveDynamic() or d
            local list = listFor[key]
            if list then
                local btn = EnsureButton(spellID)
                local i = #list + 1
                btn.layoutIndex = 90000 + i
                btn:Show()
                list[i] = btn
                ns.TimersRender.Update(btn, SyntheticTimer(spellID))
                sig[#sig + 1] = key .. ":" .. spellID
            end
        else
            local btn = buttons[spellID]
            if btn then btn:Hide(); btn.layoutIndex = nil end
        end
    end
    if db.customGroupsOnly then sig[#sig + 1] = "cgonly" end
    local s = tconcat(sig, ",")
    if s ~= lastSig then
        lastSig = s
        if ns.CDMIcons and ns.CDMIcons.RefreshAll then ns.CDMIcons.RefreshAll() end
        if ns.CDMText and ns.CDMText.RefreshAll then ns.CDMText.RefreshAll() end

        C_Timer.After(0, function()
            if ns.EssentialMover and ns.EssentialMover.Apply then ns.EssentialMover.Apply() end
            if ns.BarSetup and ns.BarSetup.ApplyStack then ns.BarSetup.ApplyStack() end
            if ns.TUI and ns.TUI.UpdateClusterPositioning then ns.TUI:UpdateClusterPositioning() end
            if ns.MoverSync and ns.MoverSync.Queue then ns.MoverSync.Queue() end
        end)
    end
end

function M.GetInlineButtonsFor(viewer)
    if viewer == _G.EssentialCooldownViewer then
        return (#listFor.essential > 0) and listFor.essential or nil
    elseif viewer == _G.UtilityCooldownViewer then
        return (#listFor.utility > 0) and listFor.utility or nil
    end
end

function TUI:UpdateRacialsCDM() M.Refresh() end

local cdPending = false
local function ThrottledCooldowns()
    if cdPending or not next(buttons) then return end
    cdPending = true
    C_Timer.After(0.1, function() cdPending = false; M.RefreshCooldowns() end)
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterUnitEvent("PLAYER_SPECIALIZATION_CHANGED", "player")
ev:RegisterEvent("SPELL_UPDATE_COOLDOWN")
ev:SetScript("OnEvent", function(_, event, arg1)
    if event == "SPELL_UPDATE_COOLDOWN" then
        if not arg1 or buttons[arg1] then ThrottledCooldowns() end
    else
        M.Refresh()
    end
end)
