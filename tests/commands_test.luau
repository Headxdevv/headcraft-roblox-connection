-- Vollständiger Command-Test (Server-DataModel während eines Playtests mit genau einem Spieler, dem Owner).
-- Führt jeden Command über CommandExecutor:Execute (Quelle "Test") aus und prüft Rückgabe UND Wirkung.
-- Offline-Ziel: UserId 156 (builderman) – so beenden Ban-Tests den Playtest nicht.
-- Aufruf: python tools/studio_push.py --datamodel Server tests/commands_test.luau
-- Optional vorher _G.HEADCRAFT_TEST_FILTER = "ban" setzen, um nur passende Fälle auszuführen.

local Players = game:GetService("Players")
local hook = game:GetService("ServerScriptService").Headcraft:WaitForChild("HeadcraftDebug", 15)
local me = Players:GetPlayers()[1]
if not me then
	return "FEHLER: kein Spieler im Playtest"
end
local character = me.Character or me.CharacterAdded:Wait()
character:WaitForChild("HumanoidRootPart", 10)

local OFFLINE = 156 -- builderman
local NOBODY = 999999 -- UserId ohne Rang (für Rechte-Tests als Ausführender)
local ME = me.UserId

local function svc(name: string, method: string, ...: any): any
	local result = hook:Invoke("service", { name = name, method = method, args = { ... } })
	if not result.ok then
		error(string.format("%s:%s fehlgeschlagen: %s", name, method, tostring(result.results and result.results[1] or result.error)))
	end
	return table.unpack(result.results)
end

local function run(text: string, executor: number?): any
	return svc("CommandExecutor", "Execute", executor or ME, text, "Test")
end

local function root(): BasePart?
	local c = me.Character
	return c and c:FindFirstChild("HumanoidRootPart") :: BasePart?
end

-- { Command-Text, erwartet erfolgreich?, optionale Prüfung (gibt true oder Fehlermeldung zurück), optional Ausführender }
local cases = {
	-- Allgemein / Parser / Präfix / Groß-Klein / Aliase / Fehler
	{ "serverinfo", true },
	{ ";serverinfo", true },
	{ "SERVERINFO", true },
	{ "si", true },
	{ "gibtsnicht", false },
	{ "", false },
	{ string.rep("a", 600), false },
	{ "help", true },
	{ "help kick", true },
	{ "help gibtsnicht", false },
	{ "h ban", true },
	{ "cmds", true },
	{ "cmds Player", true },
	{ "players", true },
	{ "players 1", true },
	{ "players abc", false },
	{ "announce Test-Ankündigung mit Leerzeichen und Umlauten äöü", true },
	{ "say kurz", true },
	{ "announce", false },

	-- Spieler-Argument: verschiedene Schreibweisen
	{ "freeze me", true, function() return root() and root().Anchored == true or "nicht verankert" end },
	{ "unfreeze me", true, function() return root() and root().Anchored == false or "noch verankert" end },
	{ "fz " .. me.Name, true, function() return root().Anchored == true or "Name-Ziel nicht verankert" end },
	{ "ufz " .. string.lower(string.sub(me.Name, 1, 3)), true, function() return root().Anchored == false or "Präfix-Ziel nicht gelöst" end },
	{ "freeze @" .. me.DisplayName, true },
	{ "unfreeze " .. ME, true },
	{ "freeze all", true },
	{ "unfreeze all", true },
	{ "freeze others", false }, -- keine anderen Spieler online
	{ "freeze niemandhier", false },
	{ "freeze", false },

	-- Teleport / Respawn / Spectate
	{ "teleport me 0,60,0", true, function()
		local r = root()
		return r and (r.Position - Vector3.new(0, 60, 0)).Magnitude < 8 or "Position falsch: " .. tostring(r and r.Position)
	end },
	{ "tp me 10, 20, 30", true, function()
		-- Nur X/Z prüfen: Nach dem Teleport fällt der Charakter auf den Boden.
		local r = root()
		return r and Vector2.new(r.Position.X - 10, r.Position.Z - 30).Magnitude < 4 or "Position falsch: " .. tostring(r and r.Position)
	end },
	{ "teleport me " .. me.Name, true },
	{ "teleport me nirgendwo", false },
	{ "teleport me", false },
	{ "bring me", false }, -- der Ausführende wird beim Bringen übersprungen
	{ "goto me", true },
	{ "goto niemandhier", false },
	{ "respawn me", true },
	{ "spectate " .. me.Name, true },
	{ "spectate", true },

	-- Rechte: Ausführender ohne Rang
	{ "freeze me", false, nil, NOBODY },
	{ "kick " .. me.Name .. " test", false, nil, NOBODY },
	{ "shutdown", false, nil, NOBODY },
	{ "setrank " .. OFFLINE .. " Owner", false, nil, NOBODY },
	{ "cmds", true, nil, NOBODY },
	{ "help", true, nil, NOBODY },

	-- Ränge & Permissions (Offline-Ziel)
	{ "setrank " .. OFFLINE .. " Moderator", true, function()
		local rank = svc("PermissionService", "GetRank", OFFLINE)
		return rank and rank.Name == "Moderator" or "Rang ist " .. tostring(rank and rank.Name)
	end },
	{ "rank " .. OFFLINE .. " admin", true, function()
		local rank = svc("PermissionService", "GetRank", OFFLINE)
		return rank and rank.Name == "Admin" or "Rang (kleingeschrieben) ist " .. tostring(rank and rank.Name)
	end },
	{ "setrank " .. OFFLINE .. " Gibtsnicht", false },
	{ "setrank me Moderator", false }, -- eigener Rang nicht änderbar
	{ "setrank " .. OFFLINE, false },
	{ "permissions", true },
	{ "permissions " .. OFFLINE, true },
	{ "grantpermission " .. OFFLINE .. " Logs.Manage", true, function()
		return svc("PermissionService", "Has", OFFLINE, "Logs.Manage") == true or "Permission fehlt"
	end },
	{ "revokepermission " .. OFFLINE .. " Logs.Manage", true, function()
		return svc("PermissionService", "Has", OFFLINE, "Logs.Manage") == false or "Permission noch vorhanden"
	end },
	{ "grantpermission " .. OFFLINE .. " Fantasie.Recht", false },
	{ "removerank " .. OFFLINE, true, function()
		local rank = svc("PermissionService", "GetRank", OFFLINE)
		return rank and rank.Name == "Player" or "Rang ist " .. tostring(rank and rank.Name)
	end },

	-- Ban / Tempban / Unban mit allen Dauer- und Grund-Varianten (Offline-Ziel)
	{ "ban " .. OFFLINE .. " 1d Grund mit Leerzeichen", true, function()
		local ban = svc("BanService", "CheckBan", OFFLINE)
		if not ban then return "kein Ban gespeichert" end
		if ban.Reason ~= "Grund mit Leerzeichen" then return "Grund falsch: " .. tostring(ban.Reason) end
		local left = (ban.ExpiresAt or 0) - os.time()
		return (left > 86000 and left <= 86400) or ("Ablauf falsch: " .. tostring(left))
	end },
	{ "unban " .. OFFLINE .. " Test vorbei", true, function()
		return svc("BanService", "CheckBan", OFFLINE) == nil or "Ban noch aktiv"
	end },
	{ "ban " .. OFFLINE .. " perm \"Grund in Anführungszeichen\"", true, function()
		local ban = svc("BanService", "CheckBan", OFFLINE)
		if not ban then return "kein Ban" end
		if ban.ExpiresAt ~= nil then return "sollte permanent sein" end
		return ban.Reason == "Grund in Anführungszeichen" or ("Grund falsch: " .. tostring(ban.Reason))
	end },
	{ "unban " .. OFFLINE, true },
	{ "ban " .. OFFLINE .. " Spam im Chat", true, function()
		local ban = svc("BanService", "CheckBan", OFFLINE)
		if not ban then return "kein Ban" end
		if ban.ExpiresAt ~= nil then return "ohne Dauer sollte permanent sein" end
		return ban.Reason == "Spam im Chat" or ("Grund ohne Dauer verloren: " .. tostring(ban.Reason))
	end },
	{ "unban " .. OFFLINE, true },
	{ "ban " .. OFFLINE, true, function()
		local ban = svc("BanService", "CheckBan", OFFLINE)
		return ban ~= nil or "kein Ban ohne Grund"
	end },
	{ "ub " .. OFFLINE, true },
	{ "unban " .. OFFLINE, false }, -- nicht (mehr) gebannt
	{ "tempban " .. OFFLINE .. " 2h Test", true, function()
		local ban = svc("BanService", "CheckBan", OFFLINE)
		local left = ban and (ban.ExpiresAt or 0) - os.time() or -1
		return (left > 7100 and left <= 7200) or ("2h falsch: " .. tostring(left))
	end },
	{ "unban " .. OFFLINE, true },
	{ "tb " .. OFFLINE .. " 1d12h", true, function()
		local ban = svc("BanService", "CheckBan", OFFLINE)
		local left = ban and (ban.ExpiresAt or 0) - os.time() or -1
		return (left > 129500 and left <= 129600) or ("1d12h falsch: " .. tostring(left))
	end },
	{ "unban " .. OFFLINE, true },
	{ "tempban " .. OFFLINE .. " 30s", true },
	{ "unban " .. OFFLINE, true },
	{ "tempban " .. OFFLINE .. " 90", true, function()
		local ban = svc("BanService", "CheckBan", OFFLINE)
		local left = ban and (ban.ExpiresAt or 0) - os.time() or -1
		return (left > 80 and left <= 90) or ("90 Sekunden falsch: " .. tostring(left))
	end },
	{ "unban " .. OFFLINE, true },
	{ "tempban " .. OFFLINE .. " 1w", true },
	{ "unban " .. OFFLINE, true },
	{ "tempban " .. OFFLINE .. " perm", false }, -- tempban braucht eine echte Dauer
	{ "tempban " .. OFFLINE .. " 10x", false },
	{ "tempban " .. OFFLINE .. " -5m", false },
	{ "tempban " .. OFFLINE .. " 0", false },
	{ "tempban " .. OFFLINE, false },
	{ "ban " .. OFFLINE .. " 10x Grund", true, function() -- ungültige Dauer → wird Teil des Grundes, permanent
		local ban = svc("BanService", "CheckBan", OFFLINE)
		return ban ~= nil and ban.ExpiresAt == nil or "erwartet permanenten Ban"
	end },
	{ "unban " .. OFFLINE, true },
	{ "ban me 1m Selbsttest", false }, -- sich selbst bannen ist gesperrt
	{ "ban zz__keiner", false }, -- doppelter Unterstrich ist als Roblox-Name ungültig
	{ "ban", false },

	-- Warn / Mute (eigener Spieler, ungefährlich) und offline
	{ "warn me Erste Verwarnung", true, function()
		local list = svc("WarnService", "GetWarnings", ME)
		return type(list) == "table" and #list >= 1 or "keine Verwarnung gespeichert"
	end },
	{ "w " .. OFFLINE .. " Offline-Verwarnung", true },
	{ "warn me", false },
	{ "viewwarnings me", true },
	{ "vw " .. OFFLINE, true },
	{ "mute me 5m Lautstärke", true, function()
		return svc("MuteService", "IsMuted", ME) == true or "nicht gemutet"
	end },
	{ "unmute me", true, function()
		return svc("MuteService", "IsMuted", ME) == false or "noch gemutet"
	end },
	{ "m me Ohne Dauer", true, function()
		return svc("MuteService", "IsMuted", ME) == true or "nicht gemutet (ohne Dauer)"
	end },
	{ "um me", true },
	{ "mute me 10x", true }, -- ungültige Dauer → Teil des Grundes
	{ "unmute me", true },
	{ "unmute me", false }, -- nicht gemutet

	-- Verlauf / Profile
	{ "viewhistory me", true },
	{ "vh " .. OFFLINE .. " 5", true },
	{ "viewhistory me abc", false },
	{ "viewprofile me", true },
	{ "vp " .. OFFLINE, true },
	{ "moderationhistory", true },
	{ "mh Bans", true },
	{ "moderationhistory Quatsch", false },

	-- Anti-Cheat
	{ "anticheat", true },
	{ "ac Enforce", true, function()
		return svc("DetectionManager", "GetMode") == "Enforce" or "Modus nicht Enforce"
	end },
	{ "anticheat monitor", true, function()
		return svc("DetectionManager", "GetMode") == "Monitor" or "Modus nicht Monitor"
	end },
	{ "anticheat Chaos", false },
	{ "anticheat Monitor false", true, function()
		return svc("DetectionManager", "GetStatus").Enabled == false or "nicht deaktiviert"
	end },
	{ "anticheat Monitor true", true, function()
		return svc("DetectionManager", "GetStatus").Enabled == true or "nicht aktiviert"
	end },
	{ "anticheat Monitor vielleicht", false },
	{ "whitelist me", true, function()
		return svc("DetectionManager", "IsWhitelisted", ME) == true or "nicht auf Whitelist"
	end },
	{ "wl me false", true, function()
		return svc("DetectionManager", "IsWhitelisted", ME) == false or "noch auf Whitelist"
	end },
	{ "blacklist me", true },
	{ "bl me false", true },
	{ "setrisk me 50", true, function()
		local score = svc("RiskManager", "Get", ME)
		return math.abs((score or 0) - 50) < 1 or "Risk ist " .. tostring(score)
	end },
	{ "setrisk me -5", false },
	{ "setrisk me abc", false },
	{ "sr me 12.5", false },
	{ "resetrisk me", true, function()
		return (svc("RiskManager", "Get", ME) or 0) == 0 or "Risk nicht zurückgesetzt"
	end },
	{ "detections", true },
	{ "dets me 5", true },
	{ "detections me 0", false },
	{ "detectioninfo gibtsnicht", false },

	-- Logs
	{ "clearlogs", true },
}

local filter = _G.HEADCRAFT_TEST_FILTER
local passed, failed, lines = 0, 0, {}
for index, case in ipairs(cases) do
	local text, expected, check, executor = case[1], case[2], case[3], case[4]
	if filter and not string.find(string.lower(text), string.lower(filter), 1, true) then
		continue
	end
	print(string.format("[CommandTest] #%d %s", index, string.sub(text, 1, 80)))
	local okCall, result = pcall(run, text, executor)
	local success = okCall and type(result) == "table" and result.success == true
	local message = okCall and (type(result) == "table" and tostring(result.message) or tostring(result)) or ("EXCEPTION " .. tostring(result))
	local verdict = success == expected
	local detail = ""
	if verdict and expected and check then
		task.wait(0.4)
		local okCheck, checkResult = pcall(check)
		if not okCheck then
			verdict, detail = false, "Prüfung warf Fehler: " .. tostring(checkResult)
		elseif checkResult ~= true then
			verdict, detail = false, "Wirkung: " .. tostring(checkResult)
		end
	end
	if verdict then
		passed += 1
	else
		failed += 1
		local shown = #text > 60 and (string.sub(text, 1, 57) .. "...") or text
		table.insert(lines, string.format("FAIL #%d %-48s erwartet=%s erhalten=%s | %s %s",
			index, (executor and "[als " .. executor .. "] " or "") .. shown, tostring(expected), tostring(success), message, detail))
	end
	task.wait(0.15)
end

-- Aufräumen: nichts eingefroren/gemutet/gebannt lassen
pcall(run, "unfreeze me")
pcall(run, "unmute me")
pcall(run, "unban " .. OFFLINE)
pcall(run, "removerank " .. OFFLINE)

table.insert(lines, 1, string.format("Ergebnis: %d bestanden, %d fehlgeschlagen (von %d)", passed, failed, passed + failed))
return table.concat(lines, "\n")
