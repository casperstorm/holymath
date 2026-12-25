--[[ Holy Math - Core.lua
     Saved settings, recalculating when your gear/buffs/talents change, and /hm.
]]--

local ADDON, ns = ...
local G = ns.Game
-- E = the model for the player's class, chosen at login (ns.model).
local E = setmetatable({}, { __index = function(_, k) return ns.model and ns.model[k] end })

-- Saved settings live per class: HolyMathDB.PRIEST = { settings, ... },
-- so another healer class can be added without touching the priest's settings.
-- Gear is valued from raid logs (Models/RaidValues.lua): of these, the spell numbers use overheal,
-- the bounces and people reached, Litany of Light's share, the Oath's target and the Vigil (all set on
-- the Math tab). The rest (rotation, fight length, potions, mana from others...) belong to the old
-- fight model: kept for its tests and tools, and so an older version finds them as they were.
local ACTIVE_DEFAULT = 0.75   -- top healing priests on Warcraft Logs (see the activeShare row's help)
local function ClassDefaults(model)
  local d = { rotation = model.BEST, settings = model.copy(model.DEFAULTS.settings) }
  d.settings.shadowSpiritBuff = false
  -- A typical Classic raid boss lasts about 2 minutes (the sheet assumed 5).
  d.settings.fightLength = 120
  -- Potions: a list (Stats tab); the sheet's two switches are only for its tests.
  d.settings.majorManaPotions, d.settings.cheapManaPotions = nil, nil
  d.settings.potions = { { key = "majorMana", n = model.POTION_ALL } }
  -- the fight as raids go (Models/Engine.lua E.ActiveShare, E.RaidManaParts): you cast in part of
  -- it, with a paladin's Blessing of Wisdom and a shaman's Mana Spring Totem (both in the
  -- maintainer's raid log, 17 Dec 2026); no Innervate unless you say so
  d.settings.activeShare = ACTIVE_DEFAULT
  d.settings.blessingOfWisdom, d.settings.manaSpring = true, true
  -- raid-realistic stat values (19 Dec 2026): your stats as in a raid (Game.lua G.ToRaidStats), a
  -- stat's worth over a mix of fights (Models/Engine.lua E.FightMix), Penance as often as people
  -- cast it (Models/Priest.lua E.CooldownUse), overheal from raid logs (E.RAID_OVERHEAL)
  d.settings.raidStats, d.settings.statMix, d.settings.penanceUse = true, true, 0.75
  -- steadier stat values (Fable's review of the swings, 19 Dec 2026): shields and filler split by
  -- your mana (Models/Priest.lua), cooldowns at their expected uses, haste's extra casts at 60%
  -- (Models/Engine.lua E.WithHaste)
  d.settings.balanceFill, d.settings.smoothCounts, d.settings.hasteWorth = true, true, model.HASTE_CAST_WORTH
  -- the adaptive plan (19 Dec 2026, Fable's method review /mnt/project-files/fable-review/method.md): a
  -- playstyle's blocks are what you cast and how often at most, and the fight plans how many of each
  -- (and which ranks) heal most with its mana and time (Models/Priest.lua rotationPass)
  -- (priests only: the paladin model has no plan and keeps its lists, three fights and haste as before)
  d.settings.adaptive = model.ADAPTIVE or nil
  -- where the settings start: measured on raid logs (E.RAID_DEFAULTS, E.RAID_OVERHEAL)
  for k, v in pairs(model.RAID_DEFAULTS or {}) do d.settings[k] = v end
  if model.RAID_OVERHEAL then d.settings.overheal = model.copy(model.RAID_OVERHEAL) end
  d.settings.groupHits = nil   -- (a number for each group heal; the tests' sheet has one)
  return d
end
ns.ClassDefaults = ClassDefaults

-- What the tooltips show (the window's Options tab): the item lines, the spell lines; and the
-- upgrade arrows on your bags and bank (BagArrows.lua).
local TOOLTIP_DEFAULTS = { items = true, spells = true, bagArrows = true }
function ns.TooltipDefaults()
  local d = {}
  for k, v in pairs(TOOLTIP_DEFAULTS) do d[k] = v end
  return d
end

-- Fills in what dst is missing from src. A list (the potions) is taken whole when
-- missing, never filled in item by item: an emptied list stays empty.
local function merge(dst, src)
  for k, v in pairs(src) do
    if type(v) == "table" and v[1] ~= nil then
      if dst[k] == nil then dst[k] = {}; merge(dst[k], v) end
    elseif type(v) == "table" then dst[k] = type(dst[k]) == "table" and dst[k] or {}; merge(dst[k], v)
    elseif dst[k] == nil then dst[k] = v end
  end
end

local function say(msg, ...) print("|cffffd100Holy Math|r: " .. string.format(msg, ...)) end

---------------------------------------------------------------------------
-- State: rebuilt from the game whenever something changed (not in combat,
-- where the client may hide stat values; the last good state is kept).
---------------------------------------------------------------------------
local state, dirty = nil, true
-- auraOnly: nothing but buffs coming and going since the last rebuild (UNIT_AURA, UNIT_STATS: in a
-- raid many times a second). Those rebuild at most every AURA_EVERY s, and only do the work when
-- your stats, buffs or settings really changed (19 Dec 2026: a raid's aura churn made the window,
-- the action bar numbers and the bag arrows rebuild everything every 2 s).
local auraOnly, lastBuild, AURA_EVERY = false, nil, 5
-- Buffs only mark the state old: nothing is worked out until something needs it (a tooltip,
-- an open bag, the window), and the action bars and bags follow when a new state is made
-- (Casper, 19 Dec 2026: "do it when we actually need the data").
function ns.MarkDirty(reason)
  if reason == "aura" then
    if not dirty then auraOnly = true end
    dirty = true
    return
  end
  auraOnly = false
  dirty = true
  if ns.Profiles then ns.Profiles.Sync() end   -- auto-save into the loaded profile
  if ns.ActionBars then ns.ActionBars.StateChanged() end   -- the numbers on your action bars follow
  if ns.BagArrows then ns.BagArrows.StateChanged() end     -- and the arrows on your bags
end

-- How many of your own values (Math tab) are in use.
function ns.OverrideCount()
  local n = 0
  for id, v in pairs(ns.db and ns.db.overrides or {}) do
    if not E.OverrideOK or E.OverrideOK(id, v) then n = n + 1 end
  end
  return n
end

-- A stable text for a table (keys in order), to tell when it changed.
local function fingerprint(v)
  if type(v) ~= "table" then return tostring(v) end
  local keys = {}
  for k in pairs(v) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  local out = {}
  for _, k in ipairs(keys) do out[#out + 1] = tostring(k) .. "=" .. fingerprint(v[k]) end
  return "{" .. table.concat(out, ",") .. "}"
end

local function statsKey(st)
  local parts = {}
  for k, v in pairs(st) do if type(v) == "number" then parts[#parts + 1] = k .. "=" .. string.format("%.5g", v) end end
  table.sort(parts)
  return table.concat(parts, ",")
end

local function Rebuild(light)
  local db = ns.db
  local input, st, info = G.BuildInput(db)
  -- only buffs changed since the last rebuild: nothing to work out again when what goes in is the same
  local buildKey = fingerprint(input) .. "|" .. statsKey(st) .. "|" .. fingerprint(db.overrides)
  if light and state and state.buildKey == buildKey and not st.invalid and not state.st.invalid then
    dirty = false
    return
  end
  if E.ClearRunCache then E.ClearRunCache() end   -- the spells' figures can change below
  local t = E.Talents(input.talents)
  -- Take every known rank's cost, cast time and base heal from the game
  -- (Models/Priest.lua ApplyClientData). clientSeen: this session's first readings,
  -- so a buff that changes them for a moment isn't taken as the spell's own.
  -- In an instance the spell tooltips aren't read (G.ClientSpells): the heals read
  -- outside are kept.
  info.inInstance = G.InInstance()
  local spells, pending, missing = G.ClientSpells(info.spellIds, info.inInstance)
  ns.clientSeen = ns.clientSeen or {}
  info.client = E.ApplyClientData(st.invalid and {} or spells, st, t, input.settings, ns.clientSeen, GetTime and GetTime())
  -- a Mender's Potion active now: the tooltips above had its healing in them (as
  -- they should); your own stats are without it, so it comes out
  if (st.potionBuff or 0) > 0 then st.healing = math.max(0, st.healing - st.potionBuff) end
  -- Insight's buff up now: the same, its doubled spirit comes out (counted on average below)
  if st.insightBuff then
    local extra = G.TakeOutInsight(st, input)
    info.how.insightBuff = string.format("Insight's buff active: its +%d spirit taken out (counted over the fight when your weapon has Insight)", extra)
  end
  -- your stats as in a raid (Game.lua G.ToRaidStats): Warchief's Blessing comes off, the raid's
  -- class buffs you don't have now go on
  if db.settings.raidStats and not st.invalid then
    local r = G.ToRaidStats(st, input)
    st.raidStats = r
    local parts = {}
    if r.warchief then parts[#parts + 1] = "Warchief's Blessing taken out (15% haste, 10 MP5: it ends in a raid)" end
    if r.rallying then parts[#parts + 1] = "Rallying Cry of the Dragonslayer taken out (10% crit: it ends in a raid)" end
    if #r.added > 0 then parts[#parts + 1] = "added as a raid gives them: " .. table.concat(r.added, ", ") end
    if #parts > 0 then info.how.raidStats = "Raid stats: " .. table.concat(parts, "; ") end
  end
  -- a buff from what you wear up now (a trinket's use or proc): the same, what it gives
  -- comes out (each item's effects are counted on average below)
  local worn = (not st.invalid) and G.WornWithEffects() or {}
  if #worn > 0 then
    local names = G.TakeOutItemBuffs(st, input, worn)
    if #names > 0 then
      info.how.itemBuffs = "Buffs from your items active: " .. table.concat(names, ", ") ..
        " - taken out (counted over the fight)"
    end
  end
  -- a reading held back as a buff's: look again once a buff would be over, so a
  -- lasting change becomes the rank's own even if nothing else happens meanwhile
  -- (a heal kept from outside an instance has no new reading to wait for)
  local held = false
  for _, r in ipairs(info.client) do
    if (r.baseFrom == "earlier" and r.client) or r.costFrom == "earlier" or r.castFrom == "earlier" then held = true end
  end
  if held and not ns.heldTimer and C_Timer and C_Timer.After then
    ns.heldTimer = true
    C_Timer.After(E.HOLD + 1, function() ns.heldTimer = nil; ns.MarkDirty() end)
  end
  -- Tooltip text the client hasn't loaded yet (often at login): ask it to load
  -- (once per spell per session); SPELL_DATA_LOAD_RESULT / SPELL_TEXT_UPDATE then
  -- say it's there (events below). One look 3 s later as well, for clients
  -- without that request.
  ns.textPending = pending
  if pending then
    ns.requestedText = ns.requestedText or {}
    for _, id in ipairs(missing or {}) do
      if not ns.requestedText[id] and C_Spell and C_Spell.RequestLoadSpellData then
        ns.requestedText[id] = true
        G.safe(C_Spell.RequestLoadSpellData, id)
      end
    end
    if not ns.retriedText then
      ns.retriedText = true
      if C_Timer and C_Timer.After then C_Timer.After(3, function() ns.MarkDirty() end) end
    end
  end
  -- Your own values from the Math tab: only now, after the check against the
  -- game, so that check always uses the game's own numbers. gameSt keeps those.
  local gameSt = st
  if E.ApplyStatOverrides and type(db.overrides) == "table" and next(db.overrides) then
    input.settings.overrides = db.overrides
    t = E.Talents(input.talents, nil, db.overrides)
    st = E.ApplyStatOverrides(st, db.overrides)
  end
  -- what gear is worth to your spec, and the casts its raids have (Models/RaidValues.lua)
  local RV = ns.RaidValues
  local raid = RV.For(E, input, info.talentsByName)
  local casts = not st.invalid and RV.Casts(E, st, t, input.settings, raid) or nil
  -- What you wear that the game's stats leave out, counted on average over a raid fight like
  -- the item tooltips count it, in your stats like the rest of your gear: your items' use
  -- and proc effects (Dormant Heart, Serenity Field...), then Insight and Revelation on your
  -- weapon (as the item tooltips' enchant rows count them). Insight comes after the items, so it doubles
  -- their spirit too. st.wornProc: each enchant's part, which CR.EnchantChange takes off.
  if not st.invalid then
    local ok, err = pcall(function()
      local added = {}   -- st.wornAdded: what all this added, for the notes beside your stats
      local function add(stat, n)
        for k, v in pairs(E.StatDelta(input, stat)) do
          st[k] = (st[k] or 0) + v * n
          added[k] = (added[k] or 0) + v * n
        end
        st.wornAdded = added
      end
      local copied = false
      local function own() if not copied then st, copied = E.copy(st), true end end
      local fx, heal, names = {}, 0, {}
      -- (an Alchemist's Stone, more mana from potions, isn't a stat of yours: only its tooltip counts it)
      for _, w in ipairs(worn) do
        local only = true
        for _, f in ipairs(w.it.fx) do if not f.potion then only = false end end
        local a, h
        if not only then a, h = ns.GearEffects(w.link, casts) end
        if a then
          for k, v in pairs(a) do fx[k] = (fx[k] or 0) + v end
          heal = heal + (h or 0)
          names[#names + 1] = w.it.name
        end
      end
      if #names > 0 then
        own()
        for k, v in pairs(fx) do add(k, v) end
        st.wornFx, st.wornHeal = fx, heal
        local parts = {}
        for _, k in ipairs({ "healing", "int", "spirit", "mp5", "crit" }) do
          if (fx[k] or 0) > 0.05 then parts[#parts + 1] = string.format("+%.1f %s", fx[k], k == "crit" and "% crit" or k) end
        end
        info.how.worn = string.format("Your items' effects (%s), on average: %s", table.concat(names, ", "),
          #parts > 0 and table.concat(parts, ", ") or "no stats")
      end
      -- your set's mana proc (Vestments of the Devout 5, Virtuous 4: 5% a cast, 200 mana): the game's
      -- regen numbers never have it in them. As MP5 at the raid's casts a second, as the item tooltips
      -- count it (Sudden Insight in the maintainer's raid log, 17 Dec 2026: 68 procs in 1,433 casts).
      local D = ns.GearData
      if D and D.sets and ns.WornSetCounts then
        local proc = 0
        for id, n in pairs(ns.WornSetCounts()) do
          for pieces, b in pairs(D.sets[id] or {}) do if n >= pieces and b.proc then proc = proc + b.proc end end
        end
        if proc > 0 then
          -- (every spell rolls it at 5%, Penance too: 1,849 procs in 36,636 Penances in raid logs, Dec 2026)
          local n = 0
          for _, s in ipairs(casts.steps) do n = n + s.casts end
          local mp5 = 0.05 * proc * n / casts.fl * 5
          if mp5 > 0 then
            own()
            add("mp5", mp5)
            st.setProcMp5 = mp5
            info.how.setProc = string.format("Your set's mana proc (5%% of casts: %d mana), at raid logs' %.2f casts a second: +%.1f MP5",
              proc, n / casts.fl, mp5)
          end
        end
      end
      local enchant = G.WeaponEnchant()
      local CR = ns.ConsumableRank
      if CR and enchant == G.INSIGHT_ENCHANT then
        local a, share = CR.ProcStats(E, { st = st, input = input }, "insight", casts)
        if (a.spirit or 0) > 0 then
          own()
          add("spirit", a.spirit)
          st.wornProc = { insight = a }
          st.insightSpirit = a.spirit * E.Multipliers(input).spirit
          -- and every point of spirit you add is that much more while it's up
          input.insightShare = share
          info.how.insight = string.format("Insight on your weapon: up %.0f%% of the fight, +%.0f spirit on average (and the healing Spiritual Guidance makes of it)",
            share * 100, st.insightSpirit)
        end
      elseif CR and enchant == G.REVELATION_ENCHANT then
        local a = CR.ProcStats(E, { st = st, input = input }, "revelation", casts)
        if (a.crit or 0) > 0 then
          own()
          add("crit", a.crit)
          st.wornProc = { revelation = a }
          info.how.revelation = string.format("Revelation on your weapon: +%.1f%% crit on average", a.crit)
        end
      end
    end)
    if not ok then ns.LogError("worn", err) end
    -- a stat you typed on the Math tab is still yours: it wins over the average too
    if st.wornAdded and st.orig and E.ApplyStatOverrides and type(db.overrides) == "table" then
      local orig = st.orig
      st = E.ApplyStatOverrides(st, db.overrides)
      st.orig = orig
    end
  end
  -- values: what 1 of each stat on gear is worth to you, in healing power (nil while your stats
  -- can't be read). The spell table (the Math tab) is worked out when something asks for it.
  state = { buildKey = buildKey, input = input, st = st, gameSt = gameSt, t = t, info = info, raid = raid, casts = casts,
            values = not st.invalid and RV.Values(E, input, raid) or nil, time = time() }
  local S = state
  local lazy = {
    spells = function()
      if st.invalid then return nil end
      local ok, res = pcall(E.SpellTable, st, t, input.settings)
      if ok then return res end
      ns.LogError("spellTable", res)
    end,
  }
  local done = {}
  setmetatable(state, { __index = function(_, k)
    local fn = lazy[k]
    if not fn or done[k] then return nil end
    done[k] = true
    local v = fn()
    rawset(S, k, v)
    return v
  end })
  G.ClearItemCache()
  if ns.ClearVerdicts then ns.ClearVerdicts() end
  dirty = false
end

-- The game can hide your stats out of combat too (secret values: seen in Alterac Valley,
-- 3 Dec 2026). Then the last good read is kept, as in combat (state.held), and with none
-- yet it reads again a few times, in case they were hidden for only a moment.
local retries, lastTry = 0, nil
-- In a fight: the game's combat lockdown, but also you in combat before it (a pull's first
-- moments) and a boss fight going on while you haven't joined it yet: no rebuild then, the
-- last state is used (19 Dec 2026: rebuilds at a raid pull ran past the game's script limit).
local function fighting()
  if InCombatLockdown and InCombatLockdown() then return true end
  if UnitAffectingCombat and UnitAffectingCombat("player") then return true end
  if IsEncounterInProgress and IsEncounterInProgress() then return true end
  return false
end
ns.Fighting = fighting

function ns.State(force)
  local inCombat = fighting()
  local now = GetTime and GetTime() or 0
  -- a read that came back empty out of combat: tried again (at most once a second)
  local stale = state and state.st.invalid and not inCombat and (not lastTry or now - lastTry >= 1)
  -- buffs alone: at most every AURA_EVERY s (the state you have is kept till then)
  local wait = dirty and auraOnly and state and not force and not stale and lastBuild and now - lastBuild < AURA_EVERY
  if (dirty or force or not state or stale) and not (inCombat and state) and not wait then
    local prev = state
    lastTry, lastBuild = now, now
    local light = auraOnly and not force and not stale
    auraOnly = false
    local ok, err = pcall(Rebuild, light)
    if not ok then
      ns.LogError("rebuild", err)
      if not ns.reportedError then ns.reportedError = true; say("could not read your stats (%s). /hm dump saves details.", tostring(err)) end
      dirty = false
    end
    if state and state ~= prev and state.st.invalid and state.info.how.secret then
      if prev and not prev.st.invalid then
        state = prev
        state.held = true
      elseif not inCombat and retries < 10 and not ns.retryTimer and C_Timer and C_Timer.After then
        retries, ns.retryTimer = retries + 1, true
        C_Timer.After(2, function()
          ns.retryTimer = nil
          ns.MarkDirty()
          local O = ns.Options
          if O and O.frame and O.frame:IsShown() then O.Refresh(true) end
        end)
      end
    elseif state and not state.st.invalid then
      retries = 0
    end
    -- a new state, whoever asked for it: the action bars and bags draw from it next
    if state ~= prev then
      if ns.ActionBars then ns.ActionBars.StateChanged() end
      if ns.BagArrows then ns.BagArrows.StateChanged() end
    end
  end
  return state
end

-- The state as it stands: nothing read, nothing worked out (the bag arrows, between looks).
function ns.StateNow() return state end

---------------------------------------------------------------------------
-- Profiles: named sets of your settings (overheal per spell and the Math
-- tab's other settings), to swap between.
-- db.profiles[name] = { settings = {...} }; db.profile = the
-- loaded one, which every change is saved into (P.Sync). None loaded: your
-- settings are just your settings, as before profiles. Not in a profile: the values you typed over the
-- game's on the Math tab (db.overrides, about your character, not the fight) and
-- the tooltip options.
---------------------------------------------------------------------------
local P = {}
ns.Profiles = P
P.MAX_NAME = 32

local function deepEqual(a, b)
  if type(a) ~= "table" or type(b) ~= "table" then return a == b end
  for k, v in pairs(a) do if not deepEqual(v, b[k]) then return false end end
  for k in pairs(b) do if a[k] == nil then return false end end
  return true
end

local function current() return { settings = E.copy(ns.db.settings) } end

-- "  Raid  " -> "Raid"; nil when empty or too long.
function P.CleanName(name)
  -- no "|": it would start a colour or texture code in the menu
  name = type(name) == "string" and name:gsub("|", ""):gsub("^%s+", ""):gsub("%s+$", "") or ""
  if name == "" or #name > P.MAX_NAME then return nil end
  return name
end

function P.List()
  local out = {}
  for name in pairs(ns.db.profiles or {}) do out[#out + 1] = name end
  table.sort(out, function(a, b) return a:lower() < b:lower() end)
  return out
end

function P.Exists(name) return name ~= nil and (ns.db.profiles or {})[name] ~= nil end
function P.Loaded() return P.Exists(ns.db.profile) and ns.db.profile or nil end

-- Auto-save: while a profile is loaded, every change to your settings is written
-- into it (ns.MarkDirty calls this on every change).
function P.Sync()
  local name = ns.db and P.Loaded()
  if not name then return end
  local p = ns.db.profiles[name]
  p.settings = E.copy(ns.db.settings)
end

-- At login: profiles saved by an older version get the settings added since
-- (their defaults).
function P.FillDefaults()
  local d = ClassDefaults(ns.model)
  for _, p in pairs(ns.db.profiles or {}) do
    if type(p) == "table" then
      p.settings = type(p.settings) == "table" and p.settings or {}
      E.MigrateSettings(p.settings)
      merge(p.settings, d.settings)
    end
  end
end

-- A new profile with your settings now; it is loaded.
function P.Save(name)
  name = P.CleanName(name)
  if not name then return nil end
  ns.db.profiles = ns.db.profiles or {}
  ns.db.profiles[name] = current()
  ns.db.profile = name
  return name
end

function P.Load(name)
  local p = (ns.db.profiles or {})[name]
  if not p then return false end
  -- a profile saved by an older version gets the settings added since (their defaults)
  local d = ClassDefaults(ns.model)
  p.settings = type(p.settings) == "table" and p.settings or {}
  E.MigrateSettings(p.settings)
  merge(p.settings, d.settings)
  ns.db.settings = E.copy(p.settings)
  ns.db.profile = name
  ns.MarkDirty()
  return true
end

-- false, why: the new name is empty, too long, or another profile's.
function P.Rename(old, new)
  new = P.CleanName(new)
  if not (P.Exists(old) and new) then return false, "empty" end
  if new ~= old and P.Exists(new) then return false, "taken" end
  local p = ns.db.profiles[old]
  ns.db.profiles[old] = nil
  ns.db.profiles[new] = p
  if ns.db.profile == old then ns.db.profile = new end
  return true
end

function P.Delete(name)
  if not P.Exists(name) then return false end
  ns.db.profiles[name] = nil
  if ns.db.profile == name then ns.db.profile = nil end
  return true
end

-- How a profile differs from your current settings, one line each:
-- "Prayer of Mending bounces: 1 (now 3)".
-- (only settings that still change something: LABELS has one for each)
local LABELS = {
  pomHits = { "Prayer of Mending bounces", "num2" }, pohHits = { "People reached by Prayer of Healing", "num2" },
  novaHits = { "People reached by Holy Nova", "num2" },
  litanyAlternation = { "Litany of Light, on its own", "pct0" }, raidStats = { "Value gear with raid buffs", "onoff" },
}
-- the class's own settings (Models/PaladinMath.lua E.SETTING_LABELS)
local function label(k)
  return LABELS[k] or (E.SETTING_LABELS and E.SETTING_LABELS[k])
end
local function show(v, unit)
  if unit == "onoff" or type(v) == "boolean" then return v and "on" or "off" end
  if unit and E.MathFormat and type(v) == "number" then return E.MathFormat(unit, v) end
  return tostring(v)
end
function P.Diff(name)
  local p = (ns.db.profiles or {})[name]
  if not p then return {} end
  local cur, out = ns.db.settings, {}
  local function line(label, a, b, unit) out[#out + 1] = string.format("%s: %s (now %s)", label, show(a, unit), show(b, unit)) end
  local keys = {}
  for k in pairs(p.settings or {}) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b) return (label(a) and label(a)[1] or a) < (label(b) and label(b)[1] or b) end)
  for _, k in ipairs(keys) do
    local a, b = p.settings[k], cur[k]
    if k == "overheal" and type(a) == "table" and type(b) == "table" then
      local spells = {}
      for s in pairs(a) do if a[s] ~= b[s] then spells[#spells + 1] = s end end
      table.sort(spells)
      for _, s in ipairs(spells) do
        local def = E.SPELLS and E.SPELLS[s]
        line("Overheal, " .. (def and def.name or s), a[s], b[s], "pct0")
      end
    elseif label(k) and not deepEqual(a, b) then
      line(label(k)[1], a, b, label(k)[2])
    end
  end
  return out
end

---------------------------------------------------------------------------
-- Output
---------------------------------------------------------------------------
local function Summary()
  local S = ns.State(true)
  if not S then return say("no data yet.") end
  local st = S.st
  say("%s  (spell data: %s)", S.raid.name, E.DATA.source)
  print(string.format("  Your stats: healing %.0f, int %.0f, spirit %.0f, crit %.1f%%, MP5 %.0f, mana %.0f, regen %.0f/%.0f per 5 s (out of / in combat)",
    st.healing, st.int, st.spirit, st.crit * 100, st.mp5, st.manaPool, st.oocRegen, st.combatRegen))
  local note = E.WornNote and E.WornNote(S)
  if note then print("  " .. note) end
  if S.held then
    print("  The game hides your stats here (as in a battleground); these are from your last read.")
  elseif #S.info.how.missing > 0 then
    if InCombatLockdown and InCombatLockdown() then
      print("  Your stats can't be read in combat; Holy Math fills them in when the fight ends.")
    elseif S.info.how.secret then
      print("  The game hides your stats here (as in a battleground); Holy Math fills them in when it shows them again.")
    else
      print("  |cffff5050Could not read:|r " .. table.concat(S.info.how.missing, ", "))
    end
  end
  local mine = ns.OverrideCount and ns.OverrideCount() or 0
  if mine > 0 then
    print(string.format("  |cff66bbff%d value(s) typed by you on the Math tab are in these numbers|r (/hm reset puts back the game's)", mine))
  end
  if st.invalid then return print("  Not showing any numbers: a required stat could not be read. /hm dump, then /reload, saves details.") end
  local v = S.values
  print(string.format("  What a stat on gear is worth to you (healing power = 1.00): intellect %.2f, spirit %.2f, MP5 %.2f, 1%% crit %.1f, 1%% haste %.1f",
    v.int, v.spirit, v.mp5, v.crit, v.haste))
  print(string.format("  As healers of your spec really played in %s raid boss kills on Warcraft Logs, with your talents and buffs.", ns.RaidValues.KILLS))
end

local function Check()
  local S = ns.State(true)
  if not S then return say("no data yet.") end
  say("where the numbers come from")
  print("  Crit: " .. S.info.how.crit)
  print("  Regen: " .. S.info.how.regen)
  print("  Talents read via: " .. S.info.talentSource)
  if S.info.how.potionBuff then print("  Potion: " .. S.info.how.potionBuff) end
  if S.info.how.insightBuff then print("  " .. S.info.how.insightBuff) end
  if S.info.how.raidStats then print("  " .. S.info.how.raidStats) end
  if S.info.how.insight then print("  " .. S.info.how.insight) end
  if S.info.how.itemBuffs then print("  " .. S.info.how.itemBuffs) end
  if S.info.how.worn then print("  " .. S.info.how.worn) end
  if S.info.how.setProc then print("  " .. S.info.how.setProc) end
  if S.info.how.revelation then print("  " .. S.info.how.revelation) end
  local found, missing = {}, {}
  for key, name in pairs(E.TALENT_NAMES) do
    local r = S.info.talentsByName[name]
    if r then if r.rank > 0 then found[#found + 1] = string.format("%s %d/%s", name, r.rank, tostring(r.max)) end
    else missing[#missing + 1] = name end
  end
  table.sort(found); table.sort(missing)
  print("  Talents with points: " .. (#found > 0 and table.concat(found, ", ") or "none"))
  if #missing > 0 then print("  Not found in your tree: " .. table.concat(missing, ", ")) end
  local ks = {}
  for k, r in pairs(S.input.settings.known or {}) do ks[#ks + 1] = E.SPELLS[k].name .. " " .. r end
  table.sort(ks)
  print("  Highest ranks known: " .. (#ks > 0 and table.concat(ks, ", ") or "none"))
  print("  Kings: " .. tostring(S.input.buffs.kings) .. "  Human: " .. tostring(S.input.race.human))

  -- What was taken from the game: every known rank's cost, cast time and base heal
  -- (Models/Priest.lua ApplyClientData). "data" = the game data, kept.
  local rows, none, held, misread = S.info.client or {}, 0, 0, 0
  local WHERE = { client = "from the game", earlier = "the earlier reading (changed for a moment, e.g. a buff; a change that lasts 2 minutes is taken)",
                  misread = "|cffff5050the game's number looks misread, using the game data|r" }
  local inside = S.info.inInstance
  local kept = 0
  for _, r in ipairs(rows) do
    if not r.client then
      if inside and r.baseFrom == "earlier" then kept = kept + 1 else none = none + 1 end
    end
    if (r.baseFrom == "earlier" and r.client) or r.costFrom == "earlier" or r.castFrom == "earlier" then held = held + 1 end
    if r.baseFrom == "misread" or r.costFrom == "misread" or r.castFrom == "misread" then misread = misread + 1 end
  end
  if inside then
    print("  You're in an instance: spell tooltips there can show low ranks healing more than they do, " ..
      "so heals are the ones read outside (costs and cast times are still read).")
  end
  local notes = {}
  if kept > 0 then notes[#notes + 1] = string.format("%d heals kept from outside the instance", kept) end
  if none > 0 then
    notes[#notes + 1] = string.format(inside and "%d heals from the game data (not read outside yet this session)"
      or "%d with no readable tooltip yet (game data used)", none)
  end
  if held > 0 then notes[#notes + 1] = string.format("%d changed for a moment (the earlier reading used)", held) end
  if misread > 0 then notes[#notes + 1] = string.format("%d looked misread (game data used)", misread) end
  print(string.format("  Spells: %d ranks known, read from the game%s", #rows,
    #notes > 0 and (": " .. table.concat(notes, "; ")) or ", all of them"))
  for _, r in ipairs(rows) do
    local parts, name = {}, E.SPELLS[r.key].name .. " " .. r.rank
    if r.client and (math.abs(r.client - r.model) > 1 or r.baseFrom ~= "client" or r.tooltipFull) then
      local was = math.abs(r.client - r.model) <= 1 and "the game data agrees"
        or string.format("the game data said %.0f", r.model)
      parts[#parts + 1] = string.format("heals %.0f, %s; base %s", r.client, was, WHERE[r.baseFrom] or "from the game data")
      if r.tooltipFull then
        parts[#parts + 1] = string.format("the tooltip leaves out downranking: real heals get %d%% of your healing power",
          math.floor(r.rulePower * 100 + 0.5))
      end
    end
    local data = r.dataCost and math.floor(r.dataCost + 0.5)
    if r.clientCost and data and (math.abs(r.clientCost - r.dataCost) >= 1 or r.costFrom ~= "client") then
      parts[#parts + 1] = string.format("costs %d (game data with your talents %d), %s", r.clientCost, data,
        WHERE[r.costFrom] or "from the game data")
    end
    if r.clientCast and type(r.dataCast) == "number" and (math.abs(r.clientCast - r.dataCast) > 0.001 or r.castFrom ~= "client") then
      parts[#parts + 1] = string.format("casts in %.2f s before haste (game data %.2f s), %s", r.clientCast, r.dataCast,
        WHERE[r.castFrom] or "from the game data")
    end
    if #parts > 0 then print("    " .. name .. ": " .. table.concat(parts, "; ")) end
  end
end

-- Everything we read, written to SavedVariables (WTF/.../SavedVariables/HolyMath.lua
-- after /reload), so the model's assumptions can be checked against this client.
-- Each section runs on its own: one failing section records its error and the
-- rest still get saved.
local function Dump()
  local d = { time = date and date("%Y-%m-%d %H:%M:%S"), build = { G.safe(GetBuildInfo) }, sectionErrors = {} }
  local function section(name, fn)
    local ok, err = pcall(fn)
    if not ok then d.sectionErrors[name] = tostring(err) end
  end
  local S
  section("state", function() S = ns.State(true) end)
  section("player", function()
    d.level = UnitLevel("player")
    d.race = select(2, UnitRace("player"))
  end)
  -- where it was taken: tooltips inside instances can differ from outside
  section("where", function()
    local inside, kind = G.InInstance()
    d.inInstance, d.instanceType = inside, kind
    if inside and GetInstanceInfo then d.instanceName = (G.safe(GetInstanceInfo)) end
    d.zone = GetRealZoneText and G.safe(GetRealZoneText) or nil
  end)
  section("raw", function()
    local _, _, raw = G.KnownSpells()
    d.spellbookRaw = raw
    local byName, src = G.TalentsByName()
    d.talentSource = src
    d.talentsRaw = byName            -- every talent node the client gave us, by name
  end)
  section("api", function() d.api = {
    bonusHealing = G.safe(GetSpellBonusHealing),
    bonusDamage = {}, crit = {},
    manaRegen = { G.safe(GetManaRegen) },
    manaMax = G.safe(UnitPowerMax, "player", 0),
    spellHaste = G.safe(UnitSpellHaste, "player"),
    stats = {},
  }
  for school = 1, 7 do
    d.api.bonusDamage[school] = G.safe(GetSpellBonusDamage, school)
    d.api.crit[school] = G.safe(GetSpellCritChance, school)
  end
  for i = 1, 5 do d.api.stats[i] = { G.safe(UnitStat, "player", i) } end
  end)

  -- talents we use: rank, max, and the talent's own description (to check per-rank effects)
  section("talents", function()
  d.talents = {}
  local byName = G.TalentsByName()
  for key, name in pairs(E.TALENT_NAMES) do
    local r = byName[name]
    local desc = r and r.spellID and ((C_Spell and C_Spell.GetSpellDescription and G.safe(C_Spell.GetSpellDescription, r.spellID))
      or (GetSpellDescription and G.safe(GetSpellDescription, r.spellID)))
    d.talents[key] = r and { name = name, rank = r.rank, max = r.max, spellID = r.spellID, desc = desc } or "not found"
  end
  end)

  -- healing spells: what the client says each rank costs and heals
  section("spells", function()
  d.spells = {}
  local _, ids = G.KnownSpells()
  for _, s in ipairs(ids) do
    local cost
    local costs = (C_Spell and C_Spell.GetSpellPowerCost and G.safe(C_Spell.GetSpellPowerCost, s.id)) or (GetSpellPowerCost and G.safe(GetSpellPowerCost, s.id))
    if type(costs) == "table" and costs[1] then cost = costs[1].cost end
    local info = C_Spell and C_Spell.GetSpellInfo and G.safe(C_Spell.GetSpellInfo, s.id)
    local castTime = type(info) == "table" and info.castTime or select(4, G.safe(GetSpellInfo, s.id))
    local learned = (C_Spell and C_Spell.GetSpellLevelLearned and G.safe(C_Spell.GetSpellLevelLearned, s.id))
      or (GetSpellLevelLearned and G.safe(GetSpellLevelLearned, s.id))
    local desc = (C_Spell and C_Spell.GetSpellDescription and G.safe(C_Spell.GetSpellDescription, s.id))
      or (GetSpellDescription and G.safe(GetSpellDescription, s.id))
    local data = E.GAME_SPELLS[s.key] and E.GAME_SPELLS[s.key].ranks[s.rank]
    d.spells[#d.spells + 1] = { id = s.id, key = s.key, rank = s.rank, cost = cost, castTime = castTime,
      learned = learned, desc = desc, dataCost = data and data.cost, dataLvl = data and data.lvl,
      dataBase = data and E.BaseAt(data, UnitLevel("player")) }
  end
  end)

  section("buffs", function()
    d.buffs = G.BuffNames()
    -- each buff's spell ID too, to match a potion's buff (Mender's Potion) by its spell
    d.buffIds = {}
    for i = 1, 60 do
      local a = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex and G.safe(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
      if type(a) ~= "table" then break end
      d.buffIds[#d.buffIds + 1] = { name = a.name, spellId = a.spellId }
    end
    d.potionSpells = {}
    local getItemSpell = (C_Item and C_Item.GetItemSpell) or GetItemSpell
    for _, def in ipairs(E.POTIONS or {}) do
      if def.healing and getItemSpell then
        local name, id = G.safe(getItemSpell, def.id)
        d.potionSpells[def.key] = { item = def.id, spell = name, spellId = id }
      end
    end
  end)
  section("items", function()
    d.items = {}
    for slot = 1, 18 do
      local link = GetInventoryItemLink("player", slot)
      if link then
        -- the game's own stat table for the item, to compare with our text reading
        local getStats = (C_Item and C_Item.GetItemStats) or GetItemStats
        d.items[slot] = { link = link, parsed = G.ItemStats(link), lines = G.tooltipLines(link),
                          gameStats = G.safe(getStats, link) }
      end
    end
  end)
  section("hooks", function()
    d.hooks = {
      path = ns.hookPath, hookError = ns.hookError,
      pipeline = type(GameTooltip.ProcessInfo) == "function" and TooltipDataProcessor ~= nil,
      tooltipInfo = C_TooltipInfo ~= nil, traits = C_Traits ~= nil, spellbook = C_SpellBook ~= nil,
      combatLog = CombatLogGetCurrentEventInfo ~= nil,
    }
  end)
  section("model", function()
    if not S then return end
    d.model = { st = S.st, how = S.info.how, talents = S.input.talents, known = S.input.settings.known,
                overrides = ns.db.overrides, gameSt = S.gameSt ~= S.st and S.gameSt or nil,
                spec = S.raid.name, values = S.values }
  end)
  section("client", function() d.client = S and S.info.client end)
  d.errors, d.counts = ns.errors, ns.counts
  d.inCombat = InCombatLockdown and InCombatLockdown() or false
  HolyMathDB.dump = d
  -- A short history of snapshots: with two or more at different gear, the
  -- regen formula and the spell coefficients can be checked by their slope.
  section("history", function()
    local h = HolyMathDB.history or {}
    local base, casting = G.safe(GetManaRegen)
    local snap = { time = d.time, level = d.level, inCombat = d.inCombat, inInstance = d.inInstance, zone = d.zone,
                   -- the client's own numbers, as read (the regen check pairs them with its regen)
                   healing = G.safe(GetSpellBonusHealing),
                   int = select(2, G.safe(UnitStat, "player", 4)), spirit = select(2, G.safe(UnitStat, "player", 5)),
                   regen = { base, casting }, tooltips = {},
                   spellCrit = { G.safe(GetSpellCritChance, 2), G.safe(GetSpellCritChance, 6) } }
    for _, r in ipairs(S and S.info.client or {}) do
      if r.client then snap.tooltips[r.key .. " " .. r.rank] = r.client end
    end
    h[#h + 1] = snap
    while #h > 20 do table.remove(h, 1) end
    HolyMathDB.history = h
  end)
  local n = 0
  for _ in pairs(d.sectionErrors) do n = n + 1 end
  say("saved%s. Type /reload so the game writes it to disk.", n > 0 and string.format(" (%d section(s) failed; the error text is saved too)", n) or "")
  if d.inCombat then
    say("note: you're in combat, so the game hides your combat stats from addons. A dump out of combat is more useful.")
  end
end

---------------------------------------------------------------------------
-- /hm
---------------------------------------------------------------------------

local function Set(args)
  local db = ns.db
  local what, a, b = args:match("^(%S+)%s*(%S*)%s*(%S*)")
  what = what and what:lower()
  if what == "oh" and E.OVERHEAL_ALIASES[a:lower()] and tonumber(b) then
    db.settings.overheal[E.OVERHEAL_ALIASES[a:lower()]] = tonumber(b) / (tonumber(b) > 1 and 100 or 1)
  elseif what == "pomhits" and tonumber(a) then db.settings.pomHits = tonumber(a)
  elseif what == "group" and tonumber(a) and tonumber(a) >= 1 and tonumber(a) <= 5 and db.settings.pohHits ~= nil then
    db.settings.pohHits, db.settings.novaHits = tonumber(a), tonumber(a)
  elseif what == "oath" and tonumber(a) and db.settings.oathShare ~= nil then
    local v = tonumber(a)
    db.settings.oathShare = math.max(0, math.min(1, v > 1 and v / 100 or v))
  elseif what == "vigil" and tonumber(a) and tonumber(a) >= 1 and tonumber(a) <= 5 and db.settings.vigilHits ~= nil then
    db.settings.vigilHits = tonumber(a)
  else
    local ohs = {}
    for k in pairs(E.OVERHEAL_ALIASES) do ohs[#ohs + 1] = k end
    table.sort(ohs)
    if db.settings.oathShare ~= nil then
      say("set oh <%s> <percent> | oath <percent on your Oath's target> | vigil <1-5>",
        table.concat(ohs, "|"))
    else
      say("set oh <%s> <percent> | pomhits <n> | group <1-5>",
        table.concat(ohs, "|"))
    end
    return
  end
  ns.MarkDirty()
  Summary()
end

SLASH_HOLYMATH1 = "/hm"
SLASH_HOLYMATH2 = "/holymath"
SlashCmdList.HOLYMATH = function(msg)
  msg = (msg or ""):gsub("^%s+", ""):gsub("%s+$", "")
  local cmd, rest = msg:match("^(%S*)%s*(.*)$")
  cmd = (cmd or ""):lower()
  if not ns.enabled then return say("made for priests and paladins - it stays off on other classes.") end
  if cmd == "" or cmd == "options" or cmd == "config" then ns.Options.Toggle()
  elseif cmd == "minimap" then
    local on = not ns.Minimap.Shown()
    ns.Minimap.SetShown(on)
    if ns.Options and ns.Options.frame and ns.Options.frame:IsShown() then ns.Options.Refresh() end
    say(on and "minimap button shown." or "minimap button hidden (/hm minimap shows it again).")
  elseif cmd == "show" or cmd == "recalc" then Summary()
  elseif cmd == "check" then Check()
  elseif cmd == "dump" then Dump()
  elseif cmd == "bags" then
    -- a new file in the .toc loads only after a full restart of the game, not /reload
    if not ns.BagArrows then return say("the bag arrows aren't loaded: quit and start the game again (a /reload doesn't load a new file).") end
    ns.BagArrows.Report(say)
  elseif cmd == "set" then Set(rest)
  elseif cmd == "profile" or cmd == "profiles" then
    -- /hm profile <name> loads one (for a macro); /hm profile lists them
    local name = P.CleanName(rest)
    if name then
      local found
      for _, n in ipairs(P.List()) do if n:lower() == name:lower() then found = n end end
      if not found then return say("no profile called %q. /hm profile lists them.", name) end
      P.Load(found)
      if ns.Options and ns.Options.frame and ns.Options.frame:IsShown() then ns.Options.Changed(true) end
      Summary()
    else
      local names = P.List()
      if #names == 0 then return say("no profiles yet. Save one from the bottom of the Stats tab (/hm).") end
      local parts = {}
      for _, n in ipairs(names) do
        parts[#parts + 1] = n .. (n == P.Loaded() and " - loaded" or "")
      end
      say("profiles: %s. /hm profile <name> loads one.", table.concat(parts, ", "))
    end
  elseif cmd == "reset" then
    -- your own values from the Math tab (also the way out if one ever breaks the window)
    local n = 0
    for _ in pairs(ns.db.overrides or {}) do n = n + 1 end
    ns.db.overrides = {}
    ns.MarkDirty()
    if ns.Options and ns.Options.frame and ns.Options.frame:IsShown() then ns.Options.Changed(true) end
    say("%d value(s) you typed on the Math tab are back to the game's.", n)
  else say("/hm (options window) | /hm show (summary in chat) | /hm check | /hm dump | /hm set ... | /hm profile [name] | /hm minimap | /hm bags | /hm reset (your Math tab values)") end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:SetScript("OnEvent", function(self, event, unit)
  if event == "PLAYER_LOGIN" then
    HolyMathDB = HolyMathDB or {}
    local _, class = UnitClass("player")
    ns.model = ns.Models and ns.Models[class]
    ns.enabled = ns.model ~= nil
    if not ns.enabled then return end
    HolyMathDB[class] = HolyMathDB[class] or {}
    -- older saved settings: the potion list, shield waste (Models/Priest.lua MigrateSettings)
    ns.model.MigrateSettings(HolyMathDB[class].settings)
    merge(HolyMathDB[class], ClassDefaults(ns.model))
    merge(HolyMathDB[class], { tooltips = ns.TooltipDefaults(), actionBars = ns.ActionBarDefaults() })
    -- options the window no longer has (only upgrades, Shift only, notes): their old defaults
    for _, k in ipairs({ "cantEquip", "useNote", "onlyUpgrades", "itemShift" }) do HolyMathDB[class].tooltips[k] = nil end
    if type(HolyMathDB[class].overrides) ~= "table" then HolyMathDB[class].overrides = {} end
    if type(HolyMathDB[class].profiles) ~= "table" then HolyMathDB[class].profiles = {} end
    ns.db = HolyMathDB[class]
    P.FillDefaults()
    ns.db = HolyMathDB[class]
    -- one-time: the old default fight length (300 s) becomes the new one (120 s)
    if not ns.db.fight120 then
      if ns.db.settings.fightLength == 300 then ns.db.settings.fightLength = 120 end
      ns.db.fight120 = true
    end
    -- one-time: the playstyle is the best for you unless you pick a built-in (the old
    -- default, Renew filler, and playstyles of your own from the old editor become it)
    if not ns.db.bestDefault then
      ns.db.rotation = ns.model.BEST
      ns.db.bestDefault = true
    end
    -- A Forever build once threw while hooking tooltips (StatCap's notes); keep
    -- the rest of the addon working if it does.
    local ok, err = pcall(ns.HookTooltips)
    if not ok then ns.hookError = tostring(err); ns.LogError("hookTooltips", err) end
    -- numbers on your action bars (ActionBars.lua)
    local okA, errA = pcall(ns.ActionBars.Init)
    if not okA then ns.LogError("actionBars", errA) end
    -- upgrade arrows on the items in your bags and bank (BagArrows.lua)
    local okB, errB = pcall(ns.BagArrows.Init)
    if not okB then ns.LogError("bagArrows", errB) end
    -- Read your stats once, out of combat, a little after login: in combat the game
    -- won't give them out, so that read is what the window and tooltips use if
    -- you first look in a fight (it updates when the fight ends)
    if C_Timer and C_Timer.After then
      C_Timer.After(3, function()
        if not (InCombatLockdown and InCombatLockdown()) then ns.State(true); ns.warmed = true end
      end)
    end
    -- the minimap button (Minimap.lua)
    if ns.Minimap then
      local okM, errM = pcall(ns.Minimap.Create)
      if not okM then ns.LogError("minimap", errM) end
    end
    for _, ev in ipairs({ "PLAYER_EQUIPMENT_CHANGED", "UNIT_AURA", "UNIT_STATS", "PLAYER_LEVEL_UP",
                          "SPELLS_CHANGED", "TRAIT_CONFIG_UPDATED", "CHARACTER_POINTS_CHANGED",
                          "PLAYER_REGEN_ENABLED", "ENCOUNTER_END", "UNIT_MAXPOWER",
                          "PLAYER_ENTERING_WORLD",                          -- into or out of an instance
                          "SPELL_DATA_LOAD_RESULT", "SPELL_TEXT_UPDATE" }) do -- tooltip text loaded
      pcall(self.RegisterEvent, self, ev)
    end
    return
  end
  if (event == "UNIT_AURA" or event == "UNIT_STATS" or event == "UNIT_MAXPOWER") and unit ~= "player" then return end
  -- spell text arriving only matters while some was missing (these fire often)
  if (event == "SPELL_DATA_LOAD_RESULT" or event == "SPELL_TEXT_UPDATE") and not ns.textPending then return end
  local O = ns.Options
  local quiet = event == "PLAYER_REGEN_ENABLED" or event == "ENCOUNTER_END" or event == "SPELLS_CHANGED"
  if quiet or event == "UNIT_AURA" or event == "UNIT_STATS" or event == "UNIT_MAXPOWER" then
    -- buffs: the window is drawn again only when that changed what it shows
    -- (a fight over, the spellbook touched: the same; 20 Dec 2026: each fight's end built everything
    -- again, with the same stats too, and every item in your bags after it)
    ns.MarkDirty("aura")
    -- after a fight the numbers on your action bars look once, a few seconds on, if your stats moved
    if quiet and event ~= "SPELLS_CHANGED" and ns.ActionBars then ns.ActionBars.StateChanged(3) end
    if O and O.frame and O.frame:IsShown() and not fighting() then
      local before = state
      if ns.State() ~= before then O.Refresh() end
    end
    return
  end
  ns.MarkDirty()
  -- an open options window follows your gear/buffs/talents
  if O and O.frame and O.frame:IsShown() then O.Changed() end
end)
