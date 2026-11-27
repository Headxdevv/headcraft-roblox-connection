--!nonstrict
-- Headcraft-Premium-Commands. Das Feld Premium sperrt einen Command im CommandExecutor,
-- die Services prüfen die Funktion beim Ausführen ein zweites Mal.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Headcraft.Shared
local Constants = require(Shared.Constants)
local Util = require(Shared.Utilities.Util)

local Definitions = {}

local FEATURE_ALIASES = {
	serverlock = "ServerLock", lock = "ServerLock",
	crossserver = "CrossServer", cross = "CrossServer", global = "CrossServer",
	anticheatenforce = "AntiCheatEnforce", enforce = "AntiCheatEnforce", anticheat = "AntiCheatEnforce",
}

local function tryService(context: any, name: string): any?
	if type(context) ~= "table" or type(context.Framework) ~= "table" then
		return nil
	end
	local ok, service = pcall(context.Framework.TryGetService, context.Framework, name)
	if ok then
		return service
	end
	return nil
end

local function executorName(context: any): string
	if type(context) == "table" and typeof(context.Executor) == "Instance" and context.Executor:IsA("Player") then
		return context.Executor.Name
	end
	return "System"
end

local function userIdOf(value: any): number?
	if typeof(value) == "Instance" and value:IsA("Player") then
		return value.UserId
	end
	if type(value) == "number" and value % 1 == 0 and value > 0 then
		return value
	end
	if type(value) == "table" and type(value.UserId) == "number" and value.UserId > 0 then
		return value.UserId
	end
	return nil
end

Definitions[#Definitions + 1] = {
	Name = "premium",
	Aliases = { "pro" },
	Category = "Premium",
	Description = "Zeigt die Headcraft-Premium-Funktionen oder öffnet für den Spielbesitzer den Kauf.",
	Permission = Constants.Permissions.AdminPanel,
	Args = {
		{ Name = "feature", Type = "string", Required = false, Description = "ServerLock, CrossServer oder AntiCheatEnforce" },
	},
	Run = function(context: any, args: any)
		local premium = tryService(context, "PremiumService")
		if premium == nil then
			return false, "PremiumService ist nicht verfügbar."
		end
		local requested = type(args.feature) == "string" and args.feature or ""
		if requested == "" then
			local status = premium:GetStatus()
			local parts = {}
			for _, feature in ipairs(status.features) do
				table.insert(parts, string.format("%s: %s", feature.Title,
					feature.Owned and "aktiv" or (tostring(feature.Price) .. " Robux")))
			end
			return true, "Headcraft Premium – " .. table.concat(parts, " · ") .. ". Kaufen: ;premium <Funktion>", status
		end
		local feature = FEATURE_ALIASES[string.lower(requested)] or requested
		if not premium:IsFeature(feature) then
			return false, "Unbekannte Funktion. Möglich: ServerLock, CrossServer, AntiCheatEnforce."
		end
		local player = context.Executor
		if typeof(player) ~= "Instance" then
			return false, "Der Kauf ist nur im Spiel möglich."
		end
		return premium:Prompt(player, feature)
	end,
}

Definitions[#Definitions + 1] = {
	Name = "lockserver",
	Aliases = { "slock" },
	Category = "Premium",
	Premium = "ServerLock",
	Description = "Sperrt den Server: Nur Staff kann noch beitreten. Spieler auf dem Server bleiben.",
	Permission = Constants.Permissions.ServerManage,
	Args = {
		{ Name = "reason", Type = "string", Required = false, Default = "", Rest = true, Description = "Grund" },
	},
	Run = function(context: any, args: any)
		local lock = tryService(context, "ServerLockService")
		if lock == nil then
			return false, "ServerLockService ist nicht verfügbar."
		end
		return lock:Lock(context.ExecutorId, args.reason)
	end,
}

Definitions[#Definitions + 1] = {
	Name = "unlockserver",
	Aliases = { "sunlock" },
	Category = "Premium",
	Description = "Hebt die Serversperre wieder auf.",
	Permission = Constants.Permissions.ServerManage,
	Args = {},
	Run = function(context: any)
		local lock = tryService(context, "ServerLockService")
		if lock == nil then
			return false, "ServerLockService ist nicht verfügbar."
		end
		return lock:Unlock(context.ExecutorId)
	end,
}

Definitions[#Definitions + 1] = {
	Name = "globalannounce",
	Aliases = { "gsay" },
	Category = "Premium",
	Premium = "CrossServer",
	Description = "Sendet eine Ankündigung an alle Server des Spiels.",
	Permission = Constants.Permissions.ServerAnnounce,
	Args = {
		{ Name = "message", Type = "string", Required = true, Rest = true, Description = "Ankündigungstext" },
	},
	Run = function(context: any, args: any)
		local cross = tryService(context, "CrossServerService")
		if cross == nil then
			return false, "CrossServerService ist nicht verfügbar."
		end
		return cross:Announce(executorName(context), args.message)
	end,
}

Definitions[#Definitions + 1] = {
	Name = "globalkick",
	Aliases = { "gkick" },
	Category = "Premium",
	Premium = "CrossServer",
	Description = "Kickt einen Spieler auf jedem Server des Spiels, auf dem er gerade ist.",
	Permission = Constants.Permissions.PlayerKick,
	Args = {
		{ Name = "target", Type = "player", Required = true, Description = "Spieler oder UserId" },
		{ Name = "reason", Type = "string", Required = false, Default = "", Rest = true, Description = "Grund" },
	},
	Run = function(context: any, args: any)
		local cross = tryService(context, "CrossServerService")
		if cross == nil then
			return false, "CrossServerService ist nicht verfügbar."
		end
		local targetId = userIdOf(args.target)
		if targetId == nil or type(context.ExecutorId) ~= "number" then
			return false, "Ungültige Spielerkennung."
		end
		return cross:Kick(context.ExecutorId, targetId, Util.truncate(tostring(args.reason or ""), 200))
	end,
}

Definitions[#Definitions + 1] = {
	Name = "serverlist",
	Aliases = { "servers" },
	Category = "Premium",
	Premium = "CrossServer",
	Description = "Listet alle laufenden Server des Spiels mit Spielerzahl und Laufzeit.",
	Permission = Constants.Permissions.AdminPanel,
	Args = {},
	Run = function(context: any)
		local cross = tryService(context, "CrossServerService")
		if cross == nil then
			return false, "CrossServerService ist nicht verfügbar."
		end
		return cross:ListServers()
	end,
}

return Definitions
