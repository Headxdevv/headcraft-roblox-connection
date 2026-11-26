--!nonstrict
-- Headcraft Roblox Connection – Studio Installer (generiert von tools/build_installer.py, nicht von Hand ändern)
local VERSION = "1.0.0"
local FILE_COUNT = 73
local PRESERVE = { "ReplicatedStorage/Headcraft/Shared/Configuration", "ServerScriptService/Headcraft/Configuration", "ServerScriptService/Headcraft/Configuration/Ranks" }
local ServerStorage = game:GetService("ServerStorage")

-- Staging: Quellen werden zuerst in ServerStorage.HeadcraftStaging gesammelt (StringValues), damit die
-- Installation auch in mehreren Teilen übertragen werden kann.
local staging = ServerStorage:FindFirstChild("HeadcraftStaging")
if not staging then
	staging = Instance.new("Folder")
	staging.Name = "HeadcraftStaging"
	staging:SetAttribute("Version", VERSION)
	staging.Parent = ServerStorage
elseif staging:GetAttribute("Version") ~= VERSION then
	staging:ClearAllChildren()
	staging:SetAttribute("Version", VERSION)
end
local function add(path, className, hash, source)
	local existing = staging:FindFirstChild(path)
	if existing then existing:Destroy() end
	local v = Instance.new("StringValue")
	v.Name = path
	v.Value = source
	v:SetAttribute("ClassName", className)
	v:SetAttribute("Hash", hash)
	v.Parent = staging
end
add("StarterPlayer/StarterPlayerScripts/HeadcraftClient", "LocalScript", 4267600822, [=[
--!nonstrict
-- Einstiegspunkt des Clients. Baut nie GUI in StarterGui auf, sondern erst zur
-- Laufzeit in PlayerGui — und auch die Admin-Oberfläche nur für berechtigte Spieler.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Constants = require(ReplicatedStorage.Headcraft.Shared.Constants)
local SharedConfig = require(ReplicatedStorage.Headcraft.Shared.Configuration)
local Maid = require(ReplicatedStorage.Headcraft.Shared.Utilities.Maid)
local CommandClient = require(ReplicatedStorage.Headcraft.Client.CommandClient)
local Notifications = require(ReplicatedStorage.Headcraft.Client.Notifications)
local AdminUI = require(ReplicatedStorage.Headcraft.Client.AdminUI)
local ChatControl = require(ReplicatedStorage.Headcraft.Client.ChatControl)
local Console = require(ReplicatedStorage.Headcraft.Client.Console)

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local maid = Maid.new()

local function permissionSet(value: any): { [string]: boolean }
	local set = {}
	if type(value) ~= "table" then
		return set
	end
	for key, entry in pairs(value) do
		if type(key) == "string" and entry == true then
			set[key] = true
		elseif type(entry) == "string" then
			set[entry] = true
		end
	end
	return set
end

local function hasPanelPermission(value: any): boolean
	local set = permissionSet(value)
	return set["Admin.Panel"] == true or set["*"] == true
end

local function start()
	-- Interface.Enabled steuert nur die Admin-Oberfläche; Mute, Freeze und Benachrichtigungen laufen immer.
	local interfaceEnabled = not (SharedConfig.Interface and SharedConfig.Interface.Enabled == false)

	local remotes = CommandClient.WaitForRemotes(4, 3)
	if not remotes then
		warn("[Headcraft] Remotes nicht erreichbar — Client bleibt im Benachrichtigungsmodus.")
		return
	end
	local client = CommandClient.new(remotes)
	if not client then
		warn("[Headcraft] Ein Remote fehlt — Client bleibt im Benachrichtigungsmodus.")
		return
	end
	maid:Give(client)

	local notifications = Notifications.new(client, playerGui)
	maid:Give(notifications)

	-- Mute: Chat-Fenster und Eingabezeile aus, solange der Server den Spieler als gemutet meldet.
	local chatControl = ChatControl.new()
	maid:Give(chatControl)
	maid:Give(client:OnPush(Constants.Channels.Mute, function(payload)
		if type(payload) ~= "table" or type(payload.muted) ~= "boolean" then
			return
		end
		chatControl:SetMuted(payload.muted)
	end))

	local bootstrap = {
		isAdmin = false,
		permissions = {},
		rank = "Player",
		prefix = SharedConfig.Admin and SharedConfig.Admin.Prefix or ";",
		version = Constants.Version,
	}
	-- Der Server registriert seine Request-Aktionen erst in Service:Start(); ein früh startender Client
	-- kann daher kurz eine Ablehnung erhalten. Mehrere Versuche mit wachsender Pause.
	local ok, data = false, nil
	for attempt = 1, 6 do
		ok, data = client:Request("GetBootstrap", nil, 6)
		if ok then
			break
		end
		task.wait(math.min(0.5 * attempt, 2))
	end
	if ok and type(data) == "table" then
		bootstrap.isAdmin = data.isAdmin == true
		bootstrap.permissions = type(data.permissions) == "table" and data.permissions or {}
		bootstrap.rank = type(data.rank) == "string" and data.rank or bootstrap.rank
		bootstrap.prefix = type(data.prefix) == "string" and data.prefix or bootstrap.prefix
		bootstrap.version = type(data.version) == "string" and data.version or bootstrap.version
	else
		notifications:Toast("warning", "Headcraft", "Serverdaten nicht verfügbar — nur Benachrichtigungen sind aktiv.")
	end

	-- Konsole (F3): für jeden mit mindestens einer Permission. Welche Commands er sieht und ausführen
	-- darf, entscheidet der Server (Autocomplete und Ausführung filtern serverseitig).
	local console: any = nil
	local function ensureConsole(permissions: any)
		local hasAny = next(permissionSet(permissions)) ~= nil
		if hasAny and not console then
			console = Console.new(client, {
				prefix = bootstrap.prefix,
				toggleKey = SharedConfig.Interface and SharedConfig.Interface.ConsoleKey or "F3",
			})
			maid:Give(function()
				if console then
					console:Destroy()
					console = nil
				end
			end)
		elseif not hasAny and console then
			console:Destroy()
			console = nil
		end
	end

	local admin: any = nil
	local function ensureAdmin(permissions: any, rank: string?)
		ensureConsole(permissions)
		if not interfaceEnabled then
			return
		end
		if hasPanelPermission(permissions) then
			if not admin then
				admin = AdminUI.new(client, {
					isAdmin = true,
					permissions = permissions,
					rank = rank or bootstrap.rank,
					prefix = bootstrap.prefix,
					version = bootstrap.version,
				})
				admin:SetNotify(function(kind, title, message)
					notifications:Toast(kind, title, message)
				end)
				-- Geschlossen starten, damit das Panel nicht bei jedem Join über dem Spiel liegt.
				admin:SetVisible(false)
				local panelKey = SharedConfig.Interface and SharedConfig.Interface.ToggleKey or "F2"
				local consoleKey = SharedConfig.Interface and SharedConfig.Interface.ConsoleKey or "F3"
				notifications:Toast("info", "Headcraft", string.format("Admin-Panel: %s · Konsole: %s", panelKey, consoleKey))
				maid:Give(function()
					if admin then
						admin:Destroy()
					end
				end)
			else
				admin:RefreshPermissions(permissions, rank)
			end
		elseif admin then
			admin:RefreshPermissions(permissions, rank)
		end
	end

	-- Immer aufrufen: ensureAdmin baut Konsole/Panel nur bei passenden Permissions (z. B. TrialModerator
	-- hat Commands, aber kein Admin.Panel → nur Konsole).
	ensureAdmin(bootstrap.permissions, bootstrap.rank)

	maid:Give(client:OnPush(Constants.Channels.PermissionsChanged, function(payload)
		if type(payload) ~= "table" then
			return
		end
		ensureAdmin(payload.permissions, payload.rank)
	end))

	-- Zuschauermodus: CameraSubject folgt dem Ziel, nil stellt den eigenen Charakter wieder her.
	maid:Give(client:OnPush(Constants.Channels.Spectate, function(payload)
		local targetUserId = type(payload) == "table" and payload.targetUserId or nil
		if type(targetUserId) ~= "number" then
			targetUserId = nil
		end
		local ownHumanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		local subject: Humanoid? = ownHumanoid
		if targetUserId then
			local target = Players:GetPlayerByUserId(math.floor(targetUserId))
			local character = target and target.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			if humanoid then
				subject = humanoid
			end
		end
		local camera = workspace.CurrentCamera
		if camera then
			camera.CameraSubject = subject
		end
	end))

	-- ClientReport liefert nur kleines, unverbindliches Indizmaterial an den Server.
	maid:Give(client:OnPush(Constants.Channels.Detection, function(payload)
		if type(payload) ~= "table" or payload.UserId ~= player.UserId then
			return
		end
		local category = type(payload.Category) == "string" and string.sub(payload.Category, 1, 60) or "Unbekannt"
		local severity = type(payload.Severity) == "string" and string.sub(payload.Severity, 1, 20) or "Unbekannt"
		client:Report("DetectionSeen", { category = category, severity = severity })
	end))

	maid:Give(player.AncestryChanged:Connect(function(_, parent)
		if parent == nil then
			maid:Clean()
		end
	end))
end

task.spawn(function()
	local ok, err = pcall(start)
	if not ok then
		warn("[Headcraft] Clientstart fehlgeschlagen:", tostring(err))
	end
end)

script.Destroying:Connect(function()
	maid:Clean()
end)
]=])
_G.HEADCRAFT_INSTALL_FORCE = true

-- ===================================================================================== Installation
local HttpService = game:GetService("HttpService")
local report = { "Headcraft Installer " .. VERSION }
local function note(fmt, ...) table.insert(report, string.format(fmt, ...)) end

local function fnv1a(s)
	local h = 0x811C9DC5
	for i = 1, #s do
		h = bit32.bxor(h, string.byte(s, i))
		-- h * 0x01000193 mod 2^32 = h * 0x193 + (h << 24); h * 0x193 < 2^41 bleibt als double exakt
		h = (h * 0x193 + bit32.lshift(h, 24)) % 4294967296
	end
	return h
end

local function cmpVersion(a, b)
	local function parts(v) local t = {} for n in string.gmatch(v or "0.0.0", "%d+") do table.insert(t, tonumber(n)) end return t end
	local pa, pb = parts(a), parts(b)
	for i = 1, 3 do
		local x, y = pa[i] or 0, pb[i] or 0
		if x ~= y then return x < y and -1 or 1 end
	end
	return 0
end

-- 1) Roblox-Umgebung prüfen
local RunService = game:GetService("RunService")
if RunService:IsRunning() then error("Headcraft Installer: Bitte im Edit-Modus ausführen, nicht während eines Playtests.") end
note("Place: %s (PlaceId %d)", game.Name, game.PlaceId)

-- 2) Integrität der übertragenen Dateien
local files = staging:GetChildren()
if #files ~= FILE_COUNT then
	error(string.format("Headcraft Installer: %d von %d Dateien übertragen – Installation abgebrochen.", #files, FILE_COUNT))
end
for _, v in ipairs(files) do
	if fnv1a(v.Value) ~= v:GetAttribute("Hash") then
		error("Headcraft Installer: Prüfsumme falsch für " .. v.Name .. " – Installation abgebrochen.")
	end
end
note("Integrität: %d Dateien geprüft (FNV-1a)", #files)

-- 3) Vorhandene Installation erkennen
local ROOTS = { "ServerScriptService", "ReplicatedStorage", "StarterPlayer" }
local function rootOf(service)
	if service == "StarterPlayer" then
		return game:GetService("StarterPlayer"):FindFirstChild("StarterPlayerScripts"), "HeadcraftClient"
	end
	return game:GetService(service), "Headcraft"
end
local installedVersion
do
	local sss = game:GetService("ServerScriptService"):FindFirstChild("Headcraft")
	installedVersion = sss and sss:GetAttribute("HeadcraftVersion")
end
local force = _G.HEADCRAFT_INSTALL_FORCE == true
if installedVersion then
	local c = cmpVersion(installedVersion, VERSION)
	if c == 0 and not force then
		note("Version %s ist bereits installiert – keine Änderungen (setze _G.HEADCRAFT_INSTALL_FORCE = true zum Reparieren).", VERSION)
		staging:Destroy()
		print(table.concat(report, "\n"))
		return report
	elseif c > 0 and not force then
		error(string.format("Headcraft Installer: Installierte Version %s ist neuer als %s. Abbruch (Downgrade nur mit _G.HEADCRAFT_INSTALL_FORCE).", installedVersion, VERSION))
	end
	note("Update: %s → %s", installedVersion, VERSION)
else
	note("Neuinstallation")
end

-- 4) Neuen Baum außerhalb des DataModels bauen
local built = {}       -- service -> top-level Instance
local byPath = {}
local function ensure(path, className)
	if byPath[path] then
		local inst = byPath[path]
		if className and inst.ClassName ~= className then
			-- Ordner wird zu ModuleScript (init.luau): ersetzen, Kinder übernehmen
			local repl = Instance.new(className)
			repl.Name = inst.Name
			for _, ch in ipairs(inst:GetChildren()) do ch.Parent = repl end
			repl.Parent = inst.Parent
			inst:Destroy()
			byPath[path] = repl
			local service = string.match(path, "^[^/]+")
			if built[service] == inst then built[service] = repl end
			return repl
		end
		return inst
	end
	local segments = string.split(path, "/")
	local service = segments[1]
	local inst = Instance.new(className or "Folder")
	inst.Name = segments[#segments]
	if #segments == 2 then
		built[service] = inst
	else
		inst.Parent = ensure(table.concat(segments, "/", 1, #segments - 1), nil)
	end
	byPath[path] = inst
	return inst
end
-- Ordner/Module sortiert nach Tiefe anlegen, damit init.luau-Module vor ihren Kindern existieren
table.sort(files, function(a, b)
	local da, db = select(2, string.gsub(a.Name, "/", "")), select(2, string.gsub(b.Name, "/", ""))
	if da ~= db then return da < db end
	return a.Name < b.Name
end)
for _, v in ipairs(files) do
	local path = v.Name
	if string.sub(path, 1, #"StarterPlayer/") == "StarterPlayer/" then
		-- StarterPlayer/StarterPlayerScripts/X → Top-Level X in StarterPlayerScripts
		if built["StarterPlayer"] then error("Headcraft Installer: Nur ein Client-Skript in StarterPlayerScripts erlaubt: " .. path) end
		local inst = Instance.new(v:GetAttribute("ClassName"))
		inst.Name = string.match(path, "[^/]+$")
		inst.Source = v.Value
		built["StarterPlayer"] = inst
		byPath[path] = inst
	else
		local inst = ensure(path, v:GetAttribute("ClassName"))
		inst.Source = v.Value
	end
end
built["ServerScriptService"]:SetAttribute("HeadcraftVersion", VERSION)
built["ServerScriptService"]:SetAttribute("HeadcraftInstalledAt", os.time())
-- Remotes-Ordner wird zur Laufzeit von RemoteService erstellt; der Installer legt ihn vorab an,
-- damit Clients sofort WaitForChild nutzen können.
do
	local remotes = Instance.new("Folder")
	remotes.Name = "Remotes"
	for _, spec in ipairs({ { "Command", "RemoteFunction" }, { "Request", "RemoteFunction" }, { "Autocomplete", "RemoteFunction" },
		{ "Push", "RemoteEvent" }, { "ClientReport", "RemoteEvent" } }) do
		local r = Instance.new(spec[2]); r.Name = spec[1]; r.Parent = remotes
	end
	remotes.Parent = built["ReplicatedStorage"]
end

-- 5) Kundendateien (Konfiguration) aus vorhandener Installation übernehmen
local function findOld(path)
	local segments = string.split(path, "/")
	local svc = game:GetService(segments[1])
	local cur = svc
	for i = 2, #segments do
		cur = cur and cur:FindFirstChild(segments[i])
	end
	return cur
end
local preserved = 0
if installedVersion then
	for _, path in ipairs(PRESERVE) do
		local old, new = findOld(path), byPath[path]
		if old and new and old:IsA("LuaSourceContainer") then
			new.Source = old.Source
			preserved += 1
		end
	end
end
note("Konfiguration übernommen: %d Datei(en)", preserved)

-- 6) Backup + Austausch mit Rollback
local backupRoot = ServerStorage:FindFirstChild("HeadcraftBackups") or Instance.new("Folder")
backupRoot.Name = "HeadcraftBackups"
backupRoot.Parent = ServerStorage
local backup = Instance.new("Folder")
backup.Name = string.format("%s_%s", installedVersion or "none", os.date("!%Y%m%d_%H%M%S"))
local moved = {}
local ok, err = pcall(function()
	for _, service in ipairs(ROOTS) do
		local parent, name = rootOf(service)
		local old = parent:FindFirstChild(name)
		if old then
			local holder = Instance.new("Folder"); holder.Name = service; holder.Parent = backup
			old.Parent = holder
			table.insert(moved, { inst = old, parent = parent })
		end
	end
	if #moved > 0 then backup.Parent = backupRoot end
	for _, service in ipairs(ROOTS) do
		local parent = rootOf(service)
		built[service].Parent = parent
	end
end)
if not ok then
	for _, service in ipairs(ROOTS) do if built[service] then built[service]:Destroy() end end
	for _, m in ipairs(moved) do m.inst.Parent = m.parent end
	backup:Destroy()
	error("Headcraft Installer: Fehler beim Einsetzen, Rollback ausgeführt: " .. tostring(err))
end
if #moved > 0 then note("Backup: ServerStorage.HeadcraftBackups.%s", backup.Name) end
-- alte Backups begrenzen (max. 3)
local backups = backupRoot:GetChildren()
table.sort(backups, function(a, b) return a.Name > b.Name end)
for i = 4, #backups do backups[i]:Destroy() end

-- 7) Prüfen + Bericht
local missing = 0
for path in pairs(byPath) do
	if not findOld(path) then missing += 1; note("FEHLT: %s", path) end
end
note("Installierte Instanzen: %d, fehlend: %d", #files, missing)
note("HttpService.HttpEnabled = %s%s", tostring(HttpService.HttpEnabled),
	HttpService.HttpEnabled and "" or "  → Game Settings › Security › Allow HTTP Requests aktivieren, sonst läuft Headcraft offline.")
note("API-Key: im Creator Hub unter Secrets als 'headcraft_api_key' hinterlegen (nie in ein Skript schreiben).")
note("Anti-Cheat startet im Monitor-Modus, automatische Sanktionen sind aus.")
note("Fertig. Starte einen Playtest und öffne das Admin-Panel mit F2.")
staging:Destroy()
_G.HEADCRAFT_INSTALL_FORCE = nil
print(table.concat(report, "\n"))
return report
