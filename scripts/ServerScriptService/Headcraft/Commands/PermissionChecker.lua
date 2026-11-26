--!strict
-- Command-seitige Rechteprüfung. Alle Entscheidungen fallen serverseitig über
-- den PermissionService; ein Client kann hier nichts überschreiben.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Constants = require(ReplicatedStorage.Headcraft.Shared.Constants)

local PermissionChecker = {
	Name = "PermissionChecker",
	Dependencies = { "PermissionService" },
}

local framework: any

local function normalizeUserId(value: any): number?
	if typeof(value) == "Instance" and value:IsA("Player") then
		return value.UserId
	end
	if type(value) == "number" and value % 1 == 0 and value > 0 then
		return value
	end
	return nil
end

local function getPermissionService(): any?
	if framework == nil or type(framework.TryGetService) ~= "function" then
		return nil
	end
	local ok, service = pcall(framework.TryGetService, framework, "PermissionService")
	if ok then
		return service
	end
	return nil
end

function PermissionChecker:Init(currentFramework: any)
	framework = currentFramework
end

function PermissionChecker:CanExecute(userId: any, permission: string?): (boolean, string?)
	if permission == nil or permission == "" then
		return true, nil
	end
	if type(permission) ~= "string" or #permission > 100 then
		return false, "Ungültige Berechtigungsanforderung."
	end

	local id = normalizeUserId(userId)
	if id == nil then
		return false, "Ungültige Spielerkennung."
	end

	local service = getPermissionService()
	if service == nil or type(service.Has) ~= "function" then
		return false, "Das Berechtigungssystem ist nicht verfügbar."
	end

	local ok, allowed = pcall(service.Has, service, id, permission)
	if not ok then
		if framework ~= nil and type(framework.Log) == "table" and type(framework.Log.Warn) == "function" then
			pcall(function()
				framework.Log:Warn("PermissionChecker", "Berechtigungsprüfung fehlgeschlagen", {
					userId = id,
					permission = permission,
					error = tostring(allowed),
				})
			end)
		end
		return false, "Die Berechtigung konnte nicht geprüft werden."
	end
	if allowed == true then
		return true, nil
	end
	return false, "Dir fehlt die Berechtigung: " .. permission
end

-- Einzelne Permission oder eine Liste alternativer Permissions.
function PermissionChecker:CanExecuteCommand(userId: any, definition: any): (boolean, string?)
	if type(definition) ~= "table" then
		return false, "Ungültige Command-Definition."
	end
	local permission = definition.Permission
	if type(permission) == "table" and #permission == 0 then
		return true, nil
	end
	if type(permission) == "table" then
		local lastError = "Dir fehlt die Berechtigung für diesen Befehl."
		for _, candidate in ipairs(permission) do
			local allowed, err = self:CanExecute(userId, candidate)
			if allowed then
				return true, nil
			end
			if type(err) == "string" then
				lastError = err
			end
		end
		return false, lastError
	end
	return self:CanExecute(userId, permission)
end

function PermissionChecker:CanTarget(executorId: any, targetId: any): (boolean, string?)
	local source = normalizeUserId(executorId)
	local destination = normalizeUserId(targetId)
	if source == nil or destination == nil then
		return false, "Ungültige Zielangabe."
	end
	local service = getPermissionService()
	if service == nil or type(service.CanTarget) ~= "function" then
		return false, "Das Berechtigungssystem ist nicht verfügbar."
	end
	local ok, allowed = pcall(service.CanTarget, service, source, destination)
	if not ok then
		return false, "Die Zielprüfung ist fehlgeschlagen."
	end
	if allowed == true then
		return true, nil
	end
	return false, "Du darfst dieses Ziel nicht bearbeiten."
end

function PermissionChecker:GetRank(userId: any): string
	local service = getPermissionService()
	local id = normalizeUserId(userId)
	if service == nil or id == nil or type(service.GetRank) ~= "function" then
		return "Player"
	end
	local ok, role = pcall(service.GetRank, service, id)
	if ok and type(role) == "table" and type(role.Name) == "string" then
		return role.Name
	end
	return "Player"
end

function PermissionChecker:GetPermissions(userId: any): { string }
	local service = getPermissionService()
	local id = normalizeUserId(userId)
	if service == nil or id == nil or type(service.GetPermissions) ~= "function" then
		return {}
	end
	local ok, permissions = pcall(service.GetPermissions, service, id)
	if ok and type(permissions) == "table" then
		local result: { string } = {}
		for _, permission in ipairs(permissions) do
			if type(permission) == "string" then
				table.insert(result, permission)
			end
		end
		return result
	end
	return {}
end

function PermissionChecker:IsAdmin(userId: any): boolean
	local allowed = self:CanExecute(userId, Constants.Permissions.AdminPanel)
	return allowed
end

return PermissionChecker
