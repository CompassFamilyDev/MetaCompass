local _, ns = ...

-- Bewertung nach Zielerreichung:
--   Zielerreichung = wie viel der Top-50-Zielwerte (Median: Primärwert, Krit, Tempo, Meisterschaft,
--   Vielseitigkeit) du insgesamt erreichst. Jeder Wert zählt höchstens bis zu seinem Ziel -
--   was darüber liegt, bringt dich nicht näher.
--   Item-Prozent = um wie viele Prozentpunkte sich die Zielerreichung durch den Tausch ändert.
--   Dabei zählt der Primärwert etwas mehr als ein Sekundärwert und auch über dem Ziel voll.
--   Bei Waffen-Specs kommt der Unterschied im Waffenschaden (DPS) als Schätzwert dazu.

local GetItemStats = (C_Item and C_Item.GetItemStats) or GetItemStats
local GetItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local GetItemInfoInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
local GetLevel = (C_Item and C_Item.GetDetailedItemLevelInfo) or GetDetailedItemLevelInfo

local SEC = { "crit", "haste", "mastery", "vers" }
ns.SEC = SEC

local THRESHOLD = 0.05       -- unter +/-0,05 Prozentpunkten = Sidegrade
local EFFECT_MARGIN = 0.5    -- Anlegen-/Benutzen-Effekt gleicht bis 0,5 Prozentpunkte Werteverlust aus
local KEYS = { "primary", "crit", "haste", "mastery", "vers" }

-- Specs, bei denen der Waffenschaden zählt (Zauberer und Heiler nicht)
local WEAPON_SPECS = {}
for _, id in ipairs({ 71, 72, 73,  250, 251, 252,  259, 260, 261,  253, 254, 255,
    66, 70,  263,  103, 104,  268, 269,  577, 581 }) do WEAPON_SPECS[id] = true end
-- Schätzwert: 10 % mehr Waffenschaden = +2 Prozentpunkte. Die Nebenhand zählt halb.
local DPS_WEIGHT, OFFHAND = 0.2, 0.5
local TWO_HANDED = { INVTYPE_2HWEAPON = true, INVTYPE_RANGED = true, INVTYPE_RANGEDRIGHT = true }

local STAT_KEYS = {
    ITEM_MOD_CRIT_RATING_SHORT = "crit",
    ITEM_MOD_HASTE_RATING_SHORT = "haste",
    ITEM_MOD_MASTERY_RATING_SHORT = "mastery",
    ITEM_MOD_VERSATILITY = "vers",
    ITEM_MOD_STRENGTH_SHORT = "str",
    ITEM_MOD_AGILITY_SHORT = "agi",
    ITEM_MOD_INTELLECT_SHORT = "int",
    ITEM_MOD_STRENGTH_AGILITY_INTELLECT_SHORT = "all",
    ITEM_MOD_AGILITY_INTELLECT_SHORT = "agiint",
    ITEM_MOD_STRENGTH_AGILITY_SHORT = "stragi",
    ITEM_MOD_STRENGTH_INTELLECT_SHORT = "strint",
}
-- 1 = Stärke, 2 = Beweglichkeit, 4 = Intelligenz (LE_UNIT_STAT_*)
local PRIMARY_MATCH = {
    [1] = { str = true, all = true, stragi = true, strint = true },
    [2] = { agi = true, all = true, agiint = true, stragi = true },
    [4] = { int = true, all = true, agiint = true, strint = true },
}

-- Ausrüstungsplätze -------------------------------------------------------------------
local SLOTS = {
    INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_CHEST = { 5 },
    INVTYPE_ROBE = { 5 }, INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 },
    INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 }, INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 },
    INVTYPE_CLOAK = { 15 }, INVTYPE_WEAPON = { 16, 17 }, INVTYPE_2HWEAPON = { 16 },
    INVTYPE_WEAPONMAINHAND = { 16 }, INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_HOLDABLE = { 17 },
    INVTYPE_SHIELD = { 17 }, INVTYPE_RANGED = { 16 }, INVTYPE_RANGEDRIGHT = { 16 },
}
local ARMOR_SLOT = {
    INVTYPE_HEAD = true, INVTYPE_SHOULDER = true, INVTYPE_CHEST = true, INVTYPE_ROBE = true, INVTYPE_WAIST = true,
    INVTYPE_LEGS = true, INVTYPE_FEET = true, INVTYPE_WRIST = true, INVTYPE_HAND = true,
}
local ARMOR_TYPE = {
    WARRIOR = 4, PALADIN = 4, DEATHKNIGHT = 4, HUNTER = 3, SHAMAN = 3, EVOKER = 3,
    ROGUE = 2, DRUID = 2, MONK = 2, DEMONHUNTER = 2, MAGE = 1, PRIEST = 1, WARLOCK = 1,
}
local function set(...) local t = {} for i = 1, select("#", ...) do t[select(i, ...)] = true end return t end
-- Waffen-Unterklassen: 0 1H-Axt, 1 2H-Axt, 2 Bogen, 3 Gewehr, 4 1H-Kolben, 5 2H-Kolben, 6 Stangenwaffe,
-- 7 1H-Schwert, 8 2H-Schwert, 9 Kriegsgleve, 10 Stab, 13 Faust, 15 Dolch, 18 Armbrust, 19 Zauberstab
local WEAPONS = {
    WARRIOR = set(0, 1, 4, 5, 6, 7, 8, 10, 13, 15),
    PALADIN = set(0, 1, 4, 5, 6, 7, 8),
    DEATHKNIGHT = set(0, 1, 4, 5, 6, 7, 8),
    HUNTER = set(0, 1, 2, 3, 6, 7, 8, 10, 13, 15, 18),
    SHAMAN = set(0, 1, 4, 5, 10, 13, 15),
    EVOKER = set(0, 1, 4, 5, 7, 8, 10, 13, 15),
    ROGUE = set(0, 4, 7, 13, 15),
    DRUID = set(4, 5, 6, 10, 13, 15),
    MONK = set(0, 4, 6, 7, 10, 13),
    DEMONHUNTER = set(0, 7, 9, 13),
    MAGE = set(7, 10, 15, 19),
    PRIEST = set(4, 10, 15, 19),
    WARLOCK = set(7, 10, 15, 19),
}
local RANGED_SUB = set(2, 3, 18)
local SHIELD_SPECS = set(73, 66, 65, 262, 264)  -- Schutz-Krieger, Schutz-/Heilig-Pala, Ele-/Resto-Schami
local TITANS_GRIP = set(72)                       -- Furor: Zweihänder in beiden Händen

-- Zustand ----------------------------------------------------------------------------------
-- Cache je Spec + Modus ("70:mplus"), damit der Tooltip auch andere Specs bewerten kann
local cache = {}
local C                    -- aktuell ausgewählter Cache-Eintrag
local curSpec, curPrimary  -- Spec/Primärwert der laufenden Bewertung
local current              -- aktuelle Werte des Spielers (gleiches Gear für alle Specs)
local dirty = true

-- Daten eines Specs/Modus (Raid: Mythisch, sonst HC - es zählen die Maximalwerte)
local function ModeAll(mode, specID)
    local d = MetaCompassData and MetaCompassData.specs and MetaCompassData.specs[specID]
    if not d then return nil end
    if mode == "raid" then
        local x = ns.PickRaid(d.raid)
        return x and x.all
    end
    return d.mplus and d.mplus.all
end

-- Specs der eigenen Klasse: { [specID] = { name, icon, primary } }
ns.classSpecs = {}
local function LoadClassSpecs()
    wipe(ns.classSpecs)
    for i = 1, (GetNumSpecializations and GetNumSpecializations() or 0) do
        local id, name, _, icon, _, primary = GetSpecializationInfo(i)
        if id then ns.classSpecs[id] = { index = i, name = name, icon = icon, primary = primary } end
    end
end

local function IsSecret(v)
    return issecretvalue and issecretvalue(v)
end

local function ReadItemStats(link)
    local raw = GetItemStats(link)
    if not raw then return nil end
    local s = { crit = 0, haste = 0, mastery = 0, vers = 0, primary = 0, offPrimary = false }
    local offValue = 0
    local match = PRIMARY_MATCH[curPrimary or ns.primaryStat or 0] or {}
    for k, v in pairs(raw) do
        local key = STAT_KEYS[k]
        if k == "ITEM_MOD_DAMAGE_PER_SECOND_SHORT" then s.dps = v end
        if key == "crit" or key == "haste" or key == "mastery" or key == "vers" then
            s[key] = s[key] + v
        elseif key then
            if match[key] then
                s.primary = math.max(s.primary, v)
            else
                s.offPrimary = true
                offValue = math.max(offValue, v)
            end
        end
    end
    -- Das Spiel liefert Primärwerte nur für den aktiven Spec. Rüstung des eigenen Rüstungstyps
    -- hat aber immer die Primärwerte aller Specs der Klasse (Platte beim Paladin: Stärke + Int).
    if s.primary == 0 and s.offPrimary then
        local _, _, _, equipLoc, _, classID, subclassID = GetItemInfoInstant(link)
        if classID == 4 and ARMOR_SLOT[equipLoc] and subclassID == ARMOR_TYPE[ns.classFile] then
            s.primary, s.offPrimary = offValue, false
        end
    end
    return s
end

local function GearRatings()
    local t = { crit = 0, haste = 0, mastery = 0, vers = 0, primary = 0 }
    for slot = 1, 17 do
        local link = GetInventoryItemLink("player", slot)
        local s = link and ReadItemStats(link)
        if s then
            for _, k in ipairs(KEYS) do t[k] = t[k] + s[k] end
        end
    end
    return t
end

-- aktuelle Werte (außerhalb des Kampfes; im Kampf gilt der letzte Stand)
local function CurrentRatings()
    if InCombatLockdown() and current then return current end
    local ok, t = pcall(function()
        local _, primary = UnitStat("player", ns.primaryStat or 1)
        local r = {
            crit = GetCombatRating(CR_CRIT_MELEE or 9),
            haste = GetCombatRating(CR_HASTE_MELEE or 18),
            mastery = GetCombatRating(CR_MASTERY or 26),
            vers = GetCombatRating(CR_VERSATILITY_DAMAGE_DONE or 29),
            primary = primary,
        }
        for _, k in ipairs(KEYS) do
            if IsSecret(r[k]) or type(r[k]) ~= "number" then return nil end
        end
        return r
    end)
    return (ok and t) or GearRatings()
end
ns.CurrentRatings = CurrentRatings

-- Zielwerte eines Specs/Modus: { primary, crit, haste, mastery, vers } (Median der Top 50)
local function Targets(mode, specID)
    local data = ModeAll(mode, specID)
    local st = data and data.stats
    if not st then return nil end
    local T, any = {}, false
    for _, k in ipairs(KEYS) do
        if (st[k] or 0) > 0 then T[k] = st[k]; any = true end
    end
    return any and T or nil
end

-- Überschuss über dem Ziel zählt beim Item-Vergleich zur Hälfte: weniger wert, aber nicht wertlos
local SURPLUS = 0.5
-- Ein Punkt Primärwert ist etwas mehr wert als ein Punkt Sekundärwert. Richtwert aus üblichen Stat-Gewichten:
-- im Mittel aller Specs rund das 1,3-fache. Kein abnehmender Ertrag, deshalb keine Halbierung über dem Ziel.
local PRIMARY_WEIGHT = 1.3

-- Wert für den Item-Vergleich: bis zum Ziel voll, darüber zur Hälfte (geteilt durch die Zielsumme).
-- Nur für Differenzen gedacht; die angezeigte Zielerreichung (Fulfillment) bleibt ungewichtet.
local function Value(stats, T)
    local got, need = 0, 0
    for k, t in pairs(T) do
        local v = math.max(stats[k] or 0, 0)
        need = need + t
        if k == "primary" then
            got = got + PRIMARY_WEIGHT * v
        else
            got = got + math.min(v, t) + SURPLUS * math.max(0, v - t)
        end
    end
    return need > 0 and got / need or 0
end

-- Zielerreichung 0..1 (Anzeige): erreichte Anteile, jeder Wert gedeckelt auf sein Ziel
local function Fulfillment(stats, T)
    local got, need = 0, 0
    for k, t in pairs(T) do
        need = need + t
        got = got + math.min(math.max(stats[k] or 0, 0), t)
    end
    return need > 0 and got / need or 0
end

-- Wartet eine Bewertung auf Itemdaten? Nur dann lohnt ein Neuberechnen, wenn Daten nachkommen.
-- (Im Auktionshaus lädt das Spiel ständig Itemdaten fremder Items nach - die betreffen uns nicht.)
local waitingForItems = false
ns:On("DATA_CHANGED", function() dirty = true; ns:Fire("SCORES_CHANGED") end)
ns:On("GEAR_CHANGED", function() dirty = true; ns:Fire("SCORES_CHANGED") end)
ns:On("ITEMS_LOADED", function()
    if not waitingForItems then return end
    waitingForItems = false
    for _, c in pairs(cache) do wipe(c.results) end
    ns:Fire("SCORES_CHANGED")
end)

local function Ensure(mode, specID)
    specID = specID or ns.specID
    if dirty and not InCombatLockdown() then
        dirty = false
        LoadClassSpecs()
        current = CurrentRatings()
        wipe(cache)
    end
    if not current or not specID then return nil end
    local key = specID .. ":" .. mode
    if not cache[key] then
        cache[key] = { T = Targets(mode, specID), items = {}, results = {} }
    end
    C = cache[key]
    curSpec = specID
    curPrimary = (ns.classSpecs[specID] and ns.classSpecs[specID].primary) or ns.primaryStat
    return C.T and C or nil
end

function ns:GetWeights(mode, specID) return Ensure(mode or ns:GetMode(), specID) end

-- deine aktuelle Zielerreichung (0..1) für das Zielwerte-Fenster
function ns.GetFulfillment(mode)
    local c = Ensure(mode or ns:GetMode())
    if not c then return nil end
    return Fulfillment(current, c.T)
end

-- Item-Werte ---------------------------------------------------------------------------------
local function ItemValue(link)
    if not link then return nil end
    local v = C.items[link]
    if v then return v end
    if not GetItemInfo(link) then
        local id = GetItemInfoInstant(link)
        if id and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
        waitingForItems = true
        return nil
    end
    local s = ReadItemStats(link)
    if not s then return nil end
    v = { stats = s, link = link }
    C.items[link] = v
    return v
end

-- Angelegter Zweihänder, gegen den ein Einzelteil antritt: dafür wird ein Partner aus den Taschen gesucht
local function NeedsPartner(v)
    return { stats = v.stats, link = v.link, needsPartner = true }
end

local function Sum(a, b)
    if not a then return b end
    if not b then return a end
    local s = { stats = {}, link = a.link, link2 = b.link }
    for _, k in ipairs(KEYS) do s.stats[k] = a.stats[k] + b.stats[k] end
    return s
end

local EMPTY = { stats = { primary = 0, crit = 0, haste = 0, mastery = 0, vers = 0 }, empty = true }

local function Equipped(slot)
    local link = GetInventoryItemLink("player", slot)
    if not link then return EMPTY end
    return ItemValue(link) or false   -- false = Itemdaten noch nicht geladen
end

local function IsTwoHand(link)
    return link and select(4, GetItemInfoInstant(link)) == "INVTYPE_2HWEAPON"
end

-- Zauberstäbe belegen die Haupthand, haben aber denselben equipLoc wie Gewehre und Armbrüste
local function IsWand(link)
    local _, _, _, _, _, classID, subclassID = GetItemInfoInstant(link)
    return classID == 2 and subclassID == 19
end

-- nil = nutzbar, sonst Grund: "armor" (falscher Rüstungstyp), "weapon", "shield", "level"
local function Unusable(link, equipLoc, classID, subclassID)
    local cls = ns.classFile
    local _, _, _, _, minLevel = GetItemInfo(link)
    if minLevel and minLevel > UnitLevel("player") then return "level" end
    if classID == 4 then
        -- Stoff/Leder/Kette/Platte: nur der Rüstungstyp der Klasse (Umhang, Schmuck, Ringe gelten für alle)
        if ARMOR_SLOT[equipLoc] and subclassID ~= ARMOR_TYPE[cls] then return "armor" end
        if subclassID == 6 and not SHIELD_SPECS[curSpec] then return "shield" end
    elseif classID == 2 then
        if not (WEAPONS[cls] and WEAPONS[cls][subclassID]) then return "weapon" end
        if cls == "HUNTER" then
            local wantsRanged = curSpec ~= 255
            if wantsRanged ~= (RANGED_SUB[subclassID] or false) then return "weapon" end
        end
    end
    return nil
end

-- Set-Teile: bricht der Tausch einen 2er- oder 4er-Bonus? (nur wenn das alte Teil zum Set gehört)
local function SetID(link)
    return link and select(16, GetItemInfo(link)) or nil
end

local function BreaksSet(oldLink, newLink)
    local set = SetID(oldLink)
    if not set or set == 0 or SetID(newLink) == set then return false end
    local count = 0
    for slot = 1, 17 do
        if SetID(GetInventoryItemLink("player", slot)) == set then count = count + 1 end
    end
    return count == 2 or count == 4   -- ein Teil weniger -> Bonus weg
end

-- Für das Meta-Set im Gear-Check: Werte, Ziele, Set-Teile -------------------------------------------
function ns.SetContext(mode)
    local c = Ensure(mode or ns:GetMode())
    if not c then return nil end
    return c.T, current
end
function ns.ItemStatsFor(link, mode)
    if not Ensure(mode or ns:GetMode()) then return nil end
    local v = ItemValue(link)
    return v and v.stats
end
function ns.SetValue(stats, T) return Value(stats, T) end
ns.SetIDOf = SetID
ns.IsTwoHandLink = IsTwoHand
function ns.HasTitansGrip() return TITANS_GRIP[ns.specID] or false end
ns.STAT_KEYS = KEYS

-- Welche ausgerüsteten Items könnte das neue ersetzen? (mehrere Möglichkeiten -> bester Tausch zählt)
local function Candidates(equipLoc, link)
    local mhLink = GetInventoryItemLink("player", 16)
    local titan = TITANS_GRIP[curSpec]
    local mh, oh = Equipped(16), Equipped(17)
    if equipLoc == "INVTYPE_FINGER" then
        -- denselben Ring schon angelegt (z. B. andere Itemstufe): nur mit diesem vergleichen
        local id = GetItemInfoInstant(link)
        for slot = 11, 12 do
            if GetInventoryItemID("player", slot) == id then return { Equipped(slot) } end
        end
        return { Equipped(11), Equipped(12) }
    end
    if equipLoc == "INVTYPE_TRINKET" then return { Equipped(13), Equipped(14) } end
    if equipLoc == "INVTYPE_2HWEAPON" and not titan then
        if IsTwoHand(mhLink) or mh == EMPTY then return { mh } end
        return { mh and oh and Sum(mh ~= EMPTY and mh or nil, oh ~= EMPTY and oh or nil) or nil }
    end
    if equipLoc == "INVTYPE_WEAPON" or equipLoc == "INVTYPE_2HWEAPON" then
        if IsTwoHand(mhLink) and not titan then return { mh and NeedsPartner(mh) } end
        if CanDualWield() then return { mh, oh } end
        return { mh }
    end
    if equipLoc == "INVTYPE_WEAPONOFFHAND" or equipLoc == "INVTYPE_HOLDABLE" or equipLoc == "INVTYPE_SHIELD" then
        if oh == EMPTY and IsTwoHand(mhLink) then return { mh and NeedsPartner(mh) } end
        return { oh }
    end
    if (equipLoc == "INVTYPE_WEAPONMAINHAND" or IsWand(link)) and IsTwoHand(mhLink) then return { mh and NeedsPartner(mh) } end
    if equipLoc == "INVTYPE_WEAPONMAINHAND" or equipLoc == "INVTYPE_RANGED" or equipLoc == "INVTYPE_RANGEDRIGHT" then
        return { mh }
    end
    return { Equipped(SLOTS[equipLoc][1]) }
end

-- Zweihänder angelegt, neues Teil ist einhändig: passende Partner aus den Taschen ----------------------------
local MH_LOC = { INVTYPE_WEAPON = true, INVTYPE_WEAPONMAINHAND = true }
local OH_LOC = { INVTYPE_WEAPON = true, INVTYPE_WEAPONOFFHAND = true, INVTYPE_HOLDABLE = true, INVTYPE_SHIELD = true }
local DUAL_ONLY = { INVTYPE_WEAPON = true, INVTYPE_WEAPONOFFHAND = true } -- in der Nebenhand nur mit Beidhändigkeit

local bagWeapons -- Waffen und Nebenhand-Items in den Taschen, nil = neu einlesen
local function BagWeapons()
    if bagWeapons then return bagWeapons end
    bagWeapons = {}
    for bag = 0, NUM_BAG_SLOTS or 4 do
        for i = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local link = C_Container.GetContainerItemLink(bag, i)
            if link then
                local _, _, _, equipLoc, _, classID, subclassID = GetItemInfoInstant(link)
                if MH_LOC[equipLoc] or OH_LOC[equipLoc] or IsWand(link) then
                    bagWeapons[#bagWeapons + 1] =
                        { link = link, equipLoc = equipLoc, classID = classID, subclassID = subclassID }
                end
            end
        end
    end
    return bagWeapons
end

-- Alle Taschen-Items, die zusammen mit new beide Hände füllen. slot (16/17) = Hand, in die new soll.
local function Partners(new, equipLoc, slot)
    local dual = CanDualWield()
    local asMain = (MH_LOC[equipLoc] or IsWand(new.link)) and slot ~= 17
    local asOff = OH_LOC[equipLoc] and slot ~= 16 and (dual or not DUAL_ONLY[equipLoc])
    local id, level = GetItemInfoInstant(new.link), GetLevel(new.link)
    local skipped, list = false, {}
    for _, b in ipairs(BagWeapons()) do
        -- das bewertete Item liegt meist selbst in der Tasche: einmal überspringen
        if not skipped and GetItemInfoInstant(b.link) == id and GetLevel(b.link) == level then
            skipped = true
        else
            local fits = (asMain and OH_LOC[b.equipLoc] and (dual or not DUAL_ONLY[b.equipLoc]))
                or (asOff and (MH_LOC[b.equipLoc] or IsWand(b.link)))
            if fits then
                local v = ItemValue(b.link)
                if v and not (v.stats.offPrimary and v.stats.primary == 0)
                    and not Unusable(b.link, b.equipLoc, b.classID, b.subclassID) then
                    list[#list + 1] = v
                end
            end
        end
    end
    return list
end

-- Taschen geändert: nur neu bewerten, wenn sich bei den Waffen etwas getan hat und es eine Rolle spielt
local bagSignature = ""
local bags = CreateFrame("Frame")
bags:RegisterEvent("BAG_UPDATE_DELAYED")
bags:SetScript("OnEvent", function()
    bagWeapons = nil
    local links = {}
    for i, b in ipairs(BagWeapons()) do links[i] = b.link end
    table.sort(links)
    local signature = table.concat(links)
    if signature == bagSignature then return end
    bagSignature = signature
    if not IsTwoHand(GetInventoryItemLink("player", 16)) then return end
    for _, c in pairs(cache) do wipe(c.results) end
    ns:Fire("SCORES_CHANGED")
end)

-- Hat das Item einen Anlegen- oder Benutzen-Effekt? (Tooltip-Zeilen, sprachunabhängig über Blizzard-Texte)
local function HasEffect(link)
    if C_Item.GetItemSpell and C_Item.GetItemSpell(link) then return true end
    local data = C_TooltipInfo and C_TooltipInfo.GetHyperlink(link)
    if not (data and data.lines) then return false end
    local equip, use = ITEM_SPELL_TRIGGER_ONEQUIP, ITEM_SPELL_TRIGGER_ONUSE
    for _, line in ipairs(data.lines) do
        local t = line.leftText
        if type(t) == "string" and ((equip and t:find(equip, 1, true) == 1) or (use and t:find(use, 1, true) == 1)) then
            return true
        end
    end
    return false
end

-- Niedrigere Itemstufe als das ersetzte Item? Dann zählt der Effekt nicht.
local function LowerLevel(link, old)
    if not old or old.empty or not old.link then return false end
    local new, cur = GetLevel(link), GetLevel(old.link)
    return new and cur and new < cur or false
end

-- Waffenschaden: Änderung als Anteil am aktuellen Gesamtwert. nil = zählt nicht.
-- Nur bei gleicher Bauart (Zweihand gegen Zweihand, Einhand gegen Einhand), sonst nicht vergleichbar.
local function WeaponGain(new, old, offhand)
    if not WEAPON_SPECS[curSpec] or not new.stats.dps then return nil end
    local newLoc = select(4, GetItemInfoInstant(new.link))
    if not old.empty then
        if not old.stats.dps or old.link2 then return nil end
        local oldLoc = select(4, GetItemInfoInstant(old.link))
        if (TWO_HANDED[newLoc] or false) ~= (TWO_HANDED[oldLoc] or false) then return nil end
    end
    local mh, oh = Equipped(16), Equipped(17)
    local total = (mh and mh.stats.dps or 0) + OFFHAND * (oh and oh.stats.dps or 0)
    if total <= 0 then return nil end
    local diff = new.stats.dps - (old.stats.dps or 0)
    return DPS_WEIGHT * (offhand and OFFHAND or 1) * diff / total, diff
end

-- Zustand eines Tauschs. Gleichstand bei den Zielwerten: ein Effekt (Proc, Benutzen) entscheidet,
-- ein echter Verlust bleibt rot
local function Rate(pct, link, old)
    local state = pct > THRESHOLD and "up" or (pct < -THRESHOLD and "down" or "same")
    if state ~= "up" and pct >= -EFFECT_MARGIN and not LowerLevel(link, old) and HasEffect(link) then
        return "up", true
    end
    return state
end

-- bester möglicher Tausch für new = { stats, link }: Gewinn, ersetztes Item, DPS-Änderung, bei Ringen beide Plätze.
-- slot (16/17) = bei zwei Waffen nur mit dieser Hand vergleichen, sonst zählt die bessere Möglichkeit.
-- Bei angelegtem Zweihänder wird ein Einzelteil zusammen mit dem besten Partner aus den Taschen gegen den
-- ganzen Zweihänder gerechnet (partner). Ohne Partner: das Einzelteil allein gegen den ganzen Zweihänder.
-- nil = Vergleichsitem noch nicht geladen
local EITHER_HAND = { INVTYPE_WEAPON = true, INVTYPE_2HWEAPON = true }
local function BestSwap(new, equipLoc, classID, slot)
    local link = new.link
    local before = Value(current, C.T)
    local best, bestOld, bestDps, alts, bestPartner
    local cands = Candidates(equipLoc, link)
    local partners
    if cands[1] and cands[1].needsPartner then
        local list = Partners(new, equipLoc, slot)
        if #list > 0 then
            local twoHand = Equipped(16)
            cands, partners = {}, list
            for i = 1, #list do cands[i] = twoHand end
        end
    end
    local hand = not partners and slot and EITHER_HAND[equipLoc] and #cands == 2 and slot - 15 or nil -- 1 = Haupthand, 2 = Nebenhand
    for i, old in ipairs(cands) do
        if not hand or i == hand then
            if old == false then return nil end
            local after = {}
            local partner = partners and partners[i]
            for _, k in ipairs(KEYS) do
                after[k] = (current[k] or 0) - old.stats[k] + new.stats[k] + (partner and partner.stats[k] or 0)
            end
            local gain = Value(after, C.T) - before
            local dps
            if classID == 2 and not partner then
                local offhand = equipLoc == "INVTYPE_WEAPONOFFHAND" or (EITHER_HAND[equipLoc] and i == 2)
                local bonus, diff = WeaponGain(new, old, offhand)
                if bonus then gain, dps = gain + bonus, diff end
            end
            if equipLoc == "INVTYPE_FINGER" and old.link then
                -- beide Ringplätze einzeln merken (Kurzvergleich in der Ausrüstungsliste)
                local state, effect = Rate(gain * 100, link, old)
                alts = alts or {}
                alts[old.link] = { pct = gain * 100, state = state, effect = effect }
            end
            if not best or gain > best then best, bestOld, bestDps, bestPartner = gain, old, dps, partner end
        end
    end
    return best, bestOld, bestDps, alts, bestPartner
end

-- Hergestelltes Item mit frei gewählten Sekundärwerten (stats) statt der Werte aus dem Link bewerten
function ns.RateCrafted(link, stats, mode, slot)
    if not link or not stats or not Ensure(mode or ns:GetMode()) then return nil end
    local _, _, _, equipLoc, _, classID, subclassID = GetItemInfoInstant(link)
    if not SLOTS[equipLoc] or Unusable(link, equipLoc, classID, subclassID) then return nil end
    local best, old, _, _, partner = BestSwap({ stats = stats, link = link }, equipLoc, classID, slot)
    if not best then return nil end
    local res = { pct = best * 100, vs = not old.empty and old.link or nil, partner = partner and partner.link }
    res.state, res.effect = Rate(res.pct, link, old)
    if not old.empty and BreaksSet(old.link, link) then res.setBreak, res.state = true, "down" end
    return res
end

--[[ Ergebnis:
  state  = "up" | "down" | "same" | "equipped" | "unusable" | "trinket" (nicht bewertet)
  effect = Werte etwa gleich (bis -EFFECT_MARGIN), aber das Item hat einen Effekt -> zählt als Upgrade
  pct    = Änderung des Werts in Prozentpunkten (bis zum Ziel voll, Überschuss halb)
  setBreak = true, wenn ein 2er-/4er-Set-Bonus verloren ginge
  partner = Taschen-Item, das zusammen mit diesem gegen den angelegten Zweihänder gerechnet wurde
  vs/vs2 = verglichenes Item, delta = Werteänderung, trinket = Schmuck (Effekt nicht bewertet) ]]
-- slot (optional) = nur mit der Waffe in diesem Platz (16/17) vergleichen, für die Zeilen der Ausrüstungsliste
function ns.GetUpgrade(link, mode, specID, slot)
    mode = mode or ns:GetMode()
    if not link or not Ensure(mode, specID) then return nil end
    if slot ~= 16 and slot ~= 17 then slot = nil end
    local key = slot and (link .. "#" .. slot) or link
    local cached = C.results[key]
    if cached then return cached end

    local _, _, _, equipLoc, _, classID, subclassID = GetItemInfoInstant(link)
    if not SLOTS[equipLoc] then return nil end
    local res = { mode = mode, trinket = equipLoc == "INVTYPE_TRINKET" }

    for _, slot in ipairs(SLOTS[equipLoc]) do
        if GetInventoryItemLink("player", slot) == link then res.state = "equipped" end
    end
    -- Schmuckstücke: der Effekt entscheidet, nicht die Werte -> nicht bewerten (kein Pfeil, kein Prozent)
    if not res.state and equipLoc == "INVTYPE_TRINKET" then res.state = "trinket" end
    if not res.state then
        res.why = Unusable(link, equipLoc, classID, subclassID)
        if res.why then
            res.state = "unusable"
            -- Rüstungstyp im Klartext (Stoff, Leder, Kette, Platte) aus dem Spiel
            if res.why == "armor" then res.armorName = C_Item.GetItemSubClassInfo(4, subclassID) end
        end
    end
    local new = not res.state and ItemValue(link)
    if not res.state and not new then return nil end -- Itemdaten noch nicht geladen
    if new and new.stats.offPrimary and new.stats.primary == 0 then res.state, res.why = "unusable", "primary" end
    -- dasselbe Item mit gleicher Stufe und gleichen Werten ist schon angelegt (nur Stein/Verzauberung anders):
    -- "Ausgerüstet" statt Pfeil. Waffen nicht: eine zweite gleiche kann in die Nebenhand.
    if not res.state and classID ~= 2 then
        local id = GetItemInfoInstant(link)
        for _, slot in ipairs(SLOTS[equipLoc]) do
            local old = GetInventoryItemID("player", slot) == id and Equipped(slot)
            if old and GetLevel(old.link) == GetLevel(link) then
                local same = true
                for _, k in ipairs(KEYS) do if old.stats[k] ~= new.stats[k] then same = false end end
                if same then res.state = "equipped" end
            end
        end
    end
    if res.state then
        C.results[key] = res
        return res
    end

    local best, bestOld, bestDps, alts, partner = BestSwap(new, equipLoc, classID, slot)
    if not best then return nil end

    res.pct = best * 100
    res.dps = bestDps
    res.alts = alts
    res.partner = partner and partner.link
    res.state, res.effect = Rate(res.pct, link, bestOld)
    -- Set-Bonus ginge verloren: kein Upgrade, egal was die Werte sagen
    if not bestOld.empty and BreaksSet(bestOld.link, link) then
        res.setBreak = true
        if res.state ~= "down" then res.state = "down" end
    end
    if not bestOld.empty then
        res.vs, res.vs2 = bestOld.link, bestOld.link2
        res.delta = {}
        for _, k in ipairs(KEYS) do
            res.delta[k] = new.stats[k] + (partner and partner.stats[k] or 0) - bestOld.stats[k]
        end
    end
    C.results[key] = res
    return res
end
