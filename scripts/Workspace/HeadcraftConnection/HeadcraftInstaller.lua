--!nonstrict
-- Headcraft Auto-Installer
-- Liegt im Paket (Workspace) und richtet das Framework beim Serverstart selbst ein:
-- Es findet die echten Ordner über CollectionService-Tags – egal wie tief sie im Paket
-- verschachtelt sind – verschiebt sie an ihren Zielort und startet dann das Framework.
-- Ist das Framework bereits von Hand installiert, bleibt alles unangetastet (idempotent).
--
-- Dieses Skript ist ein Script (serverseitig). Die drei echten Wurzeln tragen Tags:
--   HeadcraftServerRoot      -> der Headcraft-Ordner für ServerScriptService
--   HeadcraftReplicatedRoot  -> der Headcraft-Ordner für ReplicatedStorage
--   HeadcraftClientScript    -> das HeadcraftClient-LocalScript für StarterPlayerScripts

local CollectionService = game:GetService("CollectionService")
local ServerScriptService = game:GetService("ServerScriptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterPlayer = game:GetService("StarterPlayer")

local TAG_SERVER = "HeadcraftServerRoot"
local TAG_REPLICATED = "HeadcraftReplicatedRoot"
local TAG_CLIENT = "HeadcraftClientScript"

local function firstTagged(tag: string): Instance?
	for _, inst in CollectionService:GetTagged(tag) do
		if inst:IsDescendantOf(game) then
			return inst
		end
	end
	return nil
end

-- Verschiebt inst an service, außer es ist schon dort oder dort liegt bereits ein
-- gleichnamiges Kind (dann wurde von Hand installiert und wir fassen nichts an).
local function ensureAt(service: Instance, inst: Instance?): Instance?
	if inst == nil then
		return nil
	end
	if inst:IsDescendantOf(service) then
		return inst
	end
	local existing = service:FindFirstChild(inst.Name)
	if existing ~= nil then
		return existing
	end
	inst.Parent = service
	return inst
end

local packageRoot = script
while packageRoot.Parent ~= nil and packageRoot.Parent ~= workspace do
	packageRoot = packageRoot.Parent
end

-- Reihenfolge: zuerst Shared (Replicated), dann Client, dann Server.
local replicatedRoot = ensureAt(ReplicatedStorage, firstTagged(TAG_REPLICATED))
local starterScripts = StarterPlayer:FindFirstChildOfClass("StarterPlayerScripts")
if starterScripts ~= nil then
	ensureAt(starterScripts, firstTagged(TAG_CLIENT))
end
local serverRoot = ensureAt(ServerScriptService, firstTagged(TAG_SERVER))

-- Framework starten. Framework:Start() schützt sich selbst gegen Doppelstart,
-- und die Bootstrap-Datei läuft nach dem Umzug nicht erneut, daher starten wir hier.
if serverRoot ~= nil then
	local core = serverRoot:FindFirstChild("Core")
	local frameworkModule = core and core:FindFirstChild("Framework")
	if frameworkModule ~= nil then
		local ok, Framework = pcall(require, frameworkModule)
		if ok and type(Framework) == "table" and type(Framework.Start) == "function" then
			if serverRoot:GetAttribute("HeadcraftStarted") ~= true then
				serverRoot:SetAttribute("HeadcraftStarted", true)
				pcall(function()
					Framework:Start()
				end)
			end
		else
			warn("Headcraft-Installer: Framework konnte nicht geladen werden.")
		end
	end
end

-- Der Installer bleibt am Leben (er hat Framework:Start aufgerufen und hält damit den
-- Debug-Hook). Darum zuerst ihn selbst in ServerScriptService retten, dann die leere
-- Paket-Hülle mit allen Deko-Ordnern entfernen.
local survivor = script
task.defer(function()
	if serverRoot ~= nil then
		survivor.Parent = serverRoot
	else
		survivor.Parent = ServerScriptService
	end
	if packageRoot ~= nil and packageRoot.Parent == workspace and packageRoot.Name == "HeadcraftConnection" then
		packageRoot:Destroy()
	end
end)
