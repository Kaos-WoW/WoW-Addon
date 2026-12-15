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
    if ab.instanzTyp == "party" then return false end                 -- Fünfer-Instanz: nur zum Erproben
    if Kern.BuchRev(ab) > 0 and not ab.autoWieder then return false end -- von Hand geöffnet: bleibt offen
    if (jetzt or time()) - (tonumber(ab.start) or 0) > Automatik.MAX_ALTER then return false end
    return true
end

--- Wie lange muss der Raid vorbei sein, bevor abgeschlossen wird? nil = er läuft noch.
local function wartezeit(ab, d)
    if d.aktiverAbend ~= ab then return 0 end
    if not (IsInGroup and IsInGroup()) then return Automatik.OHNE_GRUPPE end
    if IsInInstance and not IsInInstance() then return Automatik.AUSSERHALB end
    return nil
end

--- Schließt einen Abend als Automatik ab. @return ok, Vorschau oder Grund
function Automatik.AbendAbschliessen(ab)
    local ok, v, zahl = ns.Anwesenheit.AbendAbschliessen(ab, "System", nil, true)
    if ok then
        seit[tostring(ab.id)] = nil
        local t = tonumber(ab.start) or time()
        sag(string.format(L["Abend vom %s automatisch abgeschlossen (%d im Raid). Ändern: Abend wiedereröffnen."],
            date(L["%d.%m."], t), (v and v.raidSpieler) or 0))
        fensterAktualisieren()
    end
    return ok, v, zahl
end

--- Prüft alle eigenen offenen Abende. @return Zahl der abgeschlossenen
function Automatik.AbendePruefen(jetzt)
    if probe() or not Automatik.AbendAn() then return 0 end
    jetzt = jetzt or time()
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
        local warten = wartezeit(ab, d)
        if jetzt - letzteAktivitaet(ab) >= Automatik.RUHE then warten = 0 end
        if warten == nil then
            seit[key] = nil
        else
            seit[key] = seit[key] or jetzt
            if jetzt - seit[key] >= warten then
                local ok = Automatik.AbendAbschliessen(ab)
                if ok then zahl = zahl + 1 end
                seit[key] = nil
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
        elseif Kern.BuchRev(ab) > 0 and not ab.autoWieder then
            text = L["Abend vom %s (%d Bosse): von Hand wiedereröffnet, bitte von Hand abschließen."]
        elseif jetzt - (tonumber(ab.start) or 0) > Automatik.MAX_ALTER then
            text = L["Abend vom %s (%d Bosse): älter als 14 Tage, bleibt offen."]
        elseif not Automatik.AbendAn() then
            text = L["Abend vom %s (%d Bosse): offen, die Automatik ist aus."]
        else
            local warten = wartezeit(ab, d)
            local rest
            if jetzt - letzteAktivitaet(ab) >= Automatik.RUHE then
                rest = 0
            elseif warten ~= nil then
                rest = warten - (jetzt - (seit[tostring(ab.id)] or jetzt))
                if rest < 0 then rest = 0 end
            end
            if rest == nil then
                text = L["Abend vom %s (%d Bosse): Raid läuft noch."]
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
