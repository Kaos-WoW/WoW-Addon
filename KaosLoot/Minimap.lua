--[[
    KaosLoot – Symbol an der Minikarte (Nutzerwunsch 10.12.2026, eigenes „KL“-Symbol 11.12.2026)

    Linksklick: großes Fenster, Rechtsklick: kleines Fenster, Ziehen: um die Minikarte
    verschieben. Abschalten in den Einstellungen (Würfeln & Abgleich → Fenster) oder mit
    /kl minimap.
    Seit 1.1.8 über LibDBIcon (mitgeliefert in Libs\): Nur so finden Sammel-Addons für
    Minikarten-Symbole den Knopf (Nutzerhinweis 13.12.2026). Fehlt die Bibliothek, baut
    KaosLoot den Knopf wie bisher selbst. Winkel und Schalter stehen in FairshareDB.minimap
    (winkel/aus, für LibDBIcon gespiegelt als minimapPos/hide).
]]

local ADDON, ns = ...
local L = ns.L

local Knopf = {}
ns.MinimapKnopf = Knopf

-- Eigenes Symbol „KL“ (Nutzerwunsch 11.12.2026; vorher eine Münze aus dem Spiel)
local SYMBOL = "Interface\\AddOns\\" .. ADDON .. "\\Media\\Icons\\minimap-kl.tga"
local knopf

local function db()
    FairshareDB = FairshareDB or {}
    FairshareDB.minimap = FairshareDB.minimap or { winkel = 200 }
    local m = FairshareDB.minimap
    if m.minimapPos == nil then m.minimapPos = tonumber(m.winkel) or 200 end   -- bisherige Lage übernehmen
    m.hide = m.aus and true or nil
    return m
end

-- LibDBIcon, wenn da (mitgeliefert); sonst nil
local function bibliothek()
    local stub = rawget(_G, "LibStub")
    if not stub then return nil end
    local ldb = stub("LibDataBroker-1.1", true)
    local icon = stub("LibDBIcon-1.0", true)
    if ldb and icon then return ldb, icon end
    return nil
end

local function tooltipFuellen(tt)
    tt:AddLine("KaosLoot")
    tt:AddLine(L["Linksklick: Fenster öffnen"], 1, 1, 1)
    tt:AddLine(L["Rechtsklick: kleines Fenster"], 1, 1, 1)
    tt:AddLine(L["Ziehen: verschieben"], 0.6, 0.6, 0.6)
end

local function klick(taste)
    if taste == "RightButton" then
        if ns.Kompakt then ns.Kompakt.Umschalten() end
    elseif ns.Fenster then
        ns.Fenster.Umschalten()
    end
end

local lib            -- LibDBIcon, sobald angemeldet
local function anmelden()
    if lib then return true end
    local ldb, icon = bibliothek()
    if not ldb then return false end
    local objekt = ldb:GetDataObjectByName("KaosLoot") or ldb:NewDataObject("KaosLoot", {
        type = "launcher",
        text = "KaosLoot",
        icon = SYMBOL,
        OnClick = function(_, taste) klick(taste) end,
        OnTooltipShow = function(tt) if tt and tt.AddLine then tooltipFuellen(tt) end end,
    })
    if not objekt then return false end
    if not icon:IsRegistered("KaosLoot") then icon:Register("KaosLoot", objekt, db()) end
    lib = icon
    return true
end

local function lageSetzen()
    if not knopf or not Minimap then return end
    local w = math.rad(tonumber(db().winkel) or 200)
    local r = ((Minimap:GetWidth() or 140) / 2) + 5
    knopf:ClearAllPoints()
    knopf:SetPoint("CENTER", Minimap, "CENTER", math.cos(w) * r, math.sin(w) * r)
end

local function ziehen()
    local mx, my = Minimap:GetCenter()
    local px, py = GetCursorPosition()
    local s = Minimap:GetEffectiveScale()
    if not (mx and px and s and s > 0) then return end
    local atan2 = math.atan2 or math.atan
    db().winkel = math.deg(atan2(py / s - my, px / s - mx))
    lageSetzen()
end

local function bauen()
    if knopf or not Minimap then return end
    local b = CreateFrame("Button", "KaosLootMinimapKnopf", Minimap)
    knopf = b
    b:SetSize(31, 31)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local grund = b:CreateTexture(nil, "BACKGROUND")
    grund:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    grund:SetSize(20, 20)
    grund:SetPoint("TOPLEFT", b, "TOPLEFT", 7, -5)

    local bild = b:CreateTexture(nil, "ARTWORK")
    bild:SetTexture(SYMBOL)
    bild:SetSize(21, 21)
    bild:SetPoint("TOPLEFT", b, "TOPLEFT", 6, -5)

    local rand = b:CreateTexture(nil, "OVERLAY")
    rand:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    rand:SetSize(53, 53)
    rand:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)

    b:SetScript("OnClick", function(_, taste) klick(taste) end)
    b:SetScript("OnDragStart", function(s) s:SetScript("OnUpdate", ziehen) end)
    b:SetScript("OnDragStop", function(s) s:SetScript("OnUpdate", nil) end)
    b:SetScript("OnEnter", function(s)
        if not GameTooltip then return end
        GameTooltip:SetOwner(s, "ANCHOR_LEFT")
        tooltipFuellen(GameTooltip)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
end

--- Zeigt oder versteckt das Symbol nach der Einstellung.
function Knopf.Anwenden()
    local m = db()
    if anmelden() then
        if m.aus then lib:Hide("KaosLoot") else lib:Show("KaosLoot") end
        return
    end
    if m.aus then
        if knopf then knopf:Hide() end
        return
    end
    bauen()
    if knopf then
        lageSetzen()
        knopf:Show()
    end
end

function Knopf.An()
    return not db().aus
end

function Knopf.Setzen(an)
    db().aus = (not an) or nil
    Knopf.Anwenden()
end

--- @return true, wenn das Symbol jetzt zu sehen ist
function Knopf.Umschalten()
    Knopf.Setzen(not Knopf.An())
    return Knopf.An()
end

--- Ist das Symbol zu sehen? (Tests)
function Knopf.Sichtbar()
    if lib then
        local b = lib:GetMinimapButton("KaosLoot")
        return b ~= nil and b:IsShown() and true or false
    end
    return knopf ~= nil and knopf:IsShown() and true or false
end

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:SetScript("OnEvent", function() pcall(Knopf.Anwenden) end)

return ns
