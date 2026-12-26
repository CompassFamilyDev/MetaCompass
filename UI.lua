local _, ns = ...

-- Gemeinsame UI-Bausteine (flacher, moderner Look)

function ns.ClassColor()
    local c = (C_ClassColor and C_ClassColor.GetClassColor(ns.classFile)) or RAID_CLASS_COLORS[ns.classFile]
    if c then return c.r, c.g, c.b end
    return 0.2, 0.6, 1
end

-- Fenstergröße aus den Optionen (1 = 100 % = ursprüngliche Größe); folgt Änderungen sofort
function ns.UseScale(frame, key)
    local function apply()
        if frame and ns.db then frame:SetScale(ns.db[key] or 1) end
    end
    apply()
    ns:On("SCALE_CHANGED", apply)
end

-- flacher, moderner Button mit Hover und Aktiv-Zustand
function ns.FlatButton(parent, text, w, h)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(w, h or 20)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    b.hl = b:CreateTexture(nil, "HIGHLIGHT")
    b.hl:SetAllPoints()
    b.hl:SetColorTexture(1, 1, 1, 0.08)
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.text:SetPoint("CENTER")
    b:SetFontString(b.text)
    b:SetText(text)
    b:SetPushedTextOffset(0, -1)
    function b:SetActive(on)
        local r, g, bl = ns.ClassColor()
        if on then
            self.bg:SetColorTexture(r, g, bl, 0.35)
            self.text:SetTextColor(1, 1, 1)
        else
            self.bg:SetColorTexture(1, 1, 1, 0.06)
            self.text:SetTextColor(0.75, 0.75, 0.75)
        end
    end
    b:SetActive(false)
    return b
end

-- Eigene Tooltips -----------------------------------------------------------------------------------
-- Nie den gemeinsamen GameTooltip benutzen: Öffnen/Schließen aus Addon-Code hinterlässt dort Taint. Blizzards
-- Taschen lesen diese Felder beim Aktualisieren, danach wird das Benutzen von Items blockiert
-- ("MetaCompass wurde blockiert ..."). Aus demselben Grund kein GameTooltip_ShowCompareItem (gemeinsamer Manager).
local tip = CreateFrame("GameTooltip", "MetaCompassTooltip", UIParent, "GameTooltipTemplate")
ns.tip = tip

-- Zeile mit eigener Tooltip-Funktion (row.tip) neu aufbauen
function ns.RefreshTip()
    local owner = tip:IsShown() and tip:GetOwner()
    if owner and owner.tip then owner.tip(owner) end
end

-- nachgeladene Itemdaten: die Vorlage merkt sich nur, dass sie neu zeichnen soll
tip:SetScript("OnUpdate", function(self)
    if not self.shouldRefreshData then return end
    self.shouldRefreshData = false
    ns.RefreshTip()
end)

-- Ringe und Schmuckstücke: mit welchem der beiden Plätze vergleichen? Immer mit genau einem:
-- 1) das Item ist schon angelegt -> dieser Platz, 2) derselbe Platz wie in der Bewertung ("verglichen mit ..."),
-- 3) nicht bewertet (Schmuckstücke) -> leerer Platz bzw. niedrigste Itemstufe; Listen-Items (keep) bleiben angelegt.
function ns.CompareSlot(link, slots, keep)
    if #slots < 2 then return slots[1] end
    local id = C_Item.GetItemInfoInstant(link)
    for _, slot in ipairs(slots) do
        if GetInventoryItemID("player", slot) == id then return slot end
    end
    -- gleiche Reihenfolge wie im Tooltip: M+ zuerst, sonst Raid
    local res = ns.GetUpgrade(link, "mplus") or ns.GetUpgrade(link, "raid")
    if res and res.vs then
        for _, slot in ipairs(slots) do
            if GetInventoryItemLink("player", slot) == res.vs then return slot end
        end
    end
    local best, low
    for _, slot in ipairs(slots) do
        local worn = GetInventoryItemLink("player", slot)
        local lvl = worn and C_Item.GetDetailedItemLevelInfo(worn) or 0
        if keep[GetInventoryItemID("player", slot) or 0] then lvl = lvl + 100000 end
        if not low or lvl < low then best, low = slot, lvl end
    end
    return best
end

-- Jeder Zeile einer Gruppe (ids = Item-IDs der Zeilen) genau einen Platz zuordnen: angelegte Items behalten
-- ihren Platz, die fehlenden bekommen der Reihe nach die übrigen.
function ns.RowSlots(ids, slots)
    local out, used = {}, {}
    for n = 1, #slots do
        for _, slot in ipairs(slots) do
            if ids[n] and not out[n] and not used[slot] and GetInventoryItemID("player", slot) == ids[n] then
                out[n], used[slot] = slot, true
            end
        end
    end
    for n = 1, #slots do
        for _, slot in ipairs(slots) do
            if not out[n] and not used[slot] then out[n], used[slot] = slot, true end
        end
    end
    return out
end

-- Der andere Platz bei Ringen/Schmuckstücken, wenn auch dort ein Tausch in Frage kommt: nicht, wenn das Item
-- schon angelegt ist oder dort bereits ein Item aus der Liste (keep) steckt.
function ns.OtherSlot(link, slots, slot, keep)
    if #slots < 2 then return nil end
    local id, other = C_Item.GetItemInfoInstant(link), nil
    for _, s in ipairs(slots) do
        local worn = GetInventoryItemID("player", s)
        if worn == id then return nil end
        if s ~= slot and worn and not keep[worn] then other = s end
    end
    return other
end

-- Vergleich neben dem eigenen Tooltip: groß das Item im Platz slot, darunter klein und gekürzt der Platz other
local compare = {}
function ns.HideCompare()
    for _, c in pairs(compare) do c:Hide() end
end

local function CompareTip(key)
    local c = compare[key]
    if not c then
        c = CreateFrame("GameTooltip", "MetaCompassCompareTooltip" .. key, UIParent, "GameTooltipTemplate")
        compare[key] = c
    end
    c:SetOwner(tip, "ANCHOR_NONE")
    return c
end

function ns.ShowCompare(link, slot, other)
    ns.HideCompare()
    local worn = slot and GetInventoryItemLink("player", slot)
    local data = worn and C_TooltipInfo.GetInventoryItem("player", slot)
    if not data then return end
    local c = CompareTip(1)
    c:AddLine(EQUIPPED, 0.6, 0.6, 0.6)
    c:ProcessInfo({ tooltipData = data, append = true })
    local ok, delta = pcall(C_TooltipComparison.GetItemComparisonDelta, { hyperlink = link }, { hyperlink = worn })
    if ok and delta and #delta > 0 then
        c:AddLine(" ")
        c:AddLine(ITEM_DELTA_DESCRIPTION, nil, nil, nil, true)
        for _, line in ipairs(delta) do c:AddLine(line, 1, 1, 1) end
    end
    c:Show()
    -- rechts neben dem Tooltip, ohne Platz dort links
    c:ClearAllPoints()
    if (tip:GetRight() or 0) + c:GetWidth() <= UIParent:GetRight() then
        c:SetPoint("TOPLEFT", tip, "TOPRIGHT")
    else
        c:SetPoint("TOPRIGHT", tip, "TOPLEFT")
    end

    local worn2 = other and GetInventoryItemLink("player", other)
    if not worn2 then return end
    local s = CompareTip(2)
    local lvl = C_Item.GetDetailedItemLevelInfo(worn2)
    s:AddLine((lvl and ("|cffa0a0a0" .. lvl .. "|r ") or "") .. worn2, 1, 1, 1)
    ns.AddShortCompare(s, link, worn2)
    s:Show()
    s:ClearAllPoints()
    s:SetPoint("TOPLEFT", c, "BOTTOMLEFT")
end

function ns.HideTip()
    ns.HideCompare()
    tip:Hide()
end
