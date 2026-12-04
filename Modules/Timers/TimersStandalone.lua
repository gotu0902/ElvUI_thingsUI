local _, ns = ...
local E = ns.E

ns.TimersStandalone = ns.TimersStandalone or {}
local M = ns.TimersStandalone

local CreateFrame, GetTime, ipairs, pairs = CreateFrame, GetTime, ipairs, pairs

local state = {}

local function PlainName(timer)
    if timer.kind == "spell" then
        return (C_Spell.GetSpellName and C_Spell.GetSpellName(timer.spellID)) or ("Spell " .. tostring(timer.spellID))
    end
    return (C_Item.GetItemInfo(timer.itemID)) or ("Item " .. tostring(timer.itemID))
end

local function PositionContainer(timer, c)
    local af = timer.anchorFrame or "UIParent"
    if af == "CUSTOM" then af = timer.anchorFrameCustom or "UIParent" end
    local target
    if af ~= "UIParent" then
        local SB = ns.SpecialBars
        target = (SB and SB.ResolveAnchorTarget and SB.ResolveAnchorTarget(af, c))
    end
    c:ClearAllPoints()
    ns.Pixel.SetPoint(c, timer.anchorPoint or "CENTER", target or _G.UIParent,
        timer.anchorRelativePoint or "CENTER", timer.anchorXOffset or 0, timer.anchorYOffset or 0)
end

local function EnsureContainer(timer)
    local st = state[timer.id]
    if st and st.container then return st end
    st = st or {}
    state[timer.id] = st

    local size = timer.iconSize or 36
    local cname = "TUI_TimerStandalone" .. timer.id
    local c = CreateFrame("Frame", cname, _G.UIParent)
    c:SetSize(size, size)
    st.container = c
    PositionContainer(timer, c)

    st.btn = ns.TimersRender.CreateButton(c, cname .. "Icon", function() M.Refresh() end)
    st.btn:SetAllPoints(c)

    if not st.mover then
        local mname = "TUI_TimerStandaloneMover" .. timer.id
        st.mover = mname
        local ms = ns.MoverSync
        if ms and ms.CreateManaged then
            ms.CreateManaged(c, mname, "Timer: " .. PlainName(timer), {
                configString  = "thingsUI,modulesTab,timers,tmr" .. timer.id,
                shouldDisable = function()
                    local t = ns.Timers and ns.Timers.GetByID(timer.id)
                    return not (t and ns.Timers.IsActive(t) and t.destination == "standalone")
                end,
                onSave = function(point, relPoint, x, y)
                    local t = ns.Timers and ns.Timers.GetByID(timer.id)
                    if not t then return end
                    t.anchorPoint = point
                    t.anchorRelativePoint = relPoint
                    t.anchorXOffset = x
                    t.anchorYOffset = y
                    M.Refresh()
                    if ns.NotifyChange then ns.NotifyChange() end
                end,
                onNudge = function(dx, dy)
                    ms.ShiftOffsets(ns.Timers and ns.Timers.GetByID(timer.id), dx, dy)
                    M.Refresh()
                    if ns.NotifyChange then ns.NotifyChange() end
                end,
            })
            if ms.Queue then ms.Queue() end
        end
    end
    return st
end

ns.Visibility.OnChange(function() M.Refresh() end)

function M.Refresh()
    if not (ns.Timers and ns.TimersRender) then return end
    local now = GetTime()
    for _, timer in ipairs(ns.Timers.GetTimers()) do
        if timer.destination == "standalone" and ns.Timers.IsActive(timer) then

            local st = EnsureContainer(timer)
            local size = timer.iconSize or 36
            ns.Pixel.SetSize(st.container, size, size)
            ns.Pixel.SetSize(st.btn, size, size)
            PositionContainer(timer, st.container)
            ns.STRATA.Apply(st.container, timer.frameStrata, timer.frameLevel)
            local idle = timer.showIdle
            local preview = (E and E.ConfigurationMode) or (ns.CustomGroups and ns.CustomGroups.testMode)
            local show = preview or ((idle or ns.TimersRender.TimerActive(timer, now))
                and ns.Visibility.Shown(timer.visibility))
            if show then
                st.container:Show()
                ns.TimersRender.Update(st.btn, timer)

                if ns.CDMText and ns.CDMText.StyleChild then
                    ns.CDMText.StyleChild(st.btn, timer.text or { showCooldown = true })
                end
            else
                st.container:Hide()
            end
        elseif state[timer.id] and state[timer.id].container then
            state[timer.id].container:Hide()
        end
    end
    for id, st in pairs(state) do
        local t = ns.Timers.GetByID(id)
        local standalone = t and ns.Timers.IsActive(t) and t.destination == "standalone"
        if not standalone and st.container then st.container:Hide() end
        if ns.MoverSync and ns.MoverSync.SetManagedEnabled then
            ns.MoverSync.SetManagedEnabled(st.mover, standalone)
        end
    end
end

-- a repaint only updates the buttons; one that should come or go gets the full pass
function M.Repaint()
    if not (ns.Timers and ns.TimersRender) then return end
    local now = GetTime()
    local preview = (E and E.ConfigurationMode) or (ns.CustomGroups and ns.CustomGroups.testMode)
    for _, timer in ipairs(ns.Timers.GetTimers()) do
        if timer.destination == "standalone" and ns.Timers.IsActive(timer) then
            local st = state[timer.id]
            if not (st and st.container) then return M.Refresh() end
            local show = preview or ((timer.showIdle or ns.TimersRender.TimerActive(timer, now))
                and ns.Visibility.Shown(timer.visibility))
            if (show and true or false) ~= st.container:IsShown() then return M.Refresh() end
            if show then ns.TimersRender.Update(st.btn, timer) end
        end
    end
end

if ns.Timers and ns.Timers.AddHostRefresh then
    ns.Timers.AddHostRefresh(M.Refresh)
end
if ns.Timers and ns.Timers.AddHostRepaint then
    ns.Timers.AddHostRepaint(M.Repaint)
end

if ns.TimersRender and ns.TimersRender.RegisterGlowHost then
    ns.TimersRender.RegisterGlowHost(function()
        for id, st in pairs(state) do
            local btn = st.btn
            if btn and btn:IsShown() then
                local t = ns.Timers and ns.Timers.GetByID(id)
                if t then ns.TimersRender.UpdateGlow(btn, t) end
            end
        end
    end)
end
