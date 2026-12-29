local _, ns = ...
local L = ns.L

-- Tooltip: je Spec eine Zeile mit M+ und Raid, nur Pfeil + Prozent.
--   [Icon] Vergeltung        M+ ▲ +89,2 %   Raid ▲ +98,0 %
-- Mit Shift: Vergleichsitem und Werteänderung.

local UP = "|TInterface\\AddOns\\MetaCompass\\Media\\ArrowUp:16:16|t"
local DOWN = "|TInterface\\AddOns\\MetaCompass\\Media\\ArrowDown:16:16|t"
local GREEN, RED, WHITE, GREY = "|cff42fd02", "|cffff4a3a", "|cffffffff", "|cffa0a0a0"
local NAMES = { crit = "CRIT", haste = "HASTE", mastery = "MASTERY", vers = "VERS" }

local function Short(res)
    if not res then return GREY .. "–|r" end
    if res.state == "up" and res.effect then return UP .. GREEN .. (" %+.1f %% + %s"):format(res.pct, L.EFFECT) .. "|r"
    elseif res.state == "up" then return UP .. GREEN .. (" +%.1f %%"):format(res.pct) .. "|r"
    elseif res.state == "down" then return DOWN .. RED .. (" %.1f %%"):format(res.pct) .. "|r"
    elseif res.state == "same" then return WHITE .. ("±%.1f %%"):format(math.abs(res.pct)) .. "|r"
    elseif res.state == "empty" then return UP .. GREEN .. " " .. L.EMPTY_SLOT .. "|r"
    elseif res.state == "equipped" then return WHITE .. L.EQUIPPED .. "|r"
    end
    return GREY .. "–|r"
end

ns.ShortRating = Short

function ns.UnusableText(res)
    if res.why == "armor" and res.armorName then return L.WRONG_ARMOR:format(res.armorName) end
    return L["WHY_" .. (res.why or ""):upper()] or L.NOT_USABLE
end

local function SpecLine(tooltip, specID, link, slot)
    local info = ns.classSpecs[specID]
    local mplus = ns.GetUpgrade(link, "mplus", specID, slot)
    local raid = ns.GetUpgrade(link, "raid", specID, slot)
    local left = "  " .. (info and info.icon and ("|T" .. info.icon .. ":14:14|t ") or "") .. WHITE .. (info and info.name or "") .. "|r"
    if not mplus and not raid then
        -- angehakter Spec ohne Daten: sichtbar machen statt stillschweigend weglassen
        local d = MetaCompassData and MetaCompassData.specs and MetaCompassData.specs[specID]
        if not d then tooltip:AddDoubleLine(left, GREY .. L.NO_SPEC_DATA .. "|r") end
        return nil
    end
    local any = mplus or raid
    local right
    if any.state == "unusable" then
        right = GREY .. ns.UnusableText(any) .. "|r"
    elseif any.state == "equipped" then
        right = WHITE .. L.EQUIPPED .. "|r"
    elseif any.setBreak then
        right = DOWN .. RED .. " " .. L.SET_BREAK .. "|r"
    else
        right = GREY .. L.MPLUS .. "|r " .. Short(mplus) .. "    " .. GREY .. L.RAID .. "|r " .. Short(raid)
    end
    tooltip:AddDoubleLine(left, right)
    return any
end

-- Werteänderung in einer Zeile: "+228 Krit  -212 Tempo"
local function DeltaText(delta)
    local parts = {}
    if delta.primary ~= 0 then
        parts[#parts + 1] = (delta.primary > 0 and GREEN or RED) .. ("%+d %s"):format(delta.primary, L.PRIMARY) .. "|r"
    end
    for _, k in ipairs(ns.SEC) do
        local d = math.floor(delta[k] + 0.5)
        if d ~= 0 then parts[#parts + 1] = (d > 0 and GREEN or RED) .. ("%+d %s"):format(d, L[NAMES[k]]) .. "|r" end
    end
    return #parts > 0 and table.concat(parts, "  ") or nil
end

-- Mit welchem Taschen-Item zusammen wurde gerechnet? M+ und Raid können verschiedene Partner haben.
local function PartnerLines(tooltip, link, slot)
    local mplus = ns.GetUpgrade(link, "mplus", ns.specID, slot)
    local raid = ns.GetUpgrade(link, "raid", ns.specID, slot)
    local m, r = mplus and mplus.partner, raid and raid.partner
    local function add(partner, label)
        local text = L.PAIRED_WITH:format(partner)
        tooltip:AddLine("  " .. GREY .. (label and (label .. ": ") or "") .. text .. "|r", 1, 1, 1, true)
    end
    if m and r and m ~= r then
        add(m, L.MPLUS)
        add(r, L.RAID)
    elseif m or r then
        add(m or r)
    end
end

local function Details(tooltip, res)
    if not res.vs then return end
    if not IsShiftKeyDown() then
        tooltip:AddLine("  " .. GREY .. L.SHIFT_HINT .. "|r")
        return
    end
    local vs = res.vs .. (res.vs2 and (" + " .. res.vs2) or "")
    tooltip:AddLine("  " .. GREY .. L.VERSUS .. "|r " .. vs, 1, 1, 1, true)
    local text = DeltaText(res.delta)
    if text then tooltip:AddLine("  " .. text, 1, 1, 1, true) end
end

-- Kurzer Vergleich für den zweiten Ring-/Schmuckplatz: Bewertung (nur Ringe) und Werteänderung
function ns.AddShortCompare(tooltip, link, worn)
    local function rate(mode)
        local res = ns.GetUpgrade(link, mode)
        return res and res.alts and res.alts[worn]
    end
    local mplus, raid = rate("mplus"), rate("raid")
    if mplus or raid then
        tooltip:AddLine(GREY .. L.MPLUS .. "|r " .. Short(mplus) .. "    " .. GREY .. L.RAID .. "|r " .. Short(raid))
    end
    local new, old = ns.ItemStatsFor(link), ns.ItemStatsFor(worn)
    if not (new and old) then return end
    local delta = {}
    for _, k in ipairs(ns.STAT_KEYS) do delta[k] = (new[k] or 0) - (old[k] or 0) end
    local text = DeltaText(delta)
    if text then tooltip:AddLine(text, 1, 1, 1) end
end

-- Meta-Item: wie viele der Top-Spieler (aktiver Spec) dieses Item tragen -> Text oder nil
local function MetaText(link)
    local itemID = C_Item.GetItemInfoInstant(link)
    local d = itemID and MetaCompassData.specs and MetaCompassData.specs[ns.specID]
    if not d then return nil end
    local m = d.mplus and d.mplus.all and d.mplus.all.items and d.mplus.all.items[itemID]
    local rr = ns.PickRaid(d.raid)
    rr = rr and rr.all and rr.all.items and rr.all.items[itemID]
    if not (m or rr) then return nil end
    local parts = {}
    if m then parts[#parts + 1] = L.MPLUS .. " " .. GREEN .. ("%d %%"):format(m * 100 + 0.5) .. "|r" end
    if rr then parts[#parts + 1] = L.RAID .. " " .. GREEN .. ("%d %%"):format(rr * 100 + 0.5) .. "|r" end
    return "  " .. GREY .. L.META_ITEM:format(ns.TopN()) .. "|r " .. table.concat(parts, GREY .. "  ·  |r")
end

local function MetaLine(tooltip, link)
    local text = MetaText(link)
    if text then tooltip:AddLine(text) end
end

-- Werte-Priorität: je größer der fehlende Anteil zum Zielwert, desto weiter oben.
-- Passt sich mit jedem Ausrüstungswechsel an (aktiver Spec, aktueller Modus).
local function PriorityLines(tooltip)
    local mode = ns:GetMode()
    local targets, current = ns.SetContext(mode)
    if not targets then return end
    local list = {}
    for i, k in ipairs(ns.SEC) do
        local t = targets[k]
        if t then
            local missing = math.floor(math.max(t - (current[k] or 0), 0) / t * 100 + 0.5)
            list[#list + 1] = { key = k, missing = missing, order = i }
        end
    end
    if #list == 0 then return end
    table.sort(list, function(a, b)
        if a.missing ~= b.missing then return a.missing > b.missing end
        return a.order < b.order
    end)

    tooltip:AddLine("  " .. GREY .. L.PRIO_TITLE:format(mode == "raid" and L.RAID or L.MPLUS) .. "|r")
    local rank = 0
    for _, e in ipairs(list) do
        local name = L[NAMES[e.key]]
        if e.missing > 0 then
            rank = rank + 1
            tooltip:AddDoubleLine("    " .. WHITE .. rank .. ". " .. name .. "|r",
                GREY .. L.PRIO_MISSING:format(e.missing) .. "|r")
        else
            tooltip:AddDoubleLine("    " .. GREY .. name .. "|r", GREEN .. L.PRIO_DONE .. "|r")
        end
    end
end

local function OnItemTooltip(tooltip)
    if not ns.db or not ns.db.tooltip or not ns.specID then return end
    if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip and tooltip ~= ns.tip then return end -- keine Vergleichs-Tooltips
    local _, link = TooltipUtil.GetDisplayedItem(tooltip)
    if not link then return end
    local equipLoc = select(4, C_Item.GetItemInfoInstant(link))
    if not equipLoc or equipLoc == "" or equipLoc == "INVTYPE_NON_EQUIP_IGNORE" or equipLoc == "INVTYPE_BAG" then return end

    ns:GetWeights("mplus") -- lädt bei Bedarf Gewichte und Spec-Liste
    -- aktiver Spec zuerst, dann die in den Optionen gewählten
    local specs = { ns.specID }
    for id in pairs(ns.classSpecs) do
        if id ~= ns.specID and ns.db.tooltipSpecs["s" .. id] then specs[#specs + 1] = id end
    end

    local r, g, b = ns.ClassColor()
    local header = ("|cff%02x%02x%02xMetaCompass|r"):format(r * 255, g * 255, b * 255)

    -- Schmuckstücke: nicht bewertet, nur der Hinweis und wie viele der Top-Spieler es tragen
    local probe = ns.GetUpgrade(link, "mplus") or ns.GetUpgrade(link, "raid")
    if probe and probe.state == "trinket" then
        -- Schmuckstücke werden nicht bewertet: nur zeigen, wie viele der Top-Spieler es tragen
        local text = MetaText(link)
        if text then
            tooltip:AddLine(" ")
            tooltip:AddLine(header)
            tooltip:AddLine(text)
            PriorityLines(tooltip)
        end
        return
    end

    local first, wrote = nil, false
    for i, id in ipairs(specs) do
        if not wrote then
            -- Überschrift erst, wenn es auch etwas anzuzeigen gibt
            local probe = ns.GetUpgrade(link, "mplus", id) or ns.GetUpgrade(link, "raid", id)
                or (i > 1 and not (MetaCompassData.specs or {})[id])
            if probe then
                tooltip:AddLine(" ")
                tooltip:AddLine(header)
                wrote = true
            end
        end
        local res = wrote and SpecLine(tooltip, id, link, tooltip == ns.tip and ns.tipSlot or nil)
        if i == 1 then first = res end
    end
    if not wrote then
        if not ns:GetSpecData() then tooltip:AddLine(header .. " " .. GREY .. L.NO_DATA .. "|r") end
        return
    end
    if first and first.dps and math.abs(first.dps) >= 0.05 then
        tooltip:AddLine("  " .. (first.dps > 0 and GREEN or RED) .. L.WEAPON_DPS:format(first.dps) .. "|r")
    end
    PartnerLines(tooltip, link, tooltip == ns.tip and ns.tipSlot or nil)
    MetaLine(tooltip, link)
    PriorityLines(tooltip)
    if first and first.state ~= "equipped" and first.state ~= "unusable" then Details(tooltip, first) end
end

if TooltipDataProcessor and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, OnItemTooltip)
end

-- Eigenen Tooltip bei Shift/Strg/Alt neu aufbauen, damit Details und Vergleich sofort erscheinen.
-- GameTooltip:RefreshData() hier nie aufrufen (Taint, blockiert das Benutzen von Items): Taschen, Charakterfenster
-- und Händler bauen ihren Tooltip ohnehin laufend selbst neu auf.
local f = CreateFrame("Frame")
f:RegisterEvent("MODIFIER_STATE_CHANGED")
f:SetScript("OnEvent", function() ns.RefreshTip() end)
