--!nonstrict
-- WarnService: Verwarnungen pro UserId im DataStore, mit History-Eintrag
-- und ModerationAction-Event. Offline-Ziele (UserId oder Name) sind erlaubt.

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Headcraft.Shared
local Constants = require(Shared.Constants)
local Util = require(Shared.Utilities.Util)

local WarnService = {
	Name = "WarnService",
	Dependencies = { "DataService", "EventService" },
}

local STORE = "Headcraft_Warnings"
local MAX_WARNINGS_PER_USER = 200
local MAX_KNOWN_USERS = 1000
local MAX_REASON = 500

local framework: any
local knownUsers: { [number]: boolean } = {}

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
	return string.format("warn-%d-%d", os.time(), math.random(1, 0x7FFFFFFF))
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

local function makeRecord(recordType: string, userId: number, moderatorId: number,
	reason: any, source: any): any
	local text = type(reason) == "string" and reason or "Kein Grund angegeben."
	if text == "" then
		text = "Kein Grund angegeben."
	end
	return {
		Id = newId(),
		Type = recordType,
		UserId = userId,
		ModeratorId = moderatorId,
		Reason = Util.truncate(text, MAX_REASON),
		Timestamp = os.time(),
		ExpiresAt = nil,
		Source = normalizeSource(source),
	}
end

local function isValidRecord(record: any, userId: number): boolean
	return type(record) == "table"
		and record.Type == "Warn"
		and type(record.UserId) == "number" and record.UserId == userId
		and type(record.Timestamp) == "number"
		and type(record.Reason) == "string"
end

local function publish(record: any)
	local eventService = getService("EventService")
	if eventService ~= nil then
		pcall(function()
			eventService:Fire(Constants.Events.ModerationAction, { action = record })
		end)
	end
	if framework ~= nil and framework.Log ~= nil then
		framework.Log:Write("Admin", "Info", "WarnService",
			string.format("Verwarnung gegen UserId %d: %s", record.UserId, record.Reason),
			{ userId = record.UserId, moderatorId = record.ModeratorId, source = record.Source })
	end
end

local function canTarget(moderatorId: number, userId: number, permission: string): (boolean, string?)
	if moderatorId == 0 then
		return true
	end
	local permissionService = getService("PermissionService")
	if permissionService == nil then
		return false, "Das Berechtigungssystem ist nicht verfügbar."
	end
	local okPermission, allowed = pcall(function()
		return permissionService:Has(moderatorId, permission)
	end)
	if not okPermission or allowed ~= true then
		return false, "Dir fehlt die Berechtigung " .. permission .. "."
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

local function rememberUser(userId: number)
	if knownUsers[userId] then
		return
	end
	local count = 0
	for _ in pairs(knownUsers) do
		count += 1
	end
	if count >= MAX_KNOWN_USERS then
		return
	end
	knownUsers[userId] = true
end

local function notifyPlayer(userId: number, reason: string)
	local player = Players:GetPlayerByUserId(userId)
	local remote = getService("RemoteService")
	if player ~= nil and player.Parent ~= nil and remote ~= nil then
		pcall(function()
			remote:Push(player, Constants.Channels.Toast, {
				kind = "warning",
				title = "Verwarnung",
				message = Util.truncate(reason, 300),
			})
		end)
	end
end

function WarnService:Init(currentFramework: any)
	framework = currentFramework
	knownUsers = {}
end

function WarnService:Start()
	if framework ~= nil and framework.Log ~= nil then
		framework.Log:Info("WarnService", "Warnungsspeicher bereit", { store = STORE })
	end
end

function WarnService:Warn(moderatorId: any, userId: any, reason: any, source: any): (boolean, string)
	local targetId = resolveUserId(userId)
	if targetId == nil then
		return false, "Ungültiges Ziel."
	end
	local modId = normalizeModeratorId(moderatorId)
	if modId == nil then
		return false, "Ungültige Moderator-ID."
	end
	local allowed, denyReason = canTarget(modId, targetId, Constants.Permissions.ModerationWarn)
	if not allowed then
		return false, denyReason or "Keine Berechtigung."
	end

	local dataService = getService("DataService")
	if dataService == nil then
		return false, "Der Datenspeicher ist nicht verfügbar."
	end

	local record = makeRecord("Warn", targetId, modId, reason, source)
	local ok, err = pcall(function()
		return dataService:Update(STORE, tostring(targetId), function(old: any)
			local list = type(old) == "table" and old or {}
			local clean = {}
			for _, entry in ipairs(list) do
				if isValidRecord(entry, targetId) then
					table.insert(clean, Util.deepCopy(entry))
				end
			end
			table.insert(clean, record)
			while #clean > MAX_WARNINGS_PER_USER do
				table.remove(clean, 1)
			end
			return clean
		end)
	end)
	if not ok then
		return false, "Verwarnung konnte nicht gespeichert werden: " .. tostring(err)
	end

	rememberUser(targetId)
	addHistory(record)
	publish(record)
	notifyPlayer(targetId, record.Reason)
	return true, "Verwarnung gespeichert für UserId " .. tostring(targetId) .. "."
end

function WarnService:GetWarnings(userId: any): { any }
	local targetId = normalizeUserId(userId)
	if targetId == nil then
		return {}
	end
	local dataService = getService("DataService")
	if dataService == nil then
		return {}
	end
	local ok, okFetched, stored = pcall(function()
		return dataService:Get(STORE, tostring(targetId))
	end)
	-- DataService:Get liefert (erfolgreich, wert)
	ok = ok and okFetched == true
	if not ok or type(stored) ~= "table" then
		return {}
	end
	local result = {}
	for _, entry in ipairs(stored) do
		if isValidRecord(entry, targetId) then
			table.insert(result, Util.deepCopy(entry))
		end
		if #result >= MAX_WARNINGS_PER_USER then
			break
		end
	end
	return result
end

-- Verwarnte UserIds dieser Session (für GetModeration "Warnings").
function WarnService:GetWarnedUsers(): { number }
	local result = {}
	for userId in pairs(knownUsers) do
		table.insert(result, userId)
	end
	table.sort(result)
	return result
end

-- Aggregierte Warnungen aller in dieser Session bekannten Nutzer.
function WarnService:GetAllWarnings(): { any }
	local result = {}
	for _, userId in ipairs(self:GetWarnedUsers()) do
		for _, record in ipairs(self:GetWarnings(userId)) do
			table.insert(result, record)
			if #result >= 500 then
				return result
			end
		end
	end
	table.sort(result, function(left, right)
		return (tonumber(left.Timestamp) or 0) > (tonumber(right.Timestamp) or 0)
	end)
	return result
end

function WarnService:ClearWarnings(moderatorId: any, userId: any, source: any): (boolean, string)
	local targetId = resolveUserId(userId)
	if targetId == nil then
		return false, "Ungültiges Ziel."
	end
	local modId = normalizeModeratorId(moderatorId)
	if modId == nil then
		return false, "Ungültige Moderator-ID."
	end
	local allowed, denyReason = canTarget(modId, targetId, Constants.Permissions.ModerationWarn)
	if not allowed then
		return false, denyReason or "Keine Berechtigung."
	end

	local dataService = getService("DataService")
	if dataService == nil then
		return false, "Der Datenspeicher ist nicht verfügbar."
	end
	local removed = false
	pcall(function()
		removed = dataService:Remove(STORE, tostring(targetId))
	end)
	if removed ~= true then
		return false, "Die Verwarnungen konnten nicht gelöscht werden."
	end
	knownUsers[targetId] = nil

	local record = makeRecord("Warn", targetId, modId, "Verwarnungen wurden zurückgesetzt.", source)
	addHistory(record)
	publish(record)
	return true, "Verwarnungen für UserId " .. tostring(targetId) .. " gelöscht."
end

function WarnService:Destroy()
	table.clear(knownUsers)
	framework = nil
end

return WarnService
