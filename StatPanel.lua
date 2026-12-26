local _, ns = ...
local L = ns.L

-- Fenster am Charakterfenster mit zwei Reitern:
--   Zielwerte  : Ist / Ziel (Median der Top 50), Farbe nach Abstand zum Ziel, dazu die Zielerreichung
--   Ausrüstung : Meta-Item je Slot (Anteil der Top 50), Meta-Verzauberung, Meta-Edelsteine
-- Der Umschalter M+ | Raid legt auch fest, nach welchen Zielwerten Tooltip und Pfeile bewerten.
-- Ein kleiner Knopf im Charakterfenster blendet das Fenster ein/aus.

local NAMES = { crit = "CRIT", haste = "HASTE", mastery = "MASTERY", vers = "VERS", primary = "PRIMARY" }
local ROWS = { "primary", "crit", "haste", "mastery", "vers" }
local W = 280
local GREEN, ORANGE, GREY = "|cff42fd02", "|cffffb340", "|cffa0a0a0"
local CHECK = "|TInterface\\RaidFrame\\ReadyCheck-Ready:14:14|t"
-- nicht getragen, aber deins ist nach Zielwerten besser: (Haken) - fast gleich: =
local OWN_BETTER = "|cffa0a0a0(|r|TInterface\\RaidFrame\\ReadyCheck-Ready:11:11|t|cffa0a0a0)|r"
local OWN_SAME = "|cffa0a0a0=|r"
local WARN = "|TInterface\\DialogFrame\\UI-Dialog-Icon-AlertNew:14:14|t"
-- Item vorhanden, aber auf niedrigerer Schwierigkeit/niedrigerem Pfad als bei den Top-Spielern: gelber Haken
-- (eigenes Symbol: Einfärben des grünen Hakens bleibt grün, weil die Farbe nur multipliziert wird)
local CHECK_LOW
local function CheckLow()
    if not CHECK_LOW then
        CHECK_LOW = (C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("common-icon-checkmark-yellow"))
            and "|A:common-icon-checkmark-yellow:14:14|a"
            or "|TInterface\\RaidFrame\\ReadyCheck-Waiting:14:14|t"
    end
    return CHECK_LOW
end

-- Schwierigkeit <-> Aufwertungspfad ("Mythisch" <-> "Mythos", "Heroisch" <-> "Held").
-- Umgewandelte Set-Teile und Sonderaufwertungen zeigen nur den Pfad, Schlachtzugsbeute oft nur die
-- Schwierigkeit. Für Englisch/Deutsch steht die Zuordnung fest. Andere Sprachen lernen sie aus eigenen
-- Items, die beides zeigen. Achtung: Dungeon-Beute zeigt "Mythisch" + "Held" (M0) - deshalb gilt je
-- Schwierigkeit der Pfad mit der höchsten gesehenen Itemstufe (Schlachtzug Mythisch = Mythos).
local TRACK_FIXED = {
    enUS = { Mythic = "Myth", Heroic = "Hero" },
    enGB = { Mythic = "Myth", Heroic = "Hero" },
    deDE = { Mythisch = "Mythos", Heroisch = "Held" },
}
local function TrackMap()
    local fixed = TRACK_FIXED[GetLocale()]
    if fixed then return fixed end
    ns.db.tierMap = ns.db.tierMap or {}
    local loc = GetLocale()
    ns.db.tierMap[loc] = ns.db.tierMap[loc] or {}
    local learned, m = ns.db.tierMap[loc], {}
    for diff, e in pairs(learned) do m[diff] = e.track end
    return m
end
local function Learn(props, lvl)
    if TRACK_FIXED[GetLocale()] or not (props and props.diff and props.track and lvl) then return end
    ns.db.tierMap = ns.db.tierMap or {}
    local loc = GetLocale()
    ns.db.tierMap[loc] = ns.db.tierMap[loc] or {}
    local e = ns.db.tierMap[loc][props.diff]
    if not e or lvl > e.lvl then ns.db.tierMap[loc][props.diff] = { track = props.track, lvl = lvl } end
end
-- Gleiche Stufe (Schwierigkeit bzw. Pfad)? nil = nicht feststellbar
-- Namen vergleichen, auch wenn vorn noch ein Rest eines Farbcodes klebt ("|cFF00FF00Mythisch")
local function Same(x, y)
    if not (x and y) then return false end
    if x == y then return true end
    if #x > #y then x, y = y, x end
    return #x >= 3 and y:sub(-#x) == x and not y:sub(-#x - 1, -#x - 1):match("%a")
end
local function MapTrack(m, diff)
    for d, t in pairs(m) do if Same(d, diff) then return t end end
end
local function SameTier(a, b)
    -- Aktueller Stand eines Items: Sonderaufwertung > Aufwertungspfad > Schwierigkeit
    local function tier(p)
        local t = p.ascend or p.track
        if t then return nil, t end
        return p.diff, nil
    end
    local ad, at = tier(a)
    local bd, bt = tier(b)
    local m = TrackMap()
    if ad and bd then return Same(ad, bd) end
    if at and bt then return Same(at, bt) end
    local am, bm = ad and MapTrack(m, ad), bd and MapTrack(m, bd)
    if am and bt then return Same(am, bt) end
    if at and bm then return Same(at, bm) end
    return nil
end
local CRAFT = "|TInterface\\Icons\\Trade_BlackSmithing:12:12|t"

-- Slot-Gruppen wie im Daten-Skript (Blizzard-API-Namen) -> Ausrüstungsplätze im Spiel
local GEAR_SLOTS = {
    { "HEAD", { 1 } }, { "NECK", { 2 } }, { "SHOULDER", { 3 } }, { "BACK", { 15 } }, { "CHEST", { 5 } },
    { "WRIST", { 9 } }, { "HANDS", { 10 } }, { "WAIST", { 6 } }, { "LEGS", { 7 } }, { "FEET", { 8 } },
    { "FINGER", { 11, 12 }, 2 }, { "TRINKET", { 13, 14 }, 2 }, { "MAIN_HAND", { 16 } }, { "OFF_HAND", { 17 } },
}

local panel, rows, gearRows, toggle
local STATNAME = { crit = "CRIT", haste = "HASTE", mastery = "MASTERY", vers = "VERS" }

-- Hilfen ------------------------------------------------------------------------------------
local function Fmt(v) return BreakUpLargeNumbers(math.floor((v or 0) + 0.5)) end
local function Pct(s) return ("%d %%"):format((s or 0) * 100 + 0.5) end

local function ItemText(id)
    local name, _, quality = C_Item.GetItemInfo(id)
    if not name then
        C_Item.RequestLoadItemDataByID(id)
        return "…"
    end
    local c = ITEM_QUALITY_COLORS[quality or 1]
    return (c and c.hex or "|cffffffff") .. name .. "|r"
end

-- Link wie bei den Top-Spielern: richtige Itemstufe (Bonus-IDs) und Handwerks-Werte (Modifikatoren 29/30)
local function MetaLink(it)
    if not (it.b or it.m) then return nil end
    local bonus = it.b and { strsplit(":", it.b) } or {}
    local mods = {}
    for k, stat in ipairs(it.m and { strsplit(":", it.m) } or {}) do
        if k <= 2 then mods[#mods + 1] = (28 + k) .. ":" .. stat end
    end
    local spec = ns.specID or 0
    local s = ("item:%d::::::::%d:%d:::%d"):format(it.id, UnitLevel("player"), spec, #bonus)
    if #bonus > 0 then s = s .. ":" .. table.concat(bonus, ":") end
    s = s .. ":" .. #mods
    if #mods > 0 then s = s .. ":" .. table.concat(mods, ":") end
    return s
end

-- Item-Eigenschaften aus dem Tooltip des Spiels (sprachunabhängig über Blizzards Texte/Zeilentypen):
--   emb     = Kategorie-Name, wenn "Einzigartig angelegt: <Name> (2)" -> verziert, max. 2 gleichzeitig
--   crafted = Zeile mit Handwerksqualität ("Gezeitengefertigt" o. ä.) oder verziert
--   diff    = Schwierigkeit direkt unter dem Namen ("Mythisch", "Heroisch" …), nil wenn keine
--   track   = Aufwertungspfad aus "Stufe aufwerten: <Pfad> x/y" ("Mythos", "Held" …), nil wenn keiner
--   ascend  = Pfad einer Sonderaufwertung unter der Schwierigkeit ("Aufsteigend giftgeschmiedet: Mythos")
-- Alles kommt aus den Texten des Spiels, passt sich also jeder Saison und Sprache von selbst an.
local EMB_MAX = 2
local infoCache = {}
local LIMIT_PATTERN, ILVL_PATTERN, TRACK_PATTERN
-- Steuerzeichen aus Tooltip-Texten entfernen (Farben |cffRRGGBB, |cnNAME:, |r, Symbole |T…|t, |A…|a)
local function Clean(t)
    if type(t) ~= "string" then return nil end
    t = t:gsub("|c[nN][^:]*:", ""):gsub("|[cC]%x%x%x%x%x%x%x%x", ""):gsub("|[rR]", "")
        :gsub("|T.-|t", ""):gsub("|A.-|a", ""):gsub("|n", "\n")
    return t
end
-- Blizzard-Formatstring ("Item Level %d") -> Lua-Muster
local function FormatPattern(fmt)
    return fmt and (fmt:gsub("([%(%)%.%-%+%*%?%[%]%^%$])", "%%%1"):gsub("%%s", "(.-)"):gsub("%%d", "(%%d+)"))
end
local function ItemProps(link)
    if not link then return {} end
    local c = infoCache[link]
    if c then return c end
    if not C_Item.GetItemInfo(link) then return {} end -- Item noch nicht geladen: später erneut
    local data = C_TooltipInfo and C_TooltipInfo.GetHyperlink(link)
    if not (data and data.lines) then return {} end
    if not LIMIT_PATTERN and ITEM_LIMIT_CATEGORY_MULTIPLE then
        LIMIT_PATTERN = "^" .. ITEM_LIMIT_CATEGORY_MULTIPLE:gsub("([%(%)%.%-%+%*%?%[%]%^%$])", "%%%1")
            :gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)") .. "$"
    end
    ILVL_PATTERN = ILVL_PATTERN or (ITEM_LEVEL and ("^" .. FormatPattern(ITEM_LEVEL)))
    TRACK_PATTERN = TRACK_PATTERN or (ITEM_UPGRADE_TOOLTIP_FORMAT_STRING
        and ("^" .. FormatPattern(ITEM_UPGRADE_TOOLTIP_FORMAT_STRING)))
    local qualityType = Enum.TooltipDataLineType and Enum.TooltipDataLineType.ProfessionCraftingQuality
    c = {}
    -- Zeilen zwischen Name und Itemstufe: zuerst die Schwierigkeit ("Heroisch"), danach evtl. eine
    -- Sonderaufwertung ("Aufsteigend giftgeschmiedet: Mythos") - die zählt dann statt der Schwierigkeit
    local ilvlLine
    for j = 2, math.min(#data.lines, 6) do
        local t = Clean(data.lines[j].leftText)
        if ILVL_PATTERN and t and t:match(ILVL_PATTERN) then ilvlLine = j break end
    end
    if ilvlLine and ilvlLine > 2 then
        -- Teile sammeln: eine Tooltip-Zeile kann mehrere Zeilen enthalten ("Heroisch\nAufsteigend …: Mythos"),
        -- Farbcodes entfernen
        local parts = {}
        for j = 2, ilvlLine - 1 do
            local t = Clean(data.lines[j].leftText)
            if t then
                for raw in t:gmatch("[^\r\n]+") do
                    local part = raw:match("^%s*(.-)%s*$")
                    if part ~= "" then parts[#parts + 1] = part end
                end
            end
        end
        c.diff = parts[1]
        for k = 2, #parts do
            local v = parts[k]:match("^.-:%s*(.-)$") or parts[k]:match("^.-\239\188\154%s*(.-)$") -- ":" oder "："
            if v and v ~= "" then c.ascend = v end
        end
    end
    for _, line in ipairs(data.lines) do
        local lt = Clean(line.leftText)
        if TRACK_PATTERN and not c.track and lt then
            local track = lt:match(TRACK_PATTERN)
            track = track and track:match("^%s*(.-)%s*$")
            if track and track ~= "" then c.track = track end
        end
        if qualityType and line.type == qualityType then c.crafted = true end
        local t = line.leftText
        if LIMIT_PATTERN and type(t) == "string" then
            local name, max = t:match(LIMIT_PATTERN)
            if name and tonumber(max) == EMB_MAX then c.emb = name end
        end
    end
    if c.emb then c.crafted = true end
    -- Umgewandelte Set-Teile (Katalysator) tragen Handwerks-Merkmale des Ursprungs, sind aber kein Handwerk
    if c.crafted and ns.SetIDOf then
        local sid = ns.SetIDOf(link)
        if sid and sid ~= 0 then c.crafted = nil; c.emb = nil end
    end
    c.loaded = true -- Tooltip war lesbar: die Handwerks-Angabe stammt aus dem Spiel, nicht aus den Daten
    infoCache[link] = c
    return c
end

-- Verzauberung in der Sprache des Spiels: über die Schriftrolle, sonst aus dem Tooltip eines
-- Items mit genau dieser Verzauberung ("Verzaubert: ..."). Englischer Name nur als letzte Rückfallebene.
local enchCache = {}
local function EnchantName(ench, itemID)
    if ench.item and ench.item > 0 and C_Item.GetItemInfo(ench.item) then return ItemText(ench.item) end
    if enchCache[ench.id] then return enchCache[ench.id] end
    if itemID and C_TooltipInfo and C_Item.GetItemInfo(itemID) then
        local data = C_TooltipInfo.GetHyperlink(("item:%d:%d"):format(itemID, ench.id))
        local enchType = Enum.TooltipDataLineType and Enum.TooltipDataLineType.ItemEnchantmentPermanent
        local prefix = ENCHANTED_TOOLTIP_LINE and (ENCHANTED_TOOLTIP_LINE:gsub("%%s", ""))
        for _, line in ipairs(data and data.lines or {}) do
            local t = line.leftText
            if type(t) == "string" and ((enchType and line.type == enchType)
                or (prefix and prefix ~= "" and t:find(prefix, 1, true) == 1)) then
                if prefix and prefix ~= "" and t:find(prefix, 1, true) == 1 then t = t:sub(#prefix + 1) end
                enchCache[ench.id] = t
                return t
            end
        end
    end
    if ench.item and ench.item > 0 then C_Item.RequestLoadItemDataByID(ench.item) end
    return ench.name or L.ENCHANT_ID:format(ench.id)
end

-- Item-ID und Verzauberungs-ID aus einem Item-Link
local function LinkInfo(link)
    if not link then return nil end
    local itemString = link:match("item:([%-%d:]+)")
    if not itemString then return nil end
    local id, ench = strsplit(":", itemString)
    return tonumber(id), tonumber(ench) or 0
end

-- Katalysator: Ein umgewandeltes Set-Teil behält die Werte des Ursprungs-Items. Dessen Item-ID steht
-- im Item-Link als Modifikator 64 ("umgeleitete Grundwerte"). Für den Meta-Abgleich zählt das
-- umgewandelte Teil deshalb auch als das Ursprungs-Item.
function ns.RedirectedID(link)
    local s = link and link:match("item:([%-%d:]+)")
    if not s then return nil end
    local t = { strsplit(":", s) }
    local p = 14 + (tonumber(t[13]) or 0)
    for i = 0, (tonumber(t[p]) or 0) - 1 do
        if tonumber(t[p + 1 + i * 2]) == 64 then return tonumber(t[p + 2 + i * 2]) end
    end
    return nil
end

-- Handwerk? Der Tooltip des Spiels entscheidet (Handwerksqualität). Das Daten-Flag (it.c) kommt von den
-- Top-Spielern und stimmt nicht bei umgewandelten Teilen (Katalysator): nur Rückfall, solange der Tooltip fehlt.
local function IsCrafted(it, props)
    if props and props.loaded then return props.crafted and true or false end
    return (it and it.c) and true or false
end

-- Herkunft eines Items: Boss und Instanz aus dem Dungeon-Journal (Namen in der Spielsprache),
-- sonst Handwerk oder Set-Teil. nil = unbekannt (z. B. Tiefen, Händler, Weltquest).
local function SourceText(id, link, crafted)
    local src = MetaCompassData and MetaCompassData.src and MetaCompassData.src[id]
    if src then
        local boss = EJ_GetEncounterInfo and select(1, EJ_GetEncounterInfo(src[2]))
        local inst = EJ_GetInstanceInfo and select(1, EJ_GetInstanceInfo(src[1]))
        if boss and inst then return boss .. " – " .. inst end
        if boss or inst then return boss or inst end
    end
    local setID = ns.SetIDOf and ns.SetIDOf(link or id)
    if setID and setID ~= 0 then return L.SRC_SET end -- Set-Teile sind nie Handwerk
    if crafted then return L.SRC_CRAFTED end
    return nil
end

local function ModeData()
    local d = ns:GetTargetData(ns:GetMode())
    return d and d.all
end

-- Aufbau -------------------------------------------------------------------------------------
local function Build()
    local r, g, b = ns.ClassColor()
    panel = CreateFrame("Frame", "MetaCompassStatPanel", PaperDollFrame, "BackdropTemplate")
    ns.UseScale(panel, "scaleStat")
    panel:SetWidth(W)
    panel:SetPoint("TOPLEFT", CharacterFrame, "TOPRIGHT", 6, -24)
    panel:SetFrameStrata("HIGH")
    panel:EnableMouse(true)
    panel:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    panel:SetBackdropColor(0.05, 0.05, 0.07, 0.94)
    panel:SetBackdropBorderColor(1, 1, 1, 0.08)

    local accent = panel:CreateTexture(nil, "ARTWORK")
    accent:SetPoint("TOPLEFT", 1, -1)
    accent:SetPoint("TOPRIGHT", -1, -1)
    accent:SetHeight(2)
    accent:SetColorTexture(r, g, b, 0.9)

    -- Reiter links, Modus rechts
    local function setTab(tab) return function() ns.db.panelTab = tab; ns.UpdateStatPanel() end end
    panel.tabStats = ns.FlatButton(panel, L.STAT_TARGETS, 72, 18)
    panel.tabStats:SetPoint("TOPLEFT", 8, -8)
    panel.tabStats:SetScript("OnClick", setTab("stats"))
    panel.tabGear = ns.FlatButton(panel, L.GEAR, 72, 18)
    panel.tabGear:SetPoint("LEFT", panel.tabStats, "RIGHT", 1, 0)
    panel.tabGear:SetScript("OnClick", setTab("gear"))

    local function setMode(mode) return function()
        ns.db.mode = mode
        ns:Fire("DATA_CHANGED")
    end end
    panel.raid = ns.FlatButton(panel, L.RAID, 44, 18)
    panel.raid:SetPoint("TOPRIGHT", -8, -8)
    panel.raid:SetScript("OnClick", setMode("raid"))
    panel.mplus = ns.FlatButton(panel, L.MPLUS, 36, 18)
    panel.mplus:SetPoint("RIGHT", panel.raid, "LEFT", -1, 0)
    panel.mplus:SetScript("OnClick", setMode("mplus"))

    -- SimulationCraft-Export für Raidbots
    panel.simc = ns.FlatButton(panel, "SimC", 30, 18)
    panel.simc:SetPoint("RIGHT", panel.mplus, "LEFT", -4, 0)
    panel.simc:SetScript("OnClick", function() ns.ShowSimc() end)
    panel.simc:SetScript("OnEnter", function(self)
        ns.tip:SetOwner(self, "ANCHOR_BOTTOM")
        ns.tip:SetText("SimulationCraft", 1, 1, 1)
        ns.tip:AddLine(L.SIMC_TIP, nil, nil, nil, true)
        ns.tip:Show()
    end)
    panel.simc:SetScript("OnLeave", ns.HideTip)

    -- Reiter "Zielwerte"
    panel.stats = CreateFrame("Frame", nil, panel)
    panel.stats:SetPoint("TOPLEFT", 0, -30)
    panel.stats:SetSize(W, 150)
    local function header(text, x)
        local fs = panel.stats:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        fs:SetPoint("TOPRIGHT", panel.stats, "TOPLEFT", x, -4)
        fs:SetText(text)
    end
    header(L.CURRENT, 160)
    header(L.TARGET_TOP50:format(ns.TopN()), W - 10)
    rows = {}
    for i, k in ipairs(ROWS) do
        local y = -2 - i * 22
        local row = CreateFrame("Frame", nil, panel.stats)
        row:SetPoint("TOPLEFT", 4, y + 8)
        row:SetSize(W - 8, 22)
        row:EnableMouse(true)
        row.hl = row:CreateTexture(nil, "HIGHLIGHT")
        row.hl:SetAllPoints()
        row.hl:SetColorTexture(1, 1, 1, 0.05)
        row.name = panel.stats:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.name:SetPoint("TOPLEFT", 10, y + 4)
        row.name:SetText(L[NAMES[k]])
        row.barBg = panel.stats:CreateTexture(nil, "ARTWORK")
        row.barBg:SetPoint("TOPLEFT", 10, y - 10)
        row.barBg:SetSize(W - 20, 2)
        row.barBg:SetColorTexture(1, 1, 1, 0.08)
        row.bar = panel.stats:CreateTexture(nil, "OVERLAY")
        row.bar:SetPoint("TOPLEFT", row.barBg, "TOPLEFT")
        row.bar:SetHeight(2)
        row.cur = panel.stats:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.cur:SetPoint("TOPRIGHT", panel.stats, "TOPLEFT", 160, y + 4)
        row.tgt = panel.stats:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.tgt:SetPoint("TOPRIGHT", panel.stats, "TOPLEFT", W - 10, y + 4)
        row:SetScript("OnLeave", ns.HideTip)
        rows[k] = row
    end

    panel.total = panel.stats:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    panel.total:SetPoint("TOPLEFT", 10, -2 - (#ROWS + 1) * 22 + 6)
    panel.total:SetPoint("RIGHT", -10, 0)
    panel.total:SetJustifyH("LEFT")

    -- Reiter "Ausrüstung"
    panel.gear = CreateFrame("Frame", nil, panel)
    panel.gear:SetPoint("TOPLEFT", 0, -30)
    panel.gear:SetWidth(W)
    gearRows = {}
    local function row(i)
        local f = CreateFrame("Button", nil, panel.gear)
        f:SetSize(W - 16, 18)
        f:SetPoint("TOPLEFT", 8, -(i - 1) * 19 - 20)
        f.hl = f:CreateTexture(nil, "HIGHLIGHT")
        f.hl:SetAllPoints()
        f.hl:SetColorTexture(1, 1, 1, 0.06)
        f.icon = f:CreateTexture(nil, "ARTWORK")
        f.icon:SetSize(16, 16)
        f.icon:SetPoint("LEFT", 0, 0)
        f.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        f.share = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        f.share:SetPoint("RIGHT", -2, 0)
        f.share:SetWidth(36)
        f.share:SetJustifyH("RIGHT")
        f.mark = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        f.mark:SetPoint("RIGHT", f.share, "LEFT", -2, 0)
        f.mark:SetWidth(40)
        f.mark:SetJustifyH("RIGHT")
        f.name = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        f.name:SetPoint("LEFT", f.icon, "RIGHT", 5, 0)
        f.name:SetPoint("RIGHT", f.mark, "LEFT", -4, 0)
        f.name:SetJustifyH("LEFT")
        f.name:SetWordWrap(false)
        -- Shift (Vergleich) live: Tooltip.lua ruft self.tip bei jedem Drücken/Loslassen neu auf
        f:SetScript("OnEnter", function(self)
            if self.tip then self.tip(self) end
        end)
        f:SetScript("OnLeave", ns.HideTip)
        return f
    end
    for i = 1, 18 do gearRows[i] = row(i) end

    panel.summary = panel.gear:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    panel.summary:SetPoint("TOPLEFT", 10, -2)
    panel.summary:SetPoint("RIGHT", -10, 0)
    panel.summary:SetJustifyH("LEFT")

    panel.gems = CreateFrame("Frame", nil, panel.gear)
    panel.gems:SetSize(W - 16, 20)
    panel.gems.label = panel.gems:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    panel.gems.label:SetPoint("LEFT", 0, 0)
    panel.gems.label:SetText(L.GEMS)
    panel.gems.icons = {}

    panel.empty = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    panel.empty:SetPoint("TOPLEFT", 10, -36)
    panel.empty:SetPoint("RIGHT", -10, 0)
    panel.empty:SetJustifyH("LEFT")
    panel.empty:SetText(L.NO_DATA)

    panel:SetScript("OnShow", function() ns.UpdateStatPanel() end)
end

-- kleiner Knopf im Charakterfenster: Fenster ein/aus
local function BuildToggle()
    toggle = CreateFrame("Button", nil, PaperDollFrame)
    toggle:SetSize(22, 22)
    local close = CharacterFrame.CloseButton or CharacterFrameCloseButton
    if close then
        toggle:SetPoint("RIGHT", close, "LEFT", -4, 0)
    else
        toggle:SetPoint("TOPRIGHT", CharacterFrame, "TOPRIGHT", -30, -2)
    end
    toggle:SetFrameStrata("HIGH")
    toggle.icon = toggle:CreateTexture(nil, "ARTWORK")
    toggle.icon:SetAllPoints()
    toggle.icon:SetTexture("Interface\\Icons\\INV_Misc_Spyglass_03")
    toggle.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    toggle.border = toggle:CreateTexture(nil, "OVERLAY")
    toggle.border:SetPoint("TOPLEFT", -1, 1)
    toggle.border:SetPoint("BOTTOMRIGHT", 1, -1)
    toggle.border:SetColorTexture(1, 1, 1, 0)
    toggle:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    toggle:SetScript("OnClick", function()
        ns.db.panel = not ns.db.panel
        ns:Fire("CONFIG_CHANGED")
    end)
    toggle:SetScript("OnEnter", function(self)
        ns.tip:SetOwner(self, "ANCHOR_BOTTOM")
        ns.tip:SetText("MetaCompass", 1, 1, 1)
        ns.tip:AddLine(L.TOGGLE_TIP, nil, nil, nil, true)
        ns.tip:Show()
    end)
    toggle:SetScript("OnLeave", ns.HideTip)
end

-- Reiter "Zielwerte" füllen -----------------------------------------------------------------------
-- Farbe nach Abstand zum Ziel: bis ±5 % grün, ab ±30 % rot, dazwischen fließend über Gelb.
-- Gilt in beide Richtungen: zu viel ist genauso verschenkt wie zu wenig.
local function DistanceColor(frac)
    local off = math.abs(frac - 1)
    local t = math.min(1, math.max(0, (off - 0.05) / 0.25))   -- 0 = im Ziel, 1 = weit weg
    if t < 0.5 then return 0.26 + t * 2 * 0.74, 0.99, 0.01 + t * 2 * 0.19 end   -- grün -> gelb
    return 1, 0.99 - (t - 0.5) * 2 * 0.71, 0.2 - (t - 0.5) * 2 * 0.05            -- gelb -> rot
end

local function UpdateStats(data)
    local cur = ns.CurrentRatings()
    for _, k in ipairs(ROWS) do
        local row = rows[k]
        local target = data.stats and data.stats[k] or 0   -- Ziel = Median der Top 50
        local show = target > 0
        for _, w in ipairs({ row, row.name, row.barBg, row.bar, row.cur, row.tgt }) do w:SetShown(show) end
        if show then
            local frac = cur[k] / target
            local r, g, b = DistanceColor(frac)
            row.cur:SetText(Fmt(cur[k]))
            row.cur:SetTextColor(r, g, b)
            row.tgt:SetText(Fmt(target))
            row.bar:SetWidth(math.max(1, (W - 20) * math.min(frac, 1)))
            row.bar:SetColorTexture(r, g, b, 0.9)
            row:SetScript("OnEnter", function(self)
                ns.tip:SetOwner(self, "ANCHOR_RIGHT")
                ns.tip:SetText(L[NAMES[k]], 1, 1, 1)
                ns.tip:AddDoubleLine(L.CURRENT, Fmt(cur[k]), nil, nil, nil, r, g, b)
                ns.tip:AddDoubleLine(L.TARGET, Fmt(target), nil, nil, nil, 1, 1, 1)
                local diff = math.floor(cur[k] - target + 0.5)
                ns.tip:AddDoubleLine(L.DIFFERENCE, (diff >= 0 and "+" or "") .. BreakUpLargeNumbers(diff),
                    nil, nil, nil, r, g, b)
                ns.tip:Show()
            end)
        end
    end
    -- Zielerreichung gesamt (dieselbe Größe, auf der die Item-Prozente beruhen)
    local f = ns.GetFulfillment()
    if f then
        local r, g, b = DistanceColor(f)
        local text = ("%s  |cff%02x%02x%02x%.1f %%|r"):format(L.FULFILLMENT, r * 255, g * 255, b * 255, f * 100)
        panel.total:SetText(text)
    else
        panel.total:SetText("")
    end
    return 30 + 150
end

-- Reiter "Ausrüstung" füllen ------------------------------------------------------------------------
local function EnchantState(slots, ench)
    if not ench then return nil end
    local bad = false
    for _, slot in ipairs(slots) do
        local link = GetInventoryItemLink("player", slot)
        if link then
            local _, e = LinkInfo(link)
            if e ~= ench.id then bad = true end
        end
    end
    return bad
end

-- Hinweis zur Verzauberung. Steckt im Platz ein anderes Item als das der Zeile, wird es beim Namen genannt -
-- sonst wirkt es, als wäre das angezeigte (nicht getragene) Item gemeint. Leerer Platz: kein Hinweis.
local function EnchantText(slot, itemID, bad)
    local link = GetInventoryItemLink("player", slot)
    if not link then return nil end
    if GetInventoryItemID("player", slot) == itemID then
        return bad and L.ENCHANT_DIFFERS or L.ENCHANT_OK, not bad
    end
    -- der Link bringt seine eigene Farbe mit und beendet unsere: am Ende der Zeile stört das nicht
    if bad then return L.SHOP_ENCHANT_FOR:format(link), false end
    return L.ENCHANT_OK .. " " .. link, true
end

-- Nicht getragenes Listen-Item: ist deins nach den Zielwerten schon besser ("better") oder fast gleich ("same")?
-- nil = Verbesserung oder nicht vergleichbar. Bricht der Tausch einen Set-Bonus, ist deins besser.
-- Hergestellte Items mit wählbaren Werten zählen mit den empfohlenen Werten, nicht mit denen aus dem Link.
local NEAR = 0.2 -- Prozentpunkte
local function OwnItem(r, group, slot)
    if not r.link or group == "TRINKET" then return nil end
    local res
    if r.it.m then
        res = r.craftSt and ns.RateCrafted(r.link, r.craftSt, ns:GetMode(), slot)
    else
        res = ns.GetUpgrade(r.link, ns:GetMode(), nil, slot)
    end
    if not res or not res.pct then return nil end
    if not res.vs then return nil, res end
    if res.setBreak then return "better", res end
    if res.effect then return nil, res end
    if math.abs(res.pct) <= NEAR then return "same", res end
    return res.pct < 0 and "better" or nil, res
end

-- Schmuckstücke: der Effekt entscheidet, Werte sagen nichts aus. Einziger Maßstab in den Daten ist, wie viele
-- Top-Spieler sie tragen. "same" = deins ist fast so beliebt und hat mindestens dieselbe Itemstufe.
local POPULAR = 0.1 -- höchstens 10 Prozentpunkte weniger
local function OwnTrinket(r, list, slots, keep)
    if not r.link then return nil end
    local slot = ns.CompareSlot(r.link, slots, keep)
    local id = slot and GetInventoryItemID("player", slot)
    if not id or keep[id] then return nil end
    local worn = { link = GetInventoryItemLink("player", slot) }
    for _, o in ipairs(list or {}) do if o.id == id then worn.s = o.s end end
    local own, new = C_Item.GetDetailedItemLevelInfo(worn.link), C_Item.GetDetailedItemLevelInfo(r.link)
    local same = worn.s and own and new and own >= new and r.it.s - worn.s <= POPULAR + 1e-6
    return same and "same" or nil, worn
end

-- Meta-Set -------------------------------------------------------------------------------------------
-- Die Liste ist die Meta der Top-Spieler (meistgetragen je Platz) - daraus kommen auch die Zielwerte.
-- Einzige Korrektur: höchstens 2 verzierte Items. Es bleiben die 2 meistgetragenen verzierten,
-- auf allen anderen Plätzen steht das meistgetragene NICHT verzierte Item.

local function Plan(gear, mode)
    local T, cur = ns.SetContext(mode)
    if not T or not cur then return nil end
    local KEYS = ns.STAT_KEYS
    -- Grundwerte: deine Werte ohne die Items der geplanten Plätze (Schmuck bleibt, wie er ist)
    local base = {}
    for _, k in ipairs(KEYS) do base[k] = cur[k] or 0 end
    for _, def in ipairs(GEAR_SLOTS) do
        if def[1] ~= "TRINKET" then
            for _, slot in ipairs(def[2]) do
                local link = GetInventoryItemLink("player", slot)
                local st = link and ns.ItemStatsFor(link, mode)
                if link and not st then return nil end -- Itemdaten noch nicht geladen
                if st then for _, k in ipairs(KEYS) do base[k] = base[k] - (st[k] or 0) end end
            end
        end
    end
    -- Plätze und Kandidaten
    local pos = {}
    for _, def in ipairs(GEAR_SLOTS) do
        local group, count = def[1], def[3] or 1
        if group ~= "TRINKET" then
            local cands = {}
            for idx, it in ipairs(gear[group] or {}) do
                local link = MetaLink(it) or ("item:" .. it.id)
                local st = ns.ItemStatsFor(link, mode)
                if st then
                    local e = { it = it, link = link, st = st, idx = idx, props = ItemProps(link),
                                set = ns.SetIDOf(link), twoHand = ns.IsTwoHandLink(link), group = group }
                    cands[#cands + 1] = e
                end
            end
            for k = 1, count do pos[#pos + 1] = { group = group, k = k, cands = cands } end
        end
    end
    local pick, fixed = {}, {}
    -- 1. zwei verzierte Items nach Trageanteil
    local embs = {}
    for pi, p in ipairs(pos) do
        if p.k == 1 then
            for _, e in ipairs(p.cands) do if e.props.emb then embs[#embs + 1] = { e = e, pi = pi } end end
        end
    end
    table.sort(embs, function(a, b) return a.e.it.s > b.e.it.s end)
    local usedPos, nEmb = {}, 0
    for _, x in ipairs(embs) do
        if nEmb >= 2 then break end
        -- Ringe: zweiter Ring-Platz, falls der erste schon belegt ist
        local pi = x.pi
        while usedPos[pi] and pos[pi + 1] and pos[pi + 1].group == pos[pi].group do pi = pi + 1 end
        if not usedPos[pi] then
            local dup = false
            for q, e in pairs(pick) do if pos[q].group == pos[pi].group and e.it.id == x.e.it.id then dup = true end end
            if not dup then
                pick[pi], fixed[pi], usedPos[pi], nEmb = x.e, true, true, nEmb + 1
            end
        end
    end

    local function Allowed(pi, e)
        if e.props.emb then return false end -- nur die zwei festgelegten verzierten Items
        for q, o in pairs(pick) do
            if q ~= pi and pos[q].group == pos[pi].group and o.it.id == e.it.id then return false end
        end
        return true
    end
    local function Eval()
        local st = {}
        for _, k in ipairs(KEYS) do st[k] = base[k] end
        local mh
        for pi, e in pairs(pick) do if pos[pi].group == "MAIN_HAND" then mh = e end end
        local skipOH = mh and mh.twoHand and not ns.HasTitansGrip()
        for pi, e in pairs(pick) do
            if not (skipOH and pos[pi].group == "OFF_HAND") then
                for _, k in ipairs(KEYS) do st[k] = st[k] + (e.st[k] or 0) end
            end
        end
        return ns.SetValue(st, T)
    end
    -- übrige Plätze: meistgetragenes erlaubtes (nicht verziertes) Item
    for pi, p in ipairs(pos) do
        if not fixed[pi] then
            for _, e in ipairs(p.cands) do
                if Allowed(pi, e) then pick[pi] = e break end
            end
        end
    end
    -- Hergestellte Items mit wählbaren Werten: welche zwei Sekundärwerte bringen dich am weitesten?
    for pi, e in pairs(pick) do
        if e.it.m then
            local amounts = {}
            for _, k in ipairs(ns.SEC) do if (e.st[k] or 0) > 0 then amounts[#amounts + 1] = e.st[k] end end
            table.sort(amounts, function(a, b) return a > b end)
            if #amounts == 2 then
                local orig, bestV, bestPair, bestSt = e.st, -math.huge, nil, nil
                for _, x in ipairs(ns.SEC) do
                    for _, y in ipairs(ns.SEC) do
                        if x ~= y then
                            local st = { primary = orig.primary, crit = 0, haste = 0, mastery = 0, vers = 0 }
                            st[x], st[y] = amounts[1], amounts[2]
                            st.dps = orig.dps
                            pick[pi] = { it = e.it, st = st, set = e.set, twoHand = e.twoHand, props = e.props }
                            local v = Eval()
                            if v > bestV then bestV, bestPair, bestSt = v, { x, y }, st end
                        end
                    end
                end
                pick[pi] = e
                e.craftStats, e.craftSt = bestPair, bestSt
            end
        end
    end

    local rows = {}
    for pi, p in ipairs(pos) do
        rows[p.group] = rows[p.group] or {}
        rows[p.group][p.k] = pick[pi]
    end
    local mh = rows.MAIN_HAND and rows.MAIN_HAND[1]
    if mh and mh.twoHand and not ns.HasTitansGrip() then rows.OFF_HAND = nil end
    local chosen = {}
    for _, e in pairs(pick) do chosen[e] = true end
    return { rows = rows, gain = (Eval() - ns.SetValue(cur, T)) * 100, chosen = chosen, nEmb = nEmb }
end

ns.MetaPlan = Plan -- für Tests

local function UpdateGear(data)
    local gear, enchants, embs = data.gear or {}, data.ench or {}, data.emb or {}
    ns.lastMeta = {}
    -- equipped[id] = { lvl, props } des besten getragenen Exemplars (Ringe/Schmuck können doppelt vorkommen)
    local equipped = {}
    local function wear(id, link, lvl)
        if id and (not equipped[id] or lvl > equipped[id].lvl) then
            equipped[id] = { lvl = lvl, props = ItemProps(link) }
        end
    end
    for slot = 1, 17 do
        local link = GetInventoryItemLink("player", slot)
        local id = LinkInfo(link)
        local lvl = link and C_Item.GetDetailedItemLevelInfo(link) or 0
        wear(id, link, lvl)
        if link then Learn(ItemProps(link), lvl) end
        wear(ns.RedirectedID(link), link, lvl) -- umgewandeltes Set-Teil zählt auch als Ursprungs-Item
    end

    -- Zuordnung Schwierigkeit -> Pfad auch aus den Taschen lernen (nur Sprachen ohne feste Zuordnung)
    if not TRACK_FIXED[GetLocale()] and C_Container and C_Container.GetContainerNumSlots then
        for bag = 0, (NUM_TOTAL_EQUIPPED_BAG_SLOTS or 5) do
            for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
                local link = C_Container.GetContainerItemLink(bag, slot)
                local equipLoc = link and select(9, C_Item.GetItemInfo(link))
                if equipLoc and equipLoc ~= "" then
                    Learn(ItemProps(link), C_Item.GetDetailedItemLevelInfo(link))
                end
            end
        end
    end

    local plan = Plan(gear, ns:GetMode())
    if plan then
        panel.summary:SetText(plan.gain >= 0.5 and (GREEN .. L.SET_GAIN:format(plan.gain) .. "|r")
            or (GREY .. L.SET_DONE .. "|r"))
    else
        panel.summary:SetText(GREY .. "…|r")
    end

    local i = 0
    for _, def in ipairs(GEAR_SLOTS) do
        local group, slots, count = def[1], def[2], def[3] or 1
        local list = gear[group]
        local ench = enchants[group]
        local emb = embs[group]
        -- Schmuck: nach Trageanteil (Effekt entscheidet), sonst aus dem Meta-Set für dich
        local chosen = {}
        if group == "TRINKET" then
            for n = 1, count do
                local it = list and list[n]
                if it then
                    local link = MetaLink(it)
                    chosen[n] = { it = it, link = link, props = ItemProps(link or ("item:" .. it.id)) }
                end
            end
        elseif plan then
            chosen = plan.rows[group] or {}
        else
            -- Daten noch nicht geladen: vorerst nach Trageanteil
            for n = 1, count do
                local it = list and list[n]
                if it then
                    local link = MetaLink(it)
                    chosen[n] = { it = it, link = link, props = ItemProps(link or ("item:" .. it.id)) }
                end
            end
        end
        -- übrige Meta-Items dieses Platzes (für die Alternativen)
        local rest = {}
        for _, it in ipairs(list or {}) do
            local taken = false
            for _, c in pairs(chosen) do if c.it == it then taken = true end end
            if not taken then rest[#rest + 1] = it end
        end
        -- Verzauberung je Zeile prüfen, nicht beide Ringe zusammen
        local ids = {}
        for n = 1, count do ids[n] = chosen[n] and chosen[n].it.id or false end
        local rowSlots = ns.RowSlots(ids, slots)
        for n = 1, count do
            local r = chosen[n]
            if r then
                local enchBad = EnchantState({ rowSlots[n] }, ench)
                local it, link = r.it, r.link
                i = i + 1
                local f = gearRows[i]
                f.icon:SetTexture(C_Item.GetItemIconByID(it.id))
                -- Itemstufe wie bei den Top-Spielern, Handwerkssymbol vorn (wird nicht abgeschnitten)
                local lvl = link and C_Item.GetDetailedItemLevelInfo(link)
                f.name:SetText((lvl and (GREY .. lvl .. "|r ") or "") .. (r.props.crafted and (CRAFT .. " ") or "")
                    .. ItemText(it.id))
                f.share:SetText(GREY .. Pct(it.s) .. "|r")
                -- Grüner Haken: gleiche Schwierigkeit bzw. gleicher Aufwertungspfad wie bei den Top-Spielern
                -- (z. B. Mythisch aus dem Bonuswurf, auch nicht aufgewertet) oder mindestens deren Itemstufe
                local worn = equipped[it.id]
                local low = false
                if worn and lvl and worn.lvl < lvl then
                    -- nicht feststellbar (z. B. Handwerk): Itemstufe entscheidet -> darunter = gelb
                    low = not SameTier(worn.props, r.props)
                end
                local mark = worn and (low and CheckLow() or CHECK) or ""
                local own, ownRes, ownTrinket
                if not worn and group == "TRINKET" then
                    local keep = {}
                    for k = 1, count do if chosen[k] then keep[chosen[k].it.id] = true end end
                    own, ownTrinket = OwnTrinket(r, list, slots, keep)
                elseif not worn then
                    own, ownRes = OwnItem(r, group, rowSlots[n])
                end
                if own == "better" then mark = OWN_BETTER elseif own == "same" then mark = OWN_SAME end
                ns.lastMeta[slots[n] or slots[1]] = { link = link or ("item:" .. it.id), p = r.props } -- für /mco tier
                if enchBad then mark = WARN .. mark end
                f.mark:SetText(mark)
                f.tip = function(self)
                    ns.tip:SetOwner(self, "ANCHOR_RIGHT")
                    ns.tipSlot = rowSlots[n] -- Bewertung für genau diesen Platz (zwei Waffen), siehe OnItemTooltip
                    if link then ns.tip:SetHyperlink(link) else ns.tip:SetItemByID(it.id) end
                    ns.tipSlot = nil
                    ns.tip:AddLine(" ")
                    ns.tip:AddLine(L.WORN_BY:format(Pct(it.s), ns.TopN()), 0.26, 0.99, 0.01)
                    if ownTrinket then
                        -- Trageanteil deines Schmuckstücks: steht unten bei den Alternativen
                        if own then ns.tip:AddLine(GREY .. L.OWN_POPULAR .. "|r", 1, 1, 1, true) end
                    elseif own == "same" then
                        ns.tip:AddLine(GREY .. L.OWN_SAME .. "|r", 1, 1, 1, true)
                    elseif own == "better" then
                        ns.tip:AddLine((ownRes.setBreak and (ORANGE .. L.SET_BREAK) or (GREEN .. L.OWN_BETTER)) .. "|r", 1, 1, 1, true)
                    end
                    if low then
                        ns.tip:AddLine(ORANGE .. L.ITEM_LEVEL_LOW:format(worn.props.ascend or worn.props.track or worn.props.diff or worn.lvl,
                            r.props.ascend or r.props.track or r.props.diff or lvl) .. "|r", 1, 1, 1, true)
                    end
                    if r.craftStats then
                        -- mit der Bewertung für genau diese Werte (die Zeile oben gilt für die Werte des Links)
                        ns.tip:AddLine(L.CRAFT_WITH:format(L[STATNAME[r.craftStats[1]]], L[STATNAME[r.craftStats[2]]])
                            .. (ownRes and ("   " .. ns.ShortRating(ownRes)) or ""), 1, 0.82, 0.2, true)
                    end
                    -- Alternativen: die übrigen Meta-Items dieses Platzes
                    if rest[1] then
                        ns.tip:AddLine(L.ALTERNATIVES, 1, 1, 1)
                        for _, o in ipairs(rest) do
                            local olink = MetaLink(o)
                            local emb = ItemProps(olink or ("item:" .. o.id)).emb
                            local txt = (emb and plan and plan.nEmb >= 2 and group ~= "TRINKET")
                                and (GREY .. (C_Item.GetItemInfo(o.id) or "…") .. " (" .. L.EMB_SHORT .. ")|r")
                                or ItemText(o.id)
                            if equipped[o.id] then txt = txt .. " " .. GREY .. "(" .. L.EQUIPPED .. ")|r" end
                            ns.tip:AddDoubleLine("  " .. txt, Pct(o.s))
                            local osrc = SourceText(o.id, olink, IsCrafted(o, ItemProps(olink or ("item:" .. o.id))))
                            if osrc then ns.tip:AddLine("      " .. osrc, 0.6, 0.6, 0.6) end
                        end
                    end
                    -- Verzierungen der Top-Spieler an diesem Platz (Name aus dem Spiel = Deutsch)
                    if emb and emb[1] and r.props.emb then -- nur, wenn die Liste hier ein verziertes Item hat
                        ns.tip:AddLine(" ")
                        ns.tip:AddLine(L.EMBELLISH, 1, 1, 1)
                        for _, e in ipairs(emb) do
                            local name = (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(e.id)) or ("#" .. e.id)
                            ns.tip:AddDoubleLine("  " .. name, Pct(e.s))
                        end
                    end
                    if ench then
                        local name = EnchantName(ench, it.id)
                        ns.tip:AddLine(" ")
                        ns.tip:AddDoubleLine(L.META_ENCHANT .. " " .. name, Pct(ench.s), 1, 1, 1)
                        local text, ok = EnchantText(rowSlots[n], it.id, enchBad)
                        if text then ns.tip:AddLine((ok and GREEN or ORANGE) .. text .. "|r") end
                    end
                    -- Herkunft des Items unten im Tooltip
                    local src = SourceText(it.id, link, IsCrafted(it, r.props))
                    if src then
                        ns.tip:AddLine(" ")
                        ns.tip:AddDoubleLine(L.SRC_LABEL, src, 1, 1, 1, 1, 0.82, 0.2)
                    end
                    ns.tip:Show()
                    -- Vergleich mit dem getragenen Item nur, solange Shift gedrückt ist
                    if link and IsModifiedClick("COMPAREITEMS") then
                        -- groß das Item, mit dem auch die Bewertung vergleicht, darunter kurz der andere Platz
                        local keep = {}
                        for k = 1, count do if chosen[k] then keep[chosen[k].it.id] = true end end
                        local slot = ns.CompareSlot(link, slots, keep)
                        ns.ShowCompare(link, slot, ns.OtherSlot(link, slots, slot, keep))
                    else
                        ns.HideCompare()
                    end
                end
                f:Show()
            end
        end
    end
    for k = i + 1, #gearRows do gearRows[k]:Hide() end

    -- Edelsteine
    local gems = data.gems or {}
    for _, ic in ipairs(panel.gems.icons) do ic:Hide() end
    local x = panel.gems.label:GetStringWidth() + 8
    for n, gem in ipairs(gems) do
        local b = panel.gems.icons[n]
        if not b then
            b = CreateFrame("Button", nil, panel.gems)
            b:SetSize(18, 18)
            b.tex = b:CreateTexture(nil, "ARTWORK")
            b.tex:SetAllPoints()
            b.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            b.txt = b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
            b.txt:SetPoint("LEFT", b, "RIGHT", 3, 0)
            b:SetScript("OnLeave", ns.HideTip)
            panel.gems.icons[n] = b
        end
        b:ClearAllPoints()
        b:SetPoint("LEFT", panel.gems, "LEFT", x, 0)
        b.tex:SetTexture(C_Item.GetItemIconByID(gem.id))
        b.txt:SetText(Pct(gem.s))
        b:SetScript("OnEnter", function(self)
            ns.tip:SetOwner(self, "ANCHOR_RIGHT")
            ns.tip:SetItemByID(gem.id)
            ns.tip:AddLine(L.WORN_BY:format(Pct(gem.s), ns.TopN()), 0.26, 0.99, 0.01)
            ns.tip:Show()
        end)
        b:Show()
        x = x + 18 + 3 + b.txt:GetStringWidth() + 10
    end
    local y = -i * 19 - 26
    panel.gems:ClearAllPoints()
    panel.gems:SetPoint("TOPLEFT", 8, y)
    panel.gems:SetShown(#gems > 0)
    if #gems > 0 then y = y - 22 end

    local h = -y + 4
    panel.gear:SetHeight(h)
    return 30 + h
end

-- Aktualisieren -------------------------------------------------------------------------------------
function ns.UpdateStatPanel()
    if not panel then return end
    if toggle then toggle.icon:SetDesaturated(not ns.db.panel) end
    if not (ns.db and ns.db.panel and PaperDollFrame and PaperDollFrame:IsVisible()) then
        panel:Hide()
        return
    end
    panel:Show()
    local mode, tab = ns:GetMode(), ns.db.panelTab or "stats"
    panel.mplus:SetActive(mode == "mplus")
    panel.raid:SetActive(mode == "raid")
    panel.tabStats:SetActive(tab == "stats")
    panel.tabGear:SetActive(tab == "gear")

    local data = ModeData()
    local hasGear = data and data.gear and next(data.gear)
    local show = data and (tab == "stats" or hasGear)
    panel.empty:SetShown(not show)
    panel.stats:SetShown(show and tab == "stats")
    panel.gear:SetShown(show and tab == "gear")
    if not show then
        panel:SetHeight(64)
        return
    end
    panel:SetHeight(tab == "stats" and UpdateStats(data) or UpdateGear(data))
end

ns:On("ADDON_LOADED", function(name)
    if name ~= "MetaCompass" or not CharacterFrame then return end
    Build()
    BuildToggle()
    PaperDollFrame:HookScript("OnShow", ns.UpdateStatPanel)
    PaperDollFrame:HookScript("OnHide", ns.UpdateStatPanel)
    panel:Hide()
end)
ns:On("SCORES_CHANGED", function() ns.UpdateStatPanel() end)
ns:On("CONFIG_CHANGED", function() ns.UpdateStatPanel() end)

-- Fehlersuche: /mco tier - zeigt für jedes getragene Item, was das Addon aus dem Tooltip liest
function ns.DebugTier()
    local function show(s) return s and ("[" .. s:gsub("|", "||") .. "]") or "-" end
    print("|cff33ff99MetaCompass|r tier (" .. GetLocale() .. ")")
    for slot = 1, 17 do
        local link = GetInventoryItemLink("player", slot)
        if link then
            local p = ItemProps(link)
            print(("  %d %s  diff=%s track=%s ascend=%s"):format(slot, link, show(p.diff), show(p.track), show(p.ascend)))
            local d = ns.lastMeta and ns.lastMeta[slot]
            if d then
                print(("     Top: %s  diff=%s track=%s ascend=%s"):format(d.link or "?", show(d.p.diff), show(d.p.track), show(d.p.ascend)))
            end
        end
    end
end
