local addon, ns = ...
local TUI = ns.TUI
local E = ns.E
local LSM = ns.LSM

local ipairs, select, wipe = ipairs, select, wipe
local tsort = table.sort

local skinnedBars = ns.skinnedBars
local yoinkedBars = ns.yoinkedBars

local viewerReadyHooked = false
local viewerReadyTicker
local hookedBuffChildren = {}
local applyingLayout = false
local anchoringContainer = false
local AnchorBuffBarContainer
local HookBuffBarEditMode

local NotSecret = ns.CDHelpers.NotSecret
local ChildrenInto = ns.CDHelpers.ChildrenInto
local CDMLocked = ns.CDHelpers.CDMLocked
local scanKids, procKids = {}, {}

-- bumped on anything that changes a bar's inner layout; bars re-lay only on a new stamp
local layoutVersion = 0
local laidOut = setmetatable({}, { __mode = "k" })
-- the offset each bar sits at; a bar someone else re-anchors loses it (OnBuffChildPointChanged)
local placed = setmetatable({}, { __mode = "k" })
local function InvalidateBarLayouts()
    layoutVersion = layoutVersion + 1
    wipe(placed)
end


local function OnBuffChildPointChanged(child)
    if applyingLayout then return end
    if child then placed[child] = nil end
    if child and yoinkedBars[child] then return end
    if ns.MarkBuffBarsDirty then ns.MarkBuffBarsDirty() end
end

local function HookBuffChild(child)
    if not child or hookedBuffChildren[child] then return end
    hookedBuffChildren[child] = true
    hooksecurefunc(child, "SetPoint", OnBuffChildPointChanged)
    hooksecurefunc(child, "ClearAllPoints", OnBuffChildPointChanged)

    if type(child.OnAuraInstanceInfoSet) == "function" then
        hooksecurefunc(child, "OnAuraInstanceInfoSet", function()
            if ns.MarkBuffBarsDirty then ns.MarkBuffBarsDirty() end
        end)
    end
    if type(child.OnAuraInstanceInfoCleared) == "function" then
        hooksecurefunc(child, "OnAuraInstanceInfoCleared", function()
            if ns.MarkBuffBarsDirty then ns.MarkBuffBarsDirty() end
        end)
    end
end

local function ScanAndHookBuffChildren()
    if not BuffBarCooldownViewer then return false end
    if not viewerReadyHooked then
        local hookedAny = ns.ViewerHooks.On(BuffBarCooldownViewer, "RefreshLayout", "BuffBars", function()
            if ns.MarkBuffBarsDirty then ns.MarkBuffBarsDirty() end
        end)
        if type(BuffBarCooldownViewer.Layout) == "function" then
            hooksecurefunc(BuffBarCooldownViewer, "Layout", function()
                if ns.MarkBuffBarsDirty then ns.MarkBuffBarsDirty() end
            end)
            hookedAny = true
        end

        local function onViewerMoved()
            if anchoringContainer then return end

            if InCombatLockdown() then return end
            local db = E.db.thingsUI.buffBars
            if not (db and db.anchorEnabled) then return end
            if AnchorBuffBarContainer then AnchorBuffBarContainer() end
        end
        hooksecurefunc(BuffBarCooldownViewer, "SetPoint", onViewerMoved)
        hooksecurefunc(BuffBarCooldownViewer, "ClearAllPoints", onViewerMoved)

        if type(BuffBarCooldownViewer.OnAcquireItemFrame) == "function" then
            hooksecurefunc(BuffBarCooldownViewer, "OnAcquireItemFrame", function(_, itemFrame)
                HookBuffChild(itemFrame)
                -- acquire re-runs Blizzard's SetBarContent/SetBarWidth on the bar
                if itemFrame then laidOut[itemFrame] = nil; placed[itemFrame] = nil end
                if ns.MarkBuffBarsDirty then ns.MarkBuffBarsDirty() end
            end)
        end
        if type(BuffBarCooldownViewer.SetBarContent) == "function" then
            hooksecurefunc(BuffBarCooldownViewer, "SetBarContent", function()
                InvalidateBarLayouts()
                if ns.MarkBuffBarsDirty then ns.MarkBuffBarsDirty() end
            end)
        end
        if hookedAny then viewerReadyHooked = true end
    end

    local n = ChildrenInto(BuffBarCooldownViewer, scanKids)
    for i = 1, n do HookBuffChild(scanKids[i]) end
    return n > 0
end

local function StartViewerReadyTicker()
    if viewerReadyTicker then return end
    local tries = 0
    viewerReadyTicker = C_Timer.NewTicker(0.25, function()
        tries = tries + 1
        local hasChildren = ScanAndHookBuffChildren()
        if BuffBarCooldownViewer and hasChildren and ns.MarkBuffBarsDirty then
            ns.MarkBuffBarsDirty()
        end
        if tries >= 20 then
            viewerReadyTicker:Cancel()
            viewerReadyTicker = nil
        end
    end)
end

local updateFrame = CreateFrame("Frame")
local isDirty = false
local isEnabled = false
local sortedBars = {}

local cachedClassR, cachedClassG, cachedClassB
local function GetClassColor()
    if not cachedClassR then
        local c = E:ClassColor(E.myclass, true)
        cachedClassR, cachedClassG, cachedClassB = c.r, c.g, c.b
    end
    return cachedClassR, cachedClassG, cachedClassB
end

local function SkinBuffBar(childFrame)
    if not childFrame or not childFrame.Bar then return end
    if skinnedBars[childFrame] then return end

    local db = E.db.thingsUI.buffBars
    local bar = childFrame.Bar
    local icon = childFrame.Icon

    if childFrame.tuiBackdrop then childFrame.tuiBackdrop:Hide() end

    if icon and icon.Icon then
        if db.iconEnabled then
            icon:SetAlpha(1)
            icon.Icon:SetTexCoord(db.iconZoom, 1 - db.iconZoom, db.iconZoom, 1 - db.iconZoom)
            if not icon.tuiBackdrop then
                icon.tuiBackdrop = CreateFrame("Frame", nil, icon, "BackdropTemplate")
                icon.tuiBackdrop:SetBackdrop({ bgFile = E.media.blankTex, edgeFile = E.media.blankTex, edgeSize = 1 })
                icon.tuiBackdrop:SetBackdropColor(0, 0, 0, 1)
                icon.tuiBackdrop:SetBackdropBorderColor(0, 0, 0, 1)
            end
            icon.tuiBackdrop:Show()
            icon.tuiBackdrop:SetFrameLevel(icon:GetFrameLevel() - 1)
        else

            icon:SetAlpha(0)
        end
    end

    if not bar.tuiBackdrop then
        bar.tuiBackdrop = CreateFrame("Frame", nil, childFrame, "BackdropTemplate")
        bar.tuiBackdrop:SetBackdrop({ bgFile = E.media.blankTex, edgeFile = E.media.blankTex, edgeSize = 1 })
        bar.tuiBackdrop:SetBackdropBorderColor(0, 0, 0, 1)
        bar.tuiBackdrop:SetFrameLevel(childFrame:GetFrameLevel() - 1)
    end
    local bg = db.backgroundColor or {}
    bar.tuiBackdrop:SetBackdropColor(bg.r or 0, bg.g or 0, bg.b or 0, bg.a or 0.7)
    bar.tuiBackdrop:Show()

    local texture = LSM:Fetch("statusbar", db.statusBarTexture)
    bar:SetStatusBarTexture(texture)
    bar:SetReverseFill(db.reverseFill and true or false)
    if db.useClassColor then
        bar:SetStatusBarColor(GetClassColor())
    else
        bar:SetStatusBarColor(db.customColor.r, db.customColor.g, db.customColor.b)
    end

    if bar.BarBG then bar.BarBG:SetAlpha(0) end
    if bar.Pip then bar.Pip:SetAlpha(0) end

    skinnedBars[childFrame] = true
end

local JUSTIFY_H_MAP = {
    LEFT = "LEFT", RIGHT = "RIGHT", CENTER = "CENTER",
    TOPLEFT = "LEFT", TOPRIGHT = "RIGHT", TOP = "CENTER",
    BOTTOMLEFT = "LEFT", BOTTOMRIGHT = "RIGHT", BOTTOM = "CENTER",
}
local JUSTIFY_V_MAP = {
    TOP = "TOP", BOTTOM = "BOTTOM", CENTER = "MIDDLE",
    TOPLEFT = "TOP", TOPRIGHT = "TOP",
    BOTTOMLEFT = "BOTTOM", BOTTOMRIGHT = "BOTTOM",
    LEFT = "MIDDLE", RIGHT = "MIDDLE",
}

local function LayoutBuffBar(childFrame)
    if not childFrame or not childFrame.Bar then return end

    local db = E.db.thingsUI.buffBars
    local bar = childFrame.Bar
    local icon = childFrame.Icon

    local effectiveWidth = db.width
    if db.inheritWidth and db.anchorEnabled then
        local anchorFrame = (ns.SpecialBars and ns.SpecialBars.ResolveAnchorTarget
            and ns.SpecialBars.ResolveAnchorTarget(db.anchorFrame)) or _G[db.anchorFrame]
        if anchorFrame then
            local aw = anchorFrame:GetWidth()
            if aw and aw > 0 then effectiveWidth = aw + (db.inheritWidthOffset or 0) end
        end
    end
    local s = laidOut[childFrame]
    if s and s.v == layoutVersion and s.w == effectiveWidth then return end
    if not s then s = {}; laidOut[childFrame] = s end
    s.v, s.w = layoutVersion, effectiveWidth
    childFrame:SetSize(effectiveWidth, db.height)

    local barOffset = 0
    local iconSize = db.height

    if icon and icon.Icon and db.iconEnabled then
        icon:SetSize(iconSize, iconSize)
        if icon.tuiBackdrop then icon.tuiBackdrop:SetAllPoints(icon) end
        icon:ClearAllPoints()
        icon:SetPoint("LEFT", childFrame, "LEFT", 0, 0)
        icon.Icon:ClearAllPoints()
        icon.Icon:SetPoint("TOPLEFT", icon, "TOPLEFT", 1, -1)
        icon.Icon:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", -1, 1)
        barOffset = iconSize + (db.iconSpacing or 3)
    end

    if bar.tuiBackdrop then
        bar.tuiBackdrop:ClearAllPoints()
        bar.tuiBackdrop:SetPoint("TOPLEFT", childFrame, "TOPLEFT", barOffset, 0)
        bar.tuiBackdrop:SetPoint("BOTTOMRIGHT", childFrame, "BOTTOMRIGHT", 0, 0)
    end

    bar:ClearAllPoints()
    if bar.tuiBackdrop then
        bar:SetPoint("TOPLEFT", bar.tuiBackdrop, "TOPLEFT", 1, -1)
        bar:SetPoint("BOTTOMRIGHT", bar.tuiBackdrop, "BOTTOMRIGHT", -1, 1)
    end

    if icon and icon.Applications then
        if db.stackAnchor == "BAR" then
            if icon.Applications:GetParent() ~= bar then
                icon.Applications:SetParent(bar)
            end
            local iconSize = db.height or 23
            local spacing = db.iconSpacing or 1
            local xOff = (db.stackXOffset or 0) - ((iconSize + spacing) / 2)
            local stackPoint = db.stackPoint or "CENTER"
            icon.Applications:SetWidth(iconSize)
            icon.Applications:SetJustifyH("CENTER")
            icon.Applications:ClearAllPoints()
            icon.Applications:SetPoint(stackPoint, bar, stackPoint, xOff, db.stackYOffset or 0)
        else

            if icon.Applications:GetParent() ~= icon then
                icon.Applications:SetParent(icon)
                icon.Applications:SetWidth(0)
                -- ElvUI anchors it to its parent, which was still the bar when it last ran
                local c = E.db.general.cooldownManager
                icon.Applications:ClearAllPoints()
                icon.Applications:Point(c.countPosition or "CENTER", c.countxOffset or 0, c.countyOffset or 0)
            end
        end
    end
end

local function ApplyContainerStrata()
    if not BuffBarCooldownViewer then return end
    local db = E.db.thingsUI.buffBars
    local want = (db and db.frameStrata) or "MEDIUM"
    -- a strata change re-sorts every descendant, so only on a real change
    if BuffBarCooldownViewer:GetFrameStrata() ~= want then
        BuffBarCooldownViewer:SetFrameStrata(want)
    end
end

local function AnchoredAsWanted(frame, point, rel, relPoint, x, y)
    if frame:GetNumPoints() ~= 1 then return false end
    local p, r, rp, px, py = frame:GetPoint(1)
    if not (NotSecret(p) and NotSecret(rp) and NotSecret(px) and NotSecret(py)) then return false end
    return p == point and r == rel and rp == relPoint
        and math.abs(px - (x or 0)) < 0.01 and math.abs(py - (y or 0)) < 0.01
end

function AnchorBuffBarContainer()
    if not BuffBarCooldownViewer then return end
    local db = E.db.thingsUI.buffBars
    ApplyContainerStrata()

    if not db.anchorEnabled then return end
    local anchorFrame = (ns.SpecialBars and ns.SpecialBars.ResolveAnchorTarget
        and ns.SpecialBars.ResolveAnchorTarget(db.anchorFrame)) or _G[db.anchorFrame]
    if not anchorFrame then return end
    if AnchoredAsWanted(BuffBarCooldownViewer, db.anchorPoint, anchorFrame, db.anchorRelativePoint,
        db.anchorXOffset, db.anchorYOffset) then
        return
    end
    anchoringContainer = true
    BuffBarCooldownViewer:ClearAllPoints()
    BuffBarCooldownViewer:SetPoint(db.anchorPoint, anchorFrame, db.anchorRelativePoint, db.anchorXOffset, db.anchorYOffset)
    anchoringContainer = false
end

local hookedAuraBorders = {}
local function ApplyAuraBorderHide(childFrame)
    local b = childFrame and childFrame.DebuffBorder
    if not b then return end
    if not hookedAuraBorders[b] and type(b.UpdateFromAuraData) == "function" then
        hookedAuraBorders[b] = true
        hooksecurefunc(b, "UpdateFromAuraData", function(self)
            local cdm = E.db.thingsUI and E.db.thingsUI.cdmIcons
            if cdm and cdm.hideAuraBorder and not CDMLocked(true) then self:SetAlpha(0) end
        end)
    end
    local cdm = E.db.thingsUI and E.db.thingsUI.cdmIcons
    if cdm and cdm.hideAuraBorder then b:SetAlpha(0) end
end

-- an aura our own icons or bars already show: kept out of the row
local function MarkDuplicate(child)
    local CI = ns.CDMIcons
    local dup = (CI and CI.IsAuraDuplicate and CI.IsAuraDuplicate(child)) and true or false
    if dup ~= (child._tui_hidden == true) then
        child._tui_hidden = dup or nil
        child:SetAlpha(dup and 0 or 1)
    end
end

local function ByLayoutIndex(a, b)
    return (a.layoutIndex or 0) < (b.layoutIndex or 0)
end

local function ProcessUpdate()
    if not BuffBarCooldownViewer then return end
    if not E.db.thingsUI then return end
    -- the bars take no calls while auras are secret; the unlock runs this again
    if CDMLocked(true) then return end

    ScanAndHookBuffChildren()
    if HookBuffBarEditMode then HookBuffBarEditMode() end

    local buffBarsEnabled = E.db.thingsUI.buffBars and E.db.thingsUI.buffBars.enabled
    if not buffBarsEnabled then
        -- Blizzard lays the row out again: give back what we hid
        for i = 1, ChildrenInto(BuffBarCooldownViewer, procKids) do
            local c = procKids[i]
            if c and c._tui_hidden then c._tui_hidden = nil; c:SetAlpha(1) end
        end
        return
    end

    local db = E.db.thingsUI.buffBars
    wipe(sortedBars)

    for i = 1, ChildrenInto(BuffBarCooldownViewer, procKids) do
        local childFrame = procKids[i]
        if childFrame then ApplyAuraBorderHide(childFrame) end
        if childFrame and childFrame.Bar and not yoinkedBars[childFrame] then MarkDuplicate(childFrame) end
        if childFrame and childFrame:IsShown() and childFrame.Bar
           and not yoinkedBars[childFrame] and not childFrame._tui_hidden then
            -- a bar that gets skinned again (skinnedBars wiped anywhere) is laid out again too
            if not skinnedBars[childFrame] then laidOut[childFrame] = nil end
            SkinBuffBar(childFrame)
            LayoutBuffBar(childFrame)
            sortedBars[#sortedBars + 1] = childFrame
        elseif childFrame then
            laidOut[childFrame] = nil
            placed[childFrame] = nil
        end
    end

    AnchorBuffBarContainer()
    if #sortedBars == 0 then return end
    tsort(sortedBars, ByLayoutIndex)

    local down = db.growthDirection == "DOWN"
    local point = down and "TOP" or "BOTTOM"
    local step = (db.height + db.spacing) * (down and -1 or 1)
    -- UNIT_AURA brings us here up to ten times a second: only a bar that moved is re-anchored
    applyingLayout = true
    for index, barFrame in ipairs(sortedBars) do
        local y = (index - 1) * step
        if placed[barFrame] ~= y then
            placed[barFrame] = y
            barFrame:ClearAllPoints()
            barFrame:SetPoint(point, BuffBarCooldownViewer, point, 0, y)
        end
    end
    applyingLayout = false
end

local lastProcessTime = 0
local throttledPending = false
local THROTTLE_INTERVAL = 0.1

local VerifyAnchor
local function OnNextFrame(self)
    self:SetScript("OnUpdate", nil)
    isDirty = false
    lastProcessTime = GetTime()
    VerifyAnchor()
    local BB = ns.BuffBars
    if BB and BB.ProcessUpdate then BB.ProcessUpdate() else ProcessUpdate() end
end

local function MarkDirty()
    if not isEnabled then return end
    if isDirty then return end
    isDirty = true
    updateFrame:SetScript("OnUpdate", OnNextFrame)
end

local function MarkDirtyThrottled()
    if not isEnabled then return end
    if isDirty or throttledPending then return end
    local since = GetTime() - lastProcessTime
    if since >= THROTTLE_INTERVAL then
        MarkDirty()
    else
        throttledPending = true
        C_Timer.After(THROTTLE_INTERVAL - since, function()
            throttledPending = false
            MarkDirty()
        end)
    end
end

ns.MarkBuffBarsDirty = MarkDirty

VerifyAnchor = function()
    if InCombatLockdown() then return end
    if not BuffBarCooldownViewer then return end
    local db = E.db.thingsUI and E.db.thingsUI.buffBars
    if not (db and db.anchorEnabled) then return end
    local target = (ns.SpecialBars and ns.SpecialBars.ResolveAnchorTarget
        and ns.SpecialBars.ResolveAnchorTarget(db.anchorFrame)) or _G[db.anchorFrame]
    if not target then return end
    local _, relTo = BuffBarCooldownViewer:GetPoint(1)
    if relTo ~= target then AnchorBuffBarContainer() end
end

local function MarkDirtyStaggered()
    MarkDirty()
    C_Timer.After(0.05, MarkDirty)
    C_Timer.After(0.20, MarkDirty)
end
local emmBBHooked, cvsBBHooked = false, false
HookBuffBarEditMode = function()
    if not emmBBHooked then
        local emm = _G.EditModeManagerFrame
        if emm then
            emmBBHooked = true
            if type(emm.EnterEditMode) == "function" then
                hooksecurefunc(emm, "EnterEditMode", MarkDirtyStaggered)
            end
            hooksecurefunc(emm, "ExitEditMode", MarkDirtyStaggered)
        end
    end
    if not cvsBBHooked then
        local cvs = _G.CooldownViewerSettings
        if cvs and cvs.HookScript then
            cvsBBHooked = true
            cvs:HookScript("OnShow", MarkDirtyStaggered)
            cvs:HookScript("OnHide", MarkDirtyStaggered)
        end
    end
end

local eventFrame = CreateFrame("Frame")
eventFrame:SetScript("OnEvent", function(self, event, ...)
    if not E.db.thingsUI then return end
    if not BuffBarCooldownViewer then return end

    if event == "UNIT_AURA" then
        MarkDirtyThrottled()
    elseif event == "PLAYER_REGEN_ENABLED" then
        wipe(skinnedBars)
        InvalidateBarLayouts()
        MarkDirty()
    elseif event == "PLAYER_ENTERING_WORLD" then
        StartViewerReadyTicker()
        C_Timer.After(0.5, function() wipe(skinnedBars); InvalidateBarLayouts(); MarkDirty() end)
        C_Timer.After(1.5, function() wipe(skinnedBars); InvalidateBarLayouts(); MarkDirty() end)
    elseif event == "UPDATE_SHAPESHIFT_FORM" then
        MarkDirty()
    end
end)

-- ElvUI's text refresh puts the stack text on its own point: in Bar mode ours goes back on
local hookedElvUIUpdate = false
local function HookElvUIUpdate()
    if hookedElvUIUpdate then return end
    local S = E:GetModule("Skins", true)
    if not (S and type(S.CooldownManager_UpdateViewers) == "function") then return end
    hookedElvUIUpdate = true
    hooksecurefunc(S, "CooldownManager_UpdateViewers", function()
        if isEnabled and E.db.thingsUI.buffBars.stackAnchor == "BAR" then
            wipe(skinnedBars)
            InvalidateBarLayouts()
            MarkDirty()
        end
    end)
end

function TUI:UpdateBuffBars()
    if E.db.thingsUI.buffBars.enabled then
        HookElvUIUpdate()
        isEnabled = true
        StartViewerReadyTicker()
        eventFrame:RegisterUnitEvent("UNIT_AURA", "player")
        eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
        eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
        eventFrame:RegisterEvent("UPDATE_SHAPESHIFT_FORM")
        wipe(skinnedBars)
        InvalidateBarLayouts()
        MarkDirty()
    else
        isEnabled = false
        isDirty = false
        updateFrame:SetScript("OnUpdate", nil)
        eventFrame:UnregisterAllEvents()
    end
end

ns.BuffBars = ns.BuffBars or {}
ns.BuffBars.MarkDirty = MarkDirty
ns.BuffBars.ProcessUpdate = ProcessUpdate

ns.CDHelpers.OnCDMUnlock(function()
    if not isEnabled then return end
    wipe(skinnedBars)
    InvalidateBarLayouts()
    MarkDirty()
end)