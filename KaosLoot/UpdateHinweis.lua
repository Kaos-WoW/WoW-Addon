--[[
    KaosLoot – Hinweis auf eine neue Version (Nutzerwunsch 11.12.2026, wie in KaosUI)

    KaosLoot-Spieler tauschen ihre Version per Addon-Nachricht aus (eigenes Präfix „KaosLootV“, getrennt vom
    Abgleich). Hat ein Mitspieler eine neuere Version, steht einmal pro Sitzung eine Zeile im Chat.
    Verteiler: Gilde (20 s nach dem Anmelden) und Gruppe/Raid (nach Gruppenwechseln). Nachricht: „V1|<Version>“.
    Im Kampf und bei Chat-Sperre wird nicht gesendet. Ein lokal ausgerollter Test-Stand (deploy.ps1 setzt
    „X-KaosLoot-Dev“ in die TOC) sendet nicht, sonst meldeten andere eine Version, die es noch nicht gibt.
    Abschaltbar: Einstellungen → Würfeln & Abgleich → Fenster (FairshareDB.updateHinweis). Diagnose: /kl verdiag [fake <Version>].
]]

local ADDON, ns = ...
local L = ns.L

local Hinweis = {}
ns.UpdateHinweis = Hinweis

local PREFIX = "KaosLootV"
local ABSTAND = { GUILD = 120, PARTY = 60, RAID = 60, INSTANCE_CHAT = 60 }

local function geheim(v)
    local f = rawget(_G, "issecretvalue")
    return type(f) == "function" and f(v) and true or false
end

local function meta(feld)
    local f = (C_AddOns and C_AddOns.GetAddOnMetadata) or rawget(_G, "GetAddOnMetadata")
    if not f then return nil end
    local ok, v = pcall(f, ADDON, feld)
    if ok and type(v) == "string" and v ~= "" then return v end
    return nil
end

local function eigeneVersion() return meta("Version") or "?" end
local function testStand() return meta("X-KaosLoot-Dev") ~= nil end

function Hinweis.An()
    return not (FairshareDB and FairshareDB.updateHinweis == false)
end

function Hinweis.Setzen(an)
    FairshareDB = FairshareDB or {}
    FairshareDB.updateHinweis = an and true or false
end

-- "1.1.6" -> { 1, 1, 6 }; nil bei Unlesbarem.
local function zerlegen(v)
    if type(v) ~= "string" or #v > 16 then return nil end
    local t = {}
    for n in v:gmatch("%d+") do t[#t + 1] = tonumber(n) end
    if #t == 0 or #t > 4 then return nil end
    return t
end

--- Ist Version a neuer als b?
function Hinweis.Neuer(a, b)
    local pa, pb = zerlegen(a), zerlegen(b)
    if not (pa and pb) then return false end
    for i = 1, math.max(#pa, #pb) do
        local x, y = pa[i] or 0, pb[i] or 0
        if x ~= y then return x > y end
    end
    return false
end

local protokoll, gesehen = {}, {}
local gemeldet, gesendet = nil, {}

local function merken(zeile)
    protokoll[#protokoll + 1] = string.format("%.0f %s", (GetTime and GetTime()) or 0, zeile)
    if #protokoll > 14 then table.remove(protokoll, 1) end
end

local function senden(kanal)
    local ci = rawget(_G, "C_ChatInfo")
    if not (ci and ci.SendAddonMessage) or not Hinweis.An() then return end
    if testStand() then merken("Senden " .. kanal .. L[": Test-Stand, nicht gesendet"]) return end
    if InCombatLockdown and InCombatLockdown() then return end
    if ci.InChatMessagingLockdown and ci.InChatMessagingLockdown() then merken("Senden " .. kanal .. ": Chat-Sperre") return end
    local jetzt = (GetTime and GetTime()) or 0
    if gesendet[kanal] and jetzt - gesendet[kanal] < (ABSTAND[kanal] or 60) then return end
    gesendet[kanal] = jetzt
    local ok, res = pcall(ci.SendAddonMessage, PREFIX, "V1|" .. eigeneVersion(), kanal)
    merken(string.format("Senden %s: %s %s", kanal, ok and "ok" or "Fehler", tostring(res)))
end

local function gruppeSenden()
    if IsInRaid and IsInRaid() then senden("RAID")
    elseif IsInGroup and IsInGroup(rawget(_G, "LE_PARTY_CATEGORY_INSTANCE") or 2) then senden("INSTANCE_CHAT")
    elseif IsInGroup and IsInGroup() then senden("PARTY") end
end

--- Eine Versionsmeldung ist eingetroffen.
function Hinweis.Empfangen(text, kanal, absender)
    if geheim(text) or geheim(absender) or type(text) ~= "string" or type(absender) ~= "string" then return end
    local ich = UnitName and UnitName("player")
    if ich and kanal ~= "TEST" and (absender == ich or absender:match("^([^%-]+)") == ich) then return end
    local ver = text:match("^V1|([%d%.]+)$")
    if not ver then return end
    gesehen[absender] = { ver = ver, kanal = tostring(kanal) }
    merken(string.format("Empfangen %s von %s: %s", tostring(kanal), absender, ver))
    local meine = eigeneVersion()
    if Hinweis.An() and Hinweis.Neuer(ver, meine) and not (gemeldet and not Hinweis.Neuer(ver, gemeldet)) then
        gemeldet = ver
        print("|cffff3030" .. L["KaosLoot Hinweis"] .. "|r |cffffffff"
            .. string.format(L["Version %s ist verfügbar (du hast %s)."], ver, meine) .. "|r")
    end
end

--- Diagnose für /kl verdiag; mit „fake <Version>“ eine Meldung vortäuschen.
function Hinweis.Diagnose(arg)
    local fake = type(arg) == "string" and arg:match("^fake%s+(%S+)")
    if fake then
        Hinweis.Empfangen("V1|" .. fake, "TEST", "Testspieler")
        return {}
    end
    local ci = rawget(_G, "C_ChatInfo")
    local reg = ci and ci.IsAddonMessagePrefixRegistered
    local z = {}
    z[#z + 1] = string.format(L["Version: %s, Hinweis an: %s, Präfix registriert: %s, gemeldet: %s, Test-Stand: %s"],
        eigeneVersion(), tostring(Hinweis.An()), tostring(reg and reg(PREFIX)), tostring(gemeldet), tostring(testStand()))
    for name, s in pairs(gesehen) do z[#z + 1] = string.format(L["gesehen: %s %s (%s)"], name, s.ver, s.kanal) end
    for _, zeile in ipairs(protokoll) do z[#z + 1] = zeile end
    return z
end

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:RegisterEvent("GROUP_ROSTER_UPDATE")
f:SetScript("OnEvent", function(_, ereignis, ...)
    if ereignis == "PLAYER_LOGIN" then
        local ci = rawget(_G, "C_ChatInfo")
        if ci and ci.RegisterAddonMessagePrefix then pcall(ci.RegisterAddonMessagePrefix, PREFIX) end
        f:RegisterEvent("CHAT_MSG_ADDON")
        if C_Timer then
            C_Timer.After(20, function()
                if IsInGuild and IsInGuild() then senden("GUILD") end
                gruppeSenden()
            end)
        end
    elseif ereignis == "GROUP_ROSTER_UPDATE" then
        if f.warten or not C_Timer then return end
        f.warten = true
        C_Timer.After(5, function() f.warten = nil; gruppeSenden() end)
    elseif ereignis == "CHAT_MSG_ADDON" then
        local praefix, text, kanal, absender = ...
        if geheim(praefix) or praefix ~= PREFIX then return end
        pcall(Hinweis.Empfangen, text, kanal, absender)
    end
end)
