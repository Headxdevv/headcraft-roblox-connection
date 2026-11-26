--!nonstrict
-- HistoryService: zentraler, begrenzter Verlauf aller Moderationsaktionen.
-- Registriert zusätzlich die Request-Aktionen GetPlayerProfile und
-- GetModeration für die Admin-Oberfläche. Client-Argumente werden hier
-- erneut geprüft, auch wenn RemoteService schon validiert und Rechte prüft.

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Headcraft.Shared
local Constants = require(Shared.Constants)
local Ring = require(Shared.Utilities.Ring)
local Util = require(Shared.Utilities.Util)

local HistoryService = {
	Name = "HistoryService",
	Dependencies = { "DataService", "EventService" },
}

local STORE = "Headcraft_History"
local KEY_RECENT = "Recent"
local CAPACITY = 1000
local DISK_CAPACITY = 500
local DEFAULT_LIMIT = 100
local MAX_LIMIT = 500
local MAX_REASON = 500

local framework: any
local ring = Ring.new(CAPACITY)

local ALLOWED_TYPES = {
	Ban = true, TempBan = true, Unban = true,
	Warn = true, Kick = true, Mute = true, Unmute = true,
}
local ALLOWED_SOURCE = { Command = true, AntiCheat = true, Backend = true, UI = true }
local ALLOWED_KINDS = { Bans = true, Warnings = true, Mutes = true, History = true }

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
	return string.format("history-%d-%d", os.time(), math.random(1, 0x7FFFFFFF))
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

local function normalizeSource(value: any): string
	if type(value) == "string" and ALLOWED_SOURCE[value] then
		return value
	end
	return "Command"
end

local function sanitizeRecord(record: any): any?
	if type(record) ~= "table" or not ALLOWED_TYPES[record.Type] then
		return nil
	end
	local userId = normalizeUserId(record.UserId)
	local moderatorId = record.ModeratorId
	if userId == nil then
		return nil
	end
	if type(moderatorId) ~= "number" or moderatorId < 0 or moderatorId % 1 ~= 0 then
		moderatorId = 0
	end
	local timestamp = type(record.Timestamp) == "number" and record.Timestamp or os.time()
	local expiresAt = type(record.ExpiresAt) == "number" and record.ExpiresAt or nil
	local reason = type(record.Reason) == "string" and record.Reason or "Kein Grund angegeben."
	return {
		Id = type(record.Id) == "string" and record.Id or newId(),
		Type = record.Type,
		UserId = userId,
		ModeratorId = moderatorId,
		Reason = Util.truncate(reason, MAX_REASON),
		Timestamp = timestamp,
		ExpiresAt = expiresAt,
		Source = normalizeSource(record.Source),
	}
end

local function clampLimit(limit: any): number
	if type(limit) ~= "number" or limit ~= limit then
		return DEFAULT_LIMIT
	end
	return math.clamp(math.floor(limit), 1, MAX_LIMIT)
end

function HistoryService:Init(currentFramework: any)
	framework = currentFramework
	ring = Ring.new(CAPACITY)
end

function HistoryService:Start()
	local dataService = getService("DataService")
	if dataService ~= nil then
		local ok, okFetched, stored = pcall(function()
			return dataService:Get(STORE, KEY_RECENT)
		end)
		-- DataService:Get liefert (erfolgreich, wert)
		ok = ok and okFetched == true
		if ok and type(stored) == "table" then
			local starting = math.max(0, #stored - CAPACITY + 1)
			for index = starting, #stored do
				local record = sanitizeRecord(stored[index])
				if record ~= nil then
					ring:Push(record)
				end
			end
		end
	end

	local remote = getService("RemoteService")
	if remote == nil then
		if framework ~= nil and framework.Log ~= nil then
			framework.Log:Warn("HistoryService", "RemoteService fehlt – Moderations-Requests sind deaktiviert.")
		end
		return
	end

	remote:OnRequest("GetPlayerProfile", Constants.Permissions.AdminPanel, function(player: Player, args: any)
		return self:_getPlayerProfile(player, args)
	end)
	remote:OnRequest("GetModeration", Constants.Permissions.ModerationViewHistory, function(player: Player, args: any)
		return self:_getModeration(player, args)
	end)

	if framework ~= nil and framework.Log ~= nil then
		framework.Log:Info("HistoryService", "Moderations-Requests registriert", { store = STORE, capacity = CAPACITY })
	end
end

function HistoryService:Add(record: any): boolean
	local clean = sanitizeRecord(record)
	if clean == nil then
		return false
	end
	ring:Push(clean)

	local dataService = getService("DataService")
	if dataService ~= nil then
		pcall(function()
			dataService:Update(STORE, KEY_RECENT, function(old: any)
				local list = type(old) == "table" and old or {}
				local result = {}
				for _, entry in ipairs(list) do
					local existing = sanitizeRecord(entry)
					if existing ~= nil then
						table.insert(result, existing)
					end
				end
				table.insert(result, clean)
				while #result > DISK_CAPACITY do
					table.remove(result, 1)
				end
				return result
			end)
		end)
	end
	return true
end

function HistoryService:Get(userId: any, limit: any): { any }
	local id = normalizeUserId(userId)
	if id == nil then
		return {}
	end
	local max = clampLimit(limit)
	local result = {}
	for _, entry in ipairs(ring:ToArray(true)) do
		if entry.UserId == id then
			table.insert(result, Util.deepCopy(entry))
			if #result >= max then
				break
			end
		end
	end
	return result
end

function HistoryService:GetRecent(limit: any): { any }
	local max = clampLimit(limit)
	local result = {}
	for _, entry in ipairs(ring:ToArray(true)) do
		table.insert(result, Util.deepCopy(entry))
		if #result >= max then
			break
		end
	end
	return result
end

function HistoryService:Clear(moderatorId: any): boolean
	local modId = normalizeUserId(moderatorId)
	if moderatorId ~= 0 and modId == nil then
		return false
	end
	if modId ~= nil and modId > 0 then
		local permissionService = getService("PermissionService")
		if permissionService == nil then
			return false
		end
		local ok, allowed = pcall(function()
			return permissionService:Has(modId, Constants.Permissions.LogsManage)
		end)
		if not ok or allowed ~= true then
			return false
		end
	end

	ring:Clear()
	local dataService = getService("DataService")
	if dataService ~= nil then
		pcall(function()
			dataService:Remove(STORE, KEY_RECENT)
		end)
	end
	if framework ~= nil and framework.Log ~= nil then
		framework.Log:Write("Admin", "Info", "HistoryService", "Moderationsverlauf wurde geleert.", {
			moderatorId = modId or 0,
		})
	end
	return true
end

local function errorResult(message: string): any
	return { ok = false, error = message }
end

function HistoryService:_getPlayerProfile(_player: Player, args: any): any
	if type(args) ~= "table" then
		return errorResult("Ungültige Argumente.")
	end
	local userId = resolveUserId(args.userId)
	if userId == nil then
		return errorResult("Ungültige UserId.")
	end

	local session = nil
	local playerService = getService("PlayerService")
	if playerService ~= nil and type(playerService.GetSession) == "function" then
		local ok, value = pcall(function()
			return playerService:GetSession(userId)
		end)
		if ok and type(value) == "table" then
			session = value
		end
	end
	if session == nil then
		local player = Players:GetPlayerByUserId(userId)
		local name = player ~= nil and player.Name or nil
		if name == nil then
			local okName, value = pcall(function()
				return Players:GetNameFromUserIdAsync(userId)
			end)
			if okName and type(value) == "string" then
				name = value
			end
		end
		session = {
			userId = userId,
			name = name or ("UserId " .. tostring(userId)),
			displayName = player ~= nil and player.DisplayName or name or "Unbekannt",
			joinedAt = nil,
			accountAge = player ~= nil and player.AccountAge or nil,
			ping = nil,
			frozen = false,
			muted = false,
		}
	end

	local muteService = getService("MuteService")
	if muteService ~= nil and type(muteService.IsMuted) == "function" then
		local okMuted, value = pcall(function()
			return muteService:IsMuted(userId)
		end)
		if okMuted then
			session.muted = value == true
		end
	end

	local rank = "Player"
	local permissionService = getService("PermissionService")
	if permissionService ~= nil then
		local okRank, value = pcall(function()
			return permissionService:GetRank(userId)
		end)
		if okRank and type(value) == "table" and type(value.Name) == "string" then
			rank = value.Name
		end
	end
	session.rank = rank

	local warnings = {}
	local warnService = getService("WarnService")
	if warnService ~= nil and type(warnService.GetWarnings) == "function" then
		local okWarnings, value = pcall(function()
			return warnService:GetWarnings(userId)
		end)
		if okWarnings and type(value) == "table" then
			warnings = value
		end
	end

	local bans = {}
	local banService = getService("BanService")
	if banService ~= nil and type(banService.CheckBan) == "function" then
		local okBan, value = pcall(function()
			return banService:CheckBan(userId)
		end)
		if okBan and type(value) == "table" then
			table.insert(bans, value)
		end
	end

	local detections = {}
	local detectionManager = getService("DetectionManager")
	if detectionManager ~= nil and type(detectionManager.GetRecent) == "function" then
		local okDetections, value = pcall(function()
			return detectionManager:GetRecent(50, userId)
		end)
		if okDetections and type(value) == "table" then
			for _, detection in ipairs(value) do
				if type(detection) == "table" and detection.UserId == userId then
					table.insert(detections, detection)
					if #detections >= 50 then
						break
					end
				end
			end
		end
	end

	local riskScore = 0
	local riskManager = getService("RiskManager")
	if riskManager ~= nil and type(riskManager.Get) == "function" then
		local okRisk, value = pcall(function()
			return riskManager:Get(userId)
		end)
		if okRisk and type(value) == "number" then
			riskScore = value
		end
	end

	return {
		session = session,
		rank = rank,
		warnings = warnings,
		bans = bans,
		history = self:Get(userId, 50),
		detections = detections,
		riskScore = riskScore,
		muted = session.muted == true,
	}
end

function HistoryService:_getModeration(_player: Player, args: any): any
	if type(args) ~= "table" or type(args.kind) ~= "string" or not ALLOWED_KINDS[args.kind] then
		return errorResult("Unbekannte Moderationskategorie.")
	end
	local kind = args.kind
	local source = {}

	if kind == "Bans" then
		local banService = getService("BanService")
		if banService ~= nil and type(banService.GetActiveBans) == "function" then
			local ok, value = pcall(function()
				return banService:GetActiveBans()
			end)
			if ok and type(value) == "table" then
				source = value
			end
		end
	elseif kind == "Warnings" then
		local warnService = getService("WarnService")
		if warnService ~= nil and type(warnService.GetAllWarnings) == "function" then
			local ok, value = pcall(function()
				return warnService:GetAllWarnings()
			end)
			if ok and type(value) == "table" then
				source = value
			end
		end
	elseif kind == "Mutes" then
		local muteService = getService("MuteService")
		if muteService ~= nil and type(muteService.GetMutes) == "function" then
			local ok, value = pcall(function()
				return muteService:GetMutes()
			end)
			if ok and type(value) == "table" then
				source = value
			end
		end
	else
		source = self:GetRecent(200)
	end

	local records = {}
	for _, entry in ipairs(source) do
		if type(entry) == "table" then
			table.insert(records, Util.deepCopy(entry))
			if #records >= MAX_LIMIT then
				break
			end
		end
	end
	table.sort(records, function(left, right)
		return (tonumber(left.Timestamp) or 0) > (tonumber(right.Timestamp) or 0)
	end)
	return { kind = kind, records = records }
end

function HistoryService:Destroy()
	ring:Clear()
	framework = nil
end

return HistoryService
