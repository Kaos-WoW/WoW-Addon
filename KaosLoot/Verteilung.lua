--[[----------------------------------------------------------------------
    Verteilung.lua  —  Wie die Wertung zustande kommt

    Zwei Verfahren, die Leitung waehlt eines (geteilte Einstellung):

      Punkte mit Zuschlaegen   (bisher)
          Wertung = Main-Items + Zuschlaege fuer verpasste Abende + Anhebungen.
      Items pro Abend          (neu, 1.1.0)
          Wertung = Items pro besuchtem Abend der letzten N Raid-IDs (Standard 8, gleitend,
          ohne Reset zur neuen Phase). Weder bestraft Fehlen noch Anwesenheit. Neue Spieler
          und Rueckkehrer starten am Gildenschnitt (Glaettung: k Pseudo-Abende).
              Wertung = (Items im Fenster + Korrektur + Schnitt * k) / (besuchte Abende + k)
          Besuchte Abende kommen aus den Abschluessen (Status „imRaid“), der heutige Abend zaehlt mit,
          wenn der Spieler jetzt im Raid ist.

    In beiden gilt die Regel „Heute schon ein Item“ (aus | leicht | streng, Standard streng):
    Wer an diesem Abend schon ein Main-Item bekommen hat, steht hinter allen, die noch keins haben.

    Die Korrektur der Leitung (Plus oder Minus mit Pflichtkommentar) liegt in Anwesenheit.lua; sie wird
    wie eine Anhebung als Satz des Datenbuchs verteilt (Kennung `k_…`).

    Achtung: Die Rechnung selbst steht in Kern.Bilanz; hier werden nur die Einstellungen gelesen und die Zahlen
    zusammengesucht (`Verteilung.AbendDaten`, aufgerufen aus Anwesenheit.ZuschlaegeDaten).
------------------------------------------------------------------------]]

local ADDON, ns = ...
local L = ns.L

local Verteilung = {}
ns.Verteilung = Verteilung

local Kern = ns.Kern

local TAG = 86400
Verteilung.STANDARD = { verfahren = "zuschlag", fenster = 8, glaettung = 4, regel = "streng" }
Verteilung.HEUTE_VON = 12 * 3600      -- „heute“ = die letzten 12 Stunden

local function einst() return ns.Erfassung.Einstellungen() end

-- =====================================================================
--  Einstellungen (geteilt, siehe Konfig.lua)
-- =====================================================================

function Verteilung.Verfahren()
    return (einst().verfahren == "abend") and "abend" or "zuschlag"
end

function Verteilung.Fenster()
    local n = tonumber(einst().fensterIds)
    if not n then return Verteilung.STANDARD.fenster end
    return math.max(2, math.min(52, math.floor(n)))
end

function Verteilung.Glaettung()
    local n = tonumber(einst().glaettung)
    if not n then return Verteilung.STANDARD.glaettung end
    return math.max(0, math.min(20, math.floor(n)))
end

function Verteilung.Regel()
    local r = einst().heuteRegel
    if r == "aus" or r == "leicht" or r == "streng" then return r end
    return Verteilung.STANDARD.regel
end

function Verteilung.VerfahrenSetzen(v)
    if v ~= "abend" and v ~= "zuschlag" then return false end
    einst().verfahren = v
    return true
end

function Verteilung.FensterSetzen(n)
    n = tonumber(n)
    if not n or n < 2 or n > 52 then return false end
    einst().fensterIds = math.floor(n)
    return true
end

function Verteilung.GlaettungSetzen(n)
    n = tonumber(n)
    if not n or n < 0 or n > 20 then return false end
    einst().glaettung = math.floor(n)
    return true
end

function Verteilung.RegelSetzen(r)
    if r ~= "aus" and r ~= "leicht" and r ~= "streng" then return false end
    einst().heuteRegel = r
    return true
end

-- ---------------------------------------------------------------------
--  Rezepte und Berufsvorlagen ausnehmen (Nutzerwunsch 03.12.2026)
-- ---------------------------------------------------------------------
-- Geteilte Einstellung: Ist sie an, zählen Rezepte weder in der Wertung noch bei den erhaltenen Items
-- noch im Abendschnitt; in der Historie bleiben sie stehen. Ob ein Gegenstand ein Rezept ist, liefert
-- GetItemInfoInstant (Gegenstandsklasse 9) aus den Daten des Clients, sofort und auf jedem Client gleich.
local REZEPT_KLASSE = (rawget(_G, "Enum") and Enum.ItemClass and Enum.ItemClass.Recipe) or 9
local rezeptCache = {}

local function istRezept(id)
    id = tonumber(id)
    if not id then return false end
    local r = rezeptCache[id]
    if r ~= nil then return r end
    local CI = rawget(_G, "C_Item")
    local f = (CI and CI.GetItemInfoInstant) or rawget(_G, "GetItemInfoInstant")
    if type(f) ~= "function" then return false end
    local ok, _, _, _, _, _, klasse = pcall(f, id)
    if not ok or klasse == nil then return false end          -- unbekannt: nicht merken, später noch einmal
    r = (klasse == REZEPT_KLASSE)
    rezeptCache[id] = r
    return r
end
Verteilung.IstRezept = istRezept

function Verteilung.RezepteAus()
    return einst().rezepteAus and true or false
end

function Verteilung.RezepteAusSetzen(v)
    einst().rezepteAus = v and true or false
    return true
end

-- ---------------------------------------------------------------------
--  Blaue Items ohne Wertung (Nutzerwunsch 18.12.2026)
-- ---------------------------------------------------------------------
-- Geteilte Einstellung, an, solange sie keiner ausschaltet: Was unter Episch ist (blaue Items aus dem Raid, z. B.
-- „Jungfernreif“), zählt weder in der Wertung noch bei Main oder OS; im Verlauf steht es als „ohne Wertung“.
-- Wirkt auch rückwirkend. Die Qualität kommt aus dem gespeicherten Link (auf jedem Client gleich), sonst vom Client.
local FARBE_QUALITAET = { ["9d9d9d"] = 0, ["ffffff"] = 1, ["1eff00"] = 2, ["0070dd"] = 3, ["a335ee"] = 4, ["ff8000"] = 5 }
local qualitaetCache = {}

local function qualitaet(id, e)
    local link = e and e.itemLink
    if type(link) == "string" then
        local q = tonumber(link:match("|cnIQ(%d+):"))
        if q then return q end
        local hex = link:match("|c%x%x(%x%x%x%x%x%x)|Hitem:")
        if hex and FARBE_QUALITAET[hex:lower()] then return FARBE_QUALITAET[hex:lower()] end
    end
    id = tonumber(id)
    if not id then return nil end
    if qualitaetCache[id] then return qualitaetCache[id] end
    local CI = rawget(_G, "C_Item")
    local q
    if CI and CI.GetItemQualityByID then
        local ok, v = pcall(CI.GetItemQualityByID, id)
        if ok and type(v) == "number" then q = v end
    end
    if not q then
        local f = (CI and CI.GetItemInfo) or rawget(_G, "GetItemInfo")
        if type(f) == "function" then
            local ok, _, _, v = pcall(f, id)
            if ok and type(v) == "number" then q = v end
        end
    end
    if q then
        qualitaetCache[id] = q
    elseif CI and CI.RequestLoadItemDataByID then
        pcall(CI.RequestLoadItemDataByID, id)                 -- unbekannt: zählt erst einmal, bis der Client es kennt
    end
    return q
end
Verteilung.Qualitaet = qualitaet

function Verteilung.BlaueOhne()
    return einst().blaueOhne ~= false
end

function Verteilung.BlaueOhneSetzen(v)
    einst().blaueOhne = v and true or false
    return true
end

--- Geht dieser Gegenstand (Link oder Nummer) wegen seiner Qualität ohne Wertung raus?
function Verteilung.IstBlauOhne(link)
    if not Verteilung.BlaueOhne() then return false end
    local id = tonumber(tostring(link or ""):match("item:(%d+)")) or tonumber(link)
    local q = qualitaet(id, type(link) == "string" and { itemLink = link } or nil)
    return (q ~= nil and q < 4) and true or false
end

Kern.Ausgenommen = function(id, e)
    if Verteilung.RezepteAus() and istRezept(id) then return true end
    if Verteilung.BlaueOhne() then
        local q = qualitaet(id, e)
        if q and q < 4 then return true end
    end
    return false
end

--- Der Name eines Verfahrens, wie die Gilde ihn sagt.
function Verteilung.Name(v)
    if v == "abend" then return L["Items pro Abend"] end
    return L["Punkte mit Zuschlägen"]
end

--- Ist „Items pro Abend“ gerade das Verfahren?
function Verteilung.ProAbend()
    return Verteilung.Verfahren() == "abend"
end

-- =====================================================================
--  Die Zahlen fuer „Items pro Abend“
-- =====================================================================

--- Beginn des Zeitfensters: die letzten N Raid-IDs, die laufende eingeschlossen.
--  @return Zeitstempel (Mitternacht des ersten ID-Tages) und das Datum als Text
function Verteilung.FensterVon(jetzt)
    jetzt = jetzt or time()
    local n = Verteilung.Fenster()
    local tag = date("%Y-%m-%d", jetzt - (n - 1) * 7 * TAG)
    local start = (ns.Gruppen and ns.Gruppen.IdStart) and ns.Gruppen.IdStart(tag) or tag
    local y, m, d = tostring(start):match("^(%d+)-(%d+)-(%d+)$")
    if not y then return 0, tostring(start) end
    return time({ year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 0 }), start
end

local function istWochenbuchung(ab)
    return (ab.woche or tostring(ab.id or ""):match("_wb%d+$") ~= nil) and true or false
end

--- Tage im Zeitfenster mit Main-Items, zu denen hier kein abgeschlossener Abend liegt (Nutzerfund 15.12.2026:
--  die Items eines Abends waren per Abgleich da, der Abend selbst nicht; dann zählen die Items, der Abend nicht,
--  und die Wertung stimmt nicht). Der laufende Abend zählt nicht als offen.
--  @return Liste der Tage ("JJJJ-MM-TT"), älteste zuerst
function Verteilung.OffeneAbende(jetzt)
    jetzt = jetzt or time()
    local von, vonDatum = Verteilung.FensterVon(jetzt)
    local A = ns.Anwesenheit.Daten()
    local da = {}
    for _, ab in pairs(A.abende or {}) do
        if ab.abgeschlossen and not istWochenbuchung(ab) and ab.datum then da[tostring(ab.datum)] = true end
    end
    local akt = A.aktiverAbend
    if akt and not akt.abgeschlossen and akt.datum then da[tostring(akt.datum)] = true end
    local offen, liste = {}, {}
    local H = (ns.Erfassung and ns.Erfassung.Historie and ns.Erfassung.Historie()) or {}
    for _, e in pairs(H) do
        local ts = tonumber(e.timestamp) or 0
        if Kern.Zaehlt(e) and not e.OS and ts >= von then
            -- Ein Raid über Mitternacht gehört zum Vortag
            local tag, vortag = date("%Y-%m-%d", ts), date("%Y-%m-%d", ts - 6 * 3600)
            if not da[tag] and not da[vortag] and tostring(vortag) >= tostring(vonDatum) and not offen[vortag] then
                offen[vortag] = true
                liste[#liste + 1] = vortag
            end
        end
    end
    table.sort(liste)
    return liste
end

--- Sammelt fuer Kern.Bilanz: besuchte Abende je Spieler, Korrekturen im Fenster, den Gildenschnitt und wer jetzt da ist.
function Verteilung.AbendDaten(jetzt)
    jetzt = jetzt or time()
    local von, vonDatum = Verteilung.FensterVon(jetzt)
    local A = ns.Anwesenheit.Daten()

    -- Je Spieler höchstens ein Abend pro Tag (Nutzerfund 17.12.2026: Derselbe Raid stand zweimal da, einmal vom
    -- Aufzeichner und einmal von einem Mitspieler mit anderer Gruppe; so hatte die Gilde 4 Abende statt 3).
    local abende, summeAbende, tage = {}, 0, {}
    for _, ab in pairs(A.abende or {}) do
        local datum = tostring(ab.datum or "")
        if ab.abgeschlossen and ab.abschluss and not istWochenbuchung(ab) and datum >= vonDatum then
            for k, p in pairs(ab.abschluss.spieler or {}) do
                if p.status == "imRaid" then
                    tage[k] = tage[k] or {}
                    if not tage[k][datum] then
                        tage[k][datum] = true
                        abende[k] = (abende[k] or 0) + 1
                        summeAbende = summeAbende + 1
                    end
                end
            end
        end
    end

    local korrektur = {}
    for id, h in pairs(A.anhebungsliste or {}) do
        if Kern.IstKorrektur(id) and (tonumber(h.zeit) or 0) >= von then
            local k = h.schluessel or Kern.Schluessel(h.name)
            if k then korrektur[k] = (korrektur[k] or 0) + (tonumber(h.wert) or 0) end
        end
    end

    -- Gildenschnitt: Main-Items im Fenster je besuchtem Abend.
    local items = 0
    local H = (ns.Erfassung and ns.Erfassung.Historie and ns.Erfassung.Historie()) or {}
    for _, e in pairs(H) do
        if Kern.Zaehlt(e) and not e.OS and (tonumber(e.timestamp) or 0) >= von then items = items + 1 end
    end
    -- Noch kein abgeschlossener Abend im Fenster: kein Schnitt, also 0 (Nutzerwunsch 11.12.2026: wer kein
    -- Main-Item hat, steht auf 0; vorher wurde ein halbes Item angenommen).
    local p0 = 0
    if summeAbende > 0 then p0 = items / summeAbende end

    -- Der laufende Abend zählt für alle in der Gruppe schon mit. Nur mit Gruppe und offenem Abend: Allein lieferte
    -- Rolle.Namen den eigenen Namen, man bekam einen Abend zu viel (Nutzerfund 15.12.2026: 1 Item / 2 Abende = 0,50).
    -- Nach dem Abschluss steht der Abend schon in `abende`, er darf nicht doppelt zählen.
    local heute = {}
    local akt = A.aktiverAbend
    local laeuft = (IsInGroup and IsInGroup()) and akt and not akt.abgeschlossen
    if laeuft and ns.Rolle and ns.Rolle.Namen then
        local datum = tostring(akt.datum or "")
        for _, n in ipairs(ns.Rolle.Namen()) do
            local k = Kern.Schluessel(n)
            if k and not (tage[k] and tage[k][datum]) then heute[k] = true end
        end
    end

    return { von = von, k = Verteilung.Glaettung(), p0 = p0, abende = abende, korrektur = korrektur, heute = heute }
end

return ns
