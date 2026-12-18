--[[----------------------------------------------------------------------
    Erfassung.lua  —  Vergaben selbst aufzeichnen

    Das Addon braucht kein anderes Addon mehr: Es liest die Beutemeldungen
    aus dem Chat und fuehrt eine eigene Historie.

    Haupt- und Zweitbedarf kommen aus dem Wurfbereich. Eine
    Beutemeldung allein sagt nur, wer etwas bekommen hat — nicht wofuer.
    Die Gilde wuerfelt `/rnd 100` fuer Haupt- und `/rnd 50` fuer
    Zweitbedarf, und `RANDOM_ROLL_RESULT` traegt den Bereich mit:

        %s rolls %d (%d-%d)

    Also merken wir uns die Wuerfe kurz und schlagen beim Beutefund nach.

    Achtung: Die Muster kommen aus Blizzards eigenen Textvorlagen, nie aus
    hartkodiertem Deutsch oder Englisch. Sonst laeuft es in genau einer
    Sprachfassung.

    Gespeichert wird in dieser Form: `awardedTo`, `itemID`, `timestamp`,
    `OS` (dazu Kennung, Wurf, Herkunft, Kennzeichen).
------------------------------------------------------------------------]]

local ADDON, ns = ...
local L = ns.L

local Erfassung = {}
ns.Erfassung = Erfassung

local Kern = ns.Kern

local PRAEFIX = "|cff1B6B57KaosLoot|r: "

-- Wie lange ein Wurf einer spaeteren Beutemeldung zugeordnet wird.
local WURFGEDAECHTNIS = 600   -- Sekunden

-- =====================================================================
--  Speicher und Einstellungen
-- =====================================================================

local function db()
    FairshareDB = FairshareDB or {}
    local d = FairshareDB
    d.vergaben = d.vergaben or {}
    -- Kennungen von Doppelgaengern, die verworfen wurden (siehe
    -- Kern.Zusammenfuehren). Sie zaehlen in der Pruefsumme mit.
    d.alias = d.alias or {}
    -- auto = Pluendermeister, sonst Leiter | immer | nie  (Rolle.lua)
    if d.schreiben == nil then d.schreiben = "auto" end
    -- Abweichende Historien in der Gruppe: der Leiter (Plündermeister) gleicht
    -- von selbst ab. Aus = nur ein Hinweis mit Knopf.
    if d.autoAbgleich == nil then d.autoAbgleich = true end
    -- 1.1.4 (Nutzerwunsch 08.12.2026, Teilen vereinfacht): Übernehmen, Leitungs-Abgleich und automatischer Abgleich
    -- haben keinen Schalter mehr und sind immer an. Einmal zurücksetzen, sonst bliebe ein früher abgeschalteter
    -- Schalter ohne Weg zurück aus.
    if not d.teilenEinfach then
        d.teilenEinfach = true
        d.konfigAnnehmen, d.leitungSync, d.autoAbgleich = nil, nil, true
    end
    if d.erfassen         == nil then d.erfassen = true end
    -- Der Pluendermeister steckt die Beute oft selbst ein und verteilt sie
    -- spaeter per Handel. Was er dabei aufnimmt, ist noch keine Vergabe.
    if d.pmEingesteckt    == nil then d.pmEingesteckt = true end
    -- Jede eingetragene Vergabe im Raid-/Gruppenchat ansagen (nur der Aufzeichner)
    if d.ansagen          == nil then d.ansagen = true end
    if d.nurGewuerfelt    == nil then d.nurGewuerfelt = false end

    -- Achtung: SavedVariables sind eine Versionsgrenze. Frueher gab es nur den
    -- Schalter `nurRaid`; wer ihn gesetzt hat, soll seine Wahl behalten.
    if d.ort == nil then
        if d.nurRaid == false then d.ort = "ueberall" else d.ort = "raid" end
        d.nurRaid = nil
    end
    -- Standard ist SELTEN, nicht Episch. Auf Stufe 60 ist unklar, ob in
    -- den Raids ueberhaupt episch faellt — in Zul'Gurub etwa ist das meiste
    -- blau. Und die Asymmetrie ist eindeutig: ein verpasster Drop ist
    -- unwiederbringlich, eine Zeile zu viel nur laestig.
    if d.mindestQualitaet == nil then d.mindestQualitaet = 3 end
    return d
end

Erfassung.Einstellungen = db

-- =====================================================================
--  Wuerfelbereiche (einstellbar)
-- =====================================================================

--- Die eingestellten Bereiche (Kopie).
--  @return { haupt = { min, max }, zweit = { min, max } }
function Erfassung.Bereiche()
    local b = db().bereiche
    local h = (type(b) == "table" and type(b.haupt) == "table") and b.haupt or { 1, 100 }
    local z = (type(b) == "table" and type(b.zweit) == "table") and b.zweit or { 1, 99 }
    return { haupt = { h[1], h[2] }, zweit = { z[1], z[2] } }
end

--- Bringt die gespeicherten Bereiche in Kern. Ohne Einstellung (oder bei
--  unbrauchbaren Werten) gilt 1-100 und 1-99.
function Erfassung.BereicheAnwenden()
    local b = Erfassung.Bereiche()
    if not Kern.BereicheSetzen(b.haupt[1], b.haupt[2], b.zweit[1], b.zweit[2]) then
        Kern.BereicheSetzen(1, 100, 1, 99)
    end
end

--- Stellt beide Bereiche ein und speichert sie.
--  @return true, oder false und ein Text fuer den Spieler
function Erfassung.BereicheSetzen(h1, h2, z1, z2)
    local ok, code = Kern.BereicheSetzen(h1, h2, z1, z2)
    if not ok then
        if code == "zahl" then return false, L["Bitte ganze Zahlen eingeben."] end
        if code == "gleich" then return false, L["Haupt- und Zweitbedarf dürfen nicht denselben Bereich haben."] end
        return false, L["Erlaubt sind ganze Zahlen von 1 bis 10000; die obere muss größer sein als die untere."]
    end
    local B = Kern.BEREICHE
    db().bereiche = { haupt = { B.haupt[1], B.haupt[2] }, zweit = { B.zweit[1], B.zweit[2] } }
    return true
end

--- Einen der beiden Bereiche aendern.
--  @param art  "haupt" | "zweit"
function Erfassung.BereichSetzen(art, min, max)
    local b = Erfassung.Bereiche()
    if art == "haupt" then
        return Erfassung.BereicheSetzen(min, max, b.zweit[1], b.zweit[2])
    end
    return Erfassung.BereicheSetzen(b.haupt[1], b.haupt[2], min, max)
end

--- Die eigene Historie.
function Erfassung.Historie()
    return db().vergaben
end

-- =====================================================================
--  Muster aus den Textvorlagen
-- =====================================================================

local Muster = { beute = {}, wurf = nil, wuerfe = {} }

--- Baut die Suchmuster aus den GlobalStrings.
--  Achtung: Jede Vorlage einzeln pruefen: Fehlt eine, faellt nur sie aus.
function Erfassung.MusterBauen()
    Muster.beute = {}

    -- { Vorlagenname, hat einen Empfaengernamen, hat eine Anzahl }
    local Vorlagen = {
        { "LOOT_ITEM",               true,  false },
        { "LOOT_ITEM_MULTIPLE",      true,  true  },
        { "LOOT_ITEM_SELF",          false, false },
        { "LOOT_ITEM_SELF_MULTIPLE", false, true  },
    }

    for _, V in ipairs(Vorlagen) do
        local vorlage = rawget(_G, V[1])
        if type(vorlage) == "string" then
            local muster = Kern.Muster(vorlage)
            if muster then
                Muster.beute[#Muster.beute + 1] =
                    { muster = muster, mitName = V[2], mitAnzahl = V[3], quelle = V[1] }
            end
        end
    end

    -- Die laengeren Vorlagen zuerst: „…x5." wuerde sonst von der
    -- kuerzeren Fassung mitgefressen und die Anzahl ginge verloren.
    table.sort(Muster.beute, function(a, b) return #a.muster > #b.muster end)

    local wurfVorlage = rawget(_G, "RANDOM_ROLL_RESULT")
    Muster.wurf = type(wurfVorlage) == "string" and Kern.Muster(wurfVorlage) or nil

    -- Blizzards Wuerfelfenster (Bedarf / Gier) meldet im Chat:
    --     „Need Roll - 87 for [Item] by Name"   (der Wurf)
    --     „Name has selected Need for: [Item]"  (die Wahl, sofort)
    --     „Name passed on: [Item]"              (Verzicht)
    -- Bedarf = Hauptbedarf, Gier = Zweitbedarf (wie in Blizzbeute.lua).
    -- Je Eintrag: { Vorlagenname, Art, Aktion, Argumentnummern }
    -- Achtung: Uebersetzte Vorlagen duerfen die Reihenfolge umstellen — darum die
    -- Zuordnung ueber Kern.MusterGeordnet.
    local W3 = { wert = 1, item = 2, name = 3 }
    local WurfVorlagen = {
        { "LOOT_ROLL_ROLLED_NEED",            "haupt", "wurf", W3 },
        { "LOOT_ROLL_ROLLED_NEED_ROLE_BONUS", "haupt", "wurf", W3 },
        { "LOOT_ROLL_ROLLED_GREED",           "zweit", "wurf", W3 },
        { "LOOT_ROLL_ROLLED_TRANSMOG",        "zweit", "wurf", W3 },
        { "LOOT_ROLL_NEED",        "haupt", "wahl", { name = 1, item = 2 } },
        { "LOOT_ROLL_NEED_SELF",   "haupt", "wahl", { item = 1, ich = true } },
        { "LOOT_ROLL_GREED",       "zweit", "wahl", { name = 1, item = 2 } },
        { "LOOT_ROLL_GREED_SELF",  "zweit", "wahl", { item = 1, ich = true } },
        { "LOOT_ROLL_TRANSMOG",      "zweit", "wahl", { name = 1, item = 2 } },
        { "LOOT_ROLL_TRANSMOG_SELF", "zweit", "wahl", { item = 1, ich = true } },
        { "LOOT_ROLL_PASSED",      nil, "pass", { name = 1, item = 2 } },
        { "LOOT_ROLL_PASSED_SELF", nil, "pass", { item = 1, ich = true } },
        -- Die Runde ist entschieden
        { "LOOT_ROLL_WON",         nil, "ende", { name = 1, item = 2 } },
        { "LOOT_ROLL_YOU_WON",     nil, "ende", { item = 1 } },
        { "LOOT_ROLL_ALL_PASSED",  nil, "ende", { item = 1 } },
    }

    Muster.wuerfe = {}
    for _, V in ipairs(WurfVorlagen) do
        local vorlage = rawget(_G, V[1])
        if type(vorlage) == "string" then
            local muster, nummern = Kern.MusterGeordnet(vorlage)
            if muster then
                Muster.wuerfe[#Muster.wuerfe + 1] =
                    { muster = muster, nummern = nummern, art = V[2], aktion = V[3], arg = V[4], quelle = V[1] }
            end
        end
    end
    -- Die laengere zuerst: „Need Roll - %d for %s by %s" darf die Fassung
    -- „… + Role Bonus" nicht mit einem falschen Namen verschlucken.
    table.sort(Muster.wuerfe, function(a, b) return #a.muster > #b.muster end)

    return #Muster.beute, Muster.wurf ~= nil
end

function Erfassung.Muster()
    return Muster
end

-- =====================================================================
--  Wuerfe merken
-- =====================================================================

local Wuerfe = {}   -- Schluessel -> { art, zeit, wert }: der letzte Wurf je Spieler

-- Je Gegenstand eine Wurfrunde. Blizzards Fenster wuerfelt oft mehrere
-- Gegenstaende zugleich; in EINER Liste gemischt waeren sie unlesbar.
-- Gegenstandsnummer -> { link, zeit, Spieler = { Schluessel -> { name, art, wert } } }
-- (Nummer "" = Wuerfe ohne bekannten Gegenstand, z. B. ein getipptes /rnd.)
local Runden = {}

local function gegenstandsKey(link)
    if type(link) ~= "string" or link == "" then return "" end
    return link:match("item:(%d+)") or link
end

local function runde(link, anlegen)
    local key = gegenstandsKey(link)
    local r = Runden[key]
    if not r and anlegen then
        r = { link = (key ~= "") and link or nil, zeit = time(), Spieler = {} }
        Runden[key] = r
    end
    return r
end

--- Der Eintrag eines Spielers in einer Runde. Dieselbe Person kann mit und ohne Nachnamen gemeldet
--  werden („Timo" / „Timo Weber"), darum zaehlt auch ein gleicher Spieler nach Kern.GleicherSpieler.
--  @return Schluessel, Eintrag  oder nil
local function spielerIn(r, name)
    local k = Kern.Schluessel(name)
    if not k then return nil end
    if r.Spieler[k] then return k, r.Spieler[k] end
    for k2, X in pairs(r.Spieler) do
        if Kern.GleicherSpieler(X.name, name) then return k2, X end
    end
    return k, nil
end

--- Fenster auffrischen, bei Bedarf (neue Runde) von selbst oeffnen.
local function fensterAnstossen(oeffnen)
    if not ns.Fenster then return end
    if oeffnen and ns.Fenster.AutoOeffnen() and not (ns.Kompakt and ns.Kompakt.Sichtbar()) then
        ns.Fenster.Zeigen(false)
    else
        ns.Fenster.Aktualisieren()
    end
end

--- Merkt sich einen Bedarfswurf oder eine Bedarfsmeldung.
--  @param art   bereits bekannte Bedarfsart; sonst aus dem Bereich
--  @param wert  nil = Spieler hat „Bedarf" gewaehlt, der Wurf steht noch aus
--  @param link  der Gegenstand, falls bekannt (trennt gleichzeitige Wuerfe)
function Erfassung.WurfMerken(name, wert, min, max, art, link)
    art = art or Kern.Bedarfsart(min, max)
    if not art then return false end

    if not Kern.Schluessel(name) then return false end

    -- Beginnt hier eine neue Wurfrunde? Dann darf sich das Fenster oeffnen.
    local ersterDerRunde = Erfassung.AktuelleWuerfe() == nil

    -- 0 und nil heissen „noch nicht gewuerfelt" und ueberschreiben nie einen
    -- bekannten Wert.
    local zahl = tonumber(wert)
    if zahl and zahl <= 0 then zahl = nil end

    local r = runde(link, true)
    local k, S = spielerIn(r, name)

    -- Wer gepasst hat, hat sich entschieden: ein späterer Wurf ändert das nicht.
    if S and S.art == "pass" and art ~= "pass" then return false, L["passt"] end

    -- Der ERSTE Wurf gilt. Wer fuenfmal wuerfelt, bekommt den ersten Wurf
    -- gewertet — sonst wuerfe man so lange, bis es passt (Nutzerhinweis
    -- 14.10.2026). Ein Spieler, der nur gewaehlt hat, darf noch wuerfeln.
    -- Achtung: Ohne bekannten Gegenstand (getipptes /rnd) weiss das Addon nicht,
    -- wann eine neue Runde beginnt; dort zaehlt ein Wurf nach 60 s als neu.
    if S and S.wert > 0 then
        local neueRunde = (r.link == nil) and S.zeit and (time() - S.zeit) > 60
        if not neueRunde then return false, L["schon gewürfelt"] end
    end

    r.zeit = time()
    -- Bei einer zweiten Namensform bleibt die erste: Fenster und Rangliste leiten den Schluessel aus dem Namen ab.
    r.Spieler[k] = { name = S and S.name or name, art = art, wert = zahl or 0, zeit = time() }

    local alt = Wuerfe[k]
    Wuerfe[k] = { art = art, zeit = time(), wert = zahl or (alt and alt.wert) or 0, name = name }

    -- Achtung: Es gibt kein Ereignis „Wurf beginnt". Der erste Bedarfswurf
    -- einer Runde ist der beste Ersatz dafuer.
    fensterAnstossen(ersterDerRunde)

    return true, art
end

--- Blizzards Wuerfelfenster geht fuer einen Gegenstand auf (START_LOOT_ROLL).
--  Das Fenster zeigt ab jetzt „Wurf laeuft", auch bevor jemand gewaehlt hat.
--  @param oeffnen  false: die Runde anlegen, die Uebersicht aber nicht aufspringen
--                  lassen (Wurf.lua: nur der Leiter braucht sie)
function Erfassung.WurfBeginnt(link, oeffnen)
    -- Ein neuer Wurf ist eine NEUE Runde. Blieb die alte (gleicher Gegenstand,
    -- etwa zweimal dasselbe Stueck oder ein Wurf nach einer Ruecknahme) stehen,
    -- galten die alten Wuerfe weiter: Spieler, die schon gewuerfelt hatten,
    -- waren gesperrt, und der Leiter sah veraltete Zahlen.
    if gegenstandsKey(link) ~= "" then Runden[gegenstandsKey(link)] = nil end
    local r = runde(link, true)
    r.zeit = time()
    fensterAnstossen(oeffnen ~= false)
end

--- Der Wurf eines Spielers in der Runde dieses Gegenstands.
--  @return Wert, Art  oder nil
--- Ein kurzer Fingerabdruck der Würfe zu einem Gegenstand (Anzahl, Summe, Passen): ändert er sich, ist
--  ein Wurf dazugekommen. Fürs Kompaktfenster, das sonst jeden Takt neu rechnen müsste.
function Erfassung.WurfSignatur(link)
    local r = runde(link, false)
    if not r then return "-" end
    local n, summe, pass = 0, 0, 0
    for _, X in pairs(r.Spieler) do
        n = n + 1
        summe = summe + (tonumber(X.wert) or 0)
        if X.art == "pass" then pass = pass + 1 end
    end
    return n .. ":" .. summe .. ":" .. pass
end

function Erfassung.WurfVon(name, link)
    local r = runde(link, false)
    if not r then return nil end
    local k = Kern.Schluessel(name)
    local P = k and r.Spieler[k]
    if P then return P.wert, P.art end
    for _, X in pairs(r.Spieler) do
        if Kern.GleicherSpieler(X.name, name) then return X.wert, X.art end
    end
    return nil
end

--- Ein Spieler hat im Würfelfenster „Passen" gewählt (Meldung `P` der Gruppe). Er zählt als entschieden,
--  steht aber nie in der Rangliste. Wer schon gewürfelt hat, bleibt dabei.
--  @return true, wenn eingetragen
function Erfassung.WurfPasst(name, link)
    local r = Kern.Schluessel(name) and runde(link, false)
    if not r then return false end
    local k, S = spielerIn(r, name)
    if S and (S.wert or 0) > 0 then return false end
    r.Spieler[k] = { name = S and S.name or name, art = "pass", wert = 0, zeit = time() }
    r.zeit = time()
    fensterAnstossen(false)
    return true
end

--- Ein Spieler verzichtet („passt") auf den Gegenstand.
function Erfassung.WurfZurueckziehen(name, link)
    local r = Kern.Schluessel(name) and runde(link, false)
    if not r then return end
    local k, S = spielerIn(r, name)
    if S then
        r.Spieler[k] = nil
        fensterAnstossen(false)
    end
end

--- Der Gegenstand ist vergeben: seine Runde ist vorbei.
function Erfassung.RundeBeenden(link)
    local key = gegenstandsKey(link)
    if key ~= "" and Runden[key] then
        Runden[key] = nil
        fensterAnstossen(false)
    end
end

--- Wofuer hat dieser Spieler zuletzt gewuerfelt?
--  @return "haupt" | "zweit" | nil
function Erfassung.BedarfVon(name)
    local k = Kern.Schluessel(name)
    local W = k and Wuerfe[k]
    if not W then return nil end
    if (time() - W.zeit) > WURFGEDAECHTNIS then return nil end
    return W.art
end

--- Die Wuerfe der letzten Minuten, in der Form, die das Fenster erwartet.
--
--  Die Wurf-Ansicht kommt allein aus dem Chat. Was dabei fehlt,
--  ist der Gegenstand: Man weiss nicht, WOFUER gewuerfelt wird. Aus dem
--  Chat allein laesst sich das nicht ablesen — die Reihenfolge und die
--  Hervorhebung stimmen trotzdem, und darum geht es.
--
--  Gezeigt wird die Runde mit der juengsten Bewegung (bei mehreren
--  Gegenstaenden gleichzeitig also der, an dem gerade etwas passiert).
--
--  @param fenster  Sekunden; was aelter ist, gilt als vorbei
--  @return { Wuerfe = { Schluessel -> Wert }, Arten = { Schluessel -> "haupt"|"zweit" },
--            namen = { ... }, link = Gegenstand oder nil } oder nil
--  @param link  optional: die Runde GENAU dieses Gegenstands (Vergleich ueber die Nummer, nicht den Text);
--                ohne Angabe die mit der juengsten Bewegung. Wichtig fuers Ergebnisfenster: Eine andere,
--                juengere Runde darf die Wuerfe des gerade verrollten Stuecks nicht verdraengen.
function Erfassung.AktuelleWuerfe(fenster, link)
    fenster = fenster or 120
    local jetzt = time()

    -- Die Runde des laufenden Wurfs und die gerade verlangte laeuft nicht ab: Bei langer Wurfzeit
    -- (bis 300 s) wuerde sonst nach 2 Minuten Stille der erste Wurf vergessen, und ein zweiter zaehlte.
    local behalten = {}
    local function schuetzen(l)
        local key = gegenstandsKey(l)
        if key ~= "" then behalten[key] = true end
    end
    schuetzen(link)
    if ns.Wurf and ns.Wurf.AktuellerLink then schuetzen(ns.Wurf.AktuellerLink()) end

    local beste
    for key, r in pairs(Runden) do
        if (jetzt - r.zeit) > fenster and not behalten[key] then
            Runden[key] = nil
        elseif not beste or r.zeit > beste.zeit then
            beste = r
        end
    end
    local gewollt = link and gegenstandsKey(link) ~= "" and Runden[gegenstandsKey(link)]
    if gewollt then beste = gewollt end
    if not beste then return nil end

    local Werte, Arten, namen = {}, {}, {}
    for k, S in pairs(beste.Spieler) do
        Werte[k] = S.wert
        Arten[k] = S.art
        namen[#namen + 1] = S.name
    end
    return { Wuerfe = Werte, Arten = Arten, namen = namen, link = beste.link }
end

function Erfassung.OffeneWuerfe()
    local n = 0
    for _, W in pairs(Wuerfe) do
        if (time() - W.zeit) <= WURFGEDAECHTNIS then n = n + 1 end
    end
    return n
end

--- Wurf abgebrochen: die Runde dieses Gegenstands verschwindet, ihre Wuerfe
--  zaehlen nirgends (falscher Gegenstand verrollt).
function Erfassung.RundeVerwerfen(link)
    local key = gegenstandsKey(link)
    if key ~= "" and Runden[key] then
        Runden[key] = nil
        fensterAnstossen(false)
    end
end

-- =====================================================================
--  Beute bewerten
-- =====================================================================

--- Soll dieser Gegenstand in die Historie?
--  @param name  Empfaenger, fuer die Pruefung auf einen Bedarfswurf
--  @return true, oder false und der Grund
function Erfassung.Zaehlenswert(link, name)
    local d = db()

    -- Strengste Einstellung: nur, was auch ausgewuerfelt wurde. Damit
    -- faellt jeder Trash-Aufsammler heraus, unabhaengig von der Qualitaet.
    -- Achtung: Aus gutem Grund nicht Standard: Teilt die Leitung ohne Wurf zu,
    -- ginge die Vergabe verloren.
    if d.nurGewuerfelt and name and not Erfassung.BedarfVon(name) then
        return false, L["kein Bedarfswurf"]
    end

    -- Wo darf aufgezeichnet werden?
    --   raid     nur Schlachtzugsinstanzen (Echtbetrieb)
    --   instanz  auch Fuenfergruppen — zum Erproben des Ablaufs
    --   ueberall keine Einschraenkung; dann landen auch Weltdrops darin
    if d.ort ~= "ueberall" then
        local _, typ = IsInInstance()
        if d.ort == "raid" and typ ~= "raid" then
            return false, L["kein Schlachtzug"]
        elseif d.ort == "instanz" and typ ~= "raid" and typ ~= "party" then
            return false, L["keine Instanz"]
        end
    end

    local CI = rawget(_G, "C_Item")
    local voll = (CI and CI.GetItemInfo) or rawget(_G, "GetItemInfo")
    if not voll then return true end   -- ohne Auskunft lieber erfassen

    local ok, _, _, qualitaet = pcall(voll, link)
    if not ok or not qualitaet then
        -- Achtung: Kennt der Client den Gegenstand noch nicht, wird erfasst.
        -- Eine verlorene Vergabe waere schlimmer als eine Zeile zu viel.
        return true
    end

    if qualitaet < d.mindestQualitaet then
        return false, L["Qualität zu niedrig"]
    end
    return true
end

-- =====================================================================
--  Eintragen
-- =====================================================================

--- Kennung einer Vergabe.
--  Achtung: Bewusst aus Serverzeit, Spieler und Gegenstand gebildet: Zwei
--  Raidleiter sehen dieselbe Beutemeldung und errechnen dieselbe
--  Kennung. Damit doppelt sich beim spaeteren Abgleich nichts.
function Erfassung.Kennung(name, gegenstand, zeit)
    return string.format("%s:%s:%d",
        Kern.Schluessel(name) or "?", tostring(gegenstand or "?"), zeit or 0)
end

--- Liegt dieselbe Vergabe schon vor?
--
--  Achtung: Zwei Wege schreiben in dieselbe Historie: Blizzards Beute-Historie
--  (genau, mit Bedarfsart) und die Chat-Mitschrift (deckt auch
--  Meisterpluenderer ab). Fuer dasselbe Stueck kaemen sonst zwei Zeilen
--  mit verschiedenen Schluesseln heraus.
--
--  Achtung: Der Preis: Gewinnt jemand zweimal denselben Gegenstand innerhalb
--  des Fensters, faellt der zweite weg. Das ist selten — systematisches
--  Doppelzaehlen waere schlimmer.
function Erfassung.SchonErfasst(name, id, zeit, fenster)
    if not id then return false end
    fenster = fenster or 5
    local k = Kern.Schluessel(name)
    if not k then return false end

    for eid, e in pairs(Erfassung.Historie()) do
        if e.itemID == id and Kern.Schluessel(e.awardedTo or "") == k
           and math.abs((e.timestamp or 0) - zeit) <= fenster then
            return true, eid, e
        end
    end
    return false
end

--- Eine Zeile im Raid- oder Gruppenchat: „[Gegenstand] wurde an X vergeben!"
--  Nur der Aufzeichner (hier laeuft nur sein Eintragen), und nur dort, wo
--  sonst niemand etwas sagt: bei Vergaben ueber das Wuerfelfenster und bei
--  Zuteilung durch den Pluendermeister. Blizzards Gruppenwuerfe
--  melden selbst.
--  @param warnung  true: als Raidwarnung (/rw), wenn man im Raid Leiter oder Assistent ist
local function gruppenChat(text, warnung)
    local kanal = (IsInRaid and IsInRaid()) and "RAID" or ((IsInGroup and IsInGroup()) and "PARTY" or nil)
    if warnung and kanal == "RAID" and (
        (UnitIsGroupLeader and UnitIsGroupLeader("player")) or (UnitIsGroupAssistant and UnitIsGroupAssistant("player"))) then
        kanal = "RAID_WARNING"
    end
    local senden = (C_ChatInfo and C_ChatInfo.SendChatMessage) or rawget(_G, "SendChatMessage")
    if not kanal or type(senden) ~= "function" then return end
    pcall(senden, text, kanal)
end

function Erfassung.Ansagen(name, link, art, herkunft, kennzeichen)
    if db().ansagen == false then return end

    local erlaubt = (herkunft == "wurf")
    if herkunft == "chat" and ns.Rolle then
        local _, methode = ns.Rolle.Kandidaten()
        erlaubt = (methode == "master")
    end
    if not erlaubt then return end

    -- Eine Vergabe, die vom Ergebnis abweicht, wird im Chat gekennzeichnet
    -- (Regelwerk § 6): bei Main „abweichend vom Ergebnis", bei OS neutral „nach Absprache".
    local vorlage
    if kennzeichen == "A" then
        vorlage = L["%s wurde an %s vergeben! (abweichend vom Ergebnis)"]
    elseif kennzeichen == "S" then
        vorlage = L["%s wurde an %s vergeben! (OS nach Absprache)"]
    elseif art == "zweit" then
        vorlage = L["%s wurde an %s vergeben! (OS)"]
    else
        vorlage = L["%s wurde an %s vergeben!"]
    end
    local text = string.format(vorlage, link, Kern.Anzeigename(name))
    if ns.Verteilung and ns.Verteilung.IstBlauOhne and ns.Verteilung.IstBlauOhne(link) then
        text = string.format(L["%s wurde an %s vergeben!"], link, Kern.Anzeigename(name)) .. " " .. L["(ohne Wertung)"]
    end
    gruppenChat(text, true)
end

--- Die offenen Rueckgaben (Item zurueckgegeben, noch nicht neu vergeben), aelteste zuerst.
--  @return Liste aus { id, e }
function Erfassung.OffeneRueckgaben()
    local liste = {}
    for id, e in pairs(Erfassung.Historie()) do
        if e.rueckgabe and not e.zurueck then liste[#liste + 1] = { id = id, e = e } end
    end
    table.sort(liste, function(a, b) return (a.e.rueckgabe or 0) < (b.e.rueckgabe or 0) end)
    return liste
end

--- Von Hand abschliessen: Das Item wurde anderweitig weitergegeben (zum Beispiel ausserhalb des
--  Addons), der Punkt des ersten Empfaengers wird abgezogen. Nur wer zuruecknehmen darf.
--  @return true, Eintrag; oder false und ein Grund
function Erfassung.RueckgabeAbschliessen(id)
    local e = Erfassung.Historie()[id]
    if not e then return false, L["Eintrag nicht gefunden."] end
    if not e.rueckgabe then return false, L["Dieses Item ist nicht als zurückgegeben vermerkt."] end
    if e.zurueck then return false, L["Schon zurückgenommen."] end
    if not Erfassung.DarfZuruecknehmen() then
        return false, L["Nur Leiter, Assistenten und der Plündermeister dürfen eine Vergabe zurücknehmen."]
    end
    e.zurueck = true
    e.ersetztDurch = "von Hand"
    if ns.Abgleich then
        ns.Abgleich.Verteilen(id)
        ns.Abgleich.HalloSpaeter(2)
    end
    return true, e
end

--- Rückgabe (Regelwerk § 1): Ein zurückgegebenes Item zählt weiter, bis es neu
--  vergeben ist. Dann wird der Punkt des ersten Empfängers abgezogen (`zurueck`),
--  und der neue Empfänger bekommt ihn. Wird es nie neu vergeben (verloren), behält
--  der erste Empfänger den Punkt.
--  @param itemID        Gegenstandsnummer der neuen Vergabe
--  @param neueKennung   Kennung der neuen Vergabe (wird nicht selbst aufgelöst)
--  @return Kennung des aufgelösten Eintrags, oder nil
function Erfassung.RueckgabeAufloesen(itemID, neueKennung)
    if not itemID then return nil end
    local V = Erfassung.Historie()
    local beste, besteZeit
    for id, e in pairs(V) do
        if id ~= neueKennung and e.rueckgabe and not e.zurueck and e.itemID == itemID then
            -- Die aelteste Rueckgabe zuerst (zuerst zurueckgegeben, zuerst ersetzt)
            if not besteZeit or e.rueckgabe < besteZeit then beste, besteZeit = id, e.rueckgabe end
        end
    end
    if not beste then return nil end
    V[beste].zurueck = true
    V[beste].ersetztDurch = neueKennung or "entzaubert"
    if ns.Abgleich then
        ns.Abgleich.Verteilen(beste)
        ns.Abgleich.HalloSpaeter(2)
    end
    return beste
end

--- Ein Wurf beginnt (Wurf.lua): eine Zeile in den Gruppen- oder Raidchat, damit auch
--  Spieler OHNE KaosLoot sehen, dass verwürfelt wird, worauf und wie lange
--  (Nutzerwunsch 15.10.2026). Nur der Starter ruft das auf.
function Erfassung.WurfAnsage(link, sekunden, ohneWertung)
    if db().ansagen == false then return end
    local B = Erfassung.Bereiche()
    -- Als Raidwarnung (Nutzerwunsch 15.10.2026): fällt auf, wie /rw. Das geht nur als
    -- Leiter oder Assistent im Raid; sonst Raid- bzw. Gruppenchat.
    local text = string.format(L["%s wird verwürfelt! Haupt: /roll %d-%d, OS: /roll %d-%d. Zeit: %d Sekunden"],
        link, B.haupt[1], B.haupt[2], B.zweit[1], B.zweit[2], sekunden)
    if ohneWertung then text = text .. " " .. L["(ohne Wertung)"] end
    gruppenChat(text, true)
end

-- =====================================================================
--  Ohne Wertung (Questgegenstände u. ä., Nutzerwunsch 10.12.2026)
-- =====================================================================
--  Der Starter merkt sich beim Wurfstart, dass dieser Gegenstand ohne Wertung geht. Jede Vergabe
--  davon in den nächsten Stunden landet im Verlauf als „ohne Wertung“ und zählt nirgends.
--  Achtung: awardedTo ist Kern.ENTZAUBERT (ältere Fassungen zählen es so nicht), der Empfänger steht
--  in der Kennung („ow:Name:Item:Zeit“, siehe Kern.NichtGewertet).

local OHNE_FRIST = 3 * 3600

local function nummer(x)
    if type(x) == "number" then return x end
    return tonumber(tostring(x or ""):match("item:(%d+)"))
end

--- Merkt (an = true) oder löscht, dass dieser Gegenstand ohne Wertung vergeben wird.
function Erfassung.OhneWertungSetzen(link, an)
    local id = nummer(link)
    if not id then return end
    local d = db()
    d.ohneWertung = d.ohneWertung or {}
    d.ohneWertung[id] = an and time() or nil
end

--- Geht dieser Gegenstand (Link oder Nummer) gerade ohne Wertung raus?
function Erfassung.OhneWertung(link)
    local id = nummer(link)
    local t = id and db().ohneWertung and db().ohneWertung[id]
    if not t then return false end
    if (time() - t) > OHNE_FRIST then
        db().ohneWertung[id] = nil
        return false
    end
    return true
end

-- Tier-Marken (Nutzerwunsch 17.12.2026): Sie werden gegen ein Set-Teil eingetauscht und zählen wie ein normales
-- Item. Sie sind nicht anlegbar und können als Questgegenstand geführt sein; ohne diese Ausnahme gingen sie
-- „ohne Wertung“ raus oder galten nach einer Entzauber-Vergabe als Material.
-- Tier 1 (Forever, „Corrupted … of the Warden/Sentinel/Harbinger“): Kopf, Schultern, Brust, Hände, Beine, Füße.
local TIER_MARKEN = {}
for id = 279024, 279042 do TIER_MARKEN[id] = true end
TIER_MARKEN[279027] = nil      -- liegt im Bereich, ist aber keine Marke

--- Eine Tier-Marke? Bekannte Nummern, sonst ein epischer Gegenstand der Klasse Verschiedenes/Plunder (15/0):
--  So sehen Tier-Marken aus; anderes Episches dieser Art gibt es im Raid nicht.
function Erfassung.IstTierMarke(link)
    local id = nummer(link)
    if id and TIER_MARKEN[id] then return true end
    local f = rawget(_G, "GetItemInfoInstant")
    if type(f) ~= "function" or not link then return false end
    local ok, _, _, _, _, _, klasse, unter = pcall(f, link)
    if not (ok and klasse == 15 and unter == 0) then return false end
    local q = tonumber(tostring(link):match("|cnIQ(%d+):"))
    if not q then
        local CI = rawget(_G, "C_Item")
        local g = (CI and CI.GetItemInfo) or rawget(_G, "GetItemInfo")
        if type(g) == "function" then
            local ok2, _, _, q2 = pcall(g, link)
            if ok2 and type(q2) == "number" then q = q2 end
        end
    end
    return (q ~= nil and q >= 4) and true or false
end

--- Questgegenstand (Gegenstandsklasse 12)? Ohne Auskunft des Clients: nein. Tier-Marken nie.
function Erfassung.IstQuestGegenstand(link)
    if Erfassung.IstTierMarke(link) then return false end
    local f = rawget(_G, "GetItemInfoInstant")
    if type(f) ~= "function" then return false end
    local ok, _, _, _, _, _, klasse = pcall(f, link)
    return (ok and klasse == 12) and true or false
end

local function ohneWertungEintragen(name, link, id, jetzt)
    local V = Erfassung.Historie()
    local kennung = string.format("ow:%s:%d:%d", tostring(name), id, jetzt)
    if #kennung > 70 then kennung = string.format("ow:%s:%d:%d", Kern.Schluessel(name) or "?", id, jetzt) end
    local basis, i = kennung, 2
    while V[kennung] or (db().alias and db().alias[kennung]) do
        kennung = basis .. "#" .. i
        i = i + 1
    end
    V[kennung] = {
        awardedTo = Kern.ENTZAUBERT,
        itemID    = id,
        itemLink  = link,
        timestamp = jetzt,
        selbstErfasst = true,
        herkunft  = "ohneWertung",
        gruppe    = ns.Gruppen and ns.Gruppen.AktivName() or nil,
    }
    if ns.Abgleich then ns.Abgleich.Verteilen(kennung) end
    Erfassung.RueckgabeAufloesen(id, kennung)
    Erfassung.RundeBeenden(link)
    if ns.Wurf and ns.Wurf.Vergeben then ns.Wurf.Vergeben(link) end
    if db().ansagen ~= false then
        gruppenChat(string.format(L["%s wurde an %s vergeben!"], link, Kern.Anzeigename(name)) .. " " .. L["(ohne Wertung)"], true)
    end
    return true, nil, kennung
end

--- Ein Gegenstand geht zum Entzaubern an einen Verzauberer (Wurf.lua). Das ist
--  KEINE Vergabe im Sinn der Historie und zaehlt dem Verzauberer nicht.
--  Nur ein Hinweis für den, der vergibt, nicht im Gruppenchat (Nutzerwunsch 11.12.2026).
function Erfassung.EntzauberAnsagen(name, link)
    print(PRAEFIX .. string.format(L["%s wurde zum Entzaubern an %s vergeben!"], link, Kern.Anzeigename(name)))
end

-- Wer gerade etwas zum Entzaubern bekommen hat: Was er danach (15 Minuten) an nicht anlegbarer Beute
-- erhält, ist das Material daraus und keine Vergabe (Nutzerwunsch 10.12.2026).
local Material = {}   -- Schlüssel -> Zeit
local MATERIAL_FRIST = 900

--- Ein Gegenstand ging zum Entzaubern raus (Wurf.lua): ansagen, im Verlauf als „entzaubert“ führen
--  (zählt nicht, Kern.Zaehlt), und das Material daraus nicht erfassen.
--  Achtung: awardedTo ist Kern.ENTZAUBERT, damit auch ältere Fassungen den Eintrag nicht zählen; der
--  Verzauberer steht in der Kennung („de:Name:Item:Zeit“), die der Abgleich unverändert mitschickt.
function Erfassung.Entzaubert(name, link)
    Erfassung.EntzauberAnsagen(name, link)
    local k = Kern.Schluessel(name)
    if k then Material[k] = time() end

    local id = tonumber(tostring(link):match("item:(%d+)"))
    if not id or not name then return nil end
    if ns.Rolle and not ns.Rolle.IchSchreibe() then return nil end
    local jetzt = (GetServerTime and GetServerTime()) or time()
    local V = Erfassung.Historie()
    local kennung = string.format("de:%s:%d:%d", tostring(name), id, jetzt)
    if #kennung > 70 then kennung = string.format("de:%s:%d:%d", k or "?", id, jetzt) end
    local basis, i = kennung, 2
    while V[kennung] or (db().alias and db().alias[kennung]) do
        kennung = basis .. "#" .. i
        i = i + 1
    end
    V[kennung] = {
        awardedTo = Kern.ENTZAUBERT,
        itemID    = id,
        itemLink  = link,
        timestamp = jetzt,
        selbstErfasst = true,
        herkunft  = "entzaubern",
        gruppe    = ns.Gruppen and ns.Gruppen.AktivName() or nil,
    }
    if ns.Abgleich then ns.Abgleich.Verteilen(kennung) end
    return kennung
end

--- Ist diese Beute das Material aus einer Entzauberung? Wer kürzlich etwas zum Entzaubern bekam und
--  einen nicht anlegbaren Gegenstand erhält, oder ein Verzauberungs-Reagenz (Klasse 7, Unterklasse 12).
function Erfassung.EntzauberMaterial(wer, was)
    if Erfassung.IstTierMarke(was) then return false end
    local f = rawget(_G, "GetItemInfoInstant")
    local ok, ort, klasse, unter = false, nil, nil, nil
    if type(f) == "function" then
        local o, _, _, _, slot, _, c, u = pcall(f, was)
        if o then ok, ort, klasse, unter = true, slot, c, u end
    end
    if ok and klasse == 7 and unter == 12 then return true end
    local k = Kern.Schluessel(wer)
    local t = k and Material[k]
    if not t then return false end
    if (time() - t) > MATERIAL_FRIST then
        Material[k] = nil
        return false
    end
    return not (ok and type(ort) == "string" and ort ~= "")
end

-- Gegenstaende, die gerade zum Entzaubern uebergeben werden: Die Beutemeldung
-- „X erhaelt …" darf sie nicht als Vergabe an X eintragen.
local Entzauberungen = {}   -- { { id, name, zeit } }

function Erfassung.EntzauberMerken(name, link)
    local id = tonumber(tostring(link):match("item:(%d+)"))
    if id then Entzauberungen[#Entzauberungen + 1] = { id = id, name = name, zeit = time() } end
end

--- War das eine Uebergabe zum Entzaubern? (Wird dabei verbraucht.)
function Erfassung.EntzauberungPruefen(name, link)
    local id = tonumber(tostring(link):match("item:(%d+)"))
    local jetzt = time()
    for i = #Entzauberungen, 1, -1 do
        local e = Entzauberungen[i]
        if (jetzt - e.zeit) > 300 then
            table.remove(Entzauberungen, i)
        elseif id and e.id == id and Kern.GleicherSpieler(e.name, name) then
            table.remove(Entzauberungen, i)
            return true
        end
    end
    return false
end

-- Kennzeichen und Anhebung einer Zuteilung aus dem Beutefenster: Dort traegt erst die
-- Beutemeldung „X erhaelt …" ein, nicht Wurf.lua. Bis dahin merken wir uns, was zur Zuteilung gehoert.
local Zusaetze = {}   -- { { id, name, zeit, kennzeichen, anhebung, wertung } }

function Erfassung.ZusatzMerken(name, link, zusatz)
    local id = tonumber(tostring(link):match("item:(%d+)"))
    if not id or type(zusatz) ~= "table" then return end
    Zusaetze[#Zusaetze + 1] = {
        id = id, name = name, zeit = time(),
        kennzeichen = zusatz.kennzeichen, anhebung = zusatz.anhebung, wertung = zusatz.wertung,
        art = zusatz.art, wurf = zusatz.wurf,
    }
end

--- Wurde dieses Stück gerade über KaosLoot zugeteilt? (ohne zu verbrauchen)
function Erfassung.ZusatzSehen(name, id)
    local jetzt = time()
    for i = #Zusaetze, 1, -1 do
        local z = Zusaetze[i]
        if (jetzt - z.zeit) <= 600 and id and z.id == id and Kern.GleicherSpieler(z.name, name) then return z end
    end
    return nil
end

--- Das gemerkte Zusatzwissen zu dieser Vergabe (wird dabei verbraucht).
function Erfassung.ZusatzHolen(name, id)
    local jetzt = time()
    for i = #Zusaetze, 1, -1 do
        local z = Zusaetze[i]
        if (jetzt - z.zeit) > 600 then
            table.remove(Zusaetze, i)
        elseif id and z.id == id and Kern.GleicherSpieler(z.name, name) then
            table.remove(Zusaetze, i)
            return z
        end
    end
    return nil
end

--- Traegt eine Vergabe ein.
--  @param art      "haupt" | "zweit" | nil (dann aus dem gemerkten Wurf)
--  @param kennung  eigener Schluessel; sonst aus Spieler, Stueck und Zeit
--  @param extra    optional { wurf = Zahl }
--  @return true wenn neu, die Art; oder false und ein Grund
--
--  Nur der gewaehlte Schreiber (Rolle.lua) traegt ein. Alle anderen
--  bekommen die Eintraege ueber den Abgleich.
function Erfassung.Eintragen(name, link, zeit, art, kennung, extra)
    if not name or not link then return false, L["unvollständig"] end

    -- Nachtragen von Hand (/kl nachtragen): Die Leitung darf das auch ohne Gruppe und ohne Aufzeichner zu sein
    -- (Nutzerwunsch 17.12.2026: verpasste Tier-Marken nachtragen); verteilt wird über die Gilde.
    local nachtrag = extra and extra.nachtrag and ns.Konfig and ns.Konfig.Darf
        and ns.Konfig.Darf((GetUnitName and GetUnitName("player", true)) or UnitName("player"))
    if ns.Rolle and not nachtrag then
        local darf, grund = ns.Rolle.IchSchreibe()
        if not darf then return false, grund end
    end

    local id = tonumber(tostring(link):match("item:(%d+)"))
    local jetzt = zeit or (GetServerTime and GetServerTime()) or time()
    -- Ohne Wertung: im Wurf so gewählt, oder ein Questgegenstand (Klasse 12; Nutzerwunsch 11.12.2026:
    -- „Unbefleckte Eulenstatuette“ ist kein Raidloot, darf im Verlauf stehen, zählt aber nicht)
    if id and (Erfassung.OhneWertung(id) or Erfassung.IstQuestGegenstand(link)) then
        return ohneWertungEintragen(name, link, id, jetzt)
    end
    kennung = kennung or Erfassung.Kennung(name, id or link, jetzt)

    local V = Erfassung.Historie()
    local istWurf = extra and (extra.herkunft == "wurf")
    local istBlizz = (kennung and kennung:find("^blizz:")) or (extra and extra.herkunft == "blizzard")

    if istWurf then
        -- Explizite Vergabe aus Wurf.lua / Handelsfenster:
        -- Kollisionen bei identischer Sekunde durch Suffix auflösen (#2, #3, ...).
        -- Wird niemals durch SchonErfasst unterdrückt, da gewollte Vergabe durch den Plündermeister.
        if V[kennung] or (db().alias and db().alias[kennung]) then
            local basis = kennung
            local idx = 2
            while V[basis .. "#" .. idx] or (db().alias and db().alias[basis .. "#" .. idx]) do
                idx = idx + 1
            end
            kennung = basis .. "#" .. idx
        end
    elseif istBlizz then
        -- Blizzard (lootListKey) hat je Drop einen eindeutigen Schlüssel.
        if V[kennung] or (db().alias and db().alias[kennung]) then
            return false, L["schon vorhanden"]
        end
    else
        -- Chat-Beutemeldung:
        -- Echo-Prüfung: Wurde derselbe Gegenstand vor wenigen Sekunden (<= 5s) bereits
        -- strukturiert über Wurf oder Blizzard erfasst?
        local schon, _, e = Erfassung.SchonErfasst(name, id, jetzt, 5)
        if schon and e and (e.herkunft == "wurf" or e.herkunft == "blizzard") and not e.chatEcho then
            e.chatEcho = true
            return false, L["schon vorhanden"]
        end

        -- Wenn echte Chat-Vergabe und Kennung existiert bereits in dieser Sekunde:
        if V[kennung] or (db().alias and db().alias[kennung]) then
            local basis = kennung
            local idx = 2
            while V[basis .. "#" .. idx] or (db().alias and db().alias[basis .. "#" .. idx]) do
                idx = idx + 1
            end
            kennung = basis .. "#" .. idx
        end
    end

    art = art or Erfassung.BedarfVon(name)

    -- Kennzeichen und Anhebung aus Wurf.lua (direkt) oder von der Zuteilung im Beutefenster (gemerkt)
    local zusatz = extra or {}
    if not (zusatz.kennzeichen or zusatz.anhebung) then
        zusatz = Erfassung.ZusatzHolen(name, id) or zusatz
    end

    V[kennung] = {
        awardedTo = name,
        itemID    = id,
        itemLink  = link,
        timestamp = jetzt,
        -- Ohne erkannte Bedarfsart gilt Hauptbedarf. Das ist die Annahme,
        -- die zulasten des Empfaengers geht — und damit die sichere.
        OS        = (art == "zweit") or nil,
        selbstErfasst = true,
        herkunft  = (extra and extra.herkunft)
                    or (kennung:find("^blizz:") and "blizzard" or "chat"),
        gruppe    = ns.Gruppen and ns.Gruppen.AktivName() or nil,
        wurf      = (extra and extra.wurf) or zusatz.wurf or nil,
        -- „A" = abweichend vom Ergebnis, „S" = OS nach Absprache (Regelwerk § 5/§ 6)
        kennzeichen = (zusatz.kennzeichen == "A" or zusatz.kennzeichen == "S") and zusatz.kennzeichen or nil,
    }

    -- Wurde der Gewinner fuer diesen Wurf angehoben (§ 3), wird die Anhebung jetzt als
    -- einzelner Satz festgeschrieben und an die Gruppe verteilt (Datenbuch).
    if zusatz.anhebung and zusatz.anhebung > 0 and ns.Anwesenheit and ns.Anwesenheit.AnhebungBuchen then
        ns.Anwesenheit.AnhebungBuchen(name, zusatz.anhebung,
            string.format(L["Anhebung um +%.1f auf %.1f (§ 3)"], zusatz.anhebung, zusatz.wertung or 0))
    end

    if ns.Abgleich then ns.Abgleich.Verteilen(kennung) end

    -- War dieses Item zurueckgegeben, wandert der Punkt jetzt zum neuen Empfaenger.
    Erfassung.RueckgabeAufloesen(id, kennung)

    -- Vergeben: die Wurfanzeige dieses Gegenstands endet, auch ohne Beutemeldung
    -- (ein Handel liefert keine).
    Erfassung.RundeBeenden(link)
    if ns.Wurf and ns.Wurf.Vergeben then ns.Wurf.Vergeben(link) end
    Erfassung.Ansagen(name, link, art, V[kennung].herkunft, V[kennung].kennzeichen)
    return true, art, kennung
end

-- =====================================================================
--  Zuruecksetzen
-- =====================================================================

local function zaehle(t)
    local n = 0
    for _ in pairs(t or {}) do n = n + 1 end
    return n
end

--- Leert die Historie DIESES Rechners (Einstellungen und Gruppen bleiben).
--  Vorher wird sie gesichert (eine Sicherung, die naechste ersetzt sie), damit
--  sich ein Versehen zuruecknehmen laesst.
--
--  Achtung: Es loescht nur hier. Haben andere in der Gruppe die Eintraege noch,
--  bringt der naechste Abgleich sie zurueck — das ist Absicht (nur Hinzufuegen).
--  @return Zahl der entfernten Eintraege
function Erfassung.Zuruecksetzen()
    local d = db()
    local n = zaehle(d.vergaben)
    d.sicherung = { zeit = time(), n = n, vergaben = d.vergaben, alias = d.alias }
    d.vergaben, d.alias = {}, {}
    if ns.Abgleich then
        ns.Abgleich.HalloSpaeter(2)
        ns.Abgleich.Pruefen()
    end
    return n
end

-- ---------------------------------------------------------------------
--  Gildenweiter Reset (Wunsch 22.10.2026): Ein lokaler Reset wird vom nächsten Abgleich wieder aufgefüllt. Darum
--  gibt es eine Reset-Marke (`resetZeit`, Zeitpunkt des Resets): Sie reist mit den geteilten Einstellungen
--  (Konfig.lua, Zeile `Z|`, nur von Stufe 1 und 2 angenommen). Wer sie bekommt, leert seine Daten; und alles, was
--  älter ist als die Marke, nimmt der Abgleich nicht mehr an (Abgleich.lua), auch nicht von jemandem, der den
--  Reset noch nicht hat.
-- ---------------------------------------------------------------------

--- Der Zeitpunkt des letzten gildenweiten Resets (0 = es gab keinen).
function Erfassung.ResetZeit()
    return tonumber(db().resetZeit) or 0
end

--- Leert Historie UND Datenbuch (Abschlüsse, Zuschläge, Anhebungen) und setzt die Reset-Marke. Einstellungen,
--  Gruppen, Raidkader und Einteilung bleiben. Vorher wird alles gesichert (in der Datei, nicht im Spiel wiederherstellbar).
local function allesLeeren(zeit)
    local d = db()
    local n = zaehle(d.vergaben)
    d.sicherung = { zeit = time(), n = n, gilde = true, vergaben = d.vergaben, alias = d.alias,
                    abende = d.abende, zuschlaege = d.zuschlaege, anhebungen = d.anhebungen,
                    anhebungsliste = d.anhebungsliste }
    d.vergaben, d.alias = {}, {}
    d.abende, d.zuschlaege, d.anhebungen, d.anhebungsliste = {}, {}, {}, {}
    d.aktiverAbend = nil
    d.resetZeit = zeit
    if ns.Abgleich then
        ns.Abgleich.HalloSpaeter(2)
        ns.Abgleich.Pruefen()
    end
    if ns.Fenster and ns.Fenster.Aktualisieren then ns.Fenster.Aktualisieren() end
    return n
end

--- Den gildenweiten Reset auslösen (nur Stufe 1 und 2): leert hier und schickt die Reset-Marke an alle.
--  @return Zahl der entfernten Einträge, oder nil und ein Grund
function Erfassung.GildenReset()
    -- Im Probe-Modus nie: er würde die ECHTEN Daten löschen (der Probe-Modus lenkt nur das Datenbuch um)
    if ns.Probe and ns.Probe.Aktiv and ns.Probe.Aktiv() then
        return nil, L["Im Probe-Modus nicht möglich: erst den Probe-Modus beenden."]
    end
    if not (ns.Konfig and ns.Konfig.DarfWurzel and ns.Konfig.DarfWurzel()) then
        return nil, L["Nur Gildenmeister und Offiziere (Stufe 1 und 2) dürfen die Daten gildenweit zurücksetzen."]
    end
    local zeit = (GetServerTime and GetServerTime()) or time()
    local n = allesLeeren(zeit)
    local gesendet, grund = ns.Konfig.Senden()
    if not gesendet then
        return n, grund          -- hier geleert; wer die Marke nicht bekommt, behält seine Daten
    end
    return n
end

--- Die Reset-Marke einer geteilten Einstellung ist angekommen und neuer als die eigene: Daten leeren.
function Erfassung.ResetAnwenden(zeit, von)
    if ns.Probe and ns.Probe.Aktiv and ns.Probe.Aktiv() then return false end
    zeit = tonumber(zeit)
    if not zeit or zeit <= Erfassung.ResetZeit() then return false end
    allesLeeren(zeit)
    print("|cff1B6B57KaosLoot|r: " .. string.format(L["Die Gildenleitung (%s) hat die Daten zurückgesetzt: Historie und Wertungen sind gelöscht."],
        tostring(von or "?")))
    return true
end

--- Die Sicherung vor dem letzten lokalen Zuruecksetzen (nicht nach einem gildenweiten Reset).
--  @return { n =, zeit = } oder nil
function Erfassung.SicherungInfo()
    local s = db().sicherung
    if s and s.gilde then return nil end
    return s and { n = s.n or zaehle(s.vergaben), zeit = s.zeit } or nil
end

--- Spielt die Sicherung wieder ein. Nichts, was inzwischen neu dazukam,
--  geht verloren (es wird zusammengefuehrt, nicht ersetzt).
--  @return Zahl der zurueckgeholten Eintraege, oder nil (und ein Grund) wenn es keine gibt
function Erfassung.Wiederherstellen()
    local d = db()
    local s = d.sicherung
    if not s then return nil end
    if s.gilde then return nil, L["Ein gildenweiter Reset lässt sich nicht zurücknehmen."] end
    local n = 0
    for id, e in pairs(s.vergaben or {}) do
        if not d.vergaben[id] then
            d.vergaben[id] = e
            n = n + 1
        end
    end
    for id, ziel in pairs(s.alias or {}) do
        if not d.alias[id] then d.alias[id] = ziel end
    end
    d.sicherung = nil
    if ns.Abgleich then
        ns.Abgleich.HalloSpaeter(2)
        ns.Abgleich.Pruefen()
    end
    return n
end

-- =====================================================================
--  Chat auswerten
-- =====================================================================

local function eigenerName()
    if GetUnitName then
        -- Achtung: In Forever hat ein Charakter einen Nachnamen. UnitName gibt
        -- ihn als ZWEITEN Wert zurueck (nicht den Realm!); GetUnitName
        -- mit showSurname setzt ihn richtig zusammen.
        local n = GetUnitName("player", true)
        if n and n ~= "" then return n end
    end
    return (UnitName("player"))
end

--- Eine Vergabe zuruecknehmen (falsch zugeteilt, jemand gibt sie zurueck).
--  Der Eintrag bleibt liegen, zaehlt aber nicht mehr — Loeschen brachte der
--  Abgleich zurueck. Das Merkmal geht an die Gruppe (live) und wird beim
--  naechsten Abgleich auch bei allen nachgezogen, die nicht dabei waren.
--  Achtung: Es laesst sich nicht wieder aufheben (das macht das Zusammenfuehren
--  eindeutig): Ein Versehen korrigiert man mit einer neuen Vergabe.
function Erfassung.DarfZuruecknehmen()
    if not (IsInGroup and IsInGroup()) then return true end
    return (ns.Rolle and ns.Rolle.Berechtigt(eigenerName())) and true or false
end

--- @return true und der Eintrag, oder false und ein Grund
function Erfassung.Zuruecknehmen(id)
    local e = Erfassung.Historie()[id]
    if not e then return false, L["Eintrag nicht gefunden."] end
    if e.zurueck then return false, L["Schon zurückgenommen."] end
    if e.rueckgabe then return false, L["Schon zurückgegeben – der Punkt wird abgezogen, sobald das Item neu vergeben ist."] end
    if not Erfassung.DarfZuruecknehmen() then
        return false, L["Nur Leiter, Assistenten und der Plündermeister dürfen eine Vergabe zurücknehmen."]
    end
    -- Rückgabe (Regelwerk § 1): Der Punkt bleibt, bis das Item neu vergeben ist
    -- (`Erfassung.RueckgabeAufloesen`). Ist es verloren, behält der Empfänger ihn.
    e.rueckgabe = (GetServerTime and GetServerTime()) or time()
    return true, e
end

--- Steckt der Pluendermeister die Beute selbst ein, ist das keine Vergabe:
--  Er verteilt sie spaeter (Wurf.lua traegt dann den Gewinner ein).
local function eingesteckt(name)
    if db().pmEingesteckt == false then return false end
    if not (ns.Rolle and ns.Rolle.IchBinPluendermeister()) then return false end
    return Kern.GleicherSpieler(name, eigenerName()) and true or false
end

-- Die letzten Beutemeldungen, die nicht eingetragen wurden, mit Grund (`/kl beutetest`).
local abgelehnt = {}

function Erfassung.Abgelehnt()
    return abgelehnt
end

local function ablehnen(wer, was, grund)
    table.insert(abgelehnt, 1, string.format("%s  %s  %s: %s", date("%H:%M:%S"), tostring(wer), tostring(was), tostring(grund)))
    while #abgelehnt > 5 do table.remove(abgelehnt) end
end

--- Eine Beutemeldung „X bekommt Beute: …“ verbuchen.
--  Hat der Plündermeister das Stück über KaosLoot zugeteilt, ist es eine gewollte Vergabe: Ort und
--  Qualität zählen dann nicht (sonst ging z. B. in einer Fünfer-Instanz bei Ort „Schlachtzug“ jede
--  Zuteilung still verloren). Scheitert das Eintragen trotzdem, steht der Grund im Chat.
local function beuteVerbuchen(wer, was)
    if Erfassung.EntzauberungPruefen(wer, was) then return end
    local id = tonumber(tostring(was):match("item:(%d+)"))
    local zugeteilt = Erfassung.ZusatzSehen(wer, id)
    if not zugeteilt then
        if Erfassung.EntzauberMaterial(wer, was) then return ablehnen(wer, was, L["aus dem Entzaubern"]) end
        local ok, grund = Erfassung.Zaehlenswert(was, wer)
        if not ok then return ablehnen(wer, was, grund) end
        if eingesteckt(wer) then return ablehnen(wer, was, L["vom Plündermeister eingesteckt"]) end
    end
    local ok, grund = Erfassung.Eintragen(wer, was, nil, zugeteilt and zugeteilt.art or nil)
    if not ok then
        ablehnen(wer, was, grund)
        if zugeteilt then
            print(PRAEFIX .. "|cffff5555" .. string.format(L["Zuteilung von %s an %s nicht eingetragen: %s"], tostring(was), tostring(wer), tostring(grund)) .. "|r")
        end
    end
end

--- Eine Beutemeldung auswerten.
function Erfassung.Beutemeldung(text)
    if not db().erfassen or type(text) ~= "string" then return end

    for _, M in ipairs(Muster.beute) do
        if M.mitName then
            local wer, was = text:match(M.muster)
            if wer and was then
                beuteVerbuchen(wer, was)
                Erfassung.RundeBeenden(was)   -- vergeben: die Wurfanzeige endet
                return
            end
        else
            local was = text:match(M.muster)
            if was then
                beuteVerbuchen(eigenerName(), was)
                Erfassung.RundeBeenden(was)
                return
            end
        end
    end
end

--- Eine Meldung aus Blizzards Wuerfelfenster auswerten.
--  @return true, wenn es eine solche Meldung war (dann ist es keine Beute)
function Erfassung.Wurfmeldung(text)
    if type(text) ~= "string" then return false end

    for _, M in ipairs(Muster.wuerfe) do
        local A = Kern.Argumente(text, M.muster, M.nummern)
        if A then
            local name = M.arg.ich and eigenerName() or A[M.arg.name]
            local link = A[M.arg.item]
            if M.aktion == "ende" then
                Erfassung.RundeBeenden(link)
            elseif name and name ~= "" then
                if M.aktion == "wurf" then
                    Erfassung.WurfMerken(name, A[M.arg.wert], nil, nil, M.art, link)
                elseif M.aktion == "wahl" then
                    Erfassung.WurfMerken(name, nil, nil, nil, M.art, link)
                else
                    Erfassung.WurfZurueckziehen(name, link)
                end
            end
            return true
        end
    end
    return false
end

--- Eine Systemmeldung auf einen Wurf pruefen.
function Erfassung.Systemmeldung(text)
    if not Muster.wurf or type(text) ~= "string" then return end
    local wer, wert, min, max = text:match(Muster.wurf)
    if wer then
        -- Laeuft ein Wurf aus Wurf.lua, gehoert der Wurf zu dessen Gegenstand.
        local link = ns.Wurf and ns.Wurf.AktuellerLink()
        if not link and ns.Wurf and ns.Wurf.letzterLink then
            -- Der Wurf ist vorbei: Wer darin schon gewuerfelt hat, wuerfelt nicht noch einmal mit.
            local alt = Erfassung.WurfVon(wer, ns.Wurf.letzterLink)
            if alt and alt > 0 then return end
        end
        Erfassung.WurfMerken(wer, wert, min, max, nil, link)
    end
end

-- =====================================================================
--  Ereignisse
-- =====================================================================

local rahmen = CreateFrame("Frame")
rahmen:RegisterEvent("PLAYER_ENTERING_WORLD")
rahmen:RegisterEvent("CHAT_MSG_LOOT")
rahmen:RegisterEvent("CHAT_MSG_SYSTEM")
-- Blizzards Wuerfelfenster geht auf. Achtung: Nicht jede Fassung kennt das Ereignis.
pcall(function() rahmen:RegisterEvent("START_LOOT_ROLL") end)

--- Der Gegenstand einer Wuerfelrunde (nur lesen, alles geprueft).
local function wurfGegenstand(rollID)
    local f = rawget(_G, "GetLootRollItemLink")
    if type(f) ~= "function" then return nil end
    local ok, link = pcall(f, rollID)
    if ok and type(link) == "string" then return link end
    return nil
end

rahmen:SetScript("OnEvent", function(_, ereignis, a1)
    if ereignis == "PLAYER_ENTERING_WORLD" then
        Erfassung.MusterBauen()
        -- Die gespeicherten Daten sind erst jetzt sicher da.
        pcall(Erfassung.BereicheAnwenden)
        return
    end

    -- Ohne Plündermeister als Beutemethode ruht das Addon: weder Aufzeichnung
    -- noch Wurfanzeige noch aufspringendes Fenster (Entscheid 15.10.2026).
    if not (ns.Rolle and ns.Rolle.Aktiv()) then return end

    -- Im Bosskampf kommen Chat-Meldungen als Secret: type() sagt „string“, jedes :match wirft
    -- (Screenshot 10.12.2026, Erfassung.lua:1100). Nicht lesbar, also still übergehen.
    local geheim = rawget(_G, "issecretvalue")
    if type(geheim) == "function" and geheim(a1) then return end

    -- Achtung: Ein Fehler hier darf nicht den Chat mitreissen.
    local ok, fehler = pcall(function()
        if ereignis == "START_LOOT_ROLL" then
            Erfassung.WurfBeginnt(wurfGegenstand(a1))
        elseif ereignis == "CHAT_MSG_LOOT" then
            if not Erfassung.Wurfmeldung(a1) then Erfassung.Beutemeldung(a1) end
        else
            Erfassung.Systemmeldung(a1)
        end
    end)
    if not ok then
        print(PRAEFIX .. "|cffff5555" .. string.format(L["Fehler beim Aufzeichnen: %s"], tostring(fehler)) .. "|r")
    end
end)

-- Beim Laden schon einmal bauen, falls das Ereignis spaeter kommt.
Erfassung.MusterBauen()

return ns
