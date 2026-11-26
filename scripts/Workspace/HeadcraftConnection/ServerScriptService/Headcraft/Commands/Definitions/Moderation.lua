--!nonstrict
-- Moderationsauswertungen. Die Commands lesen ausschließlich über die
-- öffentlichen APIs der Moderationsdienste und bauen keine History-Einträge
-- selbst. Rechte und Zielprüfung laufen serverseitig.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Headcraft.Shared
local Constants = require(Shared.Constants)
local Util = require(Shared.Utilities.Util)

local Definitions = {}
local MAX_RECORDS = 200
local ALLOWED_KINDS = { Bans = true, Warnings = true, Mutes = true, History = true }

local function tryService(context: any, name: string): any?
	if type(context) ~= "table" or type(context.Framework) ~= "table" then
		return nil
	end
	local framework = context.Framework
	if type(framework.TryGetService) ~= "function" then
		return nil
	end
	local ok, service = pcall(framework.TryGetService, framework, name)
	if ok then
		return service
	end
	return nil
end

local function userIdOf(value: any): number?
	if typeof(value) == "Instance" and value:IsA("Player") then
		local id = value.UserId
		if type(id) == "number" and id % 1 == 0 and id > 0 then
			return id
		end
		return nil
	end
	if type(value) == "number" and value % 1 == 0 and value > 0 then
		return value
	end
	if type(value) == "table" then
		local id = value.UserId
		if type(id) == "number" and id % 1 == 0 and id > 0 then
			return id
		end
	end
	return nil
end

local function labelOf(value: any): string
	local id = userIdOf(value)
	local name = "Unbekannt"
	if typeof(value) == "Instance" and value:IsA("Player") then
		name = value.Name
	elseif type(value) == "table" and type(value.Name) == "string" then
		name = value.Name
	end
	if id ~= nil then
		return name .. " (" .. tostring(id) .. ")"
	end
	return name
end

local function executorIdOf(context: any): number?
	if type(context) ~= "table" then
		return nil
	end
	local id = userIdOf(context.ExecutorId)
	if id ~= nil then
		return id
	end
	return userIdOf(context.Executor)
end

local function canTarget(context: any, executorId: number, targetId: number): (boolean, string?)
	local checker = type(context) == "table" and context.PermissionChecker or nil
	if checker ~= nil and type(checker.CanTarget) == "function" then
		local ok, allowed, err = pcall(checker.CanTarget, checker, executorId, targetId)
		if ok then
			return allowed == true, type(err) == "string" and err or nil
		end
	end
	local permissionService = tryService(context, "PermissionService")
	if permissionService ~= nil and type(permissionService.CanTarget) == "function" then
		local ok, allowed = pcall(permissionService.CanTarget, permissionService, executorId, targetId)
		if ok then
			return allowed == true, "Du darfst dieses Ziel nicht einsehen."
		end
	end
	return false, "Das Berechtigungssystem ist nicht verfügbar."
end

local function clampedLimit(value: any, fallback: number, maximum: number): number
	if type(value) ~= "number" or value ~= value then
		return fallback
	end
	return math.clamp(math.floor(value), 1, maximum)
end

local function formatTimestamp(value: any): string
	if type(value) ~= "number" then
		return "unbekannt"
	end
	local ok, text = pcall(os.date, "!%Y-%m-%d %H:%M:%S", value)
	if ok and type(text) == "string" then
		return text
	end
	return tostring(value)
end

local function formatRecord(record: any): string
	if type(record) ~= "table" then
		return "Ungültiger Eintrag."
	end
	local text = tostring(record.Type) .. " | " .. formatTimestamp(record.Timestamp)
		.. " | Mod " .. tostring(record.ModeratorId)
		.. " | " .. Util.truncate(tostring(record.Reason or "Kein Grund angegeben."), 80)
	if type(record.ExpiresAt) == "number" then
		text = text .. " | bis " .. formatTimestamp(record.ExpiresAt)
	end
	return text
end

local function formatRecords(records: { any }, heading: string, dataKey: string): (boolean, string, any)
	local lines: { string } = {}
	for _, record in ipairs(records) do
		if #lines >= 25 then
			break
		end
		table.insert(lines, formatRecord(record))
	end
	local message = heading .. ": " .. tostring(#records) .. " Eintrag/Einträge."
	if #lines > 0 then
		message = message .. "\n" .. table.concat(lines, "\n")
	end
	local data = {}
	data[dataKey] = records
	return true, Util.truncate(message, 500), data
end

Definitions[#Definitions + 1] = {
	Name = "viewhistory",
	Aliases = { "vh" },
	Category = "Moderation",
	Description = "Zeigt den Moderationsverlauf eines Spielers.",
	Permission = Constants.Permissions.ModerationViewHistory,
	Args = {
		{ Name = "target", Type = "player", Required = true, Description = "Spieler oder UserId" },
		{ Name = "limit", Type = "integer", Required = false, Default = 50, Description = "Anzahl (1–200)" },
	},
	Run = function(context: any, args: any)
		local executorId = executorIdOf(context)
		local targetId = userIdOf(args.target)
		if executorId == nil or targetId == nil then
			return false, "Ungültige Spielerkennung."
		end
		local allowed, err = canTarget(context, executorId, targetId)
		if not allowed then
			return false, err or "Ziel abgelehnt."
		end
		local history = tryService(context, "HistoryService")
		if history == nil or type(history.Get) ~= "function" then
			return false, "HistoryService ist nicht verfügbar."
		end
		local limit = clampedLimit(args.limit, 50, MAX_RECORDS)
		local ok, records = pcall(history.Get, history, targetId, limit)
		if not ok or type(records) ~= "table" then
			return false, "Verlauf konnte nicht gelesen werden."
		end
		local applied, message, data = formatRecords(records,
			"Verlauf von " .. labelOf(args.target), "records")
		return applied, message, data
	end,
}

Definitions[#Definitions + 1] = {
	Name = "viewwarnings",
	Aliases = { "vw" },
	Category = "Moderation",
	Description = "Zeigt alle Verwarnungen eines Spielers.",
	Permission = Constants.Permissions.ModerationViewHistory,
	Args = {
		{ Name = "target", Type = "player", Required = true, Description = "Spieler oder UserId" },
	},
	Run = function(context: any, args: any)
		local executorId = executorIdOf(context)
		local targetId = userIdOf(args.target)
		if executorId == nil or targetId == nil then
			return false, "Ungültige Spielerkennung."
		end
		local allowed, err = canTarget(context, executorId, targetId)
		if not allowed then
			return false, err or "Ziel abgelehnt."
		end
		local warningsService = tryService(context, "WarnService")
		if warningsService == nil or type(warningsService.GetWarnings) ~= "function" then
			return false, "WarnService ist nicht verfügbar."
		end
		local ok, records = pcall(warningsService.GetWarnings, warningsService, targetId)
		if not ok or type(records) ~= "table" then
			return false, "Verwarnungen konnten nicht gelesen werden."
		end
		local applied, message, data = formatRecords(records,
			"Verwarnungen von " .. labelOf(args.target), "warnings")
		return applied, message, data
	end,
}

Definitions[#Definitions + 1] = {
	Name = "viewprofile",
	Aliases = { "vp" },
	Category = "Moderation",
	Description = "Bündelt Sitzung, Rang, Bans, Mutes, Risiko und Verlauf eines Spielers.",
	Permission = Constants.Permissions.AdminPanel,
	Args = {
		{ Name = "target", Type = "player", Required = true, Description = "Spieler oder UserId" },
	},
	Run = function(context: any, args: any)
		local executorId = executorIdOf(context)
		local targetId = userIdOf(args.target)
		if executorId == nil or targetId == nil then
			return false, "Ungültige Spielerkennung."
		end
		local allowed, err = canTarget(context, executorId, targetId)
		if not allowed then
			return false, err or "Ziel abgelehnt."
		end

		local function read(serviceName, method, ...)
			local service = tryService(context, serviceName)
			if service == nil or type(service[method]) ~= "function" then
				return nil
			end
			local ok, value = pcall(service[method], service, ...)
			if ok then
				return value
			end
			return nil
		end

		local session = read("PlayerService", "GetSession", targetId)
		if type(session) ~= "table" then
			local targetName = "Unbekannt"
			if typeof(args.target) == "Instance" and args.target:IsA("Player") then
				targetName = args.target.Name
			elseif type(args.target) == "table" and type(args.target.Name) == "string" then
				targetName = args.target.Name
			end
			session = {
				userId = targetId,
				name = targetName,
				displayName = targetName,
				joinedAt = nil,
				accountAge = nil,
				ping = nil,
				frozen = false,
				muted = false,
			}
		end

		local rank = read("PermissionService", "GetRank", targetId)
		local rankName = type(rank) == "table" and type(rank.Name) == "string" and rank.Name or "Player"
		local ban = read("BanService", "CheckBan", targetId)
		local warnings = read("WarnService", "GetWarnings", targetId)
		local history = read("HistoryService", "Get", targetId, 50)
		local detections = read("DetectionManager", "GetRecent", 50, targetId)
		local riskScore = read("RiskManager", "Get", targetId)
		local muted = read("MuteService", "IsMuted", targetId)

		if type(warnings) ~= "table" then
			warnings = {}
		end
		if type(history) ~= "table" then
			history = {}
		end
		if type(detections) ~= "table" then
			detections = {}
		end
		if type(riskScore) ~= "number" then
			riskScore = 0
		end

		local profile = {
			session = session,
			rank = rankName,
			ban = ban,
			warnings = warnings,
			history = history,
			detections = detections,
			riskScore = math.floor(riskScore),
			muted = muted == true,
		}
		local message = "Profil " .. labelOf(args.target) .. ": Rang " .. rankName
			.. ", " .. tostring(#warnings) .. " Verwarnung(en), "
			.. tostring(#history) .. " History-Eintrag(Einträge), Risiko "
			.. tostring(profile.riskScore) .. "."
		return true, Util.truncate(message, 500), profile
	end,
}

Definitions[#Definitions + 1] = {
	Name = "moderationhistory",
	Aliases = { "mh" },
	Category = "Moderation",
	Description = "Zeigt Bans, Verwarnungen, Mutes oder den Gesamtverlauf der letzten Aktionen.",
	Permission = Constants.Permissions.ModerationViewHistory,
	Args = {
		{ Name = "kind", Type = "string", Required = false, Default = "History", Description = "Bans, Warnings, Mutes oder History" },
	},
	Run = function(context: any, args: any)
		local kind = type(args.kind) == "string" and args.kind or "History"
		if not ALLOWED_KINDS[kind] then
			return false, "Unbekannte Moderationskategorie: " .. Util.truncate(kind, 40)
		end
		local records: { any } = {}
		local serviceName = "HistoryService"
		local method = "GetRecent"
		if kind == "Bans" then
			serviceName, method = "BanService", "GetActiveBans"
		elseif kind == "Warnings" then
			serviceName, method = "WarnService", "GetAllWarnings"
		elseif kind == "Mutes" then
			serviceName, method = "MuteService", "GetMutes"
		end
		local service = tryService(context, serviceName)
		if service == nil or type(service[method]) ~= "function" then
			return false, serviceName .. " ist nicht verfügbar."
		end
		local ok, source = pcall(service[method], service)
		if not ok or type(source) ~= "table" then
			return false, kind .. " konnten nicht gelesen werden."
		end
		for _, record in ipairs(source) do
			if #records >= MAX_RECORDS then
				break
			end
			if type(record) == "table" then
				table.insert(records, record)
			end
		end
		table.sort(records, function(left, right)
			return (tonumber(left.Timestamp) or 0) > (tonumber(right.Timestamp) or 0)
		end)
		local applied, message, data = formatRecords(records, "Moderation " .. kind, "records")
		return applied, message, data
	end,
}

return Definitions
