--!nonstrict
-- KickService: Kickt einen online Spieler mit serverseitiger Rechte- und
-- Zielprüfung. Der ModerationRecord wird vor dem Kick erzeugt, damit die
-- History den Grund auch bei sofortigem Verlassen des Spielers enthält.

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Headcraft.Shared
local Constants = require(Shared.Constants)
local Util = require(Shared.Utilities.Util)

local KickService = {
	Name = "KickService",
	Dependencies = { "EventService" },
}

local MAX_REASON = 500
local MAX_KICK_MESSAGE = 200

local framework: any

local function getService(name: string): any?
	if framework == nil or type(framework.TryGetService) ~= "function" then
		return nil
	end
	local ok, service = pcall(framework.TryGetService, framework, name)
	if ok then
		return service
	end
	return nil
end

local function newId(): string
	local ok, value = pcall(function()
		return HttpService:GenerateGUID(false)
	end)
	if ok and type(value) == "string" and value ~= "" then
		return value
	end
	return string.format("kick-%d-%d", os.time(), math.random(1, 0x7FFFFFFF))
end

local function normalizeUserId(value: any): number?
	if typeof(value) == "Instance" and value:IsA("Player") then
		local id = value.UserId
		if type(id) == "number" and id % 1 == 0 and id > 0 then
			return id
		end
		return nil
	end
	local kind = type(value)
	if kind == "number" then
		if value % 1 == 0 and value > 0 and value < 1e15 then
			return value
		end
		return nil
	end
	if kind == "string" and value ~= "" and #value <= 64 then
		local number = tonumber(value)
		if number ~= nil and number % 1 == 0 and number > 0 and number < 1e15 then
			return number
		end
	end
	return nil
end

local function resolveUserId(value: any): number?
	local direct = normalizeUserId(value)
	if direct ~= nil then
		return direct
	end
	if type(value) ~= "string" or value == "" or #value > 50 then
		return nil
	end
	local ok, id = pcall(function()
		return Players:GetUserIdFromNameAsync(value)
	end)
	if ok and type(id) == "number" and id % 1 == 0 and id > 0 then
		return id
	end
	return nil
end

local function normalizeModeratorId(value: any): number?
	if value == 0 then
		return 0
	end
	return normalizeUserId(value)
end

local ALLOWED_SOURCE = { Command = true, AntiCheat = true, Backend = true, UI = true }

local function normalizeSource(value: any): string
	if type(value) == "string" and ALLOWED_SOURCE[value] then
		return value
	end
	return "Command"
end

local function canTarget(moderatorId: number, userId: number): (boolean, string?)
	if moderatorId == 0 then
		return true
	end
	local permissionService = getService("PermissionService")
	if permissionService == nil then
		return false, "Das Berechtigungssystem ist nicht verfügbar."
	end
	local okPermission, allowed = pcall(function()
		return permissionService:Has(moderatorId, Constants.Permissions.PlayerKick)
	end)
	if not okPermission or allowed ~= true then
		return false, "Dir fehlt die Berechtigung " .. Constants.Permissions.PlayerKick .. "."
	end
	local okTarget, canHit = pcall(function()
		return permissionService:CanTarget(moderatorId, userId)
	end)
	if not okTarget or canHit ~= true then
		return false, "Du darfst dieses Ziel nicht bearbeiten."
	end
	return true
end

local function addHistory(record: any)
	local history = getService("HistoryService")
	if history ~= nil and type(history.Add) == "function" then
		pcall(function()
			history:Add(record)
		end)
	end
end

function KickService:Init(currentFramework: any)
	framework = currentFramework
end

function KickService:Start()
	if framework ~= nil and framework.Log ~= nil then
		framework.Log:Info("KickService", "Kick-Service bereit")
	end
end

function KickService:Kick(moderatorId: any, userId: any, reason: any, source: any): (boolean, string)
	local targetId = resolveUserId(userId)
	if targetId == nil then
		return false, "Ungültiges Ziel."
	end
	local modId = normalizeModeratorId(moderatorId)
	if modId == nil then
		return false, "Ungültige Moderator-ID."
	end

	local allowed, denyReason = canTarget(modId, targetId)
	if not allowed then
		return false, denyReason or "Keine Berechtigung."
	end

	local player = Players:GetPlayerByUserId(targetId)
	if player == nil or player.Parent == nil then
		return false, "Der Spieler ist nicht mehr auf dem Server."
	end

	local text = type(reason) == "string" and reason or "Kein Grund angegeben."
	if text == "" then
		text = "Kein Grund angegeben."
	end
	local record = {
		Id = newId(),
		Type = "Kick",
		UserId = targetId,
		ModeratorId = modId,
		Reason = Util.truncate(text, MAX_REASON),
		Timestamp = os.time(),
		ExpiresAt = nil,
		Source = normalizeSource(source),
	}

	addHistory(record)

	local eventService = getService("EventService")
	if eventService ~= nil then
		pcall(function()
			eventService:Fire(Constants.Events.ModerationAction, { action = record })
		end)
	end
	if framework ~= nil and framework.Log ~= nil then
		framework.Log:Write("Admin", "Info", "KickService",
			string.format("Kick gegen %s (UserId %d): %s", player.Name, targetId, record.Reason),
			{ userId = targetId, moderatorId = modId, source = record.Source })
	end

	local prefix = modId == 0 and "Du wurdest vom System gekickt." or "Du wurdest von einem Administrator gekickt."
	pcall(function()
		player:Kick(Util.truncate(prefix .. "\nGrund: " .. record.Reason, MAX_KICK_MESSAGE))
	end)
	return true, "Spieler " .. player.Name .. " wurde gekickt."
end

function KickService:Destroy()
	framework = nil
end

return KickService
