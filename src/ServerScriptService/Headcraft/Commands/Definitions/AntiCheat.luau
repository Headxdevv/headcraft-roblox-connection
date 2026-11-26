--!nonstrict
-- Anti-Cheat-Commands. Alle Dienste werden erst in Run über context.Framework
-- aufgelöst. DetectionManager/RiskManager bleiben die einzigen Schreiber ihrer
-- Daten; die Commands rufen nur deren öffentliche API auf.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Headcraft.Shared
local Constants = require(Shared.Constants)
local Util = require(Shared.Utilities.Util)

local Definitions = {}
local MAX_DETECTIONS = 200
local MAX_RISK = 10000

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
			return allowed == true, "Du darfst dieses Ziel nicht bearbeiten."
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

local function formatDetection(detection: any): string
	if type(detection) ~= "table" then
		return "Ungültige Detection."
	end
	local confidence = math.clamp(tonumber(detection.Confidence) or 0, 0, 1) * 100
	return tostring(detection.Id) .. " | " .. tostring(detection.Category)
		.. " | " .. tostring(detection.Severity)
		.. " | " .. string.format("%.0f%%", confidence)
		.. " | User " .. tostring(detection.UserId)
		.. " | " .. formatTimestamp(detection.Timestamp)
end

local function summarize(notes: { string }, successCount: number, total: number, verb: string): (boolean, string)
	local text = verb .. ": " .. tostring(successCount) .. "/" .. tostring(total) .. " erfolgreich."
	if #notes > 0 then
		text = text .. " " .. table.concat(notes, " ")
	end
	return successCount > 0, Util.truncate(text, 500)
end

Definitions[#Definitions + 1] = {
	Name = "anticheat",
	Aliases = { "ac" },
	Category = "AntiCheat",
	Description = "Zeigt den Anti-Cheat-Status oder setzt Modus und Aktivierung.",
	Permission = Constants.Permissions.AntiCheatManage,
	Args = {
		{ Name = "mode", Type = "string", Required = false, Description = "Monitor oder Enforce" },
		{ Name = "enabled", Type = "boolean", Required = false, Description = "An oder aus" },
	},
	Run = function(context: any, args: any)
		local manager = tryService(context, "DetectionManager")
		if manager == nil or type(manager.GetStatus) ~= "function" then
			return false, "DetectionManager ist nicht verfügbar."
		end
		local notes: { string } = {}
		local successCount = 0
		local total = 0
		if args.mode ~= nil then
			total += 1
			-- Groß-/Kleinschreibung egal: "monitor" / "ENFORCE" → kanonische Schreibweise
			local mode = type(args.mode) == "string" and args.mode or ""
			mode = ({ monitor = "Monitor", enforce = "Enforce" })[string.lower(mode)] or mode
			if mode ~= "Monitor" and mode ~= "Enforce" then
				table.insert(notes, "Ungültiger Modus: " .. Util.truncate(mode, 40))
			elseif type(manager.SetMode) ~= "function" then
				table.insert(notes, "Modus kann nicht gesetzt werden.")
			else
				local ok, applied, err = pcall(manager.SetMode, manager, mode)
				if ok and applied == true then
					successCount += 1
				else
					table.insert(notes, ok and tostring(err) or ("Modusfehler: " .. tostring(applied)))
				end
			end
		end
		if args.enabled ~= nil then
			total += 1
			if type(manager.SetEnabled) ~= "function" then
				table.insert(notes, "Aktivierung kann nicht gesetzt werden.")
			else
				local ok = pcall(manager.SetEnabled, manager, args.enabled == true)
				if ok then
					successCount += 1
				else
					table.insert(notes, "Aktivierung konnte nicht gesetzt werden.")
				end
			end
		end
		local statusOk, status = pcall(manager.GetStatus, manager)
		if not statusOk or type(status) ~= "table" then
			return false, "Anti-Cheat-Status konnte nicht gelesen werden."
		end
		local message = "Anti-Cheat: " .. tostring(status.Mode) .. ", "
			.. (status.Enabled == true and "aktiv" or "inaktiv")
			.. ", Module " .. tostring(#status.Modules)
			.. ", Detection-Queue " .. tostring(status.DetectionsRecent) .. "."
		if total > 0 then
			local ok, text = summarize(notes, successCount, total, "Einstellung")
			if not ok then
				return false, text
			end
			message = text .. " " .. message
		end
		return true, Util.truncate(message, 500), status
	end,
}

Definitions[#Definitions + 1] = {
	Name = "detections",
	Aliases = { "dets" },
	Category = "AntiCheat",
	Description = "Zeigt die letzten Detection-Einträge optional für einen Spieler.",
	Permission = Constants.Permissions.AntiCheatViewDetections,
	Args = {
		{ Name = "target", Type = "player", Required = false, Description = "Spieler oder UserId" },
		{ Name = "limit", Type = "integer", Required = false, Default = 25, Description = "Anzahl (1–200)" },
	},
	Run = function(_context: any, args: any)
		local manager = tryService(_context, "DetectionManager")
		if manager == nil or type(manager.GetRecent) ~= "function" then
			return false, "DetectionManager ist nicht verfügbar."
		end
		if args.limit ~= nil and (type(args.limit) ~= "number" or args.limit < 1) then
			return false, "Die Anzahl muss mindestens 1 sein."
		end
		local limit = clampedLimit(args.limit, 25, MAX_DETECTIONS)
		local targetId = userIdOf(args.target)
		if targetId ~= nil and not canTarget(_context, executorIdOf(_context) or 0, targetId) then
			return false, "Du darfst die Detections dieses Spielers nicht einsehen."
		end
		local ok, result = pcall(manager.GetRecent, manager, limit, targetId)
		if not ok or type(result) ~= "table" then
			return false, "Detections konnten nicht gelesen werden."
		end
		local lines: { string } = {}
		for _, detection in ipairs(result) do
			if #lines >= 25 then
				break
			end
			table.insert(lines, formatDetection(detection))
		end
		local message = #result .. " Detection(s)"
		if targetId ~= nil then
			message = message .. " für " .. labelOf(args.target)
		end
		message = message .. "."
		if #lines > 0 then
			message = message .. "\n" .. table.concat(lines, "\n")
		end
		return true, Util.truncate(message, 500), { detections = result }
	end,
}

Definitions[#Definitions + 1] = {
	Name = "detectioninfo",
	Aliases = { "di" },
	Category = "AntiCheat",
	Description = "Zeigt alle Felder einer Detection anhand ihrer ID.",
	Permission = Constants.Permissions.AntiCheatViewDetections,
	Args = {
		{ Name = "id", Type = "detectionId", Required = true, Description = "Detection-ID" },
	},
	Run = function(_context: any, args: any)
		local manager = tryService(_context, "DetectionManager")
		if manager == nil or type(manager.GetById) ~= "function" then
			return false, "DetectionManager ist nicht verfügbar."
		end
		local ok, detection = pcall(manager.GetById, manager, args.id)
		if not ok or type(detection) ~= "table" then
			return false, "Detection nicht gefunden."
		end
		local metadata = type(detection.Metadata) == "table" and detection.Metadata or {}
		local metadataCount = 0
		for _ in pairs(metadata) do
			metadataCount += 1
		end
		local message = formatDetection(detection)
			.. " | Risiko " .. tostring(detection.RiskScore)
			.. " | " .. tostring(metadataCount) .. " Metadaten."
		return true, Util.truncate(message, 500), detection
	end,
}

Definitions[#Definitions + 1] = {
	Name = "whitelist",
	Aliases = { "wl" },
	Category = "AntiCheat",
	Description = "Setzt oder entfernt einen Spieler auf der Anti-Cheat-Whitelist.",
	Permission = Constants.Permissions.AntiCheatManage,
	Args = {
		{ Name = "target", Type = "player", Required = true, Description = "Spieler oder UserId" },
		{ Name = "whitelisted", Type = "boolean", Required = false, Default = true, Description = "true oder false" },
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
		local manager = tryService(context, "DetectionManager")
		if manager == nil or type(manager.SetWhitelisted) ~= "function" then
			return false, "DetectionManager ist nicht verfügbar."
		end
		local whitelisted = args.whitelisted == true
		local ok, applied, reason = pcall(manager.SetWhitelisted, manager, targetId, whitelisted)
		if not ok or applied ~= true then
			return false, "Whitelist konnte nicht gesetzt werden: " .. tostring(ok and reason or applied)
		end
		return true, labelOf(args.target) .. (whitelisted
			and " wurde auf die Whitelist gesetzt."
			or " wurde von der Whitelist entfernt.")
	end,
}

Definitions[#Definitions + 1] = {
	Name = "blacklist",
	Aliases = { "bl" },
	Category = "AntiCheat",
	Description = "Setzt einen Spieler auf die Anti-Cheat-Blacklist, also außerhalb der Whitelist.",
	Permission = Constants.Permissions.AntiCheatManage,
	Args = {
		{ Name = "target", Type = "player", Required = true, Description = "Spieler oder UserId" },
		{ Name = "blacklisted", Type = "boolean", Required = false, Default = true, Description = "true oder false" },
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
		local manager = tryService(context, "DetectionManager")
		if manager == nil or type(manager.SetWhitelisted) ~= "function" then
			return false, "DetectionManager ist nicht verfügbar."
		end
		local blacklisted = args.blacklisted == true
		local ok, applied, reason = pcall(manager.SetWhitelisted, manager, targetId, not blacklisted)
		if not ok or applied ~= true then
			return false, "Blacklist konnte nicht gesetzt werden: " .. tostring(ok and reason or applied)
		end
		return true, labelOf(args.target) .. (blacklisted
			and " wurde auf die Blacklist gesetzt."
			or " wurde von der Blacklist entfernt.")
	end,
}

Definitions[#Definitions + 1] = {
	Name = "setrisk",
	Aliases = { "sr" },
	Category = "AntiCheat",
	Description = "Setzt den Risikowert eines Spielers direkt zwischen 0 und 10000.",
	Permission = Constants.Permissions.AntiCheatManage,
	Args = {
		{ Name = "target", Type = "player", Required = true, Description = "Spieler oder UserId" },
		{ Name = "score", Type = "integer", Required = true, Description = "Neuer Risikowert" },
	},
	Run = function(context: any, args: any)
		local executorId = executorIdOf(context)
		local targetId = userIdOf(args.target)
		if executorId == nil or targetId == nil then
			return false, "Ungültige Spielerkennung."
		end
		if type(args.score) ~= "number" or args.score < 0 or args.score > MAX_RISK then
			return false, "Ungültiger Risikowert – erlaubt ist 0 bis " .. MAX_RISK .. "."
		end
		local allowed, err = canTarget(context, executorId, targetId)
		if not allowed then
			return false, err or "Ziel abgelehnt."
		end
		local risk = tryService(context, "RiskManager")
		if risk == nil or type(risk.Set) ~= "function" then
			return false, "RiskManager ist nicht verfügbar."
		end
		local score = math.clamp(math.floor(args.score), 0, MAX_RISK)
		local ok, applied, reason = pcall(risk.Set, risk, targetId, score)
		if not ok or applied ~= true then
			return false, "Risikowert konnte nicht gesetzt werden: " .. tostring(ok and reason or applied)
		end
		return true, "Risikowert von " .. labelOf(args.target) .. " ist jetzt " .. tostring(score) .. "."
	end,
}

Definitions[#Definitions + 1] = {
	Name = "resetrisk",
	Aliases = { "rr" },
	Category = "AntiCheat",
	Description = "Setzt den Risikowert eines Spielers auf Null zurück.",
	Permission = Constants.Permissions.AntiCheatManage,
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
		local risk = tryService(context, "RiskManager")
		if risk == nil or type(risk.Reset) ~= "function" then
			return false, "RiskManager ist nicht verfügbar."
		end
		local ok, applied, reason = pcall(risk.Reset, risk, targetId)
		if not ok or applied ~= true then
			return false, "Risikowert konnte nicht zurückgesetzt werden: " .. tostring(ok and reason or applied)
		end
		return true, "Risikowert von " .. labelOf(args.target) .. " wurde zurückgesetzt."
	end,
}

return Definitions
