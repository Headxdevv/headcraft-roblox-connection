--!nonstrict
-- Serverweite Commands. Die Definitionen halten keinen Spielerzustand und
-- holen alle Dienste erst in Run über context.Framework:TryGetService.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Headcraft.Shared
local Constants = require(Shared.Constants)
local Util = require(Shared.Utilities.Util)

local Definitions = {}
local startedAt = os.time()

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

local function executorName(context: any): string
	if type(context) == "table" and typeof(context.Executor) == "Instance"
		and context.Executor:IsA("Player") then
		return context.Executor.Name
	end
	return "System"
end

local function clampedLimit(value: any, fallback: number, maximum: number): number
	if type(value) ~= "number" or value ~= value then
		return fallback
	end
	return math.clamp(math.floor(value), 1, maximum)
end

Definitions[#Definitions + 1] = {
	Name = "announce",
	Aliases = { "say" },
	Category = "Server",
	Description = "Sendet eine serverweite Ankündigung an alle Spieler.",
	Permission = Constants.Permissions.ServerAnnounce,
	Args = {
		{ Name = "message", Type = "string", Required = true, Rest = true, Description = "Ankündigungstext" },
	},
	Run = function(context: any, args: any)
		local message = type(args.message) == "string" and Util.truncate(args.message, 500) or ""
		if message == "" then
			return false, "Die Ankündigung darf nicht leer sein."
		end
		local remote = tryService(context, "RemoteService")
		if remote == nil or type(remote.PushAll) ~= "function" then
			return false, "RemoteService ist nicht verfügbar."
		end
		local from = executorName(context)
		pcall(remote.PushAll, remote, Constants.Channels.Announcement, { message = message, from = from })

		local eventService = tryService(context, "EventService")
		if eventService ~= nil and type(eventService.Fire) == "function" then
			pcall(eventService.Fire, eventService, Constants.Events.ServerEvent, {
				kind = "Announcement",
				message = message,
				data = { from = from },
			})
		end
		return true, "Ankündigung an alle Spieler gesendet."
	end,
}

Definitions[#Definitions + 1] = {
	Name = "serverinfo",
	Aliases = { "si" },
	Category = "Server",
	Description = "Zeigt Laufzeit, Spielerzahl, Place und Job des Servers.",
	Permission = Constants.Permissions.AdminPanel,
	Args = {},
	Run = function(context: any)
		local data = {
			jobId = game.JobId,
			placeId = game.PlaceId,
			uptimeSeconds = math.max(0, os.time() - startedAt),
			players = #Players:GetPlayers(),
			maxPlayers = Players.MaxPlayers,
		}
		local remote = tryService(context, "RemoteService")
		if remote ~= nil and type(remote.PushToPermission) == "function" then
			pcall(remote.PushToPermission, remote, Constants.Permissions.AdminPanel, Constants.Channels.Activity, {
				Id = "serverinfo-" .. tostring(data.uptimeSeconds),
				Kind = "ServerInfo",
				Message = "Serverinfo abgerufen.",
				Timestamp = os.time(),
				UserId = type(context) == "table" and context.ExecutorId or nil,
			})
		end
		return true, "Serverinfo: " .. tostring(data.players) .. "/" .. tostring(data.maxPlayers)
			.. " Spieler, Laufzeit " .. Util.formatDuration(data.uptimeSeconds) .. ".", data
	end,
}

Definitions[#Definitions + 1] = {
	Name = "players",
	Aliases = { "pl" },
	Category = "Server",
	Description = "Listet aktive Spieler mit Rang, Sitzung und Risikowert auf.",
	Permission = Constants.Permissions.AdminPanel,
	Args = {
		{ Name = "limit", Type = "integer", Required = false, Default = 50, Description = "Maximale Anzahl (1–100)" },
	},
	Run = function(_context: any, args: any)
		local playerService = tryService(_context, "PlayerService")
		if playerService == nil or type(playerService.GetSessions) ~= "function" then
			return false, "PlayerService ist nicht verfügbar."
		end
		local permissionService = tryService(_context, "PermissionService")
		local riskManager = tryService(_context, "RiskManager")
		local sessions = playerService:GetSessions()
		local limit = clampedLimit(args.limit, 50, 100)
		local result = {}
		for _, session in ipairs(sessions) do
			if #result >= limit then
				break
			end
			local userId = session.userId
			local rank = "Player"
			if permissionService ~= nil and type(permissionService.GetRank) == "function" then
				local ok, role = pcall(permissionService.GetRank, permissionService, userId)
				if ok and type(role) == "table" and type(role.Name) == "string" then
					rank = role.Name
				end
			end
			local risk = 0
			if riskManager ~= nil and type(riskManager.Get) == "function" then
				local ok, score = pcall(riskManager.Get, riskManager, userId)
				if ok and type(score) == "number" then
					risk = math.floor(score)
				end
			end
			table.insert(result, {
				userId = userId,
				name = session.name,
				displayName = session.displayName,
				ping = session.ping,
				accountAge = session.accountAge,
				joinedAt = session.joinedAt,
				frozen = session.frozen == true,
				muted = session.muted == true,
				rank = rank,
				riskScore = risk,
			})
		end
		return true, tostring(#result) .. " Spieler aufgelistet.", { players = result }
	end,
}

Definitions[#Definitions + 1] = {
	Name = "shutdown",
	Aliases = { "sd" },
	Category = "Server",
	Description = "Fährt den Server nach einer kurzen Ankündigung herunter.",
	Permission = Constants.Permissions.ServerShutdown,
	Args = {},
	Run = function(context: any)
		local remote = tryService(context, "RemoteService")
		if remote ~= nil and type(remote.PushAll) == "function" then
			pcall(remote.PushAll, remote, Constants.Channels.Toast, {
				kind = "warning",
				title = "Server",
				message = "Der Server wird gleich heruntergefahren.",
			})
		end
		local eventService = tryService(context, "EventService")
		if eventService ~= nil and type(eventService.Fire) == "function" then
			pcall(eventService.Fire, eventService, Constants.Events.ServerEvent, {
				kind = "Shutdown",
				message = "Server-Shutdown angefordert.",
				data = { by = type(context) == "table" and context.ExecutorId or nil },
			})
		end
		local ok, err = pcall(function()
			game:Shutdown()
		end)
		if not ok then
			return false, "Shutdown konnte nicht ausgelöst werden: " .. tostring(err)
		end
		return true, "Server-Shutdown eingeleitet."
	end,
}

Definitions[#Definitions + 1] = {
	Name = "clearlogs",
	Aliases = { "cl" },
	Category = "Server",
	Description = "Leert Admin-, Security- und System-Log sowie den Moderationsverlauf.",
	Permission = Constants.Permissions.LogsManage,
	Args = {},
	Run = function(context: any)
		local framework = type(context) == "table" and context.Framework or nil
		local cleared = 0
		if framework ~= nil and type(framework.Log) == "table" and type(framework.Log.Clear) == "function" then
			for _, category in ipairs({ "Admin", "Security", "System" }) do
				local ok = pcall(framework.Log.Clear, framework.Log, category)
				if ok then
					cleared += 1
				end
			end
		end

		local historyCleared = false
		local history = tryService(context, "HistoryService")
		if history ~= nil and type(history.Clear) == "function" then
			local ok, applied = pcall(history.Clear, history, context.ExecutorId)
			historyCleared = ok and applied == true
		end

		if framework ~= nil and type(framework.Log) == "table" and type(framework.Log.Write) == "function" then
			pcall(framework.Log.Write, framework.Log, "Admin", "Info", "clearlogs",
				"Logs wurden geleert.", { userId = context.ExecutorId, categories = cleared })
		end
		return true, "Log-Kategorien geleert: " .. tostring(cleared) .. "/3. Moderationsverlauf: "
			.. (historyCleared and "geleert" or "nicht verfügbar") .. "."
	end,
}

return Definitions
