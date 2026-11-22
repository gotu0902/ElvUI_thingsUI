local addon, ns = ...

-- load time per file group (TOC order), shown by /tui prof
ns.loadMarks = { { "start", debugprofilestop() } }
function ns.LoadMark(name) ns.loadMarks[#ns.loadMarks + 1] = { name, debugprofilestop() } end

local E, L, V, P, G = unpack(ElvUI)
local EP = LibStub("LibElvUIPlugin-1.0")

local TUI = E:NewModule("thingsUI", "AceHook-3.0", "AceEvent-3.0")

ns.addon = addon
ns.E = E
ns.EP = EP
ns.TUI = TUI
ns.LSM = E.Libs.LSM

TUI.version = C_AddOns.GetAddOnMetadata(addon, "Version") or "dev"
TUI.name = "thingsUI"

ns.skinnedBars = ns.skinnedBars or {}
ns.yoinkedBars = ns.yoinkedBars or {}

-- WoW Forever: the 12.1 engine with vanilla content (Core\Forever.lua holds its data)
ns.FOREVER = WOW_PROJECT_ID == WOW_PROJECT_CAMELOT

local function FireNotify()
    local E = ns.E
    local reg = (E and E.Libs and E.Libs.AceConfigRegistry)
        or LibStub("AceConfigRegistry-3.0-ElvUI", true)
        or LibStub("AceConfigRegistry-3.0", true)
    if reg and reg.NotifyChange then reg:NotifyChange("ElvUI") end
end

local notifyPending = false
function ns.NotifyChange()
    if IsMouseButtonDown and IsMouseButtonDown("LeftButton") then
        if notifyPending then return end
        notifyPending = true
        local t
        t = C_Timer.NewTicker(0.05, function()
            if not IsMouseButtonDown("LeftButton") then
                t:Cancel()
                notifyPending = false
                FireNotify()
            end
        end)
        return
    end
    FireNotify()
end

function ns.ClassColor(token)
    local c = (RAID_CLASS_COLORS and RAID_CLASS_COLORS[token]) or { r = 1, g = 1, b = 1 }
    return ("|cff%02x%02x%02x"):format(c.r * 255, c.g * 255, c.b * 255)
end

function ns.DeepCopy(src)
    if type(src) ~= "table" then return src end
    local out = {}
    for k, v in pairs(src) do out[k] = ns.DeepCopy(v) end
    return out
end

-- nil color = white
function ns.TextColor(fs, c)
    fs:SetTextColor(c and c.r or 1, c and c.g or 1, c and c.b or 1)
end

-- an options list entry in its own tab color, if it has one
function ns.TabName(name, c)
    if not c then return name end
    return ("|cff%02x%02x%02x%s|r"):format(c.r * 255, c.g * 255, c.b * 255, name)
end

-- "Tab Color" toggle and swatch; tbl(create) returns the entry's table
function ns.TabColorArgs(tbl, onChange, order)
    return {
        order = order, type = "toggle", name = "Tab Color", width = 0.7,
        get = function() local t = tbl() return (t and t.tabColor) ~= nil end,
        set = function(_, v)
            tbl(true).tabColor = v and { r = 0.3, g = 0.82, b = 0.65 } or nil
            onChange()
        end,
    }, {
        order = order + 0.01, type = "color", name = "", width = 0.3,
        hidden = function() local t = tbl() return not (t and t.tabColor) end,
        get = function()
            local c = tbl().tabColor
            return c.r, c.g, c.b
        end,
        set = function(_, r, g, b)
            tbl(true).tabColor = { r = r, g = g, b = b }
            onChange()
        end,
    }
end

-- Custom Icon: a texture file ID or path, or another spell's icon; get() -> icon, set(icon or nil)
function ns.CustomIconArgs(get, set, base, hidden, disabled)
    local function none() return (hidden and hidden()) or get() == nil end
    return {
        customIcon = {
            order = base, type = "input", name = "Custom Icon", desc = "Texture file ID or path.",
            hidden = hidden, disabled = disabled,
            get = function() local v = get() return v and tostring(v) or "" end,
            set = function(_, v)
                v = strtrim(v or "")
                set(v ~= "" and (tonumber(v) or v) or nil)
            end,
        },
        iconFromSpell = {
            order = base + 0.01, type = "input", name = "Icon From Spell", desc = "Spell ID or name.",
            hidden = hidden, disabled = disabled,
            get = function() return "" end,
            set = function(_, v)
                v = strtrim(v or "")
                local info = v ~= "" and C_Spell.GetSpellInfo(tonumber(v) or v)
                if info and info.iconID then set(info.iconID) end
            end,
        },
        iconPreview = {
            order = base + 0.02, type = "description", name = "", width = 0.25, hidden = none,
            image = function() return get() end, imageWidth = 28, imageHeight = 28,
            imageCoords = { 0.08, 0.92, 0.08, 0.92 },
        },
        iconClear = {
            order = base + 0.03, type = "execute", name = "Spell's Own Icon", width = 0.9,
            hidden = none, disabled = disabled,
            func = function() set(nil) end,
        },
    }
end

-- is an aura up (side HELPFUL = on you, HARMFUL = yours on the target, nil = either): the CDM's
-- answer holds in combat, plain reads only out of it; an untracked aura keeps its last answer
-- in combat. 2nd return: the CDM follows it (Aura Combo Bars, Groups - Text When Missing)
local lastUp = {}
local function PlainUp(ids, side)
    if side ~= "HARMFUL" then
        for id in pairs(ids) do
            if C_UnitAuras.GetPlayerAuraBySpellID(id) then return true end
        end
    end
    if side ~= "HELPFUL" and UnitExists("target") then
        for i = 1, 40 do
            local a = C_UnitAuras.GetAuraDataByIndex("target", i, "HARMFUL|PLAYER")
            if not a then break end
            local sid = a.spellId
            if not (issecretvalue and issecretvalue(sid)) and ids[sid] then return true end
        end
    end
    return false
end

function ns.AuraUp(id, side)
    local SA = ns.SpecialAura
    local ids = (SA and SA.ExpandSpellIDs and SA.ExpandSpellIDs(id)) or { [id] = true }
    local CI = ns.CDMIcons
    local up = CI and CI.AuraUp and CI.AuraUp(ids)
    if up ~= nil then
        lastUp[id] = up
        return up, true
    end
    if InCombatLockdown() then return lastUp[id] or false, false end
    up = PlainUp(ids, side)
    lastUp[id] = up
    return up, false
end

-- an options button: Blizzard's Cooldown Settings, to add an aura the CDM should follow
function ns.OpenCooldownSettings()
    if InCombatLockdown() then return end
    if not _G.CooldownViewerSettings and C_AddOns and C_AddOns.LoadAddOn then
        C_AddOns.LoadAddOn("Blizzard_CooldownViewer")
    end
    local cvs = _G.CooldownViewerSettings
    if cvs and cvs.ShowUIPanel and not cvs:IsShown() then cvs:ShowUIPanel() end
end

-- Add Buff pickers: the spec's Cooldown Manager buffs (a class: all its specs'), then the common ones; -> values, sorting
function ns.AuraPick(scope, key, extra)
    local mine, common, seen = {}, {}, {}
    local SB = ns.SpecialBars
    local specs = {}
    if scope == "spec" then
        specs[1] = tonumber(key)
    elseif scope == "class" then
        for _, rec in ipairs(ns.AllSpecs() or {}) do
            if rec.classToken == key then specs[#specs + 1] = rec.id end
        end
    end
    for _, sid in ipairs(specs) do
        for id in pairs((SB and SB.GetRawSpellList and SB.GetRawSpellList(sid)) or {}) do
            if not seen[id] then seen[id] = true; mine[#mine + 1] = { key = tostring(id), id = id } end
        end
    end
    for _, id in ipairs(ns.AURA_COMMON or {}) do
        if not seen[id] then seen[id] = true; common[#common + 1] = { key = tostring(id), id = id, common = true } end
    end
    for _, e in ipairs(extra or {}) do common[#common + 1] = e end
    local function nm(e)
        if not e.nm then
            e.nm = C_Spell.GetSpellName(e.id)
            if not e.nm and C_Spell.RequestLoadSpellData then C_Spell.RequestLoadSpellData(e.id) end
        end
        return e.nm or tostring(e.id)
    end
    local function byName(a, b) return nm(a) < nm(b) end
    table.sort(mine, byName)
    table.sort(common, byName)
    local values, sorting = {}, {}
    for _, list in ipairs({ mine, common }) do
        for _, e in ipairs(list) do
            local tex = C_Spell.GetSpellTexture(e.id) or 0
            values[e.key] = ("|T%d:14:14|t %s%s"):format(tex, nm(e), e.suffix or (e.common and " |cFF888888(common)|r" or ""))
            sorting[#sorting + 1] = e.key
        end
    end
    return values, sorting
end

-- Not Enough Power / Not Usable looks; tbl(state, create) -> its table, onChange(state), noArt() greys Desaturate and Tint
function ns.CastLookArgs(tbl, onChange, noArt, spellID)
    local args = {
        unknown = { order = 0, type = "description", width = "full",
            hidden = function() local id = spellID() return not id or ns.CDHelpers.CastID(id) end,
            name = "|cFF888888Not a spell you know, so there is nothing to check.|r" },
    }
    local function add(st, label, order)
        local function g(k) local x = tbl(st) return x and x[k] end
        local function s(k, v) tbl(st, true)[k] = v; onChange(st) end
        args[st .. "Head"] = { order = order, type = "description", width = "full", fontSize = "medium", name = label }
        args[st .. "Desat"] = { order = order + 0.1, type = "toggle", name = "Desaturate", disabled = noArt,
            get = function() return g("desat") end, set = function(_, v) s("desat", v or nil) end }
        args[st .. "Tint"] = { order = order + 0.2, type = "toggle", name = "Tint", disabled = noArt,
            get = function() return g("tint") end, set = function(_, v) s("tint", v or nil) end }
        args[st .. "Color"] = { order = order + 0.3, type = "color", name = "Tint Color",
            disabled = function() return (noArt and noArt()) or not g("tint") end,
            get = function() local c = g("color") or ns.CDHelpers.CAST_TINT[st] return c.r, c.g, c.b end,
            set = function(_, r, gr, b) s("color", { r = r, g = gr, b = b }) end }
        args[st .. "Alpha"] = { order = order + 0.4, type = "range", name = "Alpha", min = 0, max = 1, step = 0.01, isPercent = true,
            get = function() return g("alpha") or 1 end,
            set = function(_, v) s("alpha", (v < 1) and v or nil) end }
    end
    add("noMana", "Not Enough Power", 1)
    add("unusable", "Not Usable", 2)
    return args
end

-- 12.1.5+: a cap of 0 also disables the group, so it stops parsing UNIT_AURA
function ns.SetAuraGroupCap(container, key, cap)
    if container.SetAuraGroupEnabled then
        if cap > 0 then container:SetAuraGroupEnabled(key, true) end
        container:SetAuraGroupMaxFrameCount(key, cap)
        if cap <= 0 then container:SetAuraGroupEnabled(key, false) end
        return
    end
    container:SetAuraGroupMaxFrameCount(key, cap)
end

function ns.SolidDialog(f)
    local fr = f and f.frame
    if not fr then return end
    if not fr._tuiSolid then
        local t = fr:CreateTexture(nil, "BACKGROUND", nil, -7)
        t:SetPoint("TOPLEFT", 1, -1)
        t:SetPoint("BOTTOMRIGHT", -1, 1)
        fr._tuiSolid = t
        fr:HookScript("OnHide", function() t:Hide() end)
    end
    local E = ns.E
    local c = E and E.media and E.media.backdropcolor
    fr._tuiSolid:SetColorTexture(c and c[1] or 0.08, c and c[2] or 0.08, c and c[3] or 0.08, 1)
    fr._tuiSolid:Show()
end

function ns.FontValues()
    local out = {}
    if ns.LSM then for _, n in ipairs(ns.LSM:List("font")) do out[n] = n end end
    return out
end

-- asked in loops over every icon and group: read once a frame
local curSpec, curSpecAt
function ns.CurrentSpecID()
    local now = GetTime()
    if curSpecAt ~= now then
        local idx = C_SpecializationInfo.GetSpecialization()
        curSpec, curSpecAt = idx and C_SpecializationInfo.GetSpecializationInfo(idx) or 0, now
    end
    return curSpec
end
do
    local ev = CreateFrame("Frame")
    ev:RegisterUnitEvent("PLAYER_SPECIALIZATION_CHANGED", "player")
    ev:SetScript("OnEvent", function() curSpecAt = nil end)
end

-- Forever: every rank of a spell, nil for a spell with one
local rankOf
function ns.SpellRanks(spellID)
    local fams = ns.FV and ns.FV.RANKS
    if not (fams and spellID) or (issecretvalue and issecretvalue(spellID)) then return nil end
    if not rankOf then
        rankOf = {}
        for _, fam in ipairs(fams) do
            for _, id in ipairs(fam) do rankOf[id] = fam end
        end
    end
    return rankOf[spellID]
end

local _allSpecs, _specByID, _specsByClass
local function BuildSpecCache()
    _allSpecs, _specByID, _specsByClass = {}, {}, {}
    if not (GetNumClasses and GetClassInfo and GetSpecializationInfoForClassID) then return end
    for cid = 1, GetNumClasses() do
        local className, classToken, classID = GetClassInfo(cid)
        if classID then
            local list = {}
            for i = 1, (C_SpecializationInfo.GetNumSpecializationsForClassID(classID) or 0) do
                local id, name, _, icon = GetSpecializationInfoForClassID(classID, i)
                if id then
                    local rec = { id = id, name = name, icon = icon, classID = classID,
                                  classToken = classToken, className = className, specIndex = i }
                    _allSpecs[#_allSpecs + 1] = rec
                    _specByID[id] = rec
                    list[#list + 1] = rec
                end
            end
            _specsByClass[classID] = list
        end
    end
end
local function EnsureSpecCache() if not _allSpecs then BuildSpecCache() end end

function ns.AllSpecs()             EnsureSpecCache(); return _allSpecs end
function ns.SpecMeta(id)           EnsureSpecCache(); return _specByID[id] end
function ns.SpecsForClass(classID) EnsureSpecCache(); return _specsByClass[classID] or {} end

-- /tui <command>; modules add theirs with ns.SlashCommand
local slashCommands = {}
function ns.SlashCommand(name, fn) slashCommands[name] = fn end

SLASH_THINGSUI1 = "/tui"
SlashCmdList.THINGSUI = function(msg)
    local cmd, rest = strtrim(msg or ""):match("^(%S*)%s*(.*)$")
    cmd = strlower(cmd)
    if cmd == "" then E:ToggleOptions("thingsUI") return end
    if slashCommands[cmd] then slashCommands[cmd](rest) return end
    print("|cFF8080FFthingsUI|r: /tui opens the options, /tui install the installer, /tui alt the alt profile setup, /tui rf the Raid Frame Builder, /tui updates the pack updates, /tui prof the profiler.")
end

-- work inside hooks on ElvUI/Blizzard frames is billed to their rows, not ours
local PROF_ADDONS = { "ElvUI_thingsUI", "ElvUI", "ElvUI_Libraries" }
-- every loaded addon, worst first: run it, do the laggy thing, run it again
local function ProfAll(P, M)
    local rows = {}
    for i = 1, C_AddOns.GetNumAddOns() do
        local name = C_AddOns.GetAddOnInfo(i)
        if name and C_AddOns.IsAddOnLoaded(i) then
            rows[#rows + 1] = { name = name, over = P.GetAddOnMetric(name, M.CountTimeOver5Ms),
                peak = P.GetAddOnMetric(name, M.PeakTime), now = P.GetAddOnMetric(name, M.RecentAverageTime),
                boss = P.GetAddOnMetric(name, M.EncounterAverageTime) }
        end
    end
    table.sort(rows, function(a, b)
        if a.over ~= b.over then return a.over > b.over end
        return a.peak > b.peak
    end)
    print("|cFF8080FFthingsUI|r frames over 5 ms (since login) | peak ms | ms per frame: boss | now")
    for i = 1, math.min(12, #rows) do
        local r = rows[i]
        print(("  %-24s %4.0f | %6.1f | %.3f | %.3f"):format(r.name, r.over, r.peak, r.boss, r.now))
    end
end

-- /tui prof spec: armed, then a spec swap; every addon's time over the next 8 s and the longest frames
local capture, specTicker
local function SpecReport()
    local c = capture
    capture = nil
    c.ticker:SetScript("OnUpdate", nil)
    c.ticker:UnregisterAllEvents()
    if not c.started then
        print("|cFF8080FFthingsUI|r: no spec swap within a minute, nothing measured.")
        return
    end
    local rows, all = {}, 0
    for name, t in pairs(c.addons) do
        if t.total > 0 then rows[#rows + 1] = { name = name, total = t.total, worst = t.worst } end
        all = all + t.total
    end
    table.sort(rows, function(a, b) return a.total > b.total end)
    local E = ns.E
    local now = E.data and E.data.GetCurrentProfile and E.data:GetCurrentProfile()
    print(("|cFF8080FFthingsUI|r spec swap: %.1f s, addons %.0f ms in total%s"):format(c.game / 1000, all,
        (c.profile ~= now) and (" | ElvUI profile %s -> %s, thingsUI profile update %.0f ms"):format(
            tostring(c.profile), tostring(now), ns.lastProfileUpdateMs or 0) or ""))
    for i = 1, math.min(10, #rows) do
        print(("  %-26s %7.1f ms | worst frame %6.1f ms"):format(rows[i].name, rows[i].total, rows[i].worst))
    end
    table.sort(c.frames, function(a, b) return a.len > b.len end)
    local parts = {}
    for i = 1, math.min(6, #c.frames) do
        parts[#parts + 1] = ("%.0f (%.0f)"):format(c.frames[i].len, c.frames[i].addons)
    end
    print("  longest frames, ms (of it addons): " .. table.concat(parts, ", "))
end

local function SpecCapture(P, M)
    if capture then print("|cFF8080FFthingsUI|r: already waiting for a spec swap.") return end
    local names = {}
    for i = 1, C_AddOns.GetNumAddOns() do
        local name = C_AddOns.GetAddOnInfo(i)
        if name and C_AddOns.IsAddOnLoaded(i) then names[#names + 1] = name end
    end
    local E = ns.E
    specTicker = specTicker or CreateFrame("Frame")
    local c = { addons = {}, frames = {}, game = 0, ticker = specTicker,
        profile = E.data and E.data.GetCurrentProfile and E.data:GetCurrentProfile() }
    for _, n in ipairs(names) do c.addons[n] = { total = 0, worst = 0 } end
    capture = c
    c.deadline = GetTime() + 60
    c.ticker:RegisterUnitEvent("PLAYER_SPECIALIZATION_CHANGED", "player")
    c.ticker:SetScript("OnEvent", function()
        if c.started then return end
        c.started = true
        c.deadline = GetTime() + 8
    end)
    c.ticker:SetScript("OnUpdate", function(_, elapsed)
        if c.started then
            c.game = c.game + elapsed * 1000
            for _, n in ipairs(names) do
                local t = c.addons[n]
                local v = P.GetAddOnMetric(n, M.LastTime)
                t.total = t.total + v
                if v > t.worst then t.worst = v end
            end
            c.frames[#c.frames + 1] = { len = elapsed * 1000, addons = P.GetOverallMetric(M.LastTime) }
        end
        if GetTime() > c.deadline then SpecReport() end
    end)
    print("|cFF8080FFthingsUI|r: swap spec now; the report follows 8 s after the swap.")
end

-- /tui prof fight: armed, then every frame over 33 ms in a boss fight, and who spent it
local SLOW_MS = 33
local fight, fightFrame
local function FightReport(c)
    if c.slow == 0 then
        print(("|cFF8080FFthingsUI|r fight %s: %.0f s, no frame over %d ms."):format(c.name or "", c.time, SLOW_MS))
        return
    end
    print(("|cFF8080FFthingsUI|r fight %s: %.0f s, %d frames over %d ms; of their %.0f ms the addons took %.0f ms (%.0f%%)"):format(
        c.name or "", c.time, c.slow, SLOW_MS, c.slowMs, c.slowAddons, 100 * c.slowAddons / c.slowMs))
    local rows = {}
    for name, t in pairs(c.addons) do rows[#rows + 1] = { name = name, total = t.total, worst = t.worst } end
    table.sort(rows, function(a, b) return a.total > b.total end)
    for i = 1, math.min(8, #rows) do
        print(("  %-26s %7.1f ms in those frames | worst %6.1f ms"):format(rows[i].name, rows[i].total, rows[i].worst))
    end
    table.sort(c.frames, function(a, b) return a.len > b.len end)
    local parts = {}
    for i = 1, math.min(6, #c.frames) do
        local fr = c.frames[i]
        parts[#parts + 1] = ("%.0f (%.0f, %s %.0f)"):format(fr.len, fr.addons, fr.top or "-", fr.topMs or 0)
    end
    print("  longest frames, ms (of it addons, the biggest one): " .. table.concat(parts, "; "))
end

local function FightCapture(P, M)
    fightFrame = fightFrame or CreateFrame("Frame")
    if fight then
        fightFrame:SetScript("OnUpdate", nil)
        fightFrame:UnregisterAllEvents()
        if fight.cur then FightReport(fight.cur) end
        fight = nil
        print("|cFF8080FFthingsUI|r: fight profiling off.")
        return
    end
    local names = {}
    for i = 1, C_AddOns.GetNumAddOns() do
        local name = C_AddOns.GetAddOnInfo(i)
        if name and C_AddOns.IsAddOnLoaded(i) then names[#names + 1] = name end
    end
    fight = {}
    local function OnUpdate(_, elapsed)
        local c = fight.cur
        local ms = elapsed * 1000
        c.time = c.time + elapsed
        if ms < SLOW_MS then return end
        local all = P.GetOverallMetric(M.LastTime)
        local top, topMs = nil, 0
        for _, n in ipairs(names) do
            local v = P.GetAddOnMetric(n, M.LastTime)
            if v > 0.5 then
                local t = c.addons[n]
                if not t then t = { total = 0, worst = 0 }; c.addons[n] = t end
                t.total = t.total + v
                if v > t.worst then t.worst = v end
                if v > topMs then top, topMs = n, v end
            end
        end
        c.slow, c.slowMs, c.slowAddons = c.slow + 1, c.slowMs + ms, c.slowAddons + all
        if #c.frames < 200 then c.frames[#c.frames + 1] = { len = ms, addons = all, top = top, topMs = topMs } end
    end
    fightFrame:RegisterEvent("ENCOUNTER_START")
    fightFrame:RegisterEvent("ENCOUNTER_END")
    fightFrame:SetScript("OnEvent", function(_, event, _, name)
        if event == "ENCOUNTER_START" then
            fight.cur = { name = name, time = 0, slow = 0, slowMs = 0, slowAddons = 0, addons = {}, frames = {} }
            fightFrame:SetScript("OnUpdate", OnUpdate)
        elseif fight.cur then
            fightFrame:SetScript("OnUpdate", nil)
            FightReport(fight.cur)
            fight.cur = nil
        end
    end)
    print("|cFF8080FFthingsUI|r: fight profiling on, a report follows each boss. /tui prof fight again turns it off.")
end

ns.SlashCommand("prof", function(arg)
    local sub = strlower(strtrim(arg or ""))
    if sub == "fight" then
        local P, M = C_AddOnProfiler, Enum.AddOnProfilerMetric
        if P and P.IsEnabled and P.IsEnabled() and M then FightCapture(P, M)
        else print("|cFF8080FFthingsUI|r: the addon profiler is not available.") end
        return
    end
    if sub == "spec" then
        local P, M = C_AddOnProfiler, Enum.AddOnProfilerMetric
        if P and P.IsEnabled and P.IsEnabled() and M then SpecCapture(P, M)
        else print("|cFF8080FFthingsUI|r: the addon profiler is not available.") end
        return
    end
    if sub == "all" then
        local P, M = C_AddOnProfiler, Enum.AddOnProfilerMetric
        if P and P.IsEnabled and P.IsEnabled() and M then ProfAll(P, M)
        else print("|cFF8080FFthingsUI|r: the addon profiler is not available.") end
        return
    end
    local marks, parts = ns.loadMarks, {}
    for n = 2, #marks do
        parts[#parts + 1] = ("%s %.1f"):format(marks[n][1], marks[n][2] - marks[n - 1][2])
    end
    print(("|cFF8080FFthingsUI|r load at this login/reload: files %.1f ms (%s), Initialize %.1f ms"):format(
        marks[#marks][2] - marks[1][2], table.concat(parts, ", "), ns.loadInit or 0))

    local P, M = C_AddOnProfiler, Enum.AddOnProfilerMetric
    if not (P and P.IsEnabled and P.IsEnabled() and M) then
        print("|cFF8080FFthingsUI|r: the addon profiler is not available.")
        return
    end
    print("|cFF8080FFthingsUI|r CPU in ms per frame: now | session | boss | peak | frames over 5 ms")
    for _, name in ipairs(PROF_ADDONS) do
        if C_AddOns.IsAddOnLoaded(name) then
            print(("  %-16s %.3f | %.3f | %.3f | %.1f | %.0f"):format(name,
                P.GetAddOnMetric(name, M.RecentAverageTime),
                P.GetAddOnMetric(name, M.SessionAverageTime),
                P.GetAddOnMetric(name, M.EncounterAverageTime),
                P.GetAddOnMetric(name, M.PeakTime),
                P.GetAddOnMetric(name, M.CountTimeOver5Ms)))
        end
    end
    -- the whole game's frame on the last boss: says whether addons are even the problem
    local bossFrame = P.GetApplicationMetric(M.EncounterAverageTime)
    print(("  all addons %.3f of %.3f ms per frame%s"):format(
        P.GetOverallMetric(M.RecentAverageTime), P.GetApplicationMetric(M.RecentAverageTime),
        bossFrame > 0 and (" | last boss %.3f of %.1f (%.0f fps)"):format(
            P.GetOverallMetric(M.EncounterAverageTime), bossFrame, 1000 / bossFrame) or ""))
end)

-- Blizzard's proc art shares MEDIUM level 1-2 with the borders behind CDM and group icons
if _G.SpellActivationOverlayFrame then _G.SpellActivationOverlayFrame:SetFrameStrata("LOW") end