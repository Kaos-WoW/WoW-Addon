--[[----------------------------------------------------------------------
    Automatik.lua  —  Abend und Woche schließen sich selbst ab (1.1.9)

    Nutzerwunsch 15.12.2026: Die Wertung soll ohne Klicks stimmen. Vorher
    zählten Items sofort, der Abend aber erst nach „Abend abschließen“; fehlte
    der Klick, war die Wertung falsch.

    Abend: Wer den Abend aufgezeichnet hat, schließt ihn von selbst ab, sobald
    der Raid vorbei ist:
      * Gruppe verlassen oder aufgelöst: nach OHNE_GRUPPE Sekunden
      * in der Gruppe, aber außerhalb der Instanz: nach AUSSERHALB Sekunden
      * archiviert (Gruppenwechsel, 14 Stunden): sofort
      * spätestens RUHE Sekunden nach dem letzten Boss
    Im Raid ist, wer eingeteilt ist (wie beim Abschluss von Hand) oder beim
    letzten Boss dabei war. Wer offen ist, bekommt weder Abend noch Zuschlag.
    Kommt danach noch ein Boss oder eine Markierung, öffnet sich derselbe Abend
    wieder (Anwesenheit.AktiverAbend) und schließt sich später erneut.
    Nie angefasst: Abende, die jemand von Hand abgeschlossen oder von Hand
    wieder geöffnet hat, empfangene Abende und Fünfer-Instanzen.

    Leitung (seit 1.1.9): Die Leitung schreibt Bosskämpfe und Anwesenheit mit
    (`mitschrift`). Kommt vom Aufzeichner kein Abschluss, schließt nach
    RUECKFALL ein Leitungsmitglied ab, das dabei war (Ankündigung „C;a_<Tag>“,
    Gleichstand: kleinerer Name). Kommt ein Abschluss an, in dem ich im Raid
    stehe, wird der eigene mitgeschriebene Abend verworfen (Abgedeckt).

    Woche: Nach dem Wechsel der Raid-ID bucht das erste Leitungsmitglied, das
    online ist, die alte Woche (Abgemeldet / Keine Meldung). Nicht, solange in
    der Woche noch ein eigener Abend offen ist, und nie, wenn die Woche schon
    einmal gebucht war (auch wenn sie zurückgenommen wurde).
------------------------------------------------------------------------]]

local ADDON, ns = ...
local L = ns.L
local Kern = ns.Kern

local Automatik = {}
ns.Automatik = Automatik

Automatik.OHNE_GRUPPE = 30
Automatik.AUSSERHALB = 30 * 60      -- Reparieren zwischendurch (Nutzerhinweis 15.12.2026: 2 Minuten waren zu kurz)
Automatik.RUHE = 6 * 3600
Automatik.MAX_ALTER = 14 * 86400
Automatik.WOCHE_NACH_WECHSEL = 6 * 3600
Automatik.TAKT = 15
Automatik.RUECKFALL = 15 * 60       -- Leitung: so lange auf den Abschluss des Aufzeichners warten
Automatik.NACH_LOGIN = 180          -- nach dem Anmelden erst den Abgleich abwarten
-- Nutzerfund 17.12.2026: Die Automatik schloss alte, liegengebliebene Abende anderer ab (1 Boss mit 7 Spielern,
-- vor 1.1.9 aufgezeichnet) und verteilte sie; die Gilde hatte so 5 Abende statt 3. Darum nur echte Raids.
Automatik.MIN_SPIELER = 10

--- Wie viele waren beim letzten Boss dabei?
function Automatik.Spielerzahl(ab)
    local liste = type(ab) == "table" and ab.bossListe
    local b = type(liste) == "table" and liste[#liste]
    local n = 0
    if b and type(b.anwesende) == "table" then
        for _ in pairs(b.anwesende) do n = n + 1 end
    end
    return n
end

local function sv()
    FairshareDB = FairshareDB or {}
    return FairshareDB
end

local function probe()
    return (ns.Probe and ns.Probe.Aktiv and ns.Probe.Aktiv()) and true or false
end

local function ichName()
    if GetUnitName then
        local n = GetUnitName("player", true)
        if n and n ~= "" then return n end
    end
    return (UnitName and UnitName("player")) or "Spieler"
end

local function sag(text)
    print("|cff1B6B57KaosLoot|r: " .. text)
end

local function fensterAktualisieren()
    if ns.Fenster and ns.Fenster.Aktualisieren and ns.Fenster.Sichtbar and ns.Fenster.Sichtbar() then
        pcall(ns.Fenster.Aktualisieren)
    end
end

function Automatik.AbendAn() return sv().autoAbend ~= false end
function Automatik.AbendSetzen(v) sv().autoAbend = v and true or false end
function Automatik.WocheAn() return sv().autoWoche ~= false end
function Automatik.WocheSetzen(v) sv().autoWoche = v and true or false end

-- =====================================================================
--  Abend
-- =====================================================================

local seit = {}      -- Abend-Kennung -> seit wann der Raid vorbei aussieht (nur im Speicher)
local mein = {}      -- Abend-Kennung -> wann ich den Rückfall-Abschluss angekündigt habe
local startZeit = 0  -- Anmeldung: alte Abende erst nach dem ersten Abgleich anfassen

local function letzteAktivitaet(ab)
    local t = tonumber(ab.start) or 0
    local liste = ab.bossListe
    local b = type(liste) == "table" and liste[#liste]
    if b and tonumber(b.zeit) and b.zeit > t then t = b.zeit end
    return t
end

--- Darf die Automatik diesen Abend abschließen?
function Automatik.Kandidat(ab, jetzt)
    local A = ns.Anwesenheit
    if type(ab) ~= "table" or ab.abgeschlossen or ab.empfangen or ab.ausgeblendet then return false end
    if A.IstWochenbuchung(ab) or (tonumber(ab.bosse) or 0) <= 0 then return false end
    if ab.instanzTyp ~= "raid" then return false end                  -- Fünfer-Instanz, oder vor 1.1.9 aufgezeichnet
    if Automatik.Spielerzahl(ab) < Automatik.MIN_SPIELER then return false end -- kleine Gruppe, kein Gildenraid
    if Kern.BuchRev(ab) > 0 and not ab.autoWieder then return false end -- von Hand geöffnet: bleibt offen
    if (jetzt or time()) - (tonumber(ab.start) or 0) > Automatik.MAX_ALTER then return false end
    return true
end

--- Ist dieser Raid schon abgeschlossen, von wem auch immer? Erkannt an einem Abschluss vom selben Tag, nach dem
--  Beginn des Abends (und höchstens 12 Stunden nach dem letzten Boss), in dem ich selbst im Raid stehe. Die Kennung hilft nicht: Sie hängt an der aktiven Gruppe, und die stellt jeder
--  für sich ein. @return der abgeschlossene Abend, oder nil
function Automatik.Abgedeckt(ab, d)
    local A = ns.Anwesenheit
    d = d or A.Daten()
    local ich = Kern.Schluessel(ichName())
    local start = tonumber(ab.start) or 0
    if not ich or start <= 0 then return nil end
    for _, x in pairs(d.abende or {}) do
        if x ~= ab and type(x) == "table" and x.abgeschlossen and x.abschluss and not A.IstWochenbuchung(x) then
            local z = tonumber(x.abschluss.zeit) or 0
            local sp = x.abschluss.spieler and x.abschluss.spieler[ich]
            local tag = x.abschluss.datum or x.datum
            if sp and sp.status == "imRaid" and tag == ab.datum and z >= start
               and z - letzteAktivitaet(ab) < 12 * 3600 then
                return x
            end
        end
    end
    return nil
end

--- Der eigene, nur mitgeschriebene Abend ist schon abgeschlossen angekommen: weg damit, sonst zählte er doppelt.
local function verwerfen(ab, d)
    if d.aktiverAbend == ab then d.aktiverAbend = nil end
    if ab.id and d.abende[ab.id] == ab then d.abende[ab.id] = nil end
    seit[tostring(ab.id)] = nil
    mein[tostring(ab.id)] = nil
end

--- Wie lange muss der Raid vorbei sein, bevor abgeschlossen wird? nil = er läuft noch.
local function wartezeit(ab, d, jetzt)
    local w
    if d.aktiverAbend ~= ab then
        w = 0
    elseif not (IsInGroup and IsInGroup()) then
        w = Automatik.OHNE_GRUPPE
    elseif IsInInstance and not IsInInstance() then
        w = Automatik.AUSSERHALB
    end
    if jetzt - letzteAktivitaet(ab) >= Automatik.RUHE then w = 0 end
    -- Nur mitgeschrieben (Leitung): erst als Rückfall, RUECKFALL nach dem Zeitpunkt, zu dem der Aufzeichner abschließt
    if w and ab.mitschrift then w = w + Automatik.RUECKFALL end
    return w
end

--- Sekunden bis zum Abschluss (0 = jetzt), oder nil, solange der Raid läuft.
function Automatik.Rest(ab, d, jetzt)
    jetzt = jetzt or time()
    local w = wartezeit(ab, d, jetzt)
    if w == nil then return nil end
    local r = w - (jetzt - (seit[tostring(ab.id)] or jetzt))
    if r < 0 then r = 0 end
    return r
end

--- Schließt einen Abend als Automatik ab. @return ok, Vorschau oder Grund
function Automatik.AbendAbschliessen(ab)
    local ok, v, zahl = ns.Anwesenheit.AbendAbschliessen(ab, "System", nil, true)
    if ok then
        seit[tostring(ab.id)] = nil
        mein[tostring(ab.id)] = nil
        local t = tonumber(ab.start) or time()
        sag(string.format(L["Abend vom %s automatisch abgeschlossen (%d im Raid). Ändern: Abend wiedereröffnen."],
            date(L["%d.%m."], t), (v and v.raidSpieler) or 0))
        fensterAktualisieren()
    end
    return ok, v, zahl
end

--- Rückfall der Leitung: erst ankündigen, beim nächsten Takt abschließen, wenn keiner schneller war.
--  @return true, wenn jetzt abgeschlossen werden darf
local function rueckfallFrei(ab, jetzt)
    local A2 = ns.Abgleich
    if not (A2 and A2.AnspruchAlter and A2.AnspruchSenden) then return true end
    local key = "a_" .. tostring(ab.datum or ab.id)
    local id = tostring(ab.id)
    local alter = A2.AnspruchAlter(key)
    if not mein[id] then
        if alter < 900 then return false end              -- ein anderes Leitungsmitglied ist dran
        mein[id] = jetzt
        A2.AnspruchSenden(key)
        return false
    end
    if jetzt - mein[id] < 5 then return false end
    if alter < 900 then
        -- gleichzeitig angekündigt: der kleinere Name schließt ab
        local von = A2.AnspruchVon and A2.AnspruchVon(key)
        local ich = Kern.Schluessel(ichName())
        if not (alter <= (jetzt - mein[id]) + 10 and von and ich and ich < von) then
            mein[id] = nil
            return false
        end
    end
    return true
end

--- Prüft alle eigenen offenen Abende. @return Zahl der abgeschlossenen
function Automatik.AbendePruefen(jetzt)
    if probe() or not Automatik.AbendAn() then return 0 end
    jetzt = jetzt or time()
    -- Gleich nach dem Anmelden nichts abschließen: Erst soll der Abgleich bringen, was andere schon abgeschlossen haben
    if startZeit > 0 and jetzt - startZeit < Automatik.NACH_LOGIN then return 0 end
    local d = ns.Anwesenheit.Daten()
    local liste = {}
    if Automatik.Kandidat(d.aktiverAbend, jetzt) then liste[#liste + 1] = d.aktiverAbend end
    for _, ab in pairs(d.abende or {}) do
        if ab ~= d.aktiverAbend and Automatik.Kandidat(ab, jetzt) then liste[#liste + 1] = ab end
    end
    table.sort(liste, function(a, b) return (tonumber(a.start) or 0) < (tonumber(b.start) or 0) end)

    local zahl = 0
    for _, ab in ipairs(liste) do
        local key = tostring(ab.id)
        if Automatik.Abgedeckt(ab, d) then
            verwerfen(ab, d)
        else
            local warten = wartezeit(ab, d, jetzt)
            if warten == nil then
                seit[key] = nil
                mein[key] = nil
            else
                seit[key] = seit[key] or jetzt
                if jetzt - seit[key] >= warten and (not ab.mitschrift or rueckfallFrei(ab, jetzt)) then
                    local ok = Automatik.AbendAbschliessen(ab)
                    if ok then zahl = zahl + 1 end
                    seit[key] = nil
                end
            end
        end
    end
    return zahl
end

-- =====================================================================
--  Woche
-- =====================================================================

local function tagBeginn(datum)
    local y, m, t = tostring(datum or ""):match("^(%d+)-(%d+)-(%d+)$")
    if not y then return nil end
    return time({ year = tonumber(y), month = tonumber(m), day = tonumber(t), hour = 0 })
end

--- Ist die vorige Woche fällig? @return Datum in der Woche, Wochenkennung (oder nil und ein Grund)
function Automatik.WocheFaellig(jetzt)
    if probe() or not Automatik.WocheAn() then return nil, "aus" end
    if ns.Verteilung and ns.Verteilung.ProAbend() then return nil, "proabend" end      -- Fehlen kostet dort nichts
    if not (IsInGuild and IsInGuild()) then return nil, "gilde" end
    local G = ns.Gruppen
    if not (G and G.EinteilungDarf and G.EinteilungDarf(ichName())) then return nil, "recht" end
    jetzt = jetzt or time()
    local start = tagBeginn(G.IdStart(date("%Y-%m-%d", jetzt)))
    if not start or jetzt < start + Automatik.WOCHE_NACH_WECHSEL then return nil, "frueh" end

    local A = ns.Anwesenheit
    local vortag = date("%Y-%m-%d", start - 12 * 3600)
    local tage = A.WochenTage(vortag)
    local montag = tage[1]
    if not montag then return nil, "datum" end
    local d = A.Daten()
    if d.abende[montag .. "_wb1"] then return nil, "gebucht" end

    local imTag = {}
    for _, tg in ipairs(tage) do imTag[tg] = true end
    local function offen(ab)
        return type(ab) == "table" and not ab.abgeschlossen and not ab.empfangen and not ab.ausgeblendet
           and (tonumber(ab.bosse) or 0) > 0 and imTag[ab.datum or ""] and not A.IstWochenbuchung(ab)
           and ab.instanzTyp ~= "party"            -- Fünfer-Instanz: schließt nie, darf nicht ewig sperren
    end
    if offen(d.aktiverAbend) then return nil, "offen" end
    for _, ab in pairs(d.abende) do
        if offen(ab) then return nil, "offen" end
    end

    local v, grund = A.WocheVorschau(vortag)
    if not v then return nil, grund end
    return vortag, montag
end

--- Bucht die vorige Woche (die Prüfung vorher macht WocheFaellig). @return Vorschau oder nil und Grund
function Automatik.WocheBuchen(vortag, montag)
    local A = ns.Anwesenheit
    local ich = ichName()
    local v, grund = A.WocheBuchen(vortag, ich)
    if not v then return nil, grund end

    -- Gruppenstatus wie beim Klicken: mit Abend in der Woche „abgeschlossen“, sonst „pausiert“
    local d = A.Daten()
    d.wochenGruppen = d.wochenGruppen or {}
    d.wochenGruppen[montag] = d.wochenGruppen[montag] or {}
    local tage = {}
    for _, tg in ipairs(A.WochenTage(vortag)) do tage[tg] = true end
    local jetzt = time()
    for _, g in ipairs(A.WochenGruppen(vortag) or {}) do
        local kennung = A.GruppenKennung(g)
        local status = "pausiert"
        for _, ab in pairs(d.abende) do
            if ab.abgeschlossen and tage[ab.datum or ""] and not A.IstWochenbuchung(ab)
               and A.AbendGruppenKennung(ab) == kennung then
                status = "abgeschlossen"
                break
            end
        end
        d.wochenGruppen[montag][g] = { status = status, zeit = jetzt, autor = ich }
        if ns.Abgleich and ns.Abgleich.Senden and not g:find("[;%c]") then
            pcall(ns.Abgleich.Senden, string.format("W;%s;%s;%s;%d;%s", montag, g, status, jetzt, ich), false, "GUILD")
        end
    end

    sag(string.format(L["Woche ab %s automatisch gebucht: %d Abgemeldet, %d Keine Meldung, %d Zuschläge. Ändern: Woche zurücknehmen."],
        date(L["%d.%m."], tagBeginn(montag) or jetzt), #v.abgemeldet, #v.keineMeldung, v.gebucht or 0))
    fensterAktualisieren()
    return v
end

local wochePlan = 0

--- Prüft die Woche und bucht sie nach einer zufälligen Wartezeit, wenn kein anderes Leitungsmitglied schneller war.
function Automatik.WochePruefen()
    local vortag, montag = Automatik.WocheFaellig()
    if not vortag or not (C_Timer and C_Timer.After) then return false end
    if time() - wochePlan < 120 then return false end
    wochePlan = time()
    local key = "w_" .. montag
    C_Timer.After(5 + math.random() * 55, function()
        local A2 = ns.Abgleich
        if A2 and A2.AnspruchAlter and A2.AnspruchAlter(key) < 900 then return end
        if not Automatik.WocheFaellig() then return end
        if A2 and A2.AnspruchSenden then A2.AnspruchSenden(key) end
        C_Timer.After(4, function()
            if A2 and A2.AnspruchAlter then
                local alter = A2.AnspruchAlter(key)
                if alter < 900 then
                    -- Gleichzeitig angekündigt: der kleinere Name bucht, der andere lässt es
                    local von = A2.AnspruchVon and A2.AnspruchVon(key)
                    local ich = Kern.Schluessel(ichName())
                    if not (alter <= 10 and von and ich and ich < von) then return end
                end
            end
            local v2, m2 = Automatik.WocheFaellig()
            if v2 and m2 == montag then pcall(Automatik.WocheBuchen, v2, m2) end
        end)
    end)
    return true
end

-- =====================================================================
--  Diagnose (/kl automatik): was die Automatik gerade tun würde
-- =====================================================================

local function anAus(v) if v then return L["an"] end return L["aus"] end

--- @return Liste von Zeilen
function Automatik.Status(jetzt)
    jetzt = jetzt or time()
    local A = ns.Anwesenheit
    local d = A.Daten()
    local zeilen = {
        string.format(L["Abend automatisch abschließen: %s. Woche automatisch buchen: %s."],
            anAus(Automatik.AbendAn()), anAus(Automatik.WocheAn())),
    }

    local liste = {}
    local function nehmen(ab)
        if type(ab) == "table" and not ab.abgeschlossen and not ab.empfangen and not ab.ausgeblendet
           and (tonumber(ab.bosse) or 0) > 0 and not A.IstWochenbuchung(ab) then
            liste[#liste + 1] = ab
        end
    end
    nehmen(d.aktiverAbend)
    for _, ab in pairs(d.abende or {}) do
        if ab ~= d.aktiverAbend then nehmen(ab) end
    end
    table.sort(liste, function(a, b) return (tonumber(a.start) or 0) < (tonumber(b.start) or 0) end)

    for _, ab in ipairs(liste) do
        local tag = date(L["%d.%m."], tonumber(ab.start) or jetzt)
        local bosse = tonumber(ab.bosse) or 0
        local text
        if ab.instanzTyp == "party" then
            text = L["Abend vom %s (%d Bosse): Fünfer-Instanz, bleibt offen."]
        elseif ab.instanzTyp ~= "raid" then
            text = L["Abend vom %s (%d Bosse): vor 1.1.9 aufgezeichnet, bitte von Hand abschließen."]
        elseif Automatik.Spielerzahl(ab) < Automatik.MIN_SPIELER then
            text = L["Abend vom %s (%d Bosse): weniger als 10 Spieler, kein Gildenraid. Bleibt offen."]
        elseif Kern.BuchRev(ab) > 0 and not ab.autoWieder then
            text = L["Abend vom %s (%d Bosse): von Hand wiedereröffnet, bitte von Hand abschließen."]
        elseif jetzt - (tonumber(ab.start) or 0) > Automatik.MAX_ALTER then
            text = L["Abend vom %s (%d Bosse): älter als 14 Tage, bleibt offen."]
        elseif not Automatik.AbendAn() then
            text = L["Abend vom %s (%d Bosse): offen, die Automatik ist aus."]
        elseif Automatik.Abgedeckt(ab, d) then
            text = L["Abend vom %s (%d Bosse): ist schon abgeschlossen angekommen, die eigene Mitschrift fällt weg."]
        else
            local rest = Automatik.Rest(ab, d, jetzt)
            if rest == nil then
                text = L["Abend vom %s (%d Bosse): Raid läuft noch."]
            elseif ab.mitschrift then
                zeilen[#zeilen + 1] = string.format(L["Abend vom %s (%d Bosse): mitgeschrieben. Kommt vom Plündermeister kein Abschluss, schließt KaosLoot ihn in %d Minuten ab."],
                    tag, bosse, math.ceil(rest / 60))
            else
                zeilen[#zeilen + 1] = string.format(L["Abend vom %s (%d Bosse): wird in %d Minuten abgeschlossen."],
                    tag, bosse, math.ceil(rest / 60))
            end
        end
        if text then zeilen[#zeilen + 1] = string.format(text, tag, bosse) end
    end
    if #liste == 0 then zeilen[#zeilen + 1] = L["Kein offener Abend mit Bosskämpfen."] end

    local vortag, grund = Automatik.WocheFaellig(jetzt)
    if vortag then
        zeilen[#zeilen + 1] = string.format(L["Woche ab %s: fällig, wird in den nächsten Minuten gebucht."],
            date(L["%d.%m."], tagBeginn(grund) or jetzt))
    elseif grund == "proabend" then
        zeilen[#zeilen + 1] = L["Bei „Items pro Abend“ kostet Fehlen nichts. Die Woche muss darum nicht abgeschlossen werden."]
    elseif grund == "aus" then
        zeilen[#zeilen + 1] = L["Woche: automatisch buchen ist aus."]
    elseif grund == "gilde" then
        zeilen[#zeilen + 1] = L["Woche: ohne Gilde wird nichts gebucht."]
    elseif grund == "recht" then
        zeilen[#zeilen + 1] = L["Woche: bucht nur die Leitung (Gildenrang mit Schreibrecht)."]
    elseif grund == "frueh" then
        zeilen[#zeilen + 1] = L["Woche: noch nicht fällig (ab 6 Uhr am Tag des ID-Wechsels)."]
    elseif grund == "gebucht" then
        zeilen[#zeilen + 1] = L["Woche: die vorige Woche ist schon gebucht."]
    elseif grund == "offen" then
        zeilen[#zeilen + 1] = L["Woche: wartet, ein Abend der vorigen Woche ist noch offen."]
    else
        zeilen[#zeilen + 1] = string.format(L["Woche: nichts zu buchen (%s)."], tostring(grund))
    end
    return zeilen
end

-- =====================================================================
--  Takt
-- =====================================================================

local laeuft = false
local wocheZuletzt = 0

local function takt()
    pcall(Automatik.AbendePruefen)
    if time() - wocheZuletzt >= 1800 then
        wocheZuletzt = time()
        pcall(Automatik.WochePruefen)
    end
    if C_Timer and C_Timer.After then C_Timer.After(Automatik.TAKT, takt) end
end

function Automatik.Starten()
    if laeuft or not (C_Timer and C_Timer.After) then return end
    laeuft = true
    startZeit = time()
    wocheZuletzt = time() - 1800 + 120          -- die Woche zuerst 2 Minuten nach dem Anmelden
    C_Timer.After(Automatik.TAKT, takt)
end

local rahmen = CreateFrame and CreateFrame("Frame")
if rahmen then
    rahmen:RegisterEvent("PLAYER_ENTERING_WORLD")
    rahmen:SetScript("OnEvent", function()
        Automatik.Starten()
    end)
end

return Automatik
