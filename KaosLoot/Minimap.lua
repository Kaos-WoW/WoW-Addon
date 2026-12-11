--[[
    KaosLoot – Symbol an der Minikarte (Nutzerwunsch 10.12.2026, eigenes „KL“-Symbol 11.12.2026)

    Linksklick: großes Fenster, Rechtsklick: kleines Fenster, Ziehen: um die Minikarte
    verschieben. Abschalten in den Einstellungen (Würfeln & Abgleich → Fenster) oder mit
    /kl minimap. Ohne Bibliothek (kein LibDBIcon): ein Knopf am Rand der Minikarte, der
    Winkel steht in FairshareDB.minimap.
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
    return FairshareDB.minimap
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

    b:SetScript("OnClick", function(_, taste)
        if taste == "RightButton" then
            if ns.Kompakt then ns.Kompakt.Umschalten() end
        elseif ns.Fenster then
            ns.Fenster.Umschalten()
        end
    end)
    b:SetScript("OnDragStart", function(s) s:SetScript("OnUpdate", ziehen) end)
    b:SetScript("OnDragStop", function(s) s:SetScript("OnUpdate", nil) end)
    b:SetScript("OnEnter", function(s)
        if not GameTooltip then return end
        GameTooltip:SetOwner(s, "ANCHOR_LEFT")
        GameTooltip:AddLine("KaosLoot")
        GameTooltip:AddLine(L["Linksklick: Fenster öffnen"], 1, 1, 1)
        GameTooltip:AddLine(L["Rechtsklick: kleines Fenster"], 1, 1, 1)
        GameTooltip:AddLine(L["Ziehen: verschieben"], 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
end

--- Zeigt oder versteckt das Symbol nach der Einstellung.
function Knopf.Anwenden()
    if db().aus then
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
    return knopf ~= nil and knopf:IsShown() and true or false
end

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:SetScript("OnEvent", function() pcall(Knopf.Anwenden) end)

return ns
