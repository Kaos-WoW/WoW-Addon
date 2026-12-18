--[[----------------------------------------------------------------------
    Neu.lua  —  „Neu in KaosLoot“ (wie bei KaosUI)

    Zeigt, was sich im Release geändert hat:
      * ein Fenster mit der Änderungsliste (`/kl neu`, Knopf „Neu“ im Kopf des Fensters),
      * ein „!“ am Knopf, bis das Fenster einmal geöffnet wurde,
      * ein „!“ an Einstellungsseiten, auf denen etwas Neues steht, bis die Seite besucht wurde,
      * einmal nach dem Anmelden ein Hinweis im Chat.
    Gemerkt wird je Version (`FairshareDB.neu`): Mit der nächsten Version ist alles wieder „neu“.

    Bei jedem Release: oben in `LISTE` einen Abschnitt für die neue Version ergänzen (neueste zuerst). Die
    Einträge brauchen einen Text in Locale.lua; `seite` ist die Einstellungsseite für das „!“ (optional).
------------------------------------------------------------------------]]

local ADDON, ns = ...
local L = ns.L

local Neu = {}
ns.Neu = Neu

local S = ns.Stil
local C = S.C

local AKZENT = S.Code(C.ac)
local GRAU   = S.Code(C.mu)

local MARKE = "Interface\\GossipFrame\\AvailableQuestIcon"

-- Neueste Version zuerst. Gezeigt werden alle Abschnitte, das „!“ gilt nur für den ersten.
Neu.LISTE = {
    { version = "1.1.10", eintraege = {
        { text = L["Neu: Blaue Items geben keine Wertung und zählen weder bei Main noch bei OS (abschaltbar unter Verteilung → Ausnahmen)."], seite = "verteilung" },
        { text = L["Behoben: Tier-Marken zählen wie ein normales Item. Vorher gingen sie ohne Wertung raus oder wurden nach dem Entzaubern gar nicht erfasst."] },
        { text = L["Behoben: Derselbe Raid zählt je Spieler nur einmal, auch wenn ihn zwei Mitspieler aufgezeichnet haben."] },
        { text = L["Behoben: Die Automatik schließt nur noch echte Raids ab (Schlachtzug, mindestens 10 Spieler). Vorher schloss sie auch alte kleine Gruppen ab."], seite = "verteilung" },
        { text = L["Neu: /kl abschluss streichen TT.MM. nimmt einen Abend zurück, der kein Gildenraid war."] },
        { text = L["Neu: /kl nachtragen geht für die Leitung auch ohne Gruppe und mit der Itemnummer statt des Links."] },
    } },
    { version = "1.1.9", eintraege = {
        { text = L["Neu: Der Abend schließt sich von selbst ab, sobald der Raid vorbei ist. Die Wertung stimmt ohne Klick; kommt noch ein Boss, öffnet er sich wieder."], seite = "verteilung" },
        { text = L["Neu: Die Leitung schreibt Bosskämpfe und Anwesenheit mit. Schließt der Plündermeister den Abend nicht ab, tut es ein Leitungsmitglied, das dabei war."], seite = "verteilung" },
        { text = L["Neu: Nach dem Wechsel der Raid-ID bucht die Leitung die alte Woche von selbst (Abgemeldet und Keine Meldung)."], seite = "verteilung" },
        { text = L["Behoben: Bei „Items pro Abend“ zählte der laufende Abend auch ohne Gruppe und nach dem Abschluss doppelt."] },
        { text = L["Neu: Hinweis in der Übersicht, wenn Items von einem Tag ohne abgeschlossenen Abend zählen."] },
        { text = L["Geändert: Bei „Items pro Abend“ gibt es keinen Wochenabschluss mehr, Fehlen kostet dort nichts."] },
        { text = L["Geändert: Verständlichere Hinweise zu Wertung, Wochenabschluss und Abgleich."] },
    } },
    { version = "1.1.8", eintraege = {
        { text = L["Neu: Das Minikarten-Symbol läuft über LibDBIcon, Sammel-Addons für Minikarten-Symbole nehmen es jetzt mit auf."], seite = "wuerfeln" },
        { text = L["Neu: Abgleich über die Gilde für alle: Vergaben, Rücknahmen und Abschlüsse kommen auch ohne Gruppe an; beim Anmelden holt die Leitung Fehlendes nach."], seite = "wuerfeln" },
    } },
    { version = "1.1.7", eintraege = {
        { text = L["Neu: Hinweis im Chat, wenn ein Mitspieler eine neuere KaosLoot-Version hat (abschaltbar unter Würfeln & Abgleich → Fenster)."], seite = "wuerfeln" },
        { text = L["Geändert: Das Symbol an der Minikarte zeigt jetzt „KL“."] },
        { text = L["Geändert: Das Kompaktfenster rechnet die Wertung nur noch neu, wenn sich etwas ändert, und braucht so deutlich weniger Leistung."] },
        { text = L["Behoben: /kl liste sortiert nach derselben Wertung wie das Fenster (auch bei „Items pro Abend“)."] },
    } },
    { version = "1.1.6", eintraege = {
        { text = L["Behoben: Shift-Klick im Verlauf setzt auch bei nachgetragenen Einträgen einen anklickbaren Gegenstandslink in den Chat."] },
    } },
    { version = "1.1.5", eintraege = {
        { text = L["Neu: Gegenstände ohne Wertung vergeben (Startdialog „Ohne Wertung“). Questgegenstände gehen immer ohne Wertung in den Verlauf."], seite = "wuerfeln" },
        { text = L["Neu: Symbol an der Minikarte (Links: Fenster, Rechts: Kompaktfenster), abschaltbar oder /kl minimap."], seite = "wuerfeln" },
        { text = L["Neu: Im Verlauf setzt Shift-Klick den Gegenstand in den Chat."] },
        { text = L["Geändert: Entzaubertes steht im Verlauf als „entzaubert“ ohne Wertung. Das Material daraus wird nicht erfasst, im Gruppenchat wird nichts angesagt."] },
        { text = L["Geändert: Items pro Abend: Wer noch kein Main-Item hat, steht auf 0."], seite = "verteilung" },
        { text = L["Behoben: Ein Raidabend lässt sich auch nach Mitternacht oder nach einem Gruppenwechsel noch abschließen (oben die Gruppe wählen)."] },
        { text = L["Behoben: „Wurf starten“ im Kompaktfenster nur noch beim Plündermeister. Kein Fehler mehr durch geschützte Chatmeldungen im Bosskampf."] },
    } },
    { version = "1.1.4", eintraege = {
        { text = L["Einfacher: Teilen und Abgleich stehen in einer Karte (Würfeln & Abgleich → Abgleich) und laufen immer von selbst; ein Knopf „Abgleichen“ für alles."], seite = "wuerfeln" },
        { text = L["Geändert: Die Spielerliste hat breitere Spalten; die Köpfe heißen „Main“ und „OS“."] },
        { text = L["Behoben: Ohne Plündermeister meldet sich KaosLoot nicht mehr bei jedem Handel und übernimmt Einstellungen still."] },
    } },
    { version = "1.1.3", eintraege = {
        { text = L["Neu: Der Plündermeister kann Beute im Startdialog selbst einstecken („Einstecken“, „Alles einstecken“, /kl einstecken), um sie später zu verrollen."], seite = "wuerfeln" },
        { text = L["Neu: Rezepte und Berufsvorlagen können aus Wertung und erhaltenen Items herausgenommen werden (Einstellungen → Verteilung → Ausnahmen)."], seite = "verteilung" },
        { text = L["Behoben: /kl korrektur nimmt den vollen Namen mit Nachnamen; unbekannte Namen werden abgelehnt."] },
        { text = L["Behoben: Fehler beim Bosskampf-Ende, wenn die Gildenliste im Kampf geschützt ist."] },
        { text = L["Behoben: In der Anwesenheit liegen keine Knöpfe mehr übereinander; abgeschnittene Hinweise stehen ganz im Tooltip."] },
    } },
    { version = "1.1.2", eintraege = {
        { text = L["Neu: Plündert der Plündermeister ein Item ab der Qualitätsschwelle, öffnet sich der Startdialog mit dem Item."], seite = "wuerfeln" },
        { text = L["Neu: Ein Klick auf ein Item im Beutefenster setzt es in den Startdialog statt Blizzards Plündermeister-Menü (Alt+Klick: Blizzards Menü)."], seite = "wuerfeln" },
        { text = L["Neu: Shift+Klick auf ein Item im Rucksack öffnet den Startdialog."], seite = "wuerfeln" },
        { text = L["Neu: Mehrere Stichwörter zum Einladen per Flüstern und die Option „Nur für Gildenmitglieder“."], seite = "gruppen" },
        { text = L["Neu: /kl nachtragen trägt eine Vergabe nach, die nicht aufgezeichnet wurde."] },
        { text = L["Behoben: Bei einem Wurf zählt nur noch der erste Wurf jedes Spielers."] },
        { text = L["Behoben: Zugeteilte Items kommen beim Gewinner an, auch beim Plündermeister selbst. Klappt eine Übergabe nicht, meldet KaosLoot das und öffnet das Ergebnis wieder."] },
        { text = L["Behoben: Über KaosLoot zugeteilte Items werden immer eingetragen, auch in Fünfer-Instanzen."] },
        { text = L["Behoben: Das Kompaktfenster zeigt, wer was gewürfelt hat."] },
        { text = L["Geändert: Im Raidkader stehen nur Spieler auf Stufe 60. Ohne Einteilung zeigt die Anwesenheit den Raidkader statt der ganzen Gilde."], seite = "gruppen" },
    } },
    { version = "1.1.1", eintraege = {
        { text = L["Neu: In der Spielerliste stehen die erhaltenen Main-Items und die Wertung jetzt in getrennten Spalten, auch im Kompaktfenster."] },
    } },
    { version = "1.1.0", eintraege = {
        { text = L["Neu: Zwei Verfahren für die Wertung, die Leitung wählt in den Einstellungen unter Verteilung: Punkte mit Zuschlägen (wie bisher) und Items pro Abend."], seite = "verteilung" },
        { text = L["Neu: Items pro Abend zählt die Items pro besuchtem Abend der letzten 8 Raid-IDs, gleitend und ohne Reset. Fehlen kostet nichts, Anwesenheit schadet nicht."] },
        { text = L["Neu: Heute schon ein Item: Wer an diesem Abend schon eins bekommen hat, steht hinter allen ohne Item (aus, leicht oder streng, Standard streng)."] },
        { text = L["Neu: Korrektur der Leitung mit Pflichtkommentar, Plus oder Minus (/kl korrektur oder Knopf im Spielerdetail), für alle sichtbar."] },
        { text = L["Neu: /kl vergleich zeigt beide Verfahren nebeneinander."] },
        { text = L["Wichtig: Wer das Addon in einer Gruppe nutzt, braucht 1.1.0, sonst ordnen die Addons unterschiedlich."] },
    } },
    { version = "1.0.1", eintraege = {
        { text = L["Geändert: Der Befehl heißt jetzt /kl (vorher /fs; /fs geht vorerst weiter)."] },
        { text = L["Geändert: Der Ordner heißt jetzt KaosLoot. Den alten Ordner Fairshare im AddOns-Ordner bitte löschen; Daten der Version 1.0.0 holt der Abgleich von den Mitspielern."] },
    } },
    { version = "1.0.0", eintraege = {
        { text = L["KaosLoot ist Version 1.0.0: Die Beta ist vorbei."] },
        { text = L["Geändert: Aus Fairshare wird KaosLoot. Der Befehl /kl und deine Daten bleiben."] },
        { text = L["Neu: „Neu in KaosLoot“ (/kl neu) zeigt die Änderungen jeder Version, ein „!“ markiert Neues."] },
    } },
}

local marker = {}            -- { tex, seite } für die „!“-Zeichen
local fenster

-- =====================================================================
--  Gemerktes
-- =====================================================================

local function db()
    FairshareDB = FairshareDB or {}
    FairshareDB.neu = FairshareDB.neu or {}
    FairshareDB.neu.seiten = FairshareDB.neu.seiten or {}
    return FairshareDB.neu
end

--- Die aktuelle Version der Liste (Schlüssel für das Gemerkte).
function Neu.Version()
    return Neu.LISTE[1] and Neu.LISTE[1].version or "?"
end

function Neu.FensterNeu()
    return db().fenster ~= Neu.Version()
end

--- Steht auf dieser Einstellungsseite etwas Neues, das noch nicht gesehen wurde?
function Neu.SeiteNeu(id)
    if not id or db().seiten[id] == Neu.Version() then return false end
    -- Einträge mit `seite` gelten, solange sie in der Liste stehen (nicht nur im neuesten Abschnitt): Wer von einer
    -- älteren Version kommt, soll sie auch sehen.
    for _, rel in ipairs(Neu.LISTE) do
        for _, e in ipairs(rel.eintraege) do
            if e.seite == id then return true end
        end
    end
    return false
end

function Neu.Auffrischen()
    for _, m in ipairs(marker) do
        m.tex:SetShown(m.seite and Neu.SeiteNeu(m.seite) or (not m.seite and Neu.FensterNeu()) or false)
    end
end

function Neu.SeiteGesehen(id)
    if id and db().seiten[id] ~= Neu.Version() then
        db().seiten[id] = Neu.Version()
        Neu.Auffrischen()
    end
end

--- Hängt ein „!“ an einen Knopf: `seite` = Einstellungsseite, ohne Angabe gilt es für das Fenster „Neu“.
function Neu.Marker(knopf, seite, dx)
    local t = knopf:CreateTexture(nil, "OVERLAY")
    t:SetTexture(MARKE)
    t:SetSize(16, 16)
    t:SetPoint("RIGHT", knopf, "RIGHT", dx or 4, 0)
    marker[#marker + 1] = { tex = t, seite = seite }
    t:SetShown(seite and Neu.SeiteNeu(seite) or (not seite and Neu.FensterNeu()) or false)
    return t
end

-- =====================================================================
--  Das Fenster
-- =====================================================================

local function text()
    local zeilen = {}
    for i, rel in ipairs(Neu.LISTE) do
        if i > 1 then zeilen[#zeilen + 1] = "" end
        zeilen[#zeilen + 1] = AKZENT .. rel.version .. "|r"
        for _, e in ipairs(rel.eintraege) do
            zeilen[#zeilen + 1] = AKZENT .. "·|r " .. e.text
        end
    end
    return table.concat(zeilen, "\n")
end

local function bauen()
    if fenster then return end
    local f = CreateFrame("Frame", "FairshareNeu", UIParent)
    f:SetSize(400, 300)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetFrameLevel(30)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    S.Kasten(f, 10, C.bg, C.ln)
    f:Hide()
    tinsert(UISpecialFrames, "FairshareNeu")      -- ESC schliesst

    local k = CreateFrame("Frame", nil, f)
    k:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    k:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1)
    k:SetHeight(34)
    k:EnableMouse(true)
    k:RegisterForDrag("LeftButton")
    k:SetScript("OnDragStart", function() f:StartMoving() end)
    k:SetScript("OnDragStop", function() f:StopMovingOrSizing() end)

    local logo = CreateFrame("Frame", nil, k)
    logo:SetSize(18, 18)
    logo:SetPoint("LEFT", k, "LEFT", 12, 0)
    S.Form(logo, 4, C.ac)
    local lt = S.Text(logo, 11, C.white, "CENTER")
    lt:SetPoint("CENTER", 1, 0)
    lt:SetText("F")

    f.titel = S.Text(k, 14, C.tx, "LEFT")
    f.titel:SetPoint("LEFT", logo, "RIGHT", 8, 0)

    local zu = CreateFrame("Button", nil, k)
    zu:SetSize(20, 20)
    zu:SetPoint("RIGHT", k, "RIGHT", -10, 0)
    local x = S.Symbol(zu, "x.tga", 16, C.mu)
    x:SetPoint("CENTER")
    zu:SetScript("OnEnter", function() S.Faerbe(x, C.tx) end)
    zu:SetScript("OnLeave", function() S.Faerbe(x, C.mu) end)
    zu:SetScript("OnClick", function() f:Hide() end)

    f.scroll = S.Bildlauf(f, 40)
    f.scroll:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -46)
    f.scroll:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -18, 16)
    f.text = S.Text(f.scroll.kind, 12, C.tx, "LEFT", true)
    f.text:SetPoint("TOPLEFT", f.scroll.kind, "TOPLEFT", 0, 0)
    f.text:SetWidth(340)
    f.text:SetSpacing(4)

    fenster = f
end

function Neu.Zeigen()
    bauen()
    local f = fenster
    f.titel:SetText(L["Neu in KaosLoot"] .. " " .. Neu.Version())
    f.text:SetText(text())
    local h = math.ceil(f.text:GetStringHeight() or 0)
    f.scroll:SetInhaltHoehe(h + 6)
    f:SetHeight(math.min(480, math.max(200, h + 76)))
    f.scroll:Zurueck()
    f:Show()
    db().fenster = Neu.Version()
    Neu.Auffrischen()
end

function Neu.Umschalten()
    if fenster and fenster:IsShown() then fenster:Hide() else Neu.Zeigen() end
end

function Neu.Sichtbar()
    return fenster and fenster:IsShown() and true or false
end

-- =====================================================================
--  Hinweis im Chat, einmal je Version
-- =====================================================================

do
    local f = CreateFrame("Frame")
    f:RegisterEvent("PLAYER_ENTERING_WORLD")
    f:SetScript("OnEvent", function(self)
        self:UnregisterEvent("PLAYER_ENTERING_WORLD")
        if not C_Timer then return end
        C_Timer.After(8, function()
            if db().gemeldet == Neu.Version() then return end
            db().gemeldet = Neu.Version()
            print(string.format(L["|cff1B6B57KaosLoot|r %s: Was ist neu? |cffffff78/kl neu|r zeigt es."], Neu.Version()))
        end)
    end)
end

return ns
