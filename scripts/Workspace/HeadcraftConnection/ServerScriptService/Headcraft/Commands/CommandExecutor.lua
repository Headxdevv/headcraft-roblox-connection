--!nonstrict
-- Führt Commands serverseitig aus: Parsing, Rechte, Argumenttypen, pcall,
-- History, Admin-Log und CommandExecuted-Event. Client-Eingaben bleiben
-- überall untrusted und werden erneut geprüft.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Headcraft.Shared
local Constants = require(Shared.Constants)
local Ring = require(Shared.Utilities.Ring)
local Util = require(Shared.Utilities.Util)
local Maid = require(Shared.Utilities.Maid)

local CommandExecutor = {
	Name = "CommandExecutor",
	Dependencies = { "CommandParser", "TypeRegistry", "PermissionChecker", "CommandRegistry" },
}

local HISTORY_GLOBAL = 100
local HISTORY_USER = 20
local MAX_ARGS = 20
local MAX_TEXT = 500
local SOURCES = { Chat = true, UI = true, Console = true, Test = true }

local function hasPermissionRequirement(permission: any): boolean
	if permission == nil or permission == "" then
		return false
	end
	if type(permission) == "table" then
		return #permission > 0
	end
	return true
end

local framework: any
local maid: any
local globalHistory = Ring.new(HISTORY_GLOBAL)
local userHistory: { [number]: any } = {}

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

local function normalizeExecutorId(value: any): number?
	if typeof(value) == "Instance" and value:IsA("Player") then
		return value.UserId
	end
	if type(value) == "number" and value % 1 == 0 and value > 0 then
		return value
	end
	return nil
end

local function makeResult(success: boolean, message: string, data: any?): any
	return {
		success = success,
		message = Util.truncate(message, 500),
		data = data,
	}
end

local function recordHistory(executorId: number, commandName: string, rawText: string,
	success: boolean, message: string, source: string)
	local entry = {
		userId = executorId,
		commandName = commandName,
		rawText = rawText,
		success = success,
		message = message,
		source = source,
		timestamp = os.time(),
	}
	globalHistory:Push(entry)
	local ring = userHistory[executorId]
	if ring == nil then
		ring = Ring.new(HISTORY_USER)
		userHistory[executorId] = ring
	end
	ring:Push(entry)
end

local function writeLog(level: string, commandName: string, message: string, data: any)
	if framework == nil or type(framework.Log) ~= "table" or type(framework.Log.Write) ~= "function" then
		return
	end
	local ok, err = pcall(function()
		framework.Log:Write("Admin", level, commandName, Util.truncate(message, 400), data)
	end)
	if not ok and type(framework.Log.Warn) == "function" then
		pcall(function()
			framework.Log:Warn("CommandExecutor", "Admin-Log fehlgeschlagen", { error = tostring(err) })
		end)
	end
end

local function fireEvent(executorId: number, commandName: string, rawText: string,
	success: boolean, message: string)
	local eventService = getService("EventService")
	if eventService == nil or type(eventService.Fire) ~= "function" then
		return
	end
	pcall(function()
		eventService:Fire(Constants.Events.CommandExecuted, {
			userId = executorId,
			commandName = commandName,
			rawText = rawText,
			success = success,
			message = message,
		})
	end)
end

local function pushChatResult(player: Player?, success: boolean, message: string, alreadyReplied: boolean)
	if alreadyReplied or player == nil then
		return
	end
	local remote = getService("RemoteService")
	if remote == nil or type(remote.Push) ~= "function" then
		return
	end
	pcall(function()
		remote:Push(player, Constants.Channels.Toast, {
			kind = success and "success" or "error",
			title = "Command",
			message = Util.truncate(message, 400),
		})
	end)
end

function CommandExecutor:Init(currentFramework: any)
	framework = currentFramework
	maid = Maid.new()
	maid:Give(Players.PlayerRemoving:Connect(function(player: Player)
		userHistory[player.UserId] = nil
	end))
end

function CommandExecutor:Execute(executorValue: any, text: any, sourceValue: any): any
	local executorId = normalizeExecutorId(executorValue)
	if executorId == nil then
		return makeResult(false, "Ungültige Spielerkennung.")
	end
	if type(text) ~= "string" or #text == 0 or #text > MAX_TEXT then
		return makeResult(false, "Der Befehl ist ungültig oder zu lang.")
	end
	local source = (type(sourceValue) == "string" and SOURCES[sourceValue] == true) and sourceValue or "Console"

	local parser = getService("CommandParser")
	if parser == nil or type(parser.Parse) ~= "function" then
		return makeResult(false, "Das Befehlssystem ist noch nicht bereit.")
	end
	local parseOk, parsed = pcall(parser.Parse, parser, text)
	if not parseOk or type(parsed) ~= "table" or type(parsed.name) ~= "string" or parsed.name == "" then
		return makeResult(false, "Der Befehl konnte nicht gelesen werden.")
	end

	local registry = getService("CommandRegistry")
	if registry == nil or type(registry.Get) ~= "function" then
		return makeResult(false, "Das Befehlssystem ist noch nicht bereit.")
	end
	local lookupOk, definition = pcall(registry.Get, registry, parsed.name)
	if not lookupOk or type(definition) ~= "table" or type(definition.Run) ~= "function" then
		return makeResult(false, "Unbekannter Command: " .. parsed.name)
	end
	local commandName = type(definition.Name) == "string" and definition.Name or parsed.name

	-- Rechteprüfung ausschließlich serverseitig; ein fehlender Checker sperrt
	-- alle Commands mitPermission-Anforderung (fail closed).
	local checker = getService("PermissionChecker")
	if checker ~= nil and type(checker.CanExecuteCommand) == "function" then
		local checkOk, allowed, reason = pcall(checker.CanExecuteCommand, checker, executorId, definition)
		if not checkOk then
			return makeResult(false, "Die Berechtigung konnte nicht geprüft werden.")
		end
		if allowed ~= true then
			local message = type(reason) == "string" and reason or "Dir fehlt die Berechtigung für diesen Befehl."
			recordHistory(executorId, commandName, text, false, message, source)
			writeLog("Warn", commandName, message, { userId = executorId, source = source })
			fireEvent(executorId, commandName, text, false, message)
			return makeResult(false, message)
		end
	elseif hasPermissionRequirement(definition.Permission) then
		return makeResult(false, "Das Berechtigungssystem ist nicht verfügbar.")
	end

	-- Premium-Commands brauchen die passende Funktion. Ohne PremiumService bleiben sie gesperrt.
	if type(definition.Premium) == "string" then
		local premium = getService("PremiumService")
		local unlocked = false
		if premium ~= nil and type(premium.Has) == "function" then
			local checkOk, result = pcall(premium.Has, premium, definition.Premium)
			unlocked = checkOk and result == true
		end
		if not unlocked then
			local message = (premium ~= nil and type(premium.LockedMessage) == "function")
				and premium:LockedMessage(definition.Premium) or "Diese Premium-Funktion ist nicht verfügbar."
			recordHistory(executorId, commandName, text, false, message, source)
			writeLog("Info", commandName, message, { userId = executorId, source = source, premium = definition.Premium })
			fireEvent(executorId, commandName, text, false, message)
			return makeResult(false, message)
		end
	end

	local executorPlayer = Players:GetPlayerByUserId(executorId)
	local replies: { string } = {}
	local context = {
		Executor = executorPlayer,
		ExecutorId = executorId,
		Framework = framework,
		Source = source,
		PermissionChecker = checker,
		Reply = function(value: any)
			local message = tostring(value or "")
			table.insert(replies, message)
			if source ~= "Chat" then
				return
			end
			local remote = getService("RemoteService")
			if remote == nil or type(remote.Push) ~= "function" then
				return
			end
			pcall(function()
				remote:Push(executorPlayer, Constants.Channels.Toast, {
					kind = "info",
					title = "Command",
					message = Util.truncate(message, 400),
				})
			end)
		end,
	}

	-- Argumente nach Definition auflösen. Rest-Argumente werden zu einem
	-- String zusammengefügt (Anführungszeichen hat der Parser schon entfernt).
	local typeRegistry = getService("TypeRegistry")
	local rawArgs = type(parsed.rawArgs) == "table" and parsed.rawArgs or {}
	local argDefinitions = type(definition.Args) == "table" and definition.Args or {}
	if #argDefinitions > MAX_ARGS then
		return makeResult(false, "Dieser Command hat zu viele Argumente.")
	end

	local args: { [string]: any } = {}
	-- Token-Zeiger statt fester Position: Ein optionales Argument, dessen Token nicht zum Typ passt,
	-- wird übersprungen und das Token dem nächsten Argument überlassen
	-- (z. B. "ban Spieler Spam im Chat" → keine Dauer, Grund "Spam im Chat").
	local cursor = 1
	for index, argDef in ipairs(argDefinitions) do
		if type(argDef) == "table" and type(argDef.Name) == "string" and argDef.Name ~= "" then
			local raw = nil
			if argDef.Rest == true then
				local parts = {}
				for tokenIndex = cursor, #rawArgs do
					table.insert(parts, tostring(rawArgs[tokenIndex]))
				end
				if #parts > 0 then
					raw = table.concat(parts, " ")
				end
				cursor = #rawArgs + 1
			else
				raw = rawArgs[cursor]
				local hasLaterArgs = argDefinitions[index + 1] ~= nil
				if raw ~= nil and argDef.Required ~= true and hasLaterArgs and typeRegistry ~= nil then
					local optionalType = typeRegistry:Get(type(argDef.Type) == "string" and argDef.Type or "string")
					if optionalType ~= nil and type(optionalType.Parse) == "function" then
						local callOk, fits = pcall(optionalType.Parse, raw, context)
						if not callOk or fits ~= true then
							raw = nil -- passt nicht → Argument auslassen, Token bleibt für das nächste
						end
					end
				end
				if raw ~= nil then
					cursor += 1
				end
			end

			if raw == nil then
				if argDef.Required == true then
					local message = "Fehlendes Argument: " .. argDef.Name .. "."
					recordHistory(executorId, commandName, text, false, message, source)
					writeLog("Warn", commandName, message, { userId = executorId, source = source })
					fireEvent(executorId, commandName, text, false, message)
					return makeResult(false, message)
				end
				args[argDef.Name] = argDef.Default
				continue
			end

			local typeName = type(argDef.Type) == "string" and argDef.Type or "string"
			local argType = nil
			if typeRegistry ~= nil and type(typeRegistry.Get) == "function" then
				argType = typeRegistry:Get(typeName)
			end
			if argType == nil or type(argType.Parse) ~= "function" then
				local message = "Unbekannter Argumenttyp: " .. typeName
				recordHistory(executorId, commandName, text, false, message, source)
				writeLog("Error", commandName, message, { userId = executorId, source = source })
				fireEvent(executorId, commandName, text, false, message)
				return makeResult(false, message)
			end

			-- Typ-Funktionen haben die Signatur Parse(raw, context) (CONTRACT §7), kein Methodenaufruf.
			local callOk, parseOk, value = pcall(argType.Parse, raw, context)
			if not callOk then
				local message = "Argument " .. argDef.Name .. " konnte nicht gelesen werden."
				recordHistory(executorId, commandName, text, false, message, source)
				writeLog("Error", commandName, message, { userId = executorId, source = source, error = tostring(parseOk) })
				fireEvent(executorId, commandName, text, false, message)
				return makeResult(false, message)
			end
			if parseOk ~= true then
				local message = type(value) == "string" and value or ("Ungültiges Argument: " .. argDef.Name)
				recordHistory(executorId, commandName, text, false, message, source)
				writeLog("Warn", commandName, message, { userId = executorId, source = source })
				fireEvent(executorId, commandName, text, false, message)
				return makeResult(false, message)
			end
			args[argDef.Name] = value
		end
	end

	local runOk, success, message, data = pcall(definition.Run, context, args)
	if not runOk then
		local detail = "Command " .. commandName .. " ist fehlgeschlagen: " .. Util.truncate(tostring(success), 200)
		recordHistory(executorId, commandName, text, false, detail, source)
		writeLog("Error", commandName, detail, { userId = executorId, source = source, error = tostring(success) })
		fireEvent(executorId, commandName, text, false, detail)
		pushChatResult(source == "Chat" and executorPlayer or nil, false, detail, #replies > 0)
		return makeResult(false, detail)
	end

	local finalMessage = type(message) == "string" and message
		or (success == true and "Command ausgeführt." or "Der Command wurde abgelehnt.")
	finalMessage = Util.truncate(finalMessage, 500)
	recordHistory(executorId, commandName, text, success == true, finalMessage, source)
	writeLog(success == true and "Info" or "Warn", commandName, finalMessage, { userId = executorId, source = source })
	fireEvent(executorId, commandName, text, success == true, finalMessage)
	pushChatResult(source == "Chat" and executorPlayer or nil, success == true, finalMessage, #replies > 0)
	return makeResult(success == true, finalMessage, data)
end

function CommandExecutor:GetHistory(limit: number?): { any }
	local values = globalHistory:ToArray(true)
	if type(limit) == "number" then
		local count = math.clamp(math.floor(limit), 0, HISTORY_GLOBAL)
		while #values > count do
			table.remove(values)
		end
	end
	return values
end

function CommandExecutor:GetUserHistory(userId: number, limit: number?): { any }
	if type(userId) ~= "number" then
		return {}
	end
	local ring = userHistory[userId]
	if ring == nil then
		return {}
	end
	local values = ring:ToArray(true)
	if type(limit) == "number" then
		local count = math.clamp(math.floor(limit), 0, HISTORY_USER)
		while #values > count do
			table.remove(values)
		end
	end
	return values
end

function CommandExecutor:Destroy()
	if maid ~= nil then
		maid:Clean()
	end
	table.clear(userHistory)
	globalHistory:Clear()
	framework = nil
end

return CommandExecutor
