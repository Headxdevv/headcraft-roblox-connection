--!strict
-- Argumenttypen für Commands. Jeder Typ bietet Parse(raw, context) -> (ok, value|err)
-- und Suggest(partial, context) -> {Suggestion}. Weitere Typen können zur Laufzeit
-- über Register(name, definition) nachgerüstet werden.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Util = require(ReplicatedStorage.Headcraft.Shared.Utilities.Util)
local Constants = require(ReplicatedStorage.Headcraft.Shared.Constants)

local TypeRegistry = {
	Name = "TypeRegistry",
	Dependencies = { "PermissionService" },
}

type Suggestion = { text: string, display: string, description: string? }

local MAX_SUGGESTIONS = 50
local MAX_RAW = 500
local framework: any
local types: { [string]: any } = {}

local function suggestion(text: string, description: string?): Suggestion
	return { text = text, display = text, description = description }
end

local function beginsWith(value: string, partial: string): boolean
	return string.sub(string.lower(value), 1, #partial) == string.lower(partial)
end

local function fromValues(values: { string }, partial: string): { Suggestion }
	local result: { Suggestion } = {}
	for _, value in ipairs(values) do
		if #result >= MAX_SUGGESTIONS then
			break
		end
		if beginsWith(value, partial) then
			table.insert(result, suggestion(value))
		end
	end
	return result
end

local function tryService(context: any, name: string): any?
	if type(context) ~= "table" or type(context.Framework) ~= "table" then
		return nil
	end
	local frameworkRef: any = context.Framework
	if type(frameworkRef.TryGetService) ~= "function" then
		return nil
	end
	local ok, service = pcall(frameworkRef.TryGetService, frameworkRef, name)
	if ok then
		return service
	end
	return nil
end

-- Offline-Ziel: Keine Player-Instanz vorhanden, aber die UserId ist bekannt.
-- Die Felder spiegeln die von Player benötigten Werte, damit Definitionen
-- einheitlich auf target.UserId / target.Name zugreifen können.
local function offlineDescriptor(userId: number, name: string, displayName: string?): any
	return {
		UserId = userId,
		Name = name,
		DisplayName = displayName or name,
		IsOffline = true,
		Offline = true,
	}
end

local function resolveOffline(raw: string): (any?, string?)
	if raw == "" or #raw > 100 then
		return nil, "Ungültige Spielerangabe."
	end
	local numeric = tonumber(raw)
	if numeric ~= nil then
		if numeric % 1 ~= 0 or numeric <= 0 or numeric > 9999999999 then
			return nil, "Ungültige Spieler-ID."
		end
		return offlineDescriptor(numeric, "Spieler " .. tostring(numeric)), nil
	end

	-- Nur echte Namen async auflösen; Sonderausdrücke (all/me/…) werden
	-- ausschließlich von PlayerService:FindPlayers bearbeitet.
	if string.match(raw, "^[%w_]+$") == nil then
		return nil, "Spieler nicht gefunden."
	end
	local ok, userId = pcall(function()
		return Players:GetUserIdFromNameAsync(raw)
	end)
	if not ok or type(userId) ~= "number" or userId % 1 ~= 0 or userId <= 0 then
		return nil, "Spieler nicht gefunden."
	end
	return offlineDescriptor(userId, raw), nil
end

local function findCandidates(raw: string, context: any): { any }
	local result: { any } = {}
	local playerService = tryService(context, "PlayerService")
	local executor = type(context) == "table" and context.Executor or nil
	if playerService ~= nil and type(playerService.FindPlayers) == "function" then
		local ok, found = pcall(playerService.FindPlayers, playerService, raw, executor)
		if ok and type(found) == "table" then
			for _, player in ipairs(found) do
				table.insert(result, player)
			end
			if #result > 0 then
				return result
			end
		end
	end

	local lower = string.lower(raw)
	local special = lower == "me" or lower == "all" or lower == "others"
		or lower == "random" or lower == "admins" or lower == "nonadmins"
	if special or string.sub(raw, 1, 1) == "@" or string.find(raw, ",", 1, true) ~= nil then
		return result
	end
	local found = resolveOffline(raw)
	if found ~= nil then
		table.insert(result, found)
	end
	return result
end

local TARGET_KEYWORDS = {
	{ "me", "Du selbst" },
	{ "all", "Alle Spieler" },
	{ "others", "Alle außer dir" },
	{ "random", "Ein zufälliger Spieler" },
	{ "admins", "Alle Teammitglieder" },
	{ "nonadmins", "Alle Spieler ohne Teamrang" },
}

local function playerSuggestions(partial: string): { Suggestion }
	local result: { Suggestion } = {}
	for _, player in ipairs(Players:GetPlayers()) do
		if #result >= MAX_SUGGESTIONS then
			break
		end
		if beginsWith(player.Name, partial) or beginsWith(player.DisplayName, partial) then
			local description: string? = player.DisplayName ~= player.Name and player.DisplayName or nil
			table.insert(result, {
				text = player.Name,
				display = player.Name,
				description = description,
			})
		end
	end
	return result
end

function TypeRegistry:Init(currentFramework: any)
	framework = currentFramework

	self:Register("string", {
		Parse = function(raw: string)
			if type(raw) ~= "string" or #raw > MAX_RAW then
				return false, "Der Text ist ungültig oder zu lang."
			end
			return true, raw
		end,
		Suggest = function()
			return {}
		end,
	})

	self:Register("number", {
		Parse = function(raw: string)
			local value = tonumber(raw)
			if value == nil or value ~= value or value == math.huge or value == -math.huge then
				return false, "Eine gültige Zahl wird erwartet."
			end
			return true, value
		end,
		Suggest = function()
			return {}
		end,
	})

	self:Register("integer", {
		Parse = function(raw: string)
			local value = tonumber(raw)
			if value == nil or value % 1 ~= 0 or value > 9999999999 or value < -9999999999 then
				return false, "Eine ganze Zahl wird erwartet."
			end
			return true, value
		end,
		Suggest = function()
			return {}
		end,
	})

	self:Register("boolean", {
		Parse = function(raw: string)
			local lower = string.lower(raw)
			if lower == "true" or lower == "ja" or lower == "1" or lower == "an" then
				return true, true
			end
			if lower == "false" or lower == "nein" or lower == "0" or lower == "aus" then
				return true, false
			end
			return false, "Erwartet wird true oder false."
		end,
		Suggest = function(partial: string)
			return fromValues({ "true", "false" }, partial)
		end,
	})

	self:Register("player", {
		Parse = function(raw: string, context: any)
			if type(raw) ~= "string" or #raw > 100 then
				return false, "Ungültige Spielerangabe."
			end
			local found = findCandidates(raw, context)
			if #found == 0 then
				return false, "Spieler nicht gefunden."
			end
			if #found > 1 then
				return false, "Die Spielerauswahl ist nicht eindeutig."
			end
			return true, found[1]
		end,
		Suggest = function(partial: string)
			return playerSuggestions(partial)
		end,
	})

	self:Register("players", {
		Parse = function(raw: string, context: any)
			if type(raw) ~= "string" or #raw > 200 then
				return false, "Ungültige Spielerangabe."
			end
			local found = findCandidates(raw, context)
			if #found == 0 then
				return false, "Keine Spieler gefunden."
			end
			if #found > 50 then
				return false, "Zu viele Spieler ausgewählt."
			end
			return true, found
		end,
		Suggest = function(partial: string)
			-- Mehrfachziele: zuerst passende Schlüsselwörter, danach konkrete Spieler.
			local result: { Suggestion } = {}
			for _, keyword in ipairs(TARGET_KEYWORDS) do
				if partial ~= "" and beginsWith(keyword[1], partial) then
					table.insert(result, suggestion(keyword[1], keyword[2]))
				end
			end
			for _, entry in ipairs(playerSuggestions(partial)) do
				if #result >= MAX_SUGGESTIONS then
					break
				end
				table.insert(result, entry)
			end
			return result
		end,
	})

	self:Register("duration", {
		Parse = function(raw: string)
			if type(raw) ~= "string" or #raw > 32 then
				return false, "Ungültige Dauer."
			end
			local seconds, valid = Util.parseDuration(raw)
			if not valid then
				return false, "Ungültige Dauer."
			end
			-- seconds == nil bedeutet "perm" und ist ausdrücklich erlaubt.
			return true, seconds
		end,
		Suggest = function(partial: string)
			return fromValues({ "10m", "1h", "1d", "7d", "perm" }, partial)
		end,
	})

	self:Register("rank", {
		Parse = function(raw: string, context: any)
			if type(raw) ~= "string" or #raw > 32 then
				return false, "Ungültiger Rang."
			end
			local service = tryService(context, "PermissionService")
			if service == nil or type(service.GetRoles) ~= "function" then
				return false, "Das Berechtigungssystem ist nicht verfügbar."
			end
			local ok, roles = pcall(service.GetRoles, service)
			if not ok or type(roles) ~= "table" then
				return false, "Das Berechtigungssystem ist nicht verfügbar."
			end
			for _, role in ipairs(roles) do
				if type(role) == "table" and type(role.Name) == "string"
					and string.lower(role.Name) == string.lower(raw) then
					return true, role.Name
				end
			end
			return false, "Unbekannter Rang."
		end,
		Suggest = function(partial: string, context: any)
			local result: { Suggestion } = {}
			local service = tryService(context, "PermissionService")
			if service ~= nil and type(service.GetRoles) == "function" then
				local ok, roles = pcall(service.GetRoles, service)
				if ok and type(roles) == "table" then
					for _, role in ipairs(roles) do
						if #result >= MAX_SUGGESTIONS then
							break
						end
						if type(role) == "table" and type(role.Name) == "string" and beginsWith(role.Name, partial) then
							table.insert(result, suggestion(role.Name))
						end
					end
				end
			end
			return result
		end,
	})

	-- Nur bekannte Permissions (Constants.Permissions), "Familie.*" einer bekannten Familie oder "*".
	-- Groß-/Kleinschreibung der Eingabe ist egal, gespeichert wird die kanonische Schreibweise.
	local knownPermissions: { [string]: string } = {}
	local knownFamilies: { [string]: string } = {}
	for _, permission in pairs(Constants.Permissions) do
		knownPermissions[string.lower(permission)] = permission
		local family = string.match(permission, "^([%w]+)%.")
		if family then
			knownFamilies[string.lower(family)] = family
		end
	end
	self:Register("permission", {
		Parse = function(raw: string)
			if type(raw) ~= "string" or #raw == 0 or #raw > 100 then
				return false, "Ungültige Berechtigung."
			end
			local lower = string.lower(raw)
			if knownPermissions[lower] then
				return true, knownPermissions[lower]
			end
			local family = string.match(lower, "^([%w]+)%.%*$")
			if family and knownFamilies[family] then
				return true, knownFamilies[family] .. ".*"
			end
			return false, "Unbekannte Berechtigung: " .. Util.truncate(raw, 60)
		end,
		Suggest = function(partial: string, context: any)
			local result: { Suggestion } = {}
			local seen: { [string]: boolean } = {}
			local service = tryService(context, "PermissionService")
			local executorId = type(context) == "table" and context.ExecutorId or nil
			if service ~= nil and type(service.GetPermissions) == "function" and executorId ~= nil then
				local ok, permissions = pcall(service.GetPermissions, service, executorId)
				if ok and type(permissions) == "table" then
					for _, permission in ipairs(permissions) do
						if #result >= MAX_SUGGESTIONS then
							break
						end
						if type(permission) == "string" and not seen[permission] and beginsWith(permission, partial) then
							seen[permission] = true
							table.insert(result, suggestion(permission))
						end
					end
				end
			end
			for _, value in pairs(Constants.Permissions) do
				if #result >= MAX_SUGGESTIONS then
					break
				end
				if type(value) == "string" and not seen[value] and beginsWith(value, partial) then
					seen[value] = true
					table.insert(result, suggestion(value))
				end
			end
			return result
		end,
	})

	self:Register("command", {
		Parse = function(raw: string, context: any)
			if type(raw) ~= "string" or #raw > 64 then
				return false, "Ungültiger Command."
			end
			local registry = tryService(context, "CommandRegistry")
			if registry == nil or type(registry.Get) ~= "function" then
				return false, "Das Command-System ist nicht verfügbar."
			end
			local ok, command = pcall(registry.Get, registry, raw)
			if not ok or type(command) ~= "table" or type(command.Name) ~= "string" then
				return false, "Unbekannter Command."
			end
			return true, command.Name
		end,
		Suggest = function(partial: string, context: any)
			local result: { Suggestion } = {}
			local registry = tryService(context, "CommandRegistry")
			local executorId = type(context) == "table" and context.ExecutorId or nil
			if registry ~= nil and type(registry.GetForUser) == "function" and executorId ~= nil then
				local ok, commands = pcall(registry.GetForUser, registry, executorId)
				if ok and type(commands) == "table" then
					for _, command in ipairs(commands) do
						if #result >= MAX_SUGGESTIONS then
							break
						end
						if type(command) == "table" and type(command.Name) == "string"
							and beginsWith(command.Name, partial) then
							local description = type(command.Description) == "string" and command.Description or nil
							table.insert(result, suggestion(command.Name, description))
						end
					end
				end
			end
			return result
		end,
	})

	self:Register("detectionId", {
		Parse = function(raw: string, context: any)
			if type(raw) ~= "string" or #raw == 0 or #raw > 100 then
				return false, "Ungültige Detection-ID."
			end
			local manager = tryService(context, "DetectionManager")
			if manager == nil or type(manager.GetById) ~= "function" then
				return false, "Anti-Cheat ist nicht geladen."
			end
			local ok, detection = pcall(manager.GetById, manager, raw)
			if not ok or detection == nil then
				return false, "Detection nicht gefunden."
			end
			return true, raw
		end,
		Suggest = function(partial: string, context: any)
			local result: { Suggestion } = {}
			local manager = tryService(context, "DetectionManager")
			if manager ~= nil and type(manager.GetRecent) == "function" then
				local ok, detections = pcall(manager.GetRecent, manager, 25)
				if ok and type(detections) == "table" then
					for _, detection in ipairs(detections) do
						if #result >= MAX_SUGGESTIONS then
							break
						end
						if type(detection) == "table" and type(detection.Id) == "string"
							and beginsWith(detection.Id, partial) then
							local description = type(detection.Category) == "string" and detection.Category or nil
							table.insert(result, suggestion(detection.Id, description))
						end
					end
				end
			end
			return result
		end,
	})
end

function TypeRegistry:Register(name: string, definition: any): (boolean, string?)
	if type(name) ~= "string" or name == "" or #name > 32
		or string.match(name, "^[%w_]+$") == nil then
		return false, "Ungültiger Typname."
	end
	if type(definition) ~= "table" or type(definition.Parse) ~= "function"
		or type(definition.Suggest) ~= "function" then
		return false, "Ein Typ benötigt Parse und Suggest."
	end
	types[string.lower(name)] = definition
	return true, nil
end

function TypeRegistry:Get(name: string): any?
	if type(name) ~= "string" then
		return nil
	end
	return types[string.lower(name)]
end

function TypeRegistry:GetNames(): { string }
	local result: { string } = {}
	for name in types do
		table.insert(result, name)
	end
	table.sort(result)
	return result
end

return TypeRegistry
