--!nonstrict
local ServerStorage = game:GetService("ServerStorage")
local staging = ServerStorage:FindFirstChild("_HeadcraftPackageStaging")
assert(staging, "Paket-Staging fehlt")
local sss = staging.ServerScriptService.Headcraft
sss:SetAttribute("HeadcraftVersion", "1.0.0")
local rs = staging.ReplicatedStorage.Headcraft
local remotes = Instance.new("Folder")
remotes.Name = "Remotes"
for _, spec in ipairs({ { "Command", "RemoteFunction" }, { "Request", "RemoteFunction" }, { "Autocomplete", "RemoteFunction" },
	{ "Push", "RemoteEvent" }, { "ClientReport", "RemoteEvent" } }) do
	local r = Instance.new(spec[2]); r.Name = spec[1]; r.Parent = remotes
end
remotes.Parent = rs
local readme = Instance.new("ModuleScript")
readme.Name = "README"
readme.Source = [=[
--[[
Headcraft Roblox Connection – Installation

1. Die Ordner in diesem Paket an ihren Zielort ziehen:
     ServerScriptService/Headcraft            → ServerScriptService
     ReplicatedStorage/Headcraft              → ReplicatedStorage
     StarterPlayer/StarterPlayerScripts/HeadcraftClient → StarterPlayer › StarterPlayerScripts
   Danach diesen HeadcraftConnection-Ordner aus dem Workspace löschen.
   (Solange alles im Workspace liegt, startet nichts.)

2. Game Settings › Security › „Allow HTTP Requests“ aktivieren (nur für die Backend-Anbindung nötig).

3. ServerScriptService › Headcraft › Configuration öffnen und ProjectId auf deine Headcraft-Projekt-ID setzen.
   Den API-Key NIE in ein Skript schreiben: im Creator Hub unter
   Experience › Secrets als „headcraft_api_key“ hinterlegen.

4. Ränge: ServerScriptService › Headcraft › Configuration › Ranks. Der Besitzer des Spiels ist automatisch Owner.

Bedienung im Spiel: F2 = Admin-Panel, F3 = Konsole (Tab vervollständigt, ↑/↓ wählt Vorschläge).
Ohne Backend läuft alles offline (Commands, Moderation, Anti-Cheat im Monitor-Modus).
]]
return nil
]=]
readme.Parent = staging
staging:SetAttribute("HeadcraftVersion", "1.0.0")

local old = workspace:FindFirstChild("HeadcraftConnection")
if old then old:Destroy() end
staging.Name = "HeadcraftConnection"
staging.Parent = workspace

local scripts, total = 0, 0
for _, d in ipairs(staging:GetDescendants()) do
	total += 1
	if d:IsA("LuaSourceContainer") then scripts += 1 end
end
return string.format("Workspace.HeadcraftConnection gebaut: %d Skripte, %d Instanzen", scripts, total)
