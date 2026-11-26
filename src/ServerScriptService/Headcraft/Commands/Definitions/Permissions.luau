--!nonstrict
-- Rang- und Rechteverwaltung. Alle Mutationen laufen ausschließlich über
-- PermissionService; die Commands prüfen zusätzlich die ausführende UserId,
-- damit ein Client keine fremde Identität in den Service schmuggeln kann.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Headcraft.Shared
local Constants = require(Shared.Constants)
local Util = require(Shared.Utilities.Util)

local Definitions = {}
local MAX_LISTED = 100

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

local function permissionServiceOf(context: any): any?
	local service = tryService(context, "PermissionService")
	if service == nil or type(service.Has) ~= "function" then
		return nil
	end
	return service
end

local function applyChange(context: any, method: string, target: any, extra: any?): (boolean, string)
	local executorId = executorIdOf(context)
	local targetId = userIdOf(target)
	if executorId == nil or targetId == nil then
		return false, "Ungültige Spielerkennung."
	end
	local service = permissionServiceOf(context)
	if service == nil or type(service[method]) ~= "function" then
		return false, "PermissionService ist nicht verfügbar."
	end
	local ok, applied, err
	if extra ~= nil then
		ok, applied, err = pcall(service[method], service, executorId, targetId, extra)
	else
		ok, applied, err = pcall(service[method], service, executorId, targetId)
	end
	if not ok then
		return false, "Änderung fehlgeschlagen: " .. tostring(applied)
	end
	if applied ~= true then
		return false, Util.truncate(tostring(err or "Änderung abgelehnt."), 500)
	end
	return true, "Änderung für " .. labelOf(target) .. " übernommen."
end

Definitions[#Definitions + 1] = {
	Name = "setrank",
	Aliases = { "rank" },
	Category = "Permissions",
	Description = "Setzt den Rang eines Spielers; der eigene Rang bleibt unverändert.",
	Permission = Constants.Permissions.AdminManageRanks,
	Args = {
		{ Name = "target", Type = "player", Required = true, Description = "Spieler oder UserId" },
		{ Name = "rank", Type = "rank", Required = true, Description = "Zielrang" },
	},
	Run = function(context: any, args: any)
		local ok, message = applyChange(context, "SetRank", args.target, args.rank)
		if not ok then
			return false, message
		end
		return true, "Rang von " .. labelOf(args.target) .. " ist jetzt " .. tostring(args.rank) .. "."
	end,
}

Definitions[#Definitions + 1] = {
	Name = "removerank",
	Aliases = { "derank" },
	Category = "Permissions",
	Description = "Entfernt eine lokale Rangzuweisung und stellt den Standardrang wieder her.",
	Permission = Constants.Permissions.AdminManageRanks,
	Args = {
		{ Name = "target", Type = "player", Required = true, Description = "Spieler oder UserId" },
	},
	Run = function(context: any, args: any)
		local ok, message = applyChange(context, "RemoveRank", args.target)
		if not ok then
			return false, message
		end
		return true, "Rangzuweisung von " .. labelOf(args.target) .. " wurde entfernt. " .. message
	end,
}

Definitions[#Definitions + 1] = {
	Name = "permissions",
	Aliases = { "perms" },
	Category = "Permissions",
	Description = "Zeigt Rang und aufgelöste Berechtigungen eines Spielers.",
	Permission = Constants.Permissions.AdminPanel,
	Args = {
		{ Name = "target", Type = "player", Required = false, Description = "Spieler oder UserId, leer für sich selbst" },
	},
	Run = function(context: any, args: any)
		local service = permissionServiceOf(context)
		if service == nil or type(service.GetPermissions) ~= "function" or type(service.GetRank) ~= "function" then
			return false, "PermissionService ist nicht verfügbar."
		end
		local target = args.target
		if target == nil then
			target = type(context) == "table" and context.Executor or nil
		end
		local targetId = userIdOf(target)
		if targetId == nil then
			return false, "Ungültige Spielerkennung."
		end
		local okRank, role = pcall(service.GetRank, service, targetId)
		local okPermissions, permissions = pcall(service.GetPermissions, service, targetId)
		if not okRank or not okPermissions or type(role) ~= "table" or type(permissions) ~= "table" then
			return false, "Berechtigungen konnten nicht gelesen werden."
		end
		local rankName = type(role.Name) == "string" and role.Name or "Player"
		local listed: { string } = {}
		for _, permission in ipairs(permissions) do
			if #listed >= MAX_LISTED then
				break
			end
			if type(permission) == "string" then
				table.insert(listed, permission)
			end
		end
		local message = labelOf(target) .. ": Rang " .. rankName .. ", "
			.. tostring(#listed) .. " Berechtigung(en)."
		if #listed > 0 then
			message = message .. "\n" .. table.concat(listed, ", ")
		end
		return true, Util.truncate(message, 500), {
			userId = targetId,
			rank = rankName,
			permissions = listed,
			total = #permissions,
		}
	end,
}

Definitions[#Definitions + 1] = {
	Name = "grantpermission",
	Aliases = { "grant" },
	Category = "Permissions",
	Description = "Gibt einem Spieler eine einzelne Berechtigung zusätzlich zu seinem Rang.",
	Permission = Constants.Permissions.AdminManagePermissions,
	Args = {
		{ Name = "target", Type = "player", Required = true, Description = "Spieler oder UserId" },
		{ Name = "permission", Type = "permission", Required = true, Description = "Berechtigung, z. B. Moderation.Warn" },
	},
	Run = function(context: any, args: any)
		if type(args.permission) ~= "string" then
			return false, "Ungültige Berechtigung."
		end
		local ok, message = applyChange(context, "Grant", args.target, args.permission)
		if not ok then
			return false, message
		end
		return true, tostring(args.permission) .. " wurde " .. labelOf(args.target) .. " gewährt."
	end,
}

Definitions[#Definitions + 1] = {
	Name = "revokepermission",
	Aliases = { "revoke" },
	Category = "Permissions",
	Description = "Entzieht einem Spieler eine einzelne Berechtigung.",
	Permission = Constants.Permissions.AdminManagePermissions,
	Args = {
		{ Name = "target", Type = "player", Required = true, Description = "Spieler oder UserId" },
		{ Name = "permission", Type = "permission", Required = true, Description = "Berechtigung, z. B. Moderation.Warn" },
	},
	Run = function(context: any, args: any)
		if type(args.permission) ~= "string" then
			return false, "Ungültige Berechtigung."
		end
		local ok, message = applyChange(context, "Revoke", args.target, args.permission)
		if not ok then
			return false, message
		end
		return true, tostring(args.permission) .. " wurde " .. labelOf(args.target) .. " entzogen."
	end,
}

return Definitions
