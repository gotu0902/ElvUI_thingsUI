local _, ns = ...
local TUI = ns.TUI
local E   = ns.E

ns.TUIMeter = ns.TUIMeter or {}
local M = ns.TUIMeter

local LSM = E.Libs and E.Libs.LSM
local MAX_ROWS = 60

local function Secret(v) return issecretvalue and issecretvalue(v) end

-- 12.2: a bar takes only secrets the game tagged as quantities; meter numbers fill it whole
local function FillBar(bar, max, v)
    local H = ns.CDHelpers
    if H.BarTakes(max) and H.BarTakes(v) then
        bar:SetMinMaxValues(0, max)
        bar:SetValue(v)
    else
        bar:SetMinMaxValues(0, 1)
        bar:SetValue(1)
    end
end

local function IsSelfSrc(src)
    if not src then return false end
    local own = src.isLocalPlayer
    if own ~= nil and not Secret(own) then return own == true end
    local g = src.sourceGUID
    return not Secret(g) and g ~= nil and g == UnitGUID("player")
end

local function PlayerName()
    local n, realm = UnitName("player")
    return (realm and realm ~= "") and (n .. "-" .. realm) or n
end

-- an icon worth drawing; a secret one (a spell id in combat) is drawn as it comes
local function HasIcon(icon)
    return Secret(icon) or (icon and icon ~= 0) or false
end

local function DB() return E.db.thingsUI and E.db.thingsUI.damageMeter end
local function TDB()
    local db = DB()
    if not db then return nil end
    db.tui = db.tui or {}
    return db.tui
end
local function Active()
    return DB() and DB().provider == "TUI" and C_DamageMeter and C_DamageMeter.GetCombatSessionFromType
end

local function Cells(db)
    local h = db.splitH or 0.5
    local v = db.splitV or 0.5
    local l = db.layout or "2"
    if l == "1" then return { { 0, 0, 1, 1 } } end
    if l == "1L2R" then return { { 0, 0, h, 1 }, { h, 0, 1 - h, v }, { h, v, 1 - h, 1 - v } } end
    if l == "2L1R" then return { { 0, 0, h, v }, { 0, v, h, 1 - v }, { h, 0, 1 - h, 1 } } end
    if l == "4" then return { { 0, 0, h, v }, { h, 0, 1 - h, v }, { 0, v, h, 1 - v }, { h, v, 1 - h, 1 - v } } end
    return { { 0, 0, h, 1 }, { h, 0, 1 - h, 1 } }
end

local TYPE_NAMES = {}
local TYPE_ORDER = {}
local TYPE_NO_PS = {}
do
    local T = Enum.DamageMeterType
    if T then
        local defs = {
            { T.DamageDone,        "Damage Done" },
            { T.Dps,               "DPS" },
            { T.HealingDone,       "Healing Done" },
            { T.Hps,               "HPS" },
            { T.DamageTaken,       "Damage Taken" },
            { T.EnemyDamageTaken,  "Enemy Damage Taken" },
            { T.Interrupts,        "Interrupts" },
            { T.Dispels,           "Dispels" },
            { T.Deaths,            "Deaths" },
        }
        for _, d in ipairs(defs) do
            if d[1] then TYPE_NAMES[d[1]] = d[2]; TYPE_ORDER[#TYPE_ORDER + 1] = d[1] end
        end
        if T.Interrupts then TYPE_NO_PS[T.Interrupts] = true end
        if T.Dispels then TYPE_NO_PS[T.Dispels] = true end
        if T.Deaths then TYPE_NO_PS[T.Deaths] = true end
    end
end

local abb
if CreateAbbreviateConfig then
    abb = { config = CreateAbbreviateConfig({
        { breakpoint = 1000000000, abbreviation = "B", significandDivisor = 10000000, fractionDivisor = 100, abbreviationIsGlobal = false },
        { breakpoint = 1000000,    abbreviation = "M", significandDivisor = 10000,    fractionDivisor = 100, abbreviationIsGlobal = false },
        { breakpoint = 1000,       abbreviation = "K", significandDivisor = 100,      fractionDivisor = 10,  abbreviationIsGlobal = false },
        { breakpoint = 1,          abbreviation = "",  significandDivisor = 1,        fractionDivisor = 1,   abbreviationIsGlobal = false },
        { breakpoint = 1e-15,      abbreviation = "",  significandDivisor = 1,        fractionDivisor = 1,   abbreviationIsGlobal = false },
    }) }
end

local function Abbrev(v)
    if v == nil then return "" end
    if not Secret(v) and type(v) == "number" then v = math.floor(v + 0.5) end
    if AbbreviateNumbers then
        if abb then return AbbreviateNumbers(v, abb) or "" end
        return AbbreviateNumbers(v) or ""
    end
    if Secret(v) then return "" end
    if type(v) ~= "number" then return tostring(v) end
    if v >= 1e6 then return ("%.1fM"):format(v / 1e6) end
    if v >= 1e3 then return ("%.0fK"):format(v / 1e3) end
    return ("%.0f"):format(v)
end

local function ClampPerSec(v)
    if Secret(v) then return v end
    if type(v) == "number" and v < 1 then return 1 end
    return v
end

local function ValueText(total, perSec, mode)
    if mode == "total" then return ("%s"):format(Abbrev(total)) end
    if mode == "persec" then return ("%s"):format(Abbrev(ClampPerSec(perSec))) end
    return ("%s (%s)"):format(Abbrev(total), Abbrev(ClampPerSec(perSec)))
end

local function Clock(d)
    return ("%d:%02d"):format(math.floor(d / 60), math.floor(d % 60))
end

local windows = {}
local ApplyLayout, RefreshWindow, EnterDrill, EnterRecapDrill, RenderPopout, ShowRowTooltip
local function Panel() return _G.RightChatPanel end

local frozenCur, frozenOverall = 0, 0
local combatStart
local lastFightStart = 0
local lastFightStartWall = 0
local fightBase = 0
local fightLog = {}
local lastCombatEnd = 0
local liveSessionID, pinnedSession
local fightOn = false

local function InFight()
    return InCombatLockdown() or fightOn
end

local function GroupInCombat()
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do
            if UnitAffectingCombat("raid" .. i) then return true end
        end
    elseif IsInGroup() then
        for i = 1, GetNumSubgroupMembers() do
            if UnitAffectingCombat("party" .. i) then return true end
        end
    end
    return false
end

local function LiveNow()
    return InFight() or (GetTime() - lastCombatEnd) < 3
end

local function NewestSessionID()
    local avail = C_DamageMeter.GetAvailableCombatSessions and C_DamageMeter.GetAvailableCombatSessions()
    local newest = avail and avail[#avail]
    return newest and newest.sessionID
end

local function ResolveSession(sess)
    if type(sess) == "number" then return sess end
    if sess == "overall" then return "overall" end
    if InFight() then return "current" end
    if pinnedSession then return pinnedSession end
    return NewestSessionID() or "current"
end

local function FetchSession(win)
    local cfg = win.cfg
    local t = cfg.type or 0
    local sess = ResolveSession(cfg.session)
    if type(sess) == "number" then
        local ok, session = pcall(C_DamageMeter.GetCombatSessionFromID, sess, t)
        if ok then return session end
        return nil
    end
    local sType = (sess == "overall") and Enum.DamageMeterSessionType.Overall or Enum.DamageMeterSessionType.Current
    local ok, session = pcall(C_DamageMeter.GetCombatSessionFromType, sType, t)
    if ok then return session end
    return nil
end

local function FetchSource(session, t, d)
    if not d then return nil end
    session = ResolveSession(session)
    local ok, src
    if type(session) == "number" then
        ok, src = pcall(C_DamageMeter.GetCombatSessionSourceFromID, session, t, d.guid, d.creatureID)
    else
        local sType = (session == "overall") and Enum.DamageMeterSessionType.Overall or Enum.DamageMeterSessionType.Current
        ok, src = pcall(C_DamageMeter.GetCombatSessionSourceFromType, sType, t, d.guid, d.creatureID)
    end
    if ok then return src end
    return nil
end

local function FetchDrill(win)
    return FetchSource(win.cfg.session, win.cfg.type or 0, win.drill)
end

local function DrillInfo(src)
    if not src then return nil end
    local g, cid = src.sourceGUID, src.sourceCreatureID
    if not (Secret(g) or g or Secret(cid) or cid) then return nil end
    local recap = src.deathRecapID
    if Secret(recap) or type(recap) ~= "number" or recap <= 0 then recap = nil end
    local si = src.specIconID
    if Secret(si) or type(si) ~= "number" then si = nil end
    local guid, cid, name = src.sourceGUID, src.sourceCreatureID, src.name
    if Secret(guid) and IsSelfSrc(src) then
        guid, cid, name = UnitGUID("player"), nil, PlayerName()
    end
    return {
        guid = guid,
        creatureID = cid,
        name = name,
        classFile = (not Secret(src.classFilename)) and src.classFilename or nil,
        deathRecapID = recap,
        specIconID = si,
    }
end

local function PlainStr(v)
    if v and not Secret(v) and v ~= "" then return v end
    return nil
end

-- NSRT nicknames
local nickCache, nickShort, nickReady, nickHooked

local function BuildNickCache()
    nickCache, nickShort = nil, nil
    local db = TDB()
    if db and db.nsrtNicknames == false then nickReady = true return end
    local API = _G.NSAPI
    if not (API and API.GetAllCharacters) then return end
    nickReady = true
    -- honour NSRT's own master switch
    local S = _G.NSRT and _G.NSRT.Settings
    if not (S and S.GlobalNickNames) then return end
    if not nickHooked and API.RegisterCallback then
        nickHooked = true
        API.RegisterCallback("ElvUI_thingsUI", "NSRT_NICKNAME_UPDATED", function()
            nickReady = nil
        end)
    end
    local ok, all = pcall(API.GetAllCharacters, API)
    if not ok or type(all) ~= "table" then return end
    nickCache, nickShort = {}, {}
    for fullName, nick in pairs(all) do
        if type(fullName) == "string" and type(nick) == "string" and nick ~= "" then
            nick = nick:gsub("||", "|"):gsub("|", "||")
            nickCache[fullName] = nick
            local base = strsplit("-", fullName)
            if base then nickShort[base] = nick end
        end
    end
end

local function NickFor(name)
    if not nickReady then BuildNickCache() end
    if not nickCache or Secret(name) or type(name) ~= "string" then return nil end
    return nickCache[name] or nickShort[name]
end

M.NickFor = NickFor
function M.InvalidateNicknames() nickReady = nil end

-- in combat a row's name is secret; class + spec icon (never secret) tell which group member it is
local specName, className = {}, {}
local namesDirty = true

local function Restricted()
    local R, T = C_RestrictedActions, Enum.AddOnRestrictionType
    if InCombatLockdown() then return true end
    return (R and R.IsAddOnRestrictionActive and T and T.Combat and R.IsAddOnRestrictionActive(T.Combat)) or false
end

-- a key two people share is false: can't tell them apart
local function Bank(map, key, name)
    local had = map[key]
    if had == nil then map[key] = name elseif had and had ~= name then map[key] = false end
end

local function HarvestNames()
    if Restricted() then return end
    if namesDirty then
        namesDirty = false
        wipe(specName); wipe(className)
        local raid = IsInRaid()
        for i = 1, GetNumGroupMembers() do
            local u = (raid and "raid" or "party") .. i
            if UnitExists(u) and not UnitIsUnit(u, "player") then
                local cls, nm = PlainStr(UnitClassBase(u)), PlainStr(GetUnitName(u, true))
                if cls and nm then Bank(className, cls, nm) end
            end
        end
    end
    if not IsInGroup() then return end
    -- additive: Overall empties on reset, the names stay good for the group
    local ok, s = pcall(C_DamageMeter.GetCombatSessionFromType, Enum.DamageMeterSessionType.Overall, Enum.DamageMeterType.DamageDone)
    if not (ok and s and s.combatSources) then return end
    for _, src in ipairs(s.combatSources) do
        local nm, cls, ic = PlainStr(src.name), PlainStr(src.classFilename), src.specIconID
        if nm and cls and not Secret(ic) and type(ic) == "number" and not IsSelfSrc(src) then
            Bank(specName, cls .. ":" .. ic, nm)
        end
    end
end

local harvestQueued
local function QueueHarvest(dirty)
    if dirty then namesDirty = true end
    if harvestQueued then return end
    harvestQueued = true
    C_Timer.After(1, function() harvestQueued = false; HarvestNames() end)
end

-- a plain name for a player row, nil while it can't be told apart
local function RowName(src)
    local nm = src.name
    if not Secret(nm) then return nm end
    if IsSelfSrc(src) then return PlayerName() end
    local cls, ic = PlainStr(src.classFilename), src.specIconID
    if not cls then return nil end
    if not Secret(ic) and type(ic) == "number" then
        local n = specName[cls .. ":" .. ic]
        if n ~= nil then return n or nil end
    end
    return className[cls] or nil
end

local function SpellDisplay(spell, drill)
    local det = spell.combatSpellDetails
    local sid = spell.spellID
    if Secret(sid) then
        -- no joins or compares on what comes back; some ids get refused outright
        local okN, nm = pcall(C_Spell.GetSpellName, sid)
        local okT, tex = pcall(C_Spell.GetSpellTexture, sid)
        local icon = det and det.specIconID
        if Secret(icon) or icon == 0 then icon = nil end
        return (okN and nm) or PlainStr(spell.creatureName) or PlainStr(det and det.unitName),
            icon or (okT and tex) or 134400,
            PlainStr(det and det.unitClassFilename) or (drill and drill.classFile) or nil
    end
    if sid == 0 then sid = nil end
    local spellName = sid and C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(sid) or nil
    local unitName = PlainStr(det and det.unitName)
    local unitClass = PlainStr(det and det.unitClassFilename)
    local creature = PlainStr(spell.creatureName)
    local db = TDB()
    local colorNames = db and db.classColorText and true or false

    local name
    if spellName then
        if creature then
            name = spellName .. " (" .. creature .. ")"
        elseif unitName then
            local un = unitName
            if colorNames and unitClass and RAID_CLASS_COLORS[unitClass] then
                un = RAID_CLASS_COLORS[unitClass]:WrapTextInColorCode(un)
            end
            name = spellName .. " - " .. un
        else
            name = spellName
        end
    elseif unitName then
        name = unitName
        if colorNames and unitClass and RAID_CLASS_COLORS[unitClass] then
            name = RAID_CLASS_COLORS[unitClass]:WrapTextInColorCode(name)
        end
    else
        name = det and det.unitName or nil
    end

    local classFile = unitClass or (drill and drill.classFile) or nil
    local icon = det and det.specIconID
    if Secret(icon) or icon == 0 then icon = nil end
    if not icon and sid then
        icon = (C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(sid)) or 134400
    end
    return name, icon or 0, classFile
end

local function PlayerTargets(ctx)
    local playerName = ctx.drill and ctx.drill.name
    if not playerName or Secret(playerName) then return nil end
    local T = Enum.DamageMeterType
    local edt = T and T.EnemyDamageTaken
    if not edt then return nil end
    local session
    if type(ctx.session) == "number" then
        local ok, s = pcall(C_DamageMeter.GetCombatSessionFromID, ctx.session, edt)
        session = ok and s or nil
    else
        local sType = (ctx.session == "overall") and Enum.DamageMeterSessionType.Overall or Enum.DamageMeterSessionType.Current
        local ok, s = pcall(C_DamageMeter.GetCombatSessionFromType, sType, edt)
        session = ok and s or nil
    end
    local enemies = session and session.combatSources
    if not enemies then return nil end
    local out, byName, seenCID = {}, {}, {}
    for i = 1, math.min(#enemies, 40) do
        local en = enemies[i]
        local cid, d = en.sourceCreatureID, nil
        if not Secret(cid) and type(cid) == "number" and cid ~= 0 then
            if not seenCID[cid] then
                seenCID[cid] = true
                d = { creatureID = cid }
            end
        elseif not Secret(en.sourceGUID) and en.sourceGUID then
            d = { guid = en.sourceGUID }
        end
        local src = d and FetchSource(ctx.session, edt, d)
        local spells = src and src.combatSpells
        if spells then
            local sum = 0
            for _, sp in ipairs(spells) do
                local det = sp.combatSpellDetails
                local un = det and det.unitName
                if un and not Secret(un) and un == playerName then
                    local amt = sp.totalAmount
                    if type(amt) == "number" and not Secret(amt) then sum = sum + amt end
                end
            end
            if sum > 0 then
                local nm = PlainStr(en.name) or "?"
                local idx = byName[nm]
                if idx then
                    out[idx].amount = out[idx].amount + sum
                else
                    out[#out + 1] = { name = nm, amount = sum }
                    byName[nm] = #out
                end
            end
        end
    end
    table.sort(out, function(a, b) return a.amount > b.amount end)
    return out
end

local recapCache = {}
local function RecapEvents(id)
    if Secret(id) or type(id) ~= "number" or id <= 0 then return nil end
    local hit = recapCache[id]
    if hit ~= nil then return hit or nil end
    if not (C_DeathRecap and C_DeathRecap.GetRecapEvents) then return nil end

    local ok, events = pcall(C_DeathRecap.GetRecapEvents, id)
    if not ok or type(events) ~= "table" or #events == 0 then return nil end
    local probe = events[1]
    if not (Secret(probe.amount) or Secret(probe.timestamp) or Secret(probe.currentHP)) then
        recapCache[id] = events
    end
    return events
end

local function DeathClockText(src, overall)
    local events = RecapEvents(src and (src.deathRecapID or src.recapID))
    local ts = events and events[1] and events[1].timestamp
    if Secret(ts) or type(ts) ~= "number" then return "" end
    if overall then
        if lastFightStartWall > 0 and ts >= lastFightStartWall - 1 and ts - lastFightStartWall <= 7200 then
            return Clock(math.max(0, fightBase + (ts - lastFightStartWall)))
        end
        for i = #fightLog, 1, -1 do
            local f = fightLog[i]
            if ts >= f.sw - 1 and ts <= f.ew + 1 then
                return Clock(math.max(0, f.base + (ts - f.sw)))
            end
        end
        return ""
    end
    for _, base in ipairs({ lastFightStart, lastFightStartWall }) do
        local rel = ts - base
        if base > 0 and rel >= -1 and rel <= 7200 then
            return Clock(math.max(0, rel))
        end
    end
    for i = #fightLog, 1, -1 do
        local f = fightLog[i]
        if ts >= f.sw - 1 and ts <= f.ew + 1 then
            return Clock(math.max(0, ts - f.sw))
        end
    end
    return ""
end

-- shared formatter for drill and popout
local function RecapHPTop(events)
    local top = 1
    for i = 1, #events do
        local c = events[i].currentHP
        if not Secret(c) and type(c) == "number" and c > top then top = c end
    end
    return top
end

local function RecapLine(ev, killing, deathTime, hpTop)
    local sid = (not Secret(ev.spellId)) and ev.spellId or nil
    local nm = PlainStr(ev.spellName)
        or (sid and C_Spell.GetSpellName and C_Spell.GetSpellName(sid)) or "Melee"
    if killing then
        -- white + skull: red-on-red text drowned in the killing blow's bar
        nm = "|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_8:12|t |cFFFFFFFF" .. nm .. "|r"
    else
        local school = (not Secret(ev.school)) and ev.school or nil
        local c = school and CombatLog_Color_ColorArrayBySchool
            and CombatLog_Color_ColorArrayBySchool(school)
        if c then
            nm = ("|cFF%02x%02x%02x%s|r"):format(c.r * 255, c.g * 255, c.b * 255, nm)
        end
    end
    local srcName = (not ev.hideCaster) and PlainStr(ev.sourceName) or nil
    if srcName then nm = nm .. " |cFF808080(" .. srcName .. ")|r" end
    local ts = ev.timestamp
    if deathTime and not Secret(ts) and type(ts) == "number" and (deathTime - ts) > 0.05 then
        nm = ("|cFF606060-%.1fs|r  "):format(deathTime - ts) .. nm
    end

    local hp = ev.currentHP
    if Secret(hp) or type(hp) ~= "number" then hp = 0 end
    local hpMax = (type(hpTop) == "number" and hpTop > 1) and hpTop or 1
    local hpFrac = math.max(0, math.min(1, hp / hpMax))

    local amt = (not Secret(ev.amount)) and tonumber(ev.amount) or 0
    local vt = ""
    if amt > 0 then
        vt = "|cFFFF5050-" .. Abbrev(amt) .. "|r"
        if ev.critical == true then vt = vt .. " |cFFFFD200(Critical)|r" end
        if ev.crushing == true then vt = vt .. " |cFFFFD200(Crushing)|r" end
        local over = (not Secret(ev.overkill)) and tonumber(ev.overkill) or 0
        if over > 0 then vt = vt .. " |cFFFFA040(+" .. Abbrev(over) .. ")|r" end
        local abs = (not Secret(ev.absorbed)) and tonumber(ev.absorbed) or 0
        if abs > 0 then vt = vt .. " |cFF808080(" .. Abbrev(abs) .. " abs)|r" end
        if hpMax > 1 then vt = vt .. (" |cFF808080(%d%%)|r"):format(hpFrac * 100 + 0.5) end
    end

    local tex = sid and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(sid)
    if not tex or tex == 0 then
        tex = (C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(6603)) or 134400
    end
    return nm, vt, tex, hpFrac, amt
end

local function RecapRows(drill)
    local events = RecapEvents(drill.recapID)
    if not events then return nil end
    if drill._rows then return drill._rows end
    local rows, maxAmt = {}, 1
    local deathTime = events[1] and events[1].timestamp
    if Secret(deathTime) or type(deathTime) ~= "number" then deathTime = nil end
    local hpTop = RecapHPTop(events)
    for i = #events, 1, -1 do
        local ev = events[i]
        local nm, vt, tex, hpFrac, amt = RecapLine(ev, i == 1, deathTime, hpTop)
        if amt > maxAmt then maxAmt = amt end
        rows[#rows + 1] = {
            name = nm,
            totalAmount = amt,
            specIconID = tex,
            _recapText = vt,
            _hpFrac = hpFrac,
            _recapKill = (i == 1) or nil,
        }
    end
    if recapCache[drill.recapID] then
        drill._rows, drill._max = rows, maxAmt
    end
    return rows
end

local function SpellRowSrc(win, i, spell, drill)
    win._scratch = win._scratch or {}
    local t = win._scratch[i] or {}
    win._scratch[i] = t
    local name, icon, classFile = SpellDisplay(spell, drill)
    t.name = name
    t.specIconID = icon
    t.classFilename = classFile
    t.totalAmount = spell.totalAmount
    t.amountPerSecond = spell.amountPerSecond
    return t
end

local function StyleRowStatics(win, bar, db)
    local font = LSM and LSM:Fetch("font", db.font or "Expressway")
    local flag = (db.fontOutline ~= "NONE") and (db.fontOutline or "OUTLINE") or ""
    local nameSize = db.fontSize or 12
    local valSize  = db.valueFontSize or nameSize
    if font then
        bar.pos:SetFont(font, nameSize, flag)
        bar.label:SetFont(font, nameSize, flag)
        bar.amount:SetFont(font, valSize, flag)
    end
    local shadow = db.fontShadow
    for _, fs in ipairs({ bar.pos, bar.label, bar.amount }) do
        if shadow then fs:SetShadowColor(0, 0, 0, 1); fs:SetShadowOffset(1, -1)
        else fs:SetShadowColor(0, 0, 0, 0) end
    end
    local tex = (db.barTexture and db.barTexture ~= "" and LSM) and LSM:Fetch("statusbar", db.barTexture)
    bar.fill:SetStatusBarTexture(tex or [[Interface\Buttons\WHITE8x8]])
    bar.bg:SetColorTexture(0, 0, 0, db.barBgAlpha or 0)
    local s = db.iconBorderSize or 1
    local c = db.iconBorderColor or {}
    if db.iconBorder then
        bar.iconBorder:SetBackdrop({ edgeFile = [[Interface\Buttons\WHITE8x8]], edgeSize = s })
        bar.iconBorder:SetBackdropBorderColor(c.r or 0, c.g or 0, c.b or 0, c.a or 1)
    end
    if db.barBorder ~= false then
        bar.barBorder:SetBackdrop({ edgeFile = [[Interface\Buttons\WHITE8x8]], edgeSize = s })
        bar.barBorder:SetBackdropBorderColor(c.r or 0, c.g or 0, c.b or 0, c.a or 1)
        bar.barBorder:Show()
    else
        bar.barBorder:Hide()
    end
    bar._staticSig = win._staticSig
end

local function EffectiveBars(win, db)
    local conf = db.barHeight or 23.4
    local s = db.barSpacing or -1
    local H = win.content:GetHeight() or 0
    local step = conf + s
    if H < 5 or step <= 0.5 then return conf, 1 end
    if db.autoFit == false then
        return conf, math.min(MAX_ROWS, math.max(1, math.floor((H + s + 0.001) / step)))
    end
    local n = math.min(MAX_ROWS, math.max(1, math.floor((H + s) / step + 0.5)))
    return (H - (n - 1) * s) / n, n
end

local function PositionRow(win, row, i, db)
    local barH = win._barH or db.barHeight or 23.4
    local sp   = db.barSpacing or -1
    row:SetHeight(barH)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", win.content, "TOPLEFT", 0, -((i - 1) * (barH + sp)))
    row:SetPoint("TOPRIGHT", win.content, "TOPRIGHT", 0, -((i - 1) * (barH + sp)))
end

local function CreateRow(win, i)
    local db = TDB()
    local row = CreateFrame("Button", nil, win.content)
    row:Hide()

    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints(row)

    row.fill = CreateFrame("StatusBar", nil, row)
    row.fill:SetMinMaxValues(0, 1)
    row.fill:SetValue(0)

    row.barBorder = CreateFrame("Frame", nil, row, "BackdropTemplate")
    row.barBorder:SetAllPoints(row.fill)
    row.barBorder:SetFrameLevel(row.fill:GetFrameLevel() + 1)
    row.barBorder:Hide()

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
    row.icon:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)

    row.iconBorder = CreateFrame("Frame", nil, row, "BackdropTemplate")
    row.iconBorder:SetFrameLevel(row:GetFrameLevel() + 3)

    local tf = CreateFrame("Frame", nil, row.fill)
    tf:SetAllPoints(row.fill)
    tf:SetFrameLevel(row.fill:GetFrameLevel() + 2)
    row.pos    = tf:CreateFontString(nil, "OVERLAY")
    row.label  = tf:CreateFontString(nil, "OVERLAY")
    row.amount = tf:CreateFontString(nil, "OVERLAY")
    row.pos:SetPoint("LEFT", tf, "LEFT", 2, 0)
    row.amount:SetPoint("RIGHT", tf, "RIGHT", -2, 0)
    row.amount:SetJustifyH("RIGHT")
    row.label:SetPoint("LEFT", row.pos, "RIGHT", 2, 0)
    row.label:SetPoint("RIGHT", row.amount, "LEFT", -3, 0)
    row.label:SetJustifyH("LEFT")
    row.label:SetWordWrap(false)

    row:RegisterForClicks("LeftButtonUp", "RightButtonUp", "MiddleButtonUp")
    row:SetScript("OnEnter", function(self)
        if ShowRowTooltip then ShowRowTooltip(win, self) end
    end)
    row:SetScript("OnLeave", function() M.HideRowTooltip() end)
    row:SetScript("OnClick", function(self, btn)
        if btn ~= "RightButton" and InCombatLockdown() and not M.testMode and not IsSelfSrc(self._src) then
            return
        end
        if btn == "RightButton" then
            if win.drill then
                win.drill = nil; win.scroll = 0; RefreshWindow(win)
            else
                M.ShowModeMenu(win)
            end
        elseif btn == "MiddleButton" and not win.drill and not M.testMode then
            local DTm = Enum.DamageMeterType
            if DTm and DTm.Deaths and win.cfg and win.cfg.type == DTm.Deaths then
                M.OpenDeathRecap(self._src)
            else
                M.OpenPopout(win, DrillInfo(self._src))
            end
        elseif btn == "LeftButton" and not M.testMode then
            local DT = Enum.DamageMeterType
            local isDeaths = DT and DT.Deaths and win.cfg and win.cfg.type == DT.Deaths
            if win.drill then
                if win.drill.recapID then M.OpenDeathRecap(win.drill) return end
                M.OpenPopout(win, win.drill)
            elseif isDeaths then
                EnterRecapDrill(win, self._src)
            else
                EnterDrill(win, self._src)
            end
        end
    end)

    PositionRow(win, row, i, db)
    win.rows[i] = row
    return row
end

local function LayoutRows(win)
    local db = TDB()
    win._barH = EffectiveBars(win, db)
    for i, row in ipairs(win.rows) do
        PositionRow(win, row, i, db)
    end
end

local function UpdateRow(win, i, rank, src, maxAmt, db)
    local row = win.rows[i] or CreateRow(win, i)
    if row._staticSig ~= win._staticSig then StyleRowStatics(win, row, db) end

    local barH = win._barH or db.barHeight or 23.4
    local showIcon = (db.iconStyle or "spec") ~= "none"
    local classFile = src.classFilename
    if Secret(classFile) then classFile = nil end

    local iconW = 0
    if showIcon then
        local z = db.iconZoom or 0.05
        local specIcon
        if (db.iconStyle == "spec" or src._hpFrac) and HasIcon(src.specIconID) then
            specIcon = src.specIconID
            row.icon:SetTexture(specIcon)
            row.icon:SetTexCoord(z, 1 - z, z, 1 - z)
            row.icon:Show(); iconW = barH
        elseif classFile and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[classFile] then
            local tc = CLASS_ICON_TCOORDS[classFile]
            local w, h = tc[2] - tc[1], tc[4] - tc[3]
            row.icon:SetTexture([[Interface\Glues\CharacterCreate\UI-CharacterCreate-Classes]])
            row.icon:SetTexCoord(tc[1] + w * z, tc[2] - w * z, tc[3] + h * z, tc[4] - h * z)
            row.icon:Show(); iconW = barH
        else
            row.icon:Hide()
        end
    else
        row.icon:Hide()
    end
    row.icon:SetWidth(barH)
    -- on the row, not the icon: a secret icon (Forever's spec icons) gives what hangs on it a secret size
    row.iconBorder:ClearAllPoints()
    row.iconBorder:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
    row.iconBorder:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
    row.iconBorder:SetWidth(barH)
    row.iconBorder:SetShown(db.iconBorder and row.icon:IsShown() or false)

    row.fill:ClearAllPoints()
    row.fill:SetPoint("TOPLEFT", row, "TOPLEFT", iconW + (iconW > 0 and (db.iconGap or 0) or 0), 0)
    row.fill:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 0)

    if db.classColor ~= false and classFile and RAID_CLASS_COLORS[classFile] then
        local c = RAID_CLASS_COLORS[classFile]
        row.fill:SetStatusBarColor(c.r, c.g, c.b)
    else
        local c = db.barColor or {}
        row.fill:SetStatusBarColor(c.r or 0.35, c.g or 0.55, c.b or 0.8)
    end

    local DTr = Enum.DamageMeterType
    local deathsRow = DTr and DTr.Deaths and win.cfg and win.cfg.type == DTr.Deaths and not win.drill
    if deathsRow then
        row.fill:SetMinMaxValues(0, 1)
        row.fill:SetValue(1)
    elseif src._hpFrac then
        row.fill:SetStatusBarColor(src._recapKill and 0.7 or 0.42, 0.14, 0.14)
        row.fill:SetMinMaxValues(0, 1)
        row.fill:SetValue(src._hpFrac)
    else
        FillBar(row.fill, maxAmt, src.totalAmount or 0)
    end

    row.pos:SetText(db.showRank ~= false and (rank .. ".") or "")
    local name = src.name
    if Secret(name) and not win.drill and not (DTr and win.cfg and win.cfg.type == DTr.EnemyDamageTaken) then
        name = RowName(src) or name
    end
    if Secret(name) then
        row.label:SetText(name)
    elseif name then
        local nick = NickFor(name)
        if nick then
            row.label:SetText(nick)
        elseif win.drill then
            row.label:SetText(name)
        else
            row.label:SetText(Ambiguate and Ambiguate(name, "short") or name)
        end
    else
        row.label:SetText("")
    end
    local tc = (db.classColorText and classFile) and RAID_CLASS_COLORS[classFile] or nil
    local tr, tg, tb = tc and tc.r or 1, tc and tc.g or 1, tc and tc.b or 1
    row.pos:SetTextColor(tr, tg, tb)
    row.label:SetTextColor(tr, tg, tb)
    row.amount:SetTextColor(tr, tg, tb)
    local fmt = TYPE_NO_PS[win.cfg and win.cfg.type or 0] and "total" or db.numberFormat
    local perSec = src.amountPerSecond
    if win._psDiv and type(src.totalAmount) == "number" and not Secret(src.totalAmount) then
        perSec = src.totalAmount / win._psDiv
    end
    if deathsRow then
        row.amount:SetText(DeathClockText(src, win.cfg and win.cfg.session == "overall"))
    elseif src._recapText then
        row.amount:SetText(src._recapText)
    else
        row.amount:SetText(ValueText(src.totalAmount, perSec, fmt))
    end
    row._src = src
    row:Show()
end

local function SessionTimerText(win, session)
    local s = win.cfg.session
    if type(s) == "number" then
        local d = session and session.durationSeconds
        if Secret(d) then return "" end
        if type(d) == "number" then return Clock(d) end
        return ""
    end
    local overall = s == "overall"
    if not overall and not InFight() then
        local d = session and session.durationSeconds
        if not Secret(d) and type(d) == "number" then return Clock(d) end
    end
    if not InFight() and not pinnedSession
        and (GetTime() - lastCombatEnd) < 3 and C_DamageMeter.GetSessionDurationSeconds then
        local sType = overall and Enum.DamageMeterSessionType.Overall or Enum.DamageMeterSessionType.Current
        local ok, d = pcall(C_DamageMeter.GetSessionDurationSeconds, sType)
        if ok and type(d) == "number" and not Secret(d) then
            if overall then frozenOverall = d else frozenCur = d end
        end
    end
    local shown
    if overall then
        shown = (frozenOverall or 0) + (combatStart and (GetTime() - combatStart) or 0)
    else
        shown = combatStart and (GetTime() - combatStart) or frozenCur or 0
    end
    return Clock(shown)
end


local testSources
local function TestSources()
    if testSources then return testSources end
    testSources = {}
    local names = {
        "Gruff", "Baregeir", "Odla", "Meiler", "Drgejr", "Leoridk", "Zerlat", "Quiys",
        "Yrwenmonk", "Mcmengdh", "Askeladd", "Tussi", "Bolle", "Knerten", "Pesten", "Lusa",
        "Brumund", "Sindre", "Vaffel", "Krampus", "Fjompen", "Snerk", "Vims", "Lurifax",
    }
    local numClasses = GetNumClasses and GetNumClasses() or 13
    local total = #names
    for i = 1, total do
        local classID = ((i - 1) % numClasses) + 1
        local _, classFile = GetClassInfo(classID)
        local specIcon = 0
        if GetSpecializationInfoForClassID then
            local n = C_SpecializationInfo.GetNumSpecializationsForClassID(classID)
            if n and n > 0 then
                local _, _, _, icon = GetSpecializationInfoForClassID(classID, ((i - 1) % n) + 1)
                specIcon = icon or 0
            end
        end
        local amt = math.floor(2500000 * (1 - (i - 1) / total)) + math.random(0, 40000)
        testSources[i] = {
            name = names[i],
            classFilename = classFile,
            specIconID = specIcon,
            totalAmount = amt,
            amountPerSecond = math.floor(amt / 90),
        }
    end
    return testSources
end

RefreshWindow = function(win)
    if not (win.frame:IsShown() and Active()) then return end
    local db = TDB()
    local session, sources, drill
    if M.testMode then
        sources = TestSources()
    elseif win.drill and win.drill.recapID then
        sources = RecapRows(win.drill)
    elseif win.drill then
        drill = FetchDrill(win)
        sources = drill and drill.combatSpells
    else
        session = FetchSession(win)
        sources = session and session.combatSources
    end
    local total = sources and #sources or 0
    win._lastTotal = total
    local sess = win.cfg.session
    win._psDiv = nil
    if not M.testMode and sess == "overall" and not LiveNow() then
        local dur = frozenOverall
        if dur and dur > 1 then win._psDiv = dur end
    end
    local bh, vis = EffectiveBars(win, db)
    if math.abs(bh - (win._barH or 0)) > 0.005 then
        win._barH = bh
        for i, row in ipairs(win.rows) do PositionRow(win, row, i, db) end
    end
    local maxScroll = math.max(0, total - vis)
    if (win.scroll or 0) > maxScroll then win.scroll = maxScroll end
    local first = 1 + (win.scroll or 0)
    local maxAmt = session and session.maxAmount
    if Secret(maxAmt) or type(maxAmt) ~= "number" or maxAmt <= 0 then
        maxAmt = (sources and sources[1] and sources[1].totalAmount) or 1
    end
    if win.drill and win.drill.recapID then maxAmt = win.drill._max or 1 end
    local shown = 0
    local DTd = Enum.DamageMeterType
    local deathsView = DTd and DTd.Deaths and not win.drill
        and win.cfg and win.cfg.type == DTd.Deaths and not M.testMode
    local last = math.min(total, first + vis - 1)
    local meRank
    if db.alwaysShowPlayer ~= false and not win.drill and not M.testMode and not deathsView and total > 0 then
        for r = 1, total do
            if IsSelfSrc(sources[r]) then meRank = r break end
        end
        if meRank and meRank >= first and meRank <= last then meRank = nil end
    end
    for rank = first, last do
        shown = shown + 1
        local src, useRank = sources[deathsView and (total - rank + 1) or rank], rank
        if meRank and rank == last then src, useRank = sources[meRank], meRank end
        if win.drill and not win.drill.recapID then src = SpellRowSrc(win, rank, src, win.drill) end
        UpdateRow(win, shown, useRank, src, maxAmt, db)
    end
    for i = shown + 1, #win.rows do win.rows[i]:Hide() end
    if win.drill then
        local dn = win.drill.name
        local t = (not Secret(dn) and dn and NickFor(dn)) or dn or ""
        if win.drill.recapID then
            local c = DeathClockText(win.drill, win.cfg and win.cfg.session == "overall")
            if c ~= "" then t = t .. "  |cFF808080" .. c .. "|r" end
        end
        local si = win.drill.specIconID
        if si then t = ("|T%d:14:14:0:0:64:64:4:60:4:60|t "):format(si) .. t end
        win.title:SetText(t)
    else
        local title = TYPE_NAMES[win.cfg.type or 0] or "Damage Done"
        if db.sessionTag ~= false then
            local s = win.cfg.session
            local tag = (type(s) == "number") and ("#" .. s) or (s == "overall" and "O" or "C")
            title = title .. " |cFF808080[" .. tag .. "]|r"
        end
        win.title:SetText(title)
    end
    if win.cfg.showTimer then
        win.timer:Show()
        win.timer:SetText(M.testMode and "1:30" or SessionTimerText(win, session))
    else
        win.timer:Hide()
    end
end

function M.RefreshAll()
    for _, win in ipairs(windows) do RefreshWindow(win) end
    if RenderPopout then RenderPopout() end
end

EnterDrill = function(win, src)
    local d = DrillInfo(src)
    if not d then return end
    M.HideRowTooltip()
    win.drill = d
    win.scroll = 0
    RefreshWindow(win)
end

EnterRecapDrill = function(win, src)
    local id = src and src.deathRecapID
    if Secret(id) or type(id) ~= "number" or id <= 0 then return end
    local cf = src.classFile
    if not cf then
        local cfn = src.classFilename
        if not Secret(cfn) and type(cfn) == "string" then cf = cfn end
    end
    local si = src.specIconID
    if Secret(si) or type(si) ~= "number" then si = nil end
    M.HideRowTooltip()
    win.drill = { recapID = id, name = src.name, classFile = cf, specIconID = si }
    win.scroll = 0
    RefreshWindow(win)
end

local tip
local function TipRow(i)
    local r = tip.rows[i]
    if not r then
        r = CreateFrame("Frame", nil, tip)
        r.fill = CreateFrame("StatusBar", nil, r)
        r.fill:SetMinMaxValues(0, 1)
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetPoint("TOPLEFT", r, "TOPLEFT", 0, 0)
        r.icon:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 0, 0)
        r.iconBorder = CreateFrame("Frame", nil, r)
        r.iconBorder:SetAllPoints(r)
        r.iconBorder:SetFrameLevel(r:GetFrameLevel() + 3)
        r.iconDiv = r.iconBorder:CreateTexture(nil, "OVERLAY")
        local tf = CreateFrame("Frame", nil, r.fill)
        tf:SetAllPoints(r.fill)
        tf:SetFrameLevel(r.fill:GetFrameLevel() + 2)
        r.label = tf:CreateFontString(nil, "OVERLAY")
        r.amount = tf:CreateFontString(nil, "OVERLAY")
        r.label:SetPoint("LEFT", tf, "LEFT", 2, 0)
        r.amount:SetPoint("RIGHT", tf, "RIGHT", -2, 0)
        r.amount:SetJustifyH("RIGHT")
        r.label:SetPoint("RIGHT", r.amount, "LEFT", -3, 0)
        r.label:SetJustifyH("LEFT")
        r.label:SetWordWrap(false)
        tip.rows[i] = r
    end
    return r
end

function M.HideRowTooltip()
    if tip then tip:Hide() end
end

ShowRowTooltip = function(win, row)
    local db = TDB()
    if not db or db.tooltipEnabled == false then return end
    if M.testMode or win.drill then return end
    local src = row._src
    if not src then return end
    if InCombatLockdown() and not IsSelfSrc(src) then M.HideRowTooltip() return end
    local DTt = Enum.DamageMeterType
    local deaths = (DTt and DTt.Deaths and win.cfg and win.cfg.type == DTt.Deaths) and true or false
    local d = DrillInfo(src)
    if not d then return end
    local spells, recap
    if deaths then
        local id = src.deathRecapID
        if Secret(id) or type(id) ~= "number" or id <= 0 then M.HideRowTooltip() return end
        recap = RecapRows({ recapID = id })
        if not recap or #recap == 0 then M.HideRowTooltip() return end
    else
        local drill = FetchSource(win.cfg.session, win.cfg.type or 0, d)
        spells = drill and drill.combatSpells
        if not spells or #spells == 0 then M.HideRowTooltip() return end
    end

    if not tip then
        tip = CreateFrame("Frame", "TUI_MeterTooltip", E.UIParent, "BackdropTemplate")
        tip:SetFrameStrata("TOOLTIP")
        tip:SetBackdrop({ bgFile = [[Interface\Buttons\WHITE8x8]], edgeFile = [[Interface\Buttons\WHITE8x8]], edgeSize = 1 })
        tip:SetBackdropColor(0.04, 0.04, 0.04, 0.97)
        tip:SetBackdropBorderColor(0, 0, 0, 1)
        tip:EnableMouse(false)
        tip.title = tip:CreateFontString(nil, "OVERLAY")
        tip.rows = {}
    end

    local font = LSM and LSM:Fetch("font", db.font or "Expressway")
    local flag = (db.fontOutline ~= "NONE") and (db.fontOutline or "OUTLINE") or ""
    local size = db.fontSize or 12
    local barH = db.tooltipBarHeight or 16
    local list = spells or recap
    local n = math.min(#list, db.tooltipBars or 8)
    local start = deaths and (#list - n + 1) or 1
    local tex = (db.barTexture and db.barTexture ~= "" and LSM) and LSM:Fetch("statusbar", db.barTexture)
        or [[Interface\Buttons\WHITE8x8]]
    local pad = 4

    tip.title:SetFont(font or STANDARD_TEXT_FONT, size, flag)
    tip.title:ClearAllPoints()
    tip.title:SetPoint("TOPLEFT", tip, "TOPLEFT", pad + 1, -pad)
    local nm = d.name
    local title = (not Secret(nm) and nm)
        and (NickFor(nm) or (Ambiguate and Ambiguate(nm, "short")) or nm) or ""
    if d.classFile and RAID_CLASS_COLORS[d.classFile] then
        title = RAID_CLASS_COLORS[d.classFile]:WrapTextInColorCode(title)
    end
    if deaths then
        local c = DeathClockText(src, win.cfg and win.cfg.session == "overall")
        if c ~= "" then title = title .. "  |cFF808080" .. c .. "|r" end
    end
    tip.title:SetText(title)

    local top = spells and spells[1] and spells[1].totalAmount
    if Secret(top) or type(top) ~= "number" or top <= 0 then top = nil end
    local cc = (db.classColor ~= false) and d.classFile and RAID_CLASS_COLORS[d.classFile]
    local bc = db.barColor or {}
    local fr, fg2, fb = bc.r or 0.35, bc.g or 0.55, bc.b or 0.8
    if cc then fr, fg2, fb = cc.r, cc.g, cc.b end
    local fmt = TYPE_NO_PS[win.cfg and win.cfg.type or 0] and "total" or db.numberFormat

    local y = pad + size + 5
    for i = 1, n do
        local sp = list[start + i - 1]
        local r = TipRow(i)
        local name, icon, rowClass
        if deaths then
            name, icon = sp.name, sp.specIconID
        else
            name, icon, rowClass = SpellDisplay(sp, d)
        end
        r:SetHeight(barH)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", tip, "TOPLEFT", pad, -y)
        r:SetPoint("TOPRIGHT", tip, "TOPRIGHT", -pad, -y)
        local z = db.iconZoom or 0.05
        r.icon:SetWidth(barH)
        if HasIcon(icon) then
            r.icon:SetTexture(icon)
            r.icon:SetTexCoord(z, 1 - z, z, 1 - z)
            r.icon:Show()
        else
            r.icon:Hide()
        end
        if db.iconBorder and r.icon:IsShown() then
            local s = db.iconBorderSize or 1
            local ibc = db.iconBorderColor or {}
            r.iconDiv:SetColorTexture(ibc.r or 0, ibc.g or 0, ibc.b or 0, ibc.a or 1)
            r.iconDiv:ClearAllPoints()
            r.iconDiv:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", -1, 0)
            r.iconDiv:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", -1, 0)
            r.iconDiv:SetWidth(s + 1)
            r.iconDiv:Show()
        else
            r.iconDiv:Hide()
        end
        r.fill:ClearAllPoints()
        r.fill:SetPoint("TOPLEFT", r, "TOPLEFT", r.icon:IsShown() and (barH + (db.iconGap or 0)) or 0, 0)
        r.fill:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", 0, 0)
        r.fill:SetStatusBarTexture(tex)
        r.label:SetFont(font or STANDARD_TEXT_FONT, size, flag)
        r.amount:SetFont(font or STANDARD_TEXT_FONT, size, flag)
        r.label:SetText(name or "")
        if deaths then
            r.fill:SetStatusBarColor(sp._recapKill and 0.7 or 0.42, 0.14, 0.14)
            r.fill:SetMinMaxValues(0, 1)
            r.fill:SetValue(sp._hpFrac or 0)
            r.amount:SetText(sp._recapText or "")
        else
            local rr, rg, rb = fr, fg2, fb
            if db.classColor ~= false and rowClass and RAID_CLASS_COLORS[rowClass] then
                local c2 = RAID_CLASS_COLORS[rowClass]
                rr, rg, rb = c2.r, c2.g, c2.b
            end
            r.fill:SetStatusBarColor(rr, rg, rb)
            if top then
                FillBar(r.fill, top, sp.totalAmount or 0)
            else
                r.fill:SetMinMaxValues(0, 1)
                r.fill:SetValue(1)
            end
            r.amount:SetText(ValueText(sp.totalAmount, sp.amountPerSecond, fmt))
        end
        r:Show()
        y = y + barH + 1
    end
    for i = n + 1, #tip.rows do tip.rows[i]:Hide() end

    tip:SetHeight(y + pad - 1)
    tip:ClearAllPoints()
    tip:SetPoint("BOTTOMLEFT", win.header, "TOPLEFT", 0, 1)
    tip:SetPoint("BOTTOMRIGHT", win.header, "TOPRIGHT", 0, 1)
    tip:Show()
end

local popout

local function EnsurePopout()
    if popout then return popout end
    popout = CreateFrame("Frame", "TUI_MeterPopout", E.UIParent, "BackdropTemplate")
    popout:SetFrameStrata("DIALOG")
    popout:SetSize(460, 200)
    popout:SetPoint("CENTER", E.UIParent, "CENTER", 0, 60)
    popout:SetBackdrop({ bgFile = [[Interface\Buttons\WHITE8x8]], edgeFile = [[Interface\Buttons\WHITE8x8]], edgeSize = 1 })
    popout:SetBackdropColor(0.04, 0.04, 0.04, 0.97)
    popout:SetBackdropBorderColor(0, 0, 0, 1)
    popout:SetMovable(true)
    popout:SetClampedToScreen(true)
    popout:EnableMouse(true)
    popout:EnableMouseWheel(true)
    popout:SetScript("OnMouseUp", function(_, btn)
        if btn == "RightButton" then popout:Hide() end
    end)
    popout:SetScript("OnMouseWheel", function(_, d)
        if d > 0 then popout.offset = math.max(0, (popout.offset or 0) - 1)
        else popout.offset = (popout.offset or 0) + 1 end
        RenderPopout()
    end)
    popout:RegisterForDrag("LeftButton")
    popout:SetScript("OnDragStart", function() popout:StartMoving() end)
    popout:SetScript("OnDragStop", function() popout:StopMovingOrSizing() end)
    popout.rows = {}

    local header = CreateFrame("Button", nil, popout)
    header:SetPoint("TOPLEFT", popout, "TOPLEFT", 1, -1)
    header:SetPoint("TOPRIGHT", popout, "TOPRIGHT", -1, -1)
    header:SetHeight(26)
    header.bg = header:CreateTexture(nil, "BACKGROUND")
    header.bg:SetAllPoints(header)
    header.bg:SetColorTexture(0.08, 0.08, 0.08, 1)
    header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart", function() popout:StartMoving() end)
    header:SetScript("OnDragStop", function() popout:StopMovingOrSizing() end)
    header:RegisterForClicks("RightButtonUp")
    header:SetScript("OnClick", function() popout:Hide() end)
    popout.header = header
    popout.title = header:CreateFontString(nil, "OVERLAY")
    popout.title:SetPoint("LEFT", header, "LEFT", 8, 0)
    popout.tag = header:CreateFontString(nil, "OVERLAY")
    popout.tag:SetPoint("RIGHT", header, "RIGHT", -8, 0)
    tinsert(UISpecialFrames, "TUI_MeterPopout")
    return popout
end

local function PopoutRow(i)
    local p = popout
    if p.rows[i] then return p.rows[i] end
    local row = CreateFrame("Frame", nil, p)
    row:EnableMouse(true)
    row:RegisterForDrag("LeftButton")
    row:SetScript("OnDragStart", function() popout:StartMoving() end)
    row:SetScript("OnDragStop", function() popout:StopMovingOrSizing() end)
    row:SetScript("OnMouseUp", function(_, btn)
        if btn == "RightButton" then popout:Hide() end
    end)
    row:SetScript("OnEnter", function(self)
        local sid = self._ttSpell
        if not (sid and C_Spell.DoesSpellExist and C_Spell.DoesSpellExist(sid)) then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetSpellByID(sid)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints(row)
    row.fill = CreateFrame("StatusBar", nil, row)
    row.fill:SetMinMaxValues(0, 1)
    row.fill:SetValue(0)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
    row.icon:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
    local tf = CreateFrame("Frame", nil, row.fill)
    tf:SetAllPoints(row.fill)
    tf:SetFrameLevel(row.fill:GetFrameLevel() + 2)
    row.pos = tf:CreateFontString(nil, "OVERLAY")
    row.label = tf:CreateFontString(nil, "OVERLAY")
    row.amount = tf:CreateFontString(nil, "OVERLAY")
    row.pos:SetPoint("LEFT", tf, "LEFT", 4, 0)
    row.amount:SetPoint("RIGHT", tf, "RIGHT", -6, 0)
    row.amount:SetJustifyH("RIGHT")
    row.label:SetPoint("LEFT", row.pos, "RIGHT", 4, 0)
    row.label:SetPoint("RIGHT", row.amount, "LEFT", -6, 0)
    row.label:SetJustifyH("LEFT")
    row.label:SetWordWrap(false)
    p.rows[i] = row
    return row
end

local function RenderRecapPopout(p, db, ctx)
    local ok, events = pcall(C_DeathRecap.GetRecapEvents, ctx.recapID)
    if not ok or type(events) ~= "table" then events = {} end
    local total = #events
    local rowH = math.max(20, math.floor((db.barHeight or 20) + 0.5))
    local maxRows = math.max(4, math.floor(((E.UIParent:GetHeight() or 800) * 0.6) / (rowH + 1)))
    local offMax = math.max(0, total - maxRows)
    if (p.offset or 0) > offMax then p.offset = offMax end
    local first = 1 + (p.offset or 0)
    local font = (LSM and LSM:Fetch("font", db.font or "Expressway")) or STANDARD_TEXT_FONT
    local flag = (db.fontOutline ~= "NONE") and (db.fontOutline or "OUTLINE") or ""
    local tex = (db.barTexture and db.barTexture ~= "" and LSM) and LSM:Fetch("statusbar", db.barTexture) or [[Interface\Buttons\WHITE8x8]]
    local z = db.iconZoom or 0.05
    local deathTime = events[1] and events[1].timestamp
    if Secret(deathTime) or type(deathTime) ~= "number" then deathTime = nil end
    local hpTop = RecapHPTop(events)
    local y, shown = 28, 0

    for di = first, math.min(total, first + maxRows - 1) do
        local idx = total - di + 1   -- oldest at the top, killing blow last
        local ev = events[idx]
        shown = shown + 1
        local row = PopoutRow(shown)
        row:Show()
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", p, "TOPLEFT", 1, -y)
        row:SetPoint("TOPRIGHT", p, "TOPRIGHT", -1, -y)
        row:SetHeight(rowH)
        y = y + rowH + 1
        row.bg:SetColorTexture(0, 0, 0, math.max(db.barBgAlpha or 0, 0.25))
        row.fill:SetStatusBarTexture(tex)
        row.fill:ClearAllPoints()
        row.fill:SetPoint("TOPLEFT", row, "TOPLEFT", rowH + 1, 0)
        row.fill:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 0)
        row.pos:SetFont(font, db.fontSize or 12, flag)
        row.label:SetFont(font, db.fontSize or 12, flag)
        row.amount:SetFont(font, db.valueFontSize or 12, flag)

        local killing = idx == 1
        local nm, at, icon, hpFrac = RecapLine(ev, killing, nil, hpTop)
        row.fill:SetStatusBarColor(killing and 0.7 or 0.42, 0.14, 0.14)
        row.fill:SetMinMaxValues(0, 1)
        row.fill:SetValue(hpFrac)

        row.icon:SetWidth(rowH)
        row.icon:SetTexture(icon)
        row.icon:SetTexCoord(z, 1 - z, z, 1 - z)
        row.label:SetText(nm)

        local ts = ev.timestamp
        if deathTime and not Secret(ts) and type(ts) == "number" and (deathTime - ts) > 0.05 then
            row.pos:SetText(("|cFF808080-%.1fs|r"):format(deathTime - ts))
        else
            row.pos:SetText("")
        end

        row.amount:SetText(at)
        row._src = nil
        local esid = ev.spellId
        row._ttSpell = (not Secret(esid) and type(esid) == "number" and esid > 0) and esid or nil
    end

    for i = shown + 1, #p.rows do p.rows[i]:Hide() end
    p:SetHeight(y + 2)
    p.title:SetFont(font, db.headerFontSize or 13, flag)
    p.tag:SetFont(font, math.max(8, (db.headerFontSize or 13) - 2), flag)
    local nm = ctx.recapName
    nm = (not Secret(nm) and nm) and (NickFor(nm) or nm) or ""
    if ctx.recapClass and RAID_CLASS_COLORS[ctx.recapClass] then
        nm = RAID_CLASS_COLORS[ctx.recapClass]:WrapTextInColorCode(nm)
    end
    if ctx.recapSpec then
        nm = ("|T%d:14:14:0:0:64:64:4:60:4:60|t "):format(ctx.recapSpec) .. nm
    end
    p.title:SetText("|cFF808080Death:|r " .. nm)
    p.tag:SetText("|cFF808080Recap|r")
end

RenderPopout = function()
    local p = popout
    if not (p and p:IsShown() and p.ctx and Active()) then return end
    local db = TDB()
    local ctx = p.ctx
    if ctx.recapID then return RenderRecapPopout(p, db, ctx) end
    local src = FetchSource(ctx.session, ctx.type or 0, ctx.drill)
    local spells = src and src.combatSpells or {}
    local total = #spells
    local rowH = math.max(20, math.floor((db.barHeight or 20) + 0.5))
    local maxRows = math.max(4, math.floor(((E.UIParent:GetHeight() or 800) * 0.6) / (rowH + 1)))
    local T = Enum.DamageMeterType
    local isDamage = T and (ctx.type == T.DamageDone or ctx.type == T.Dps) or (ctx.type or 0) == 0
    local targets = (isDamage and not InCombatLockdown()) and PlayerTargets(ctx) or nil
    if targets and #targets == 0 then targets = nil end
    local spellMax = math.max(0, total - maxRows)
    local tExtra = targets and math.max(0, #targets - 10) or 0
    if (p.offset or 0) > spellMax + tExtra then p.offset = spellMax + tExtra end
    local spellOff = math.min(p.offset or 0, spellMax)
    local tOff = (p.offset or 0) - spellOff
    local first = 1 + spellOff
    local font = (LSM and LSM:Fetch("font", db.font or "Expressway")) or STANDARD_TEXT_FONT
    local flag = (db.fontOutline ~= "NONE") and (db.fontOutline or "OUTLINE") or ""
    local tex = (db.barTexture and db.barTexture ~= "" and LSM) and LSM:Fetch("statusbar", db.barTexture) or [[Interface\Buttons\WHITE8x8]]
    local cc = ctx.drill.classFile and RAID_CLASS_COLORS[ctx.drill.classFile]
    local maxAmt = (spells[1] and spells[1].totalAmount) or 1
    local pTotal = src and src.totalAmount
    local psDiv
    if ctx.session == "overall" and not LiveNow() then
        local dur = frozenOverall
        if dur and dur > 1 then psDiv = dur end
    end
    local z = db.iconZoom or 0.05
    local y = 28
    local shown = 0
    for rank = first, math.min(total, first + maxRows - 1) do
        shown = shown + 1
        local sp = spells[rank]
        local row = PopoutRow(shown)
        row:Show()
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", p, "TOPLEFT", 1, -y)
        row:SetPoint("TOPRIGHT", p, "TOPRIGHT", -1, -y)
        row:SetHeight(rowH)
        y = y + rowH + 1
        row.bg:SetColorTexture(0, 0, 0, math.max(db.barBgAlpha or 0, 0.25))
        row.fill:SetStatusBarTexture(tex)
        row.pos:SetFont(font, db.fontSize or 12, flag)
        row.label:SetFont(font, db.fontSize or 12, flag)
        row.amount:SetFont(font, db.valueFontSize or 12, flag)
        local nm, icon, cf = SpellDisplay(sp, ctx.drill)
        local tsid = sp.spellID
        row._ttSpell = (not Secret(tsid) and type(tsid) == "number" and tsid > 0) and tsid or nil
        row.icon:SetWidth(rowH)
        if HasIcon(icon) then
            row.icon:SetTexture(icon)
            row.icon:SetTexCoord(z, 1 - z, z, 1 - z)
        elseif cf and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[cf] then
            local tc = CLASS_ICON_TCOORDS[cf]
            local w, h = tc[2] - tc[1], tc[4] - tc[3]
            row.icon:SetTexture([[Interface\Glues\CharacterCreate\UI-CharacterCreate-Classes]])
            row.icon:SetTexCoord(tc[1] + w * z, tc[2] - w * z, tc[3] + h * z, tc[4] - h * z)
        else
            row.icon:SetTexture(134400)
            row.icon:SetTexCoord(z, 1 - z, z, 1 - z)
        end
        row.fill:ClearAllPoints()
        row.fill:SetPoint("TOPLEFT", row, "TOPLEFT", rowH + 1, 0)
        row.fill:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 0)
        local rc = (db.classColor ~= false) and cf and RAID_CLASS_COLORS[cf] or cc
        if rc then
            row.fill:SetStatusBarColor(rc.r, rc.g, rc.b)
        else
            local c = db.barColor or {}
            row.fill:SetStatusBarColor(c.r or 0.35, c.g or 0.55, c.b or 0.8)
        end
        FillBar(row.fill, maxAmt, sp.totalAmount or 0)
        row.pos:SetText(rank .. ".")
        if nm then row.label:SetText(nm) else row.label:SetText("") end
        local perSec = sp.amountPerSecond
        if psDiv and type(sp.totalAmount) == "number" and not Secret(sp.totalAmount) then
            perSec = sp.totalAmount / psDiv
        end
        local vt = ValueText(sp.totalAmount, perSec, db.numberFormat)
        local ta = sp.totalAmount
        if type(ta) == "number" and not Secret(ta) and type(pTotal) == "number" and not Secret(pTotal) and pTotal > 0 then
            vt = vt .. ("  |cFF808080%.1f%%|r"):format(ta / pTotal * 100)
        end
        row.amount:SetText(vt)
    end

    if targets then
            shown = shown + 1
            local hr = PopoutRow(shown)
            hr:Show()
            hr:ClearAllPoints()
            hr:SetPoint("TOPLEFT", p, "TOPLEFT", 1, -y)
            hr:SetPoint("TOPRIGHT", p, "TOPRIGHT", -1, -y)
            hr:SetHeight(18)
            y = y + 19
            hr.bg:SetColorTexture(0, 0, 0, 0)
            hr.fill:SetMinMaxValues(0, 1)
            hr.fill:SetValue(0)
            hr.icon:SetTexture(nil)
            hr.icon:SetWidth(1)
            hr.pos:SetFont(font, db.fontSize or 12, flag)
            hr.label:SetFont(font, db.fontSize or 12, flag)
            hr.amount:SetFont(font, db.valueFontSize or 12, flag)
            hr.pos:SetText("")
            hr.label:SetText("|cFF808080Targets|r")
            hr.amount:SetText("")
            hr._ttSpell = nil
            local tMax = targets[1].amount
            for ti = 1 + tOff, math.min(#targets, tOff + 10) do
                local tg = targets[ti]
                shown = shown + 1
                local row = PopoutRow(shown)
                row:Show()
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", p, "TOPLEFT", 1, -y)
                row:SetPoint("TOPRIGHT", p, "TOPRIGHT", -1, -y)
                row:SetHeight(rowH)
                y = y + rowH + 1
                row.bg:SetColorTexture(0, 0, 0, math.max(db.barBgAlpha or 0, 0.25))
                row.fill:SetStatusBarTexture(tex)
                row.fill:ClearAllPoints()
                row.fill:SetPoint("TOPLEFT", row, "TOPLEFT", 1, 0)
                row.fill:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 0)
                row.fill:SetStatusBarColor(0.6, 0.22, 0.22)
                row.fill:SetMinMaxValues(0, tMax > 0 and tMax or 1)
                row.fill:SetValue(tg.amount)
                row.icon:SetTexture(nil)
                row.icon:SetWidth(1)
                row.pos:SetFont(font, db.fontSize or 12, flag)
                row.label:SetFont(font, db.fontSize or 12, flag)
                row.amount:SetFont(font, db.valueFontSize or 12, flag)
                row.pos:SetText(ti .. ".")
                row.label:SetText(tg.name)
                local vt = Abbrev(tg.amount)
                if type(pTotal) == "number" and not Secret(pTotal) and pTotal > 0 then
                    vt = vt .. ("  |cFF808080%.1f%%|r"):format(tg.amount / pTotal * 100)
                end
                row.amount:SetText(vt)
                row._ttSpell = nil
            end
    end

    for i = shown + 1, #p.rows do p.rows[i]:Hide() end
    p:SetHeight(y + 2)
    p.title:SetFont(font, db.headerFontSize or 13, flag)
    p.tag:SetFont(font, math.max(8, (db.headerFontSize or 13) - 2), flag)
    local nm = ctx.drill.name
    if not Secret(nm) and nm then nm = NickFor(nm) or nm end
    local typeName = TYPE_NAMES[ctx.type or 0] or ""
    if nm and not Secret(nm) then
        local si = ctx.drill.specIconID
        if si then nm = ("|T%d:14:14:0:0:64:64:4:60:4:60|t "):format(si) .. nm end
        p.title:SetText("|cFF808080" .. typeName .. ":|r " .. nm)
    else
        p.title:SetText(nm or "")
    end
    local s = ctx.session
    local tag = (type(s) == "number") and ("#" .. s) or (s == "overall" and "Overall" or "Current")
    p.tag:SetText("|cFF808080" .. tag .. "|r")
end

function M.OpenPopout(win, drill)
    if not drill then return end
    local p = EnsurePopout()
    p.ctx = { session = win.cfg.session, type = win.cfg.type, drill = drill }
    p.offset = 0
    p:Show()
    RenderPopout()
end

function M.OpenDeathRecap(src)
    local id = src and (src.deathRecapID or src.recapID)
    if Secret(id) or type(id) ~= "number" or id <= 0 then return false end
    if not (C_DeathRecap and C_DeathRecap.GetRecapEvents) then return false end
    if C_DeathRecap.HasRecapEvents and not C_DeathRecap.HasRecapEvents(id) then return false end
    local cf = src.classFile
    if not cf then
        local cfn = src.classFilename
        if not Secret(cfn) and type(cfn) == "string" then cf = cfn end
    end
    local si = src.specIconID
    if Secret(si) or type(si) ~= "number" then si = nil end
    local p = EnsurePopout()
    p.ctx = { recapID = id, recapName = src.name, recapClass = cf, recapSpec = si }
    p.offset = 0
    p:Show()
    RenderPopout()
    return true
end

local function StopExpand(win)
    if not win._expanding then return end
    win._expanding = nil
    win.header:SetScript("OnUpdate", nil)
    if win._prevStrata then win.frame:SetFrameStrata(win._prevStrata); win._prevStrata = nil end
    if ApplyLayout then ApplyLayout() end
    M.RefreshAll()
end

local function ExpandMaxHeight(win, db)
    local total = win._lastTotal or 0
    local step = (db.barHeight or 18) + (db.barSpacing or 1)
    local needed = (db.headerHeight or 20) + (db.contentPad or 1) + total * step + 8
    local screen = (E.UIParent:GetTop() or 1000) - (win.frame:GetBottom() or 0) - 10
    return math.max(win._expandBaseH or 0, math.min(needed, screen))
end

local function ExpandTick(win)
    if not IsMouseButtonDown("LeftButton") then StopExpand(win); return end
    local db = TDB()
    if not db then return end
    local _, cy = GetCursorPosition()
    cy = cy / win.frame:GetEffectiveScale()
    local dh = cy - (win._expandStartY or cy)
    local newH = math.max(win._expandBaseH or 0, math.min((win._expandBaseH or 0) + dh, ExpandMaxHeight(win, db)))
    win.frame:SetHeight(newH)
    RefreshWindow(win)
end

local menuFrame
local MENU_ROW = 20
local RenderMenu

local function EnsureMenu()
    if menuFrame then return menuFrame end
    menuFrame = CreateFrame("Frame", "TUI_MeterMenuFrame", E.UIParent, "BackdropTemplate")
    menuFrame:SetFrameStrata("FULLSCREEN_DIALOG")
    menuFrame:SetFrameLevel(110)
    menuFrame:SetBackdrop({ bgFile = [[Interface\Buttons\WHITE8x8]], edgeFile = [[Interface\Buttons\WHITE8x8]], edgeSize = 1 })
    menuFrame:SetBackdropColor(0.04, 0.04, 0.04, 0.97)
    menuFrame:SetBackdropBorderColor(0, 0, 0, 1)
    menuFrame:SetClampedToScreen(true)
    menuFrame:Hide()
    menuFrame.rows = {}

    local watcher = CreateFrame("Frame")
    watcher:SetScript("OnEvent", function()
        if menuFrame:IsShown() and not menuFrame:IsMouseOver() then menuFrame:Hide() end
    end)
    menuFrame:SetScript("OnShow", function() watcher:RegisterEvent("GLOBAL_MOUSE_DOWN") end)
    menuFrame:SetScript("OnHide", function()
        watcher:UnregisterEvent("GLOBAL_MOUSE_DOWN")
        menuFrame._closedWin, menuFrame._closedKind, menuFrame._closedAt = menuFrame.win, menuFrame.kind, GetTime()
        menuFrame.win = nil
        menuFrame.kind = nil
    end)

    menuFrame.upHint = menuFrame:CreateFontString(nil, "OVERLAY")
    menuFrame.upHint:SetFont(STANDARD_TEXT_FONT, 9, "OUTLINE")
    menuFrame.upHint:SetPoint("TOPRIGHT", menuFrame, "TOPRIGHT", -5, -4)
    menuFrame.upHint:SetText("|cFF808080^|r")
    menuFrame.upHint:Hide()
    menuFrame.downHint = menuFrame:CreateFontString(nil, "OVERLAY")
    menuFrame.downHint:SetFont(STANDARD_TEXT_FONT, 9, "OUTLINE")
    menuFrame.downHint:SetPoint("BOTTOMRIGHT", menuFrame, "BOTTOMRIGHT", -5, 4)
    menuFrame.downHint:SetText("|cFF808080v|r")
    menuFrame.downHint:Hide()

    menuFrame:EnableMouseWheel(true)
    menuFrame:SetScript("OnMouseWheel", function(_, d)
        if d > 0 then
            if (menuFrame.offset or 0) <= 0 then return end
            menuFrame.offset = menuFrame.offset - 1
        else
            if not menuFrame._lastShown or menuFrame._lastShown >= #(menuFrame.entries or {}) then return end
            menuFrame.offset = (menuFrame.offset or 0) + 1
        end
        RenderMenu(menuFrame)
    end)

    tinsert(UISpecialFrames, "TUI_MeterMenuFrame")
    return menuFrame
end

local function MenuRow(i)
    local m = EnsureMenu()
    if m.rows[i] then return m.rows[i] end
    local row = CreateFrame("Button", nil, m)
    row:SetHeight(MENU_ROW)
    row:SetPoint("TOPLEFT", m, "TOPLEFT", 1, -(1 + (i - 1) * MENU_ROW))
    row:SetPoint("TOPRIGHT", m, "TOPRIGHT", -1, -(1 + (i - 1) * MENU_ROW))
    row:RegisterForClicks("LeftButtonUp")
    row:SetHighlightTexture([[Interface\Buttons\WHITE8x8]])
    row:GetHighlightTexture():SetVertexColor(1, 1, 1, 0.08)
    row.text = row:CreateFontString(nil, "OVERLAY")
    row.text:SetPoint("LEFT", row, "LEFT", 8, 0)
    row.text:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    row.text:SetJustifyH("LEFT")
    row.text:SetWordWrap(false)
    row.line = row:CreateTexture(nil, "OVERLAY")
    row.line:SetColorTexture(1, 1, 1, 0.12)
    row.line:SetHeight(1)
    row.line:SetPoint("LEFT", row, "LEFT", 6, 0)
    row.line:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    m.rows[i] = row
    return row
end

local function DoResetData()
    if C_DamageMeter.ResetAllCombatSessions then C_DamageMeter.ResetAllCombatSessions() end
    frozenCur, frozenOverall = 0, 0
    for _, w in ipairs(windows) do
        if w.cfg and type(w.cfg.session) == "number" then w.cfg.session = "current" end
    end
    M.RefreshAll()
end

local confirm
local function EnsureConfirm()
    if confirm then return confirm end
    confirm = CreateFrame("Frame", "TUI_MeterConfirmFrame", E.UIParent, "BackdropTemplate")
    confirm:SetFrameStrata("FULLSCREEN_DIALOG")
    confirm:SetFrameLevel(130)
    confirm:SetSize(260, 84)
    confirm:SetBackdrop({ bgFile = [[Interface\Buttons\WHITE8x8]], edgeFile = [[Interface\Buttons\WHITE8x8]], edgeSize = 1 })
    confirm:SetBackdropColor(0.04, 0.04, 0.04, 0.97)
    confirm:SetBackdropBorderColor(0, 0, 0, 1)
    confirm:EnableMouse(true)
    confirm:Hide()
    confirm.text = confirm:CreateFontString(nil, "OVERLAY")
    confirm.text:SetPoint("TOP", confirm, "TOP", 0, -16)
    local function MkBtn(x)
        local b = CreateFrame("Button", nil, confirm, "BackdropTemplate")
        b:SetSize(105, 26)
        b:SetBackdrop({ bgFile = [[Interface\Buttons\WHITE8x8]], edgeFile = [[Interface\Buttons\WHITE8x8]], edgeSize = 1 })
        b:SetBackdropColor(0.12, 0.12, 0.12, 1)
        b:SetBackdropBorderColor(0, 0, 0, 1)
        b:SetPoint("BOTTOM", confirm, "BOTTOM", x, 12)
        b.text = b:CreateFontString(nil, "OVERLAY")
        b.text:SetPoint("CENTER")
        b:SetHighlightTexture([[Interface\Buttons\WHITE8x8]])
        b:GetHighlightTexture():SetVertexColor(1, 1, 1, 0.08)
        return b
    end
    confirm.yes = MkBtn(-57)
    confirm.no = MkBtn(57)
    confirm.yes:SetScript("OnClick", function() confirm:Hide(); DoResetData() end)
    confirm.no:SetScript("OnClick", function() confirm:Hide() end)
    tinsert(UISpecialFrames, "TUI_MeterConfirmFrame")
    return confirm
end

local function ShowConfirm(text, yesText, noText)
    local db = TDB()
    if not db then return end
    local c = EnsureConfirm()
    local font = (LSM and LSM:Fetch("font", db.font or "Expressway")) or STANDARD_TEXT_FONT
    local flag = (db.fontOutline ~= "NONE") and (db.fontOutline or "OUTLINE") or ""
    c.text:SetFont(font, (db.fontSize or 12) + 1, flag)
    c.yes.text:SetFont(font, db.fontSize or 12, flag)
    c.no.text:SetFont(font, db.fontSize or 12, flag)
    c.text:SetText(text)
    c.yes.text:SetText(yesText)
    c.no.text:SetText(noText)
    c:ClearAllPoints()
    local p = Panel()
    if E.db.thingsUI.rightChatAsBackground and p then
        c:SetPoint("CENTER", p, "CENTER", 0, 30)
    else
        c:SetPoint("CENTER", E.UIParent, "CENTER", 0, -100)
    end
    c:Show()
end

local function ShowResetConfirm()
    ShowConfirm("Reset all damage meter data?", "|cFFFF5C5CReset|r", "Cancel")
end

-- a new dungeon or raid: Blizzard can only wipe every session, so ask by default
local function InstanceResetMode(db)
    if not db then return "never" end
    if db.instanceReset then return db.instanceReset end
    if db.resetOnNewInstance == false then return "never" end
    return "ask"
end

local function OnNewInstance()
    local mode = InstanceResetMode(TDB())
    if mode == "always" then
        DoResetData()
    elseif mode == "ask" then
        ShowConfirm("New instance: reset damage meter data?", "|cFFFF5C5CReset|r", "Keep")
    end
end

local function BuildTypeEntries(win)
    local e = {}
    for _, t in ipairs(TYPE_ORDER) do
        e[#e + 1] = { label = TYPE_NAMES[t], selected = win.cfg.type == t, func = function()
            win.cfg.type = t; win.scroll = 0; win.drill = nil
        end }
    end
    return e
end

local function AllOnSameSegment()
    local id
    for _, w in ipairs(windows) do
        if w.cfg then
            if type(w.cfg.session) ~= "number" then return false end
            id = id or w.cfg.session
            if w.cfg.session ~= id then return false end
        end
    end
    return id ~= nil
end

local function SetSession(win, session)
    if AllOnSameSegment() then
        for _, w in ipairs(windows) do
            if w.cfg then w.cfg.session = session; w.scroll = 0; w.drill = nil end
        end
    else
        win.cfg.session = session
        win.scroll = 0
        win.drill = nil
    end
end

local function BuildSessionEntries(win)
    local db = TDB()
    local e = {}
    e[#e + 1] = { label = "Current", selected = win.cfg.session ~= "overall" and type(win.cfg.session) ~= "number", func = function()
        SetSession(win, "current")
    end }
    e[#e + 1] = { label = "Overall", selected = win.cfg.session == "overall", func = function()
        SetSession(win, "overall")
    end }
    local avail = C_DamageMeter.GetAvailableCombatSessions and C_DamageMeter.GetAvailableCombatSessions()
    if avail and #avail > 0 then
        e[#e + 1] = { divider = true }
        e[#e + 1] = { header = "Segments" }
        local maxSeg = db.menuSegments or 20
        local count = 0
        for i = #avail, 1, -1 do
            count = count + 1
            if count > maxSeg then break end
            local s = avail[i]
            local nm = (s.name and s.name ~= "") and s.name or ("Combat " .. s.sessionID)
            if type(s.durationSeconds) == "number" and not Secret(s.durationSeconds) then
                nm = ("%s |cFF808080[%s]|r"):format(nm, Clock(s.durationSeconds))
            end
            nm = ("|cFF808080%d.|r %s"):format(count, nm)
            local id = s.sessionID
            e[#e + 1] = { label = nm, selected = win.cfg.session == id, func = function()
                for _, w in ipairs(windows) do
                    if w.cfg then w.cfg.session = id; w.scroll = 0; w.drill = nil end
                end
            end }
        end
    end
    e[#e + 1] = { divider = true }
    e[#e + 1] = { label = "Test Mode", selected = M.testMode and true or false, func = function()
        M.testMode = not M.testMode
    end }
    e[#e + 1] = { label = "Reset Data", func = ShowResetConfirm }
    e[#e + 1] = { label = "Settings", func = function()
        if E.ToggleOptions then E:ToggleOptions("thingsUI,modulesTab,damageMeter") end
    end }
    return e
end

RenderMenu = function(m)
    local db = TDB()
    if not db then return end
    local font = LSM and LSM:Fetch("font", db.font or "Expressway")
    local flag = (db.fontOutline ~= "NONE") and (db.fontOutline or "OUTLINE") or ""
    local entries = m.entries or {}
    local first = m.offset or 0
    local h = 2
    local shown = 0
    m._lastShown = first
    for idx = first + 1, #entries do
        local entry = entries[idx]
        local rowH = entry.divider and 7 or MENU_ROW
        if h + rowH + 2 > (m.maxH or 800) and shown > 0 then break end
        shown = shown + 1
        local row = MenuRow(shown)
        row:Show()
        row.line:Hide()
        row.text:SetFont(font or STANDARD_TEXT_FONT, db.fontSize or 12, flag)
        row.text:SetText("")
        row:SetScript("OnClick", nil)
        if entry.divider then
            row:EnableMouse(false)
            row:SetHeight(7)
            row.line:Show()
        else
            row:SetHeight(MENU_ROW)
            row:EnableMouse(not entry.header)
            if entry.header then
                row.text:SetText("|cFF808080" .. entry.header .. "|r")
            elseif entry.selected then
                row.text:SetText("|cFF8080FF" .. entry.label .. "|r")
            else
                row.text:SetText(entry.label)
            end
            row:SetScript("OnClick", function()
                if entry.func then entry.func() end
                m:Hide()
                M.RefreshAll()
            end)
        end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", m, "TOPLEFT", 1, -h)
        row:SetPoint("TOPRIGHT", m, "TOPRIGHT", -1, -h)
        h = h + rowH
        m._lastShown = idx
    end
    for i = shown + 1, #m.rows do m.rows[i]:Hide() end
    if m.autoHeight then m:SetHeight(h + 2) end
    m.upHint:SetShown(first > 0)
    m.downHint:SetShown(m._lastShown < #entries)
end

function M.ShowModeMenu(win, kind)
    kind = kind or "types"
    local m = EnsureMenu()
    if m:IsShown() and m.win == win and m.kind == kind then m:Hide(); return end
    if m._closedWin == win and m._closedKind == kind and GetTime() - (m._closedAt or 0) < 0.4 then
        m._closedWin = nil
        return
    end
    m._closedWin = nil
    local db = TDB()
    if not db then return end
    m.entries = (kind == "session") and BuildSessionEntries(win) or BuildTypeEntries(win)
    m.offset = 0
    m:ClearAllPoints()
    if kind == "session" then
        m.autoHeight = true
        local headerTop = win.header:GetTop() or 0
        local screenTop = E.UIParent:GetTop() or 1000
        m.maxH = math.max(MENU_ROW + 4, screenTop - headerTop - 8)
        m:SetPoint("BOTTOMLEFT", win.header, "TOPLEFT", 0, 1)
        m:SetPoint("BOTTOMRIGHT", win.header, "TOPRIGHT", 0, 1)
    else
        m.autoHeight = false
        m.maxH = math.max(MENU_ROW + 4, (win.frame:GetHeight() or 200) - (win.header:GetHeight() or 20))
        m:SetPoint("TOPLEFT", win.header, "BOTTOMLEFT", 0, 1)
        m:SetPoint("BOTTOMRIGHT", win.frame, "BOTTOMRIGHT", 0, 0)
    end
    m.win = win
    m.kind = kind
    RenderMenu(m)
    m:Show()
end

local function CreateWindow(i)
    local db = TDB()
    local f = CreateFrame("Frame", "TUI_MeterWindow" .. i, E.UIParent, "BackdropTemplate")
    f:SetSize(db.windowWidth or 260, db.windowHeight or 180)
    f:SetPoint("CENTER", E.UIParent, "CENTER", (i - 1) * 280 - 400, -200)

    local header = CreateFrame("Button", nil, f)
    header:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    header:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
    header:SetHeight(db.headerHeight or 20)
    header.bg = header:CreateTexture(nil, "BACKGROUND")
    header.bg:SetAllPoints(header)
    header.bg:SetColorTexture(0.08, 0.08, 0.08, 0.9)
    header:RegisterForClicks("RightButtonUp")
    header:RegisterForDrag("LeftButton")

    header.borderFrame = CreateFrame("Frame", nil, header, "BackdropTemplate")
    header.borderFrame:SetAllPoints(header)
    header.borderFrame:SetFrameLevel(header:GetFrameLevel() + 5)
    header.borderFrame:Hide()

    local title = header:CreateFontString(nil, "OVERLAY")
    title:SetPoint("LEFT", header, "LEFT", 4, 0)
    local timer = header:CreateFontString(nil, "OVERLAY")
    timer:SetPoint("RIGHT", header, "RIGHT", -4, 0)

    local content = CreateFrame("Frame", nil, f)
    content:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -(db.contentPad or 1))
    content:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
    content:SetClipsChildren(true)

    f.divider = CreateFrame("Frame", nil, f)
    f.divider:SetFrameLevel(f:GetFrameLevel() + 10)
    f.divider.tex = f.divider:CreateTexture(nil, "OVERLAY")
    f.divider.tex:SetAllPoints(f.divider)
    f.divider:Hide()

    f.dividerTop = CreateFrame("Frame", nil, f)
    f.dividerTop:SetFrameLevel(f:GetFrameLevel() + 10)
    f.dividerTop.tex = f.dividerTop:CreateTexture(nil, "OVERLAY")
    f.dividerTop.tex:SetAllPoints(f.dividerTop)
    f.dividerTop:Hide()

    local win = { frame = f, header = header, title = title, timer = timer, content = content, rows = {}, cfg = db.windows[i], index = i, scroll = 0 }
    header:SetScript("OnClick", function() M.ShowModeMenu(win, "session") end)
    header:SetScript("OnDragStart", function()
        if not (Active() and E.db.thingsUI.rightChatAsBackground and Panel()) then return end
        local left, bottom = f:GetLeft(), f:GetBottom()
        if not (left and bottom) then return end
        win._expandBaseH = f:GetHeight()
        local _, cy = GetCursorPosition()
        win._expandStartY = cy / f:GetEffectiveScale()
        win._prevStrata = f:GetFrameStrata()
        f:SetFrameStrata("DIALOG")
        f:ClearAllPoints()
        f:SetPoint("BOTTOMLEFT", E.UIParent, "BOTTOMLEFT", left, bottom)
        win._expanding = true
        header:SetScript("OnUpdate", function() ExpandTick(win) end)
    end)
    header:SetScript("OnDragStop", function() StopExpand(win) end)

    f:EnableMouse(true)
    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function(_, delta)
        win.scroll = math.max(0, (win.scroll or 0) - delta)
        RefreshWindow(win)
    end)
    f:SetScript("OnMouseUp", function(_, btn)
        if btn == "RightButton" then
            if win.drill then
                win.drill = nil; win.scroll = 0; RefreshWindow(win)
            else
                M.ShowModeMenu(win)
            end
        end
    end)

    if ns.MoverSync and ns.MoverSync.CreateManaged then
        ns.MoverSync.CreateManaged(f, "TUI_MeterMover" .. i, "thingsUI Meter " .. i, {
            configString = "thingsUI,modulesTab,damageMeter",
            shouldDisable = function()
                return not Active() or (E.db.thingsUI.rightChatAsBackground and true or false)
            end,
            onSave = function(point, relPoint, x, y)
                local c = win.cfg
                if c then c.point, c.relPoint, c.x, c.y = point, relPoint, x, y end
            end,
        })
    end

    windows[i] = win
    return win
end

local function ApplyWindowChrome(win)
    local db = TDB()
    local font = LSM and LSM:Fetch("font", db.font or "Expressway")
    local flag = (db.fontOutline ~= "NONE") and (db.fontOutline or "OUTLINE") or ""
    if font then
        win.title:SetFont(font, db.headerFontSize or 11, flag)
        win.timer:SetFont(font, db.headerFontSize or 11, flag)
    end
    win.header:SetHeight(db.headerHeight or 20)

    local wb, hb = db.windowBorder == true, db.headerBorder ~= false
    local bs = db.windowBorderSize or 1
    local c = db.windowBorderColor or {}
    local br, bg2, bb, ba = c.r or 0, c.g or 0, c.b or 0, c.a or 1
    if wb then
        win.frame:SetBackdrop({ bgFile = [[Interface\Buttons\WHITE8x8]], edgeFile = [[Interface\Buttons\WHITE8x8]], edgeSize = bs })
        win.frame:SetBackdropBorderColor(br, bg2, bb, ba)
    else
        win.frame:SetBackdrop({ bgFile = [[Interface\Buttons\WHITE8x8]] })
    end
    win.frame:SetBackdropColor(0, 0, 0, db.bgAlpha or 0)

    local header = win.header
    if hb then
        header.borderFrame:SetBackdrop({ edgeFile = [[Interface\Buttons\WHITE8x8]], edgeSize = bs })
        header.borderFrame:SetBackdropBorderColor(br, bg2, bb, ba)
        header.borderFrame:Show()
    else
        header.borderFrame:Hide()
    end

    local gap = db.windowGap or -1
    local off = -(gap + bs) / 2
    local divider = win.frame.divider
    if win._dividerOn and db.windowDivider ~= false then
        divider:ClearAllPoints()
        divider:SetPoint("TOPLEFT", win.frame, "TOPLEFT", off, 0)
        divider:SetPoint("BOTTOMLEFT", win.frame, "BOTTOMLEFT", off, 0)
        divider:SetWidth(bs)
        divider.tex:SetColorTexture(br, bg2, bb, ba)
        divider:Show()
    else
        divider:Hide()
    end
    local dividerTop = win.frame.dividerTop
    if win._dividerTopOn and db.windowDivider ~= false then
        dividerTop:ClearAllPoints()
        dividerTop:SetPoint("TOPLEFT", win.frame, "TOPLEFT", 0, -off)
        dividerTop:SetPoint("TOPRIGHT", win.frame, "TOPRIGHT", 0, -off)
        dividerTop:SetHeight(bs)
        dividerTop.tex:SetColorTexture(br, bg2, bb, ba)
        dividerTop:Show()
    else
        dividerTop:Hide()
    end

    local inset = wb and bs or 0
    win.content:ClearAllPoints()
    win.content:SetPoint("TOPLEFT", header, "BOTTOMLEFT", inset, -(db.contentPad or 1))
    win.content:SetPoint("BOTTOMRIGHT", win.frame, "BOTTOMRIGHT", -inset, inset)
end

ApplyLayout = function()
    if not Active() then return end
    local db = TDB()
    local cells = Cells(db)
    local docked = E.db.thingsUI.rightChatAsBackground and Panel()
    local pad = db.panelInset or 0
    local gap = db.windowGap or -1
    for i, win in ipairs(windows) do
        if win._expanding then StopExpand(win) end
        local cell = cells[i]
        local shown = cell and win.cfg and win.cfg.shown ~= false
        win._dividerOn, win._dividerTopOn = false, false
        win.frame:SetShown(shown and true or false)
        if shown then
            if docked then
                local p = Panel()
                local pw = (p:GetWidth() or 0) - pad * 2
                local ph = (p:GetHeight() or 0) - pad * 2
                if pw > 50 and ph > 50 then
                    local x0 = cell[1] * pw + (cell[1] > 0.001 and gap / 2 or 0)
                    local x1 = (cell[1] + cell[3]) * pw - ((cell[1] + cell[3]) < 0.999 and gap / 2 or 0)
                    local y0 = cell[2] * ph + (cell[2] > 0.001 and gap / 2 or 0)
                    local y1 = (cell[2] + cell[4]) * ph - ((cell[2] + cell[4]) < 0.999 and gap / 2 or 0)
                    win.frame:ClearAllPoints()
                    win.frame:SetPoint("TOPLEFT", p, "TOPLEFT", pad + x0, -(pad + y0))
                    win.frame:SetSize(math.max(20, x1 - x0), math.max(20, y1 - y0))
                    win._dividerOn = cell[1] > 0.001
                    win._dividerTopOn = cell[2] > 0.001
                end
                if ns.MoverSync then ns.MoverSync.SetManagedEnabled("TUI_MeterMover" .. i, false) end
            else
                win.frame:SetSize(db.windowWidth or 260, db.windowHeight or 180)
                local mv = _G["TUI_MeterMover" .. i]
                win.frame:ClearAllPoints()
                if mv then
                    win.frame:SetPoint("CENTER", mv, "CENTER", 0, 0)
                else
                    local cfg = win.cfg
                    if cfg.point then
                        win.frame:SetPoint(cfg.point, E.UIParent, cfg.relPoint or cfg.point, cfg.x or 0, cfg.y or 0)
                    else
                        win.frame:SetPoint("CENTER", E.UIParent, "CENTER", (i - 1) * 280 - 400, -200)
                    end
                end
                if ns.MoverSync then ns.MoverSync.SetManagedEnabled("TUI_MeterMover" .. i, true) end
            end
        elseif windows[i] and ns.MoverSync then
            ns.MoverSync.SetManagedEnabled("TUI_MeterMover" .. i, false)
        end
    end
    for _, win in ipairs(windows) do
        win._staticSig = (win._staticSig or 0) + 1
        ApplyWindowChrome(win)
        LayoutRows(win)
    end
end

local ticker
local function StopTicker()
    if ticker then ticker:Cancel(); ticker = nil end
end
local function StartTicker()
    if ticker or not Active() then return end
    local rate = TDB().refreshRate or 0.5
    ticker = C_Timer.NewTicker(rate, M.RefreshAll)
end

local lastEventPaint = 0
local pendingRefresh = false
local function QueueRefresh()
    if pendingRefresh then return end
    pendingRefresh = true
    C_Timer.After(0.1, function() pendingRefresh = false; M.RefreshAll() end)
end

-- every window onto one session
local function SwapAll(session)
    for _, w in ipairs(windows) do
        if w.cfg then w.cfg.session = session; w.scroll = 0; w.drill = nil end
    end
    QueueRefresh()
end

local function NewInstance()
    OnNewInstance()
    local db = TDB()
    if db and db.swapCurrentOnInstance then SwapAll("current") end
end

-- a key starts Overall over (EUI parity), apart from the zoning-in choice
local function KeyStart()
    local db = TDB()
    if db and db.resetOnKeyStart ~= false then
        if confirm then confirm:Hide() end
        DoResetData()
    end
    if db and db.swapCurrentOnInstance then SwapAll("current") end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")

local COMBAT_EVENTS = {
    "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "ENCOUNTER_START", "ENCOUNTER_END",
    "DAMAGE_METER_RESET", "DAMAGE_METER_COMBAT_SESSION_UPDATED", "DAMAGE_METER_CURRENT_SESSION_UPDATED",
    "CHALLENGE_MODE_START", "CHALLENGE_MODE_COMPLETED",
    "GROUP_ROSTER_UPDATE", "PLAYER_SPECIALIZATION_CHANGED", "ADDON_RESTRICTION_STATE_CHANGED",
}

local encounterActive = false
local lastInstMap
local settleAt = 0
local function BeginFightClock()
    combatStart = GetTime()
    lastFightStart = combatStart; lastFightStartWall = time()
    fightBase = frozenOverall or 0
end
local function EndFight()
    fightOn = false
    lastCombatEnd = GetTime()
    if combatStart then
        frozenOverall = (frozenOverall or 0) + (GetTime() - combatStart)
        frozenCur = GetTime() - combatStart
        if lastFightStartWall > 0 then
            fightLog[#fightLog + 1] = { sw = lastFightStartWall, ew = time(), base = fightBase }
            if #fightLog > 200 then table.remove(fightLog, 1) end
        end
    end
    combatStart = nil
    StopTicker()
    pinnedSession = NewestSessionID() or liveSessionID
    M.RefreshAll()
    C_Timer.After(0.5, function()
        pinnedSession = NewestSessionID() or pinnedSession
        HarvestNames()
        M.RefreshAll()
    end)
end
local function ScheduleSettle()
    settleAt = GetTime() + 3
    C_Timer.After(3.1, function()
        if fightOn and not InCombatLockdown() and GetTime() >= settleAt then EndFight() end
    end)
end
local eventsActive = false
local function SetEventsActive(on)
    if on == eventsActive then return end
    eventsActive = on
    for _, e in ipairs(COMBAT_EVENTS) do
        if on then
            local known = C_EventUtils and C_EventUtils.IsEventValid
            if known and known(e) or (not known and (C_DamageMeter or not e:find("^DAMAGE_METER"))) then
                ev:RegisterEvent(e)
            end
        else
            ev:UnregisterEvent(e)
        end
    end
end
ev:SetScript("OnEvent", function(_, event, arg1, arg2)
    if not Active() then return end
    if event == "ENCOUNTER_START" then
        encounterActive = true
        frozenCur = 0
        liveSessionID, pinnedSession = nil, nil
        if InCombatLockdown() and not combatStart then
            BeginFightClock()
        end
        lastEventPaint = 0
        StartTicker()
        QueueRefresh()
    elseif event == "ENCOUNTER_END" then
        encounterActive = false
        if fightOn and not InCombatLockdown() then EndFight() end
    elseif event == "PLAYER_REGEN_DISABLED" then
        if fightOn and combatStart then
            fightOn = false
        else
            BeginFightClock()
            frozenCur = 0
            liveSessionID, pinnedSession = nil, nil
        end
        StartTicker()
        QueueRefresh()
    elseif event == "PLAYER_REGEN_ENABLED" then
        if UnitIsDeadOrGhost("player") and (encounterActive or GroupInCombat()) then
            fightOn = true
            ScheduleSettle()
        else
            EndFight()
        end
    elseif event == "DAMAGE_METER_CURRENT_SESSION_UPDATED" then
        if InFight() then
            frozenCur = 0
            if not combatStart then
                BeginFightClock()
            end
            if fightOn and not InCombatLockdown() then ScheduleSettle() end
            QueueRefresh()
            StartTicker()
        elseif GetTime() - lastCombatEnd < 3 then
            QueueRefresh()
        end
    elseif event == "DAMAGE_METER_RESET" then
        frozenCur, frozenOverall = 0, 0
        fightBase = 0
        wipe(fightLog)
        liveSessionID, pinnedSession = nil, nil
        QueueRefresh()
    elseif event == "DAMAGE_METER_COMBAT_SESSION_UPDATED" then
        if type(arg2) == "number" and arg2 ~= 0 then liveSessionID = arg2 end
        if fightOn and not InCombatLockdown() then
            EndFight()
        elseif InCombatLockdown() then
            local now = GetTime()
            if now - lastEventPaint >= 1 then
                lastEventPaint = now
                QueueRefresh()
            end
        elseif (GetTime() - lastCombatEnd) < 3 then
            QueueRefresh()
        end
    elseif event == "CHALLENGE_MODE_START" then
        KeyStart()
    elseif event == "CHALLENGE_MODE_COMPLETED" then
        local db = TDB()
        if db and db.swapOverallOnKeyEnd then SwapAll("overall") end
    elseif event == "GROUP_ROSTER_UPDATE" or event == "PLAYER_SPECIALIZATION_CHANGED" then
        QueueHarvest(true)
    elseif event == "ADDON_RESTRICTION_STATE_CHANGED" then
        -- names and amounts read plain again a moment after combat ends
        local T = Enum.AddOnRestrictionType
        if T and arg1 == T.Combat and not Restricted() then
            HarvestNames()
            QueueRefresh()
        end
    elseif event == "PLAYER_ENTERING_WORLD" then
        local inInst = IsInInstance()
        local mapID = inInst and select(8, GetInstanceInfo()) or nil
        if mapID and mapID ~= lastInstMap and not arg1 and not arg2 then NewInstance() end
        if mapID then lastInstMap = mapID end
        QueueHarvest(true)
        C_Timer.After(1, function() TUI:UpdateTUIMeter() end)
    end
end)

ns.SlashCommand("meter", function()
    local P = function(s) print("|cFF8080FFTUIMeter|r " .. s) end
    P("client build: " .. table.concat({ GetBuildInfo() }, " / "))
    if not C_DamageMeter then P("C_DamageMeter: MISSING"); return end
    local fns = { "GetCombatSessionFromType", "GetCombatSessionFromID", "GetAvailableCombatSessions",
                  "GetSessionDurationSeconds", "GetCombatSessionSourceFromType", "GetCombatSessionSourceFromID",
                  "ResetAllCombatSessions" }
    for _, f in ipairs(fns) do
        P(("  %s: %s"):format(f, C_DamageMeter[f] and "yes" or "NO"))
    end
    if C_DamageMeter.GetAvailableCombatSessions then
        local ok, avail = pcall(C_DamageMeter.GetAvailableCombatSessions)
        P("  available sessions: " .. (ok and avail and tostring(#avail) or ("call failed: " .. tostring(avail))))
    end
    local T = Enum.DamageMeterType or {}
    for _, name in ipairs({ "DamageDone", "Dps", "HealingDone", "Hps" }) do
        local t = T[name]
        if t then
            local ok, s = pcall(C_DamageMeter.GetCombatSessionFromType, Enum.DamageMeterSessionType.Current, t)
            local n = ok and s and s.combatSources and #s.combatSources or "?"
            P(("  current/%s: %s (%s sources)"):format(name, ok and "ok" or "FAIL", tostring(n)))
        else
            P("  enum " .. name .. ": MISSING")
        end
    end
    if AbbreviateNumbers then
        P("  plain 732.14 -> " .. tostring(AbbreviateNumbers(732.14)))
        if abb then P("  config 732.14 -> " .. tostring(AbbreviateNumbers(732.14, abb))) else P("  config: not built") end
    end
end)

local panelHooked = false
function TUI:UpdateTUIMeter()
    local dm = DB()
    if dm and dm.provider == "BLIZZARD" then dm.provider = "TUI" end
    if not Active() then
        for _, win in ipairs(windows) do win.frame:Hide() end
        StopTicker()
        SetEventsActive(false)
        return
    end
    SetEventsActive(true)
    local db = TDB()
    db.windows = db.windows or {}
    local n = #Cells(db)
    local T = Enum.DamageMeterType or {}
    local typeDefaults = { 0, T.HealingDone or 2, T.DamageTaken or 7, T.Interrupts or 5 }
    for i = 1, n do
        local w = db.windows[i] or {}
        db.windows[i] = w
        if w.type == nil then w.type = typeDefaults[i] or 0 end
        if w.session == nil then w.session = "current" end
        if w.shown == nil then w.shown = true end
        if w.showTimer == nil then w.showTimer = (i == 1) end
    end
    if GetCVar and GetCVar("damageMeterEnabled") ~= "0" then
        SetCVar("damageMeterEnabled", "0")
    end
    for i = 1, n do
        if not windows[i] then CreateWindow(i) end
        windows[i].cfg = db.windows[i]
    end
    for i = n + 1, #windows do
        windows[i].cfg = nil
        windows[i].frame:Hide()
    end
    if not panelHooked and Panel() then
        panelHooked = true
        hooksecurefunc(Panel(), "SetWidth",  function() C_Timer.After(0, ApplyLayout) end)
        hooksecurefunc(Panel(), "SetHeight", function() C_Timer.After(0, ApplyLayout) end)
    end
    ApplyLayout()
    M.RefreshAll()
    if InCombatLockdown() then StartTicker() end
    if ns.MoverSync and ns.MoverSync.Queue then ns.MoverSync.Queue() end
end
