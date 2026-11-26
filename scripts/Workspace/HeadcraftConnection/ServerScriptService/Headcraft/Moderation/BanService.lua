--!nonstrict
-- BanService: persistente Bans über DataService und zusätzlich über die
-- Roblox-Ban-API. CheckBan wird von PlayerService beim Join verwendet.
-- Alle Aktionen erzeugen einen ModerationRecord, landen in der History und
-- feuern das ModerationAction-Event.

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Headcraft.Shared
local Constants = require(Shared.Constants)
local Ring = require(Shared.Utilities.Ring)
local Util = require(Shared.Utilities.Util)

local BanService = {
	Name = "BanService",
	Dependencies = { "DataService", "EventService" },
}

local STORE = "Headcraft_Bans"
local MAX_ACTIVE_CACHE = 500
local MAX_REASON = 500
local MAX_API_REASON = 200
local MAX_DURATION = 315360000 -- 10 Jahre; gröbere Werte sind Eingabefehler.

local framework: any
local activeRing = Ring.new(MAX_ACTIVE_CACHE)
local activeByUser: { [number]: any } = {}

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
	return string.format("ban-%d-%d", os.time(), math.random(1, 0x7FFFFFFF))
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

-- Offline-Ziele dürfen zusätzlich als Name übergeben werden (Auflösung serverseitig).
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

local ALLOWED_SOURCE = {
	Command = true, AntiCheat = true, Backend = true, UI = true,
}

local function normalizeSource(value: any): string
	if type(value) == "string" and ALLOWED_SOURCE[value] then
		return value
	end
	return "Command"
end

local function makeRecord(recordType: string, userId: number, moderatorId: number,
	reason: any, expiresAt: number?, source: any): any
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
		ExpiresAt = expiresAt,
		Source = normalizeSource(source),
	}
end

local function copyRecord(record: any): any
	if type(record) ~= "table" then
		return nil
	end
	return Util.deepCopy(record)
end

local function isValidStoredRecord(record: any, userId: number): boolean
	return type(record) == "table"
		and (record.Type == "Ban" or record.Type == "TempBan")
		and type(record.UserId) == "number" and record.UserId == userId
		and type(record.Timestamp) == "number"
end

local function isExpired(record: any): boolean
	return type(record.ExpiresAt) == "number" and record.ExpiresAt <= os.time()
end

local function publish(record: any)
	local eventService = getService("EventService")
	if eventService ~= nil then
		pcall(function()
			eventService:Fire(Constants.Events.ModerationAction, { action = record })
		end)
	end
	if framework ~= nil and framework.Log ~= nil then
		framework.Log:Write("Admin", "Info", "BanService",
			string.format("%s gegen UserId %d: %s", tostring(record.Type), record.UserId, tostring(record.Reason)),
			{ userId = record.UserId, moderatorId = record.ModeratorId, source = record.Source })
	end
end

local function canTarget(moderatorId: number, userId: number, permission: string): (boolean, string?)
	if moderatorId == 0 then
		return true -- Systemaktion (Backend/AntiCheat) läuft ohne Spieler-Kontext.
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

local function notifyPlayer(userId: number, record: any)
	local player = Players:GetPlayerByUserId(userId)
	if player == nil or player.Parent == nil then
		return
	end
	if record.Type == "Unban" then
		return
	end
	local reason = Util.truncate(record.Reason, 200)
	local message = record.Type == "TempBan"
		and ("Du bist temporär gebannt.\nGrund: " .. reason)
		or ("Du bist von diesem Server gebannt.\nGrund: " .. reason)
	pcall(function()
		player:Kick(message)
	end)
end

local function callRobloxBan(userId: number, duration: number?, reason: string): (boolean, string?)
	if type(Players.BanAsync) ~= "function" then
		return true, "Die Roblox-Ban-API ist auf dieser Experience nicht verfügbar."
	end
	local params = {
		UserIds = { userId },
		ApplyToUniverse = true,
		Duration = (type(duration) == "number" and duration > 0) and math.floor(duration) or -1, -- -1 = permanent (Roblox Ban API)
		DisplayReason = Util.truncate(reason, MAX_API_REASON),
		PrivateReason = Util.truncate(reason, MAX_API_REASON),
		ExcludeAltAccounts = false,
	}
	local ok, err = pcall(function()
		return Players:BanAsync(params)
	end)
	if not ok then
		return false, tostring(err)
	end
	return true, nil
end

local function callRobloxUnban(userId: number): (boolean, string?)
	if type(Players.UnbanAsync) ~= "function" then
		return true, "Die Roblox-Ban-API ist auf dieser Experience nicht verfügbar."
	end
	local ok, err = pcall(function()
		return Players:UnbanAsync({ UserIds = { userId }, ApplyToUniverse = true })
	end)
	if not ok then
		return false, tostring(err)
	end
	return true, nil
end

function BanService:Init(currentFramework: any)
	framework = currentFramework
	activeRing = Ring.new(MAX_ACTIVE_CACHE)
	activeByUser = {}
end

function BanService:Start()
	if framework ~= nil and framework.Log ~= nil then
		framework.Log:Info("BanService", "Ban-Speicher bereit", { store = STORE, cache = MAX_ACTIVE_CACHE })
	end
end

-- Gibt den aktiven Ban zurück. Abgelaufene TempBans gelten als nicht aktiv.
function BanService:CheckBan(userId: number): any?
	local id = normalizeUserId(userId)
	if id == nil then
		return nil
	end

	local cached = activeByUser[id]
	if cached ~= nil then
		if isExpired(cached) then
			activeByUser[id] = nil
			return nil
		end
		return copyRecord(cached)
	end

	local dataService = getService("DataService")
	if dataService == nil then
		if framework ~= nil and framework.Log ~= nil then
			framework.Log:Warn("BanService", "DataService fehlt – Bancheck übersprungen", { userId = id })
		end
		return nil
	end

	local ok, okFetched, stored = pcall(function()
		return dataService:Get(STORE, tostring(id))
	end)
	-- DataService:Get liefert (erfolgreich, wert)
	ok = ok and okFetched == true
	if not ok then
		if framework ~= nil and framework.Log ~= nil then
			framework.Log:Warn("BanService", "Bancheck fehlgeschlagen", { userId = id, error = tostring(stored) })
		end
		return nil
	end
	if not isValidStoredRecord(stored, id) or isExpired(stored) then
		return nil
	end

	activeByUser[id] = stored
	activeRing:Push(stored)
	return copyRecord(stored)
end

-- Alle in dieser Session bekannten, noch aktiven Bans (neueste zuerst).
function BanService:GetActiveBans(): { any }
	local result = {}
	local seen = {}
	for _, record in ipairs(activeRing:ToArray(true)) do
		local id = type(record.UserId) == "number" and record.UserId or nil
		if id ~= nil and not seen[id] and isValidStoredRecord(record, id) and not isExpired(record) then
			seen[id] = true
			local copy = copyRecord(record)
			if copy ~= nil then
				table.insert(result, copy)
			end
		end
		if #result >= MAX_ACTIVE_CACHE then
			break
		end
	end
	return result
end

-- Bekannte Ban-Einträge eines Users aus dem Session-Cache (neueste zuerst).
function BanService:GetBans(userId: number): { any }
	local id = normalizeUserId(userId)
	if id == nil then
		return {}
	end
	local record = activeByUser[id]
	if record == nil or isExpired(record) then
		return {}
	end
	local copy = copyRecord(record)
	return copy ~= nil and { copy } or {}
end

function BanService:Ban(moderatorId: any, userId: any, reason: any,
	durationSeconds: number?, source: any): (boolean, string)
	local targetId = resolveUserId(userId)
	if targetId == nil then
		return false, "Ungültiges Ziel."
	end
	local modId = normalizeModeratorId(moderatorId)
	if modId == nil then
		return false, "Ungültige Moderator-ID."
	end

	local duration: number? = nil
	if durationSeconds ~= nil then
		if type(durationSeconds) ~= "number" or durationSeconds ~= durationSeconds
			or durationSeconds <= 0 or durationSeconds > MAX_DURATION then
			return false, "Ungültige Ban-Dauer."
		end
		duration = math.floor(durationSeconds)
	end

	if modId == targetId then
		return false, "Du kannst dich nicht selbst bannen."
	end
	local allowed, denyReason = canTarget(modId, targetId, Constants.Permissions.PlayerBan)
	if not allowed then
		return false, denyReason or "Keine Berechtigung."
	end

	local now = os.time()
	local expiresAt = duration ~= nil and now + duration or nil
	local record = makeRecord(duration ~= nil and "TempBan" or "Ban", targetId, modId, reason, expiresAt, source)

	local dataService = getService("DataService")
	if dataService == nil then
		return false, "Der Datenspeicher ist nicht verfügbar."
	end
	local saved = false
	pcall(function()
		saved = dataService:Set(STORE, tostring(targetId), record)
	end)
	if saved ~= true then
		if framework ~= nil and framework.Log ~= nil then
			framework.Log:Error("BanService", "Ban konnte nicht gespeichert werden", { userId = targetId })
		end
		return false, "Der Ban konnte nicht gespeichert werden."
	end

	activeByUser[targetId] = record
	activeRing:Push(record)

	local apiOk, apiError = callRobloxBan(targetId, duration, record.Reason)
	if not apiOk and framework ~= nil and framework.Log ~= nil then
		framework.Log:Warn("BanService", "Roblox-Ban-API abgelehnt – lokaler Ban bleibt aktiv", {
			userId = targetId, error = apiError,
		})
	end

	addHistory(record)
	publish(record)
	notifyPlayer(targetId, record)

	local label = duration ~= nil and ("Temporär gebannt (" .. Util.formatDuration(duration) .. ")") or "Permanent gebannt"
	return true, label .. ": UserId " .. tostring(targetId) .. "."
end

function BanService:Unban(moderatorId: any, userId: any, reason: any, source: any): (boolean, string)
	local targetId = resolveUserId(userId)
	if targetId == nil then
		return false, "Ungültiges Ziel."
	end
	local modId = normalizeModeratorId(moderatorId)
	if modId == nil then
		return false, "Ungültige Moderator-ID."
	end
	local allowed, denyReason = canTarget(modId, targetId, Constants.Permissions.PlayerBan)
	if not allowed then
		return false, denyReason or "Keine Berechtigung."
	end
	-- Nicht gebannt: trotzdem bei Roblox aufheben (Ban kann im Creator Hub gesetzt worden sein),
	-- aber ehrlich melden, dass Headcraft keinen aktiven Ban kannte.
	if self:CheckBan(targetId) == nil then
		local apiOk = callRobloxUnban(targetId)
		return false, "Spieler " .. tostring(targetId) .. " ist nicht gebannt"
			.. (apiOk and " (ein eventueller Roblox-Ban wurde trotzdem aufgehoben)." or ".")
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
		return false, "Der Ban konnte nicht entfernt werden."
	end

	activeByUser[targetId] = nil

	local apiOk, apiError = callRobloxUnban(targetId)
	if not apiOk and framework ~= nil and framework.Log ~= nil then
		framework.Log:Warn("BanService", "Roblox-Unban-API abgelehnt", { userId = targetId, error = apiError })
	end

	local record = makeRecord("Unban", targetId, modId, reason, nil, source)
	addHistory(record)
	publish(record)
	return true, "Ban für UserId " .. tostring(targetId) .. " aufgehoben."
end

function BanService:Destroy()
	activeRing:Clear()
	table.clear(activeByUser)
	framework = nil
end

return BanService
