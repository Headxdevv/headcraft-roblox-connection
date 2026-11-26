return function()
local HttpService = game:GetService("HttpService")
local port = _G.HEADCRAFT_DEV_PORT or 34873
local bundle = HttpService:JSONDecode(HttpService:GetAsync(string.format("http://127.0.0.1:%d/bundle.json", port), true))
_G.HEADCRAFT_DEV_VERSION = bundle.version
_G.HEADCRAFT_DEV_COUNT = #bundle.files
--!nonstrict
-- Headcraft Roblox Connection – Studio Installer (generiert von tools/build_installer.py, nicht von Hand ändern)
local VERSION = _G.HEADCRAFT_DEV_VERSION
local FILE_COUNT = _G.HEADCRAFT_DEV_COUNT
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
do
	local HttpService = game:GetService("HttpService")
	local port = _G.HEADCRAFT_DEV_PORT or 34873
	if bundle.version ~= VERSION then error("Bundle-Version passt nicht: " .. tostring(bundle.version)) end
	staging:ClearAllChildren()
	for _, f in ipairs(bundle.files) do add(f.path, f.class, f.hash, f.source) end
end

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
end
