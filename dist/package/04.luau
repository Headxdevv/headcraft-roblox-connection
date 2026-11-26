--!nonstrict
local ServerStorage = game:GetService("ServerStorage")
local staging = ServerStorage:FindFirstChild("_HeadcraftPackageStaging")
assert(staging, "Paket-Staging fehlt – zuerst 01.luau ausführen")
local function add(path, className, source)
	local segments = string.split(path, "/")
	local cur = staging
	for i = 1, #segments - 1 do
		local nxt = cur:FindFirstChild(segments[i])
		if not nxt then
			nxt = Instance.new("Folder"); nxt.Name = segments[i]; nxt.Parent = cur
		end
		cur = nxt
	end
	local name = segments[#segments]
	local existing = cur:FindFirstChild(name)
	if existing and existing.ClassName ~= className then
		local inst = Instance.new(className); inst.Name = name
		for _, c in ipairs(existing:GetChildren()) do c.Parent = inst end
		existing:Destroy(); inst.Parent = cur; existing = inst
	end
	local inst = existing or Instance.new(className)
	inst.Name = name
	inst.Source = source
	inst.Parent = cur
end
add("ServerScriptService/Headcraft/Commands/CommandRegistry", "ModuleScript", [=[
--!strict
-- Verwaltet Command-Definitionen, lädt die Definitions-Module serverseitig,
-- verdrahtet Remotes/Chat und liefert Autocomplete sowie Admin-Requests.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Maid = require(ReplicatedStorage.Headcraft.Shared.Utilities.Maid)

local CommandRegistry = {
	Name = "CommandRegistry",
	Dependencies = { "CommandParser", "TypeRegistry", "PermissionChecker" },
}

local MAX_SUGGESTIONS = 50
local MAX_DEFINITION_MODULES = 64
local MAX_ALIASES = 16
local MAX_ARGS = 20

local framework: any
local maid: any
local started = false
local commandsByName: { [string]: any } = {}
local aliases: { [string]: string } = {}
local chatConnections: { [number]: any } = {}

local function normalized(value: string): string
	return string.lower((string.gsub(value, "^%s*(.-)%s*$", "%1")))
end

local function beginsWith(value: string, partial: string): boolean
	return string.sub(string.lower(value), 1, #partial) == string.lower(partial)
end

local function quoteToken(value: string): string
	local needsQuotes = false
	for index = 1, #value do
		local byte = string.byte(value, index)
		if byte == 0x20 or (byte >= 0x09 and byte <= 0x0D) or byte == 0x22 or byte == 0x5C then
			needsQuotes = true
			break
		end
	end
	if not needsQuotes then
		return value
	end
	return string.format("%q", value)
end

local function copyList(values: any, limit: number): { string }
	local result: { string } = {}
	if type(values) ~= "table" then
		return result
	end
	for _, value in ipairs(values) do
		if #result >= limit then
			break
		end
		if type(value) == "string" and value ~= "" then
			table.insert(result, value)
		end
	end
	return result
end

local function serializable(value: any): any?
	local valueType = type(value)
	if valueType == "string" or valueType == "number" or valueType == "boolean" then
		return value
	end
	return nil
end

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

local function log(level: string, message: string, data: any?)
	if framework == nil or type(framework.Log) ~= "table" then
		return
	end
	local method = framework.Log[level]
	if type(method) ~= "function" then
		return
	end
	pcall(function()
		method(framework.Log, "CommandRegistry", message, data)
	end)
end

function CommandRegistry:Init(currentFramework: any)
	framework = currentFramework
	maid = Maid.new()
	table.clear(commandsByName)
	table.clear(aliases)
	table.clear(chatConnections)
	started = false
end

function CommandRegistry:Register(definition: any): (boolean, string?)
	if type(definition) ~= "table" or type(definition.Name) ~= "string" then
		return false, "Eine Command-Definition benötigt einen Namen."
	end
	local name = normalized(definition.Name)
	if name == "" or string.match(name, "^[%w_]+$") == nil or #name > 64 then
		return false, "Ungültiger Command-Name."
	end
	if type(definition.Run) ~= "function" then
		return false, "Eine Command-Definition benötigt Run."
	end
	if commandsByName[name] ~= nil or aliases[name] ~= nil then
		return false, "Dieser Command-Name ist bereits registriert."
	end
	if definition.Aliases ~= nil and type(definition.Aliases) ~= "table" then
		return false, "Aliases muss eine Liste sein."
	end
	if definition.Args ~= nil and type(definition.Args) ~= "table" then
		return false, "Args muss eine Liste sein."
	end

	local aliasList = copyList(definition.Aliases, MAX_ALIASES)
	if type(definition.Aliases) == "table" and #aliasList < #definition.Aliases then
		return false, "Zu viele Aliase."
	end
	local seenAliases: { [string]: boolean } = {}
	for _, alias in aliasList do
		local aliasName = normalized(alias)
		if aliasName == "" or #aliasName > 64 or string.match(aliasName, "^[%w_]+$") == nil then
			return false, "Ungültiger Alias."
		end
		if seenAliases[aliasName] == true then
			return false, "Ein Alias ist doppelt angegeben."
		end
		seenAliases[aliasName] = true
		if aliasName == name or commandsByName[aliasName] ~= nil or aliases[aliasName] ~= nil then
			return false, "Ein Alias kollidiert mit einem bestehenden Command."
		end
	end

	local argList: { any } = {}
	if type(definition.Args) == "table" then
		for _, arg in ipairs(definition.Args) do
			if #argList >= MAX_ARGS then
				return false, "Zu viele Argumente."
			end
			if type(arg) ~= "table" or type(arg.Name) ~= "string" or arg.Name == "" then
				return false, "Ein Argument benötigt einen Namen."
			end
			table.insert(argList, arg)
		end
	end

	local permission = definition.Permission
	if permission ~= nil and type(permission) ~= "string" and type(permission) ~= "table" then
		return false, "Ungültige Permission."
	end

	-- Kopie statt Mutation des gemeinsam genutzten Definitions-Moduls.
	local copy: { [string]: any } = {}
	for key, value in pairs(definition) do
		copy[key] = value
	end
	copy.Name = name
	copy.Aliases = aliasList
	copy.Args = argList
	copy.Category = type(definition.Category) == "string" and definition.Category or "Allgemein"
	copy.Description = type(definition.Description) == "string" and definition.Description or "Keine Beschreibung verfügbar."

	commandsByName[name] = copy
	for _, alias in aliasList do
		aliases[normalized(alias)] = name
	end
	return true, nil
end

function CommandRegistry:Unregister(name: string): boolean
	if type(name) ~= "string" then
		return false
	end
	local canonical = normalized(name)
	canonical = aliases[canonical] or canonical
	local definition = commandsByName[canonical]
	if definition == nil then
		return false
	end
	for _, alias in definition.Aliases do
		if aliases[normalized(alias)] == canonical then
			aliases[normalized(alias)] = nil
		end
	end
	commandsByName[canonical] = nil
	return true
end

function CommandRegistry:Get(nameOrAlias: string): any?
	if type(nameOrAlias) ~= "string" then
		return nil
	end
	local key = normalized(nameOrAlias)
	return commandsByName[aliases[key] or key]
end

function CommandRegistry:GetAll(): { any }
	local result: { any } = {}
	for _, definition in commandsByName do
		table.insert(result, definition)
	end
	table.sort(result, function(left, right)
		return left.Name < right.Name
	end)
	return result
end

function CommandRegistry:GetForUser(userId: number): { any }
	local checker = getService("PermissionChecker")
	local result: { any } = {}
	for _, definition in self:GetAll() do
		local permission = definition.Permission
		if permission == nil or permission == "" or (type(permission) == "table" and #permission == 0) then
			table.insert(result, definition)
		elseif checker ~= nil and type(checker.CanExecuteCommand) == "function" then
			local ok, allowed = pcall(checker.CanExecuteCommand, checker, userId, definition)
			if ok and allowed == true then
				table.insert(result, definition)
			end
		end
	end
	return result
end

function CommandRegistry:_registerDefinitionValue(value: any, sourceName: string): number
	local count = 0
	if type(value) ~= "table" then
		log("Warn", "Definitions-Modul liefert keine Tabelle: " .. sourceName)
		return count
	end
	if type(value.Name) == "string" and type(value.Run) == "function" then
		local ok, err = self:Register(value)
		if ok then
			return 1
		end
		log("Warn", "Command " .. tostring(value.Name) .. " abgelehnt: " .. tostring(err))
		return count
	end
	for _, definition in ipairs(value) do
		if type(definition) == "table" then
			local ok, err = self:Register(definition)
			if ok then
				count += 1
			else
				log("Warn", "Command aus " .. sourceName .. " abgelehnt: " .. tostring(err))
			end
		end
	end
	if count == 0 then
		for _, definition in pairs(value) do
			if type(definition) == "table" and type(definition.Name) == "string" then
				local ok = self:Register(definition)
				if ok then
					count += 1
				end
			end
		end
	end
	return count
end

function CommandRegistry:_loadDefinitions()
	local folder = script.Parent:FindFirstChild("Definitions")
	if folder == nil then
		log("Debug", "Kein Definitions-Ordner vorhanden – Registry startet leer.")
		return
	end
	local modules: { Instance } = {}
	if folder:IsA("ModuleScript") then
		table.insert(modules, folder)
	else
		for _, child in folder:GetChildren() do
			if #modules >= MAX_DEFINITION_MODULES then
				log("Warn", "Zu viele Definitions-Module – weitere ignoriert.")
				break
			end
			if child:IsA("ModuleScript") then
				table.insert(modules, child)
			end
		end
	end
	table.sort(modules, function(left, right)
		return left.Name < right.Name
	end)

	local registered = 0
	for _, moduleScript in ipairs(modules) do
		local ok, value = pcall(require, moduleScript)
		if not ok then
			log("Warn", "Definitions-Modul " .. moduleScript.Name .. " konnte nicht geladen werden: " .. tostring(value))
		else
			registered += self:_registerDefinitionValue(value, moduleScript.Name)
		end
	end
	log("Info", string.format("%d Commands aus %d Definitions-Modulen geladen.", registered, #modules))
end

local function buildSuggestions(self: any, player: Player, text: any): any
	if type(text) ~= "string" or #text > 500 then
		return { suggestions = {} }
	end
	local parser = getService("CommandParser")
	local prefix = ";"
	if parser ~= nil and type(parser.GetPrefix) == "function" then
		local ok, value = pcall(parser.GetPrefix, parser)
		if ok and type(value) == "string" and value ~= "" then
			prefix = value
		end
	end

	local rest = string.gsub(text, "^%s+", "")
	if string.sub(rest, 1, #prefix) == prefix then
		rest = string.sub(rest, #prefix + 1)
	end
	rest = string.gsub(rest, "^%s+", "")
	if string.gsub(rest, "%s", "") == "" then
		return { suggestions = {} }
	end
	local endsWithSpace = string.match(rest, "%s$") ~= nil
	local tokens: { string } = {}
	if parser ~= nil and type(parser.Tokenize) == "function" then
		local ok, values = pcall(parser.Tokenize, parser, rest)
		if ok and type(values) == "table" then
			tokens = values
		end
	end

	local allowed = self:GetForUser(player.UserId)
	local suggestions: { any } = {}

	-- Command-Namen zuerst, aber nur erlaubte Commands.
	if #tokens == 0 or (#tokens == 1 and not endsWithSpace) then
		local partial = #tokens == 1 and tostring(tokens[1]) or rest
		for _, definition in ipairs(allowed) do
			if #suggestions >= MAX_SUGGESTIONS then
				break
			end
			if beginsWith(definition.Name, partial) then
				table.insert(suggestions, {
					text = definition.Name,
					display = definition.Name,
					description = definition.Description,
				})
			end
		end
		return { suggestions = suggestions }
	end

	local name = string.lower(tostring(tokens[1]))
	local definition = self:Get(name)
	if definition == nil then
		return { suggestions = {} }
	end
	local isAllowed = false
	-- GetForUser liefert Kopien, daher über den Namen vergleichen (nicht über Tabellenidentität).
	for _, candidate in ipairs(allowed) do
		if candidate.Name == definition.Name then
			isAllowed = true
			break
		end
	end
	if not isAllowed then
		return { suggestions = {} }
	end

	local argDefinitions = type(definition.Args) == "table" and definition.Args or {}
	local argIndex = #tokens - 1 + (endsWithSpace and 1 or 0)
	if argIndex < 1 then
		argIndex = 1
	end
	local argDefinition = argDefinitions[argIndex]
	if argDefinition == nil then
		for _, candidate in ipairs(argDefinitions) do
			if type(candidate) == "table" and candidate.Rest == true then
				argDefinition = candidate
				break
			end
		end
	end
	if type(argDefinition) ~= "table" or type(argDefinition.Type) ~= "string" then
		return { suggestions = {} }
	end

	local typeRegistry = getService("TypeRegistry")
	if typeRegistry == nil or type(typeRegistry.Get) ~= "function" then
		return { suggestions = {} }
	end
	local argType = typeRegistry:Get(argDefinition.Type)
	if argType == nil or type(argType.Suggest) ~= "function" then
		return { suggestions = {} }
	end

	local partial = endsWithSpace and "" or tostring(tokens[#tokens])
	local context = {
		Executor = player,
		ExecutorId = player.UserId,
		Framework = framework,
		Source = "UI",
		Reply = function() end,
	}
	local prefixParts = { definition.Name }
	local previousCount = endsWithSpace and #tokens or (#tokens - 1)
	for tokenIndex = 2, previousCount do
		table.insert(prefixParts, quoteToken(tostring(tokens[tokenIndex])))
	end
	local commandPrefix = table.concat(prefixParts, " ")

	-- Typ-Funktionen haben die Signatur Suggest(partial, context) (CONTRACT §7), kein Methodenaufruf.
	local ok, values = pcall(argType.Suggest, partial, context)
	if ok and type(values) == "table" then
		for _, value in ipairs(values) do
			if #suggestions >= MAX_SUGGESTIONS then
				break
			end
			if type(value) == "table" and type(value.text) == "string" and value.text ~= ""
				and type(value.display) == "string" then
				table.insert(suggestions, {
					text = commandPrefix .. " " .. quoteToken(value.text),
					display = value.display,
					description = type(value.description) == "string" and value.description or nil,
				})
			end
		end
	end
	return { suggestions = suggestions }
end

local function commandSummaries(self: any, player: Player): { any }
	local result: { any } = {}
	for _, definition in ipairs(self:GetForUser(player.UserId)) do
		local args: { any } = {}
		for _, arg in ipairs(definition.Args) do
			if type(arg) == "table" then
				table.insert(args, {
					Name = arg.Name,
					Type = type(arg.Type) == "string" and arg.Type or "string",
					Required = arg.Required == true,
					Description = type(arg.Description) == "string" and arg.Description or "",
					Default = serializable(arg.Default),
					Rest = arg.Rest == true,
				})
			end
		end
		table.insert(result, {
			Name = definition.Name,
			Aliases = copyList(definition.Aliases, MAX_ALIASES),
			Category = definition.Category,
			Description = definition.Description,
			Permission = type(definition.Permission) == "string" and definition.Permission or nil,
			Args = args,
		})
	end
	return result
end

local function commandHistory(): { any }
	local executor = getService("CommandExecutor")
	if executor == nil or type(executor.GetHistory) ~= "function" then
		return {}
	end
	local ok, history = pcall(executor.GetHistory, executor, 100)
	if ok and type(history) == "table" then
		return history
	end
	return {}
end

local function bindChat(self: any, player: Player)
	if chatConnections[player.UserId] ~= nil then
		return
	end
	local connection = player.Chatted:Connect(function(message: any)
		if type(message) ~= "string" then
			return
		end
		local parser = getService("CommandParser")
		local prefix = ";"
		if parser ~= nil and type(parser.GetPrefix) == "function" then
			local ok, value = pcall(parser.GetPrefix, parser)
			if ok and type(value) == "string" and value ~= "" then
				prefix = value
			end
		end
		local trimmed = string.gsub(message, "^%s+", "")
		if string.sub(trimmed, 1, #prefix) ~= prefix then
			return
		end
		local executor = getService("CommandExecutor")
		if executor == nil or type(executor.Execute) ~= "function" then
			return
		end
		pcall(function()
			executor:Execute(player.UserId, message, "Chat")
		end)
	end)
	chatConnections[player.UserId] = connection
	maid:Give(connection)
end

function CommandRegistry:Start()
	if started then
		return
	end
	started = true
	self:_loadDefinitions()

	local remote = getService("RemoteService")
	if remote ~= nil then
		remote:OnCommand(function(player: Player, text: string)
			local executor = getService("CommandExecutor")
			if executor == nil or type(executor.Execute) ~= "function" then
				return { success = false, message = "Das Befehlssystem ist noch nicht bereit." }
			end
			local ok, response = pcall(executor.Execute, executor, player.UserId, text, "UI")
			if not ok or type(response) ~= "table" then
				return { success = false, message = "Der Befehl konnte nicht ausgeführt werden." }
			end
			return response
		end)

		remote:OnAutocomplete(function(player: Player, text: string)
			local ok, response = pcall(buildSuggestions, self, player, text)
			if not ok or type(response) ~= "table" then
				return { suggestions = {} }
			end
			return response
		end)

		remote:OnRequest("GetCommands", "Admin.Panel", function(player: Player)
			local ok, summaries = pcall(commandSummaries, self, player)
			if not ok or type(summaries) ~= "table" then
				return {}
			end
			return summaries
		end)

		remote:OnRequest("GetCommandHistory", "Admin.Panel", function()
			return commandHistory()
		end)
	end

	maid:Give(Players.PlayerAdded:Connect(function(player: Player)
		bindChat(self, player)
	end))
	maid:Give(Players.PlayerRemoving:Connect(function(player: Player)
		local connection = chatConnections[player.UserId]
		if connection ~= nil then
			pcall(function()
				connection:Disconnect()
			end)
			chatConnections[player.UserId] = nil
		end
	end))
	for _, player in ipairs(Players:GetPlayers()) do
		bindChat(self, player)
	end
end

function CommandRegistry:Destroy()
	if maid ~= nil then
		maid:Clean()
	end
	table.clear(chatConnections)
	table.clear(aliases)
	table.clear(commandsByName)
	started = false
	framework = nil
end

return CommandRegistry
]=])
add("ServerScriptService/Headcraft/Commands/Definitions/AntiCheat", "ModuleScript", [=[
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
]=])
add("ServerScriptService/Headcraft/Commands/Definitions/Moderation", "ModuleScript", [=[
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
]=])
add("ServerScriptService/Headcraft/Commands/Definitions/Permissions", "ModuleScript", [=[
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
]=])
add("ServerScriptService/Headcraft/Commands/Definitions/Player", "ModuleScript", [=[
--!nonstrict
-- Spielerbezogene Commands. Alle Zielangaben kommen aus TypeRegistry und
-- können Online-Player oder Offline-Deskriptoren sein. Rechte- und Zielprüfung
-- laufen zusätzlich serverseitig über PermissionChecker/PermissionService.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Headcraft.Shared
local Constants = require(Shared.Constants)
local Util = require(Shared.Utilities.Util)

local Definitions = {}

-- Der gefrorene Zustand liegt pro UserId im Modul. Die Verbindung wird beim
-- Aufheben des Freeze und beim Verlassen des Servers sauber getrennt.
local frozen: { [number]: any } = {}

Players.PlayerRemoving:Connect(function(player: Player)
	local state = frozen[player.UserId]
	if state == nil then
		return
	end
	if state.connection ~= nil then
		pcall(function()
			state.connection:Disconnect()
		end)
	end
	frozen[player.UserId] = nil
end)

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

local function playerOf(value: any): Player?
	if typeof(value) == "Instance" and value:IsA("Player") and value.Parent ~= nil then
		return value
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

local function reasonOf(value: any, fallback: string): string
	if type(value) == "string" and value ~= "" then
		return Util.truncate(value, 500)
	end
	return fallback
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

local function pushFreeze(context: any, player: Player?, frozenState: boolean)
	if player == nil then
		return
	end
	local playerService = tryService(context, "PlayerService")
	if playerService ~= nil and type(playerService.SetFrozen) == "function" then
		pcall(playerService.SetFrozen, playerService, player.UserId, frozenState)
		return
	end
	local remote = tryService(context, "RemoteService")
	if remote ~= nil and type(remote.Push) == "function" then
		pcall(remote.Push, remote, player, Constants.Channels.Freeze, { frozen = frozenState })
	end
end

local function applyFreezeToCharacter(userId: number)
	local state = frozen[userId]
	if state == nil then
		return
	end
	local player = Players:GetPlayerByUserId(userId)
	local character = player ~= nil and player.Character or nil
	if character == nil then
		return
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if root ~= nil and root:IsA("BasePart") then
		if state.anchored == nil then
			state.anchored = root.Anchored
		end
		pcall(function()
			root.Anchored = true
		end)
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid ~= nil then
		if state.walkSpeed == nil then
			state.walkSpeed = humanoid.WalkSpeed
		end
		if state.jumpPower == nil then
			state.jumpPower = humanoid.JumpPower
		end
		pcall(function()
			humanoid.WalkSpeed = 0
			humanoid.JumpPower = 0
		end)
	end
end

local function freezeTarget(context: any, player: Player): (boolean, string?)
	local userId = player.UserId
	if frozen[userId] ~= nil then
		return true, labelOf(player) .. " ist bereits eingefroren."
	end
	local state = { anchored = nil, walkSpeed = nil, jumpPower = nil, connection = nil }
	frozen[userId] = state
	applyFreezeToCharacter(userId)
	local ok, connection = pcall(function()
		return player.CharacterAdded:Connect(function()
			task.defer(applyFreezeToCharacter, userId)
		end)
	end)
	if ok then
		state.connection = connection
	end
	pushFreeze(context, player, true)
	return true, labelOf(player) .. " wurde eingefroren."
end

local function unfreezeTarget(context: any, player: Player): (boolean, string?)
	local userId = player.UserId
	local state = frozen[userId]
	if state == nil then
		return true, labelOf(player) .. " ist nicht eingefroren."
	end
	if state.connection ~= nil then
		pcall(function()
			state.connection:Disconnect()
		end)
	end
	local character = player.Character
	if character ~= nil then
		local root = character:FindFirstChild("HumanoidRootPart")
		if root ~= nil and root:IsA("BasePart") then
			pcall(function()
				root.Anchored = state.anchored == true
			end)
		end
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if humanoid ~= nil then
			pcall(function()
				humanoid.WalkSpeed = type(state.walkSpeed) == "number" and state.walkSpeed or 16
				humanoid.JumpPower = type(state.jumpPower) == "number" and state.jumpPower or 50
			end)
		end
	end
	frozen[userId] = nil
	pushFreeze(context, player, false)
	return true, labelOf(player) .. " wurde freigegeben."
end

local function teleportPlayer(context: any, player: Player, destination: CFrame): (boolean, string?)
	local movement = tryService(context, "MovementExceptions")
	if movement ~= nil and type(movement.Teleport) == "function" then
		local ok, moved = pcall(movement.Teleport, movement, player, destination)
		if ok and moved == true then
			return true, nil
		end
	end
	local character = player.Character
	local root = character ~= nil and character:FindFirstChild("HumanoidRootPart") or nil
	if root == nil or not root:IsA("BasePart") then
		return false, "Kein HumanoidRootPart vorhanden."
	end
	local ok, err = pcall(function()
		root:PivotTo(destination)
	end)
	if not ok then
		return false, "Teleport fehlgeschlagen: " .. tostring(err)
	end
	return true, nil
end

local function summarize(results: { string }, successCount: number, total: number, verb: string): (boolean, string)
	local text = verb .. ": " .. tostring(successCount) .. "/" .. tostring(total) .. " erfolgreich."
	if #results > 0 then
		text = text .. " " .. table.concat(results, " ")
	end
	return successCount > 0, Util.truncate(text, 500)
end

Definitions[#Definitions + 1] = {
	Name = "kick",
	Aliases = { "k" },
	Category = "Player",
	Description = "Kickt einen oder mehrere online Spieler mit Begründung.",
	Permission = Constants.Permissions.PlayerKick,
	Args = {
		{ Name = "targets", Type = "players", Required = true, Description = "Zielspieler" },
		{ Name = "reason", Type = "string", Required = false, Default = "Kein Grund angegeben", Rest = true, Description = "Grund" },
	},
	Run = function(context: any, args: any)
		local executorId = executorIdOf(context)
		if executorId == nil then
			return false, "Ungültige Spielerkennung."
		end
		local service = tryService(context, "KickService")
		if service == nil or type(service.Kick) ~= "function" then
			return false, "KickService ist nicht verfügbar."
		end
		local reason = reasonOf(args.reason, "Kein Grund angegeben")
		local targets = type(args.targets) == "table" and args.targets or {}
		local notes: { string } = {}
		local successCount = 0
		for _, target in ipairs(targets) do
			local targetId = userIdOf(target)
			if targetId == nil then
				table.insert(notes, "Ungültiges Ziel.")
			else
				local allowed, err = canTarget(context, executorId, targetId)
				if not allowed then
					table.insert(notes, err or "Ziel abgelehnt.")
				else
					local ok, applied, message = pcall(service.Kick, service, executorId, targetId, reason, "Command")
					if ok and applied == true then
						successCount += 1
					else
						table.insert(notes, ok and tostring(message) or ("Kick fehlgeschlagen: " .. tostring(applied)))
					end
				end
			end
		end
		return summarize(notes, successCount, #targets, "Kick")
	end,
}

Definitions[#Definitions + 1] = {
	Name = "ban",
	Aliases = { "b" },
	Category = "Player",
	Description = "Bannt einen oder mehrere Spieler dauerhaft oder temporär.",
	Permission = Constants.Permissions.PlayerBan,
	Args = {
		{ Name = "targets", Type = "players", Required = true, Description = "Zielspieler" },
		{ Name = "duration", Type = "duration", Required = false, Description = "Dauer oder perm" },
		{ Name = "reason", Type = "string", Required = false, Default = "Kein Grund angegeben", Rest = true, Description = "Grund" },
	},
	Run = function(context: any, args: any)
		local executorId = executorIdOf(context)
		if executorId == nil then
			return false, "Ungültige Spielerkennung."
		end
		local service = tryService(context, "BanService")
		if service == nil or type(service.Ban) ~= "function" then
			return false, "BanService ist nicht verfügbar."
		end
		local duration = args.duration
		if duration ~= nil and (type(duration) ~= "number" or duration <= 0) then
			return false, "Ungültige Ban-Dauer."
		end
		local reason = reasonOf(args.reason, "Kein Grund angegeben")
		local targets = type(args.targets) == "table" and args.targets or {}
		local notes: { string } = {}
		local successCount = 0
		for _, target in ipairs(targets) do
			local targetId = userIdOf(target)
			if targetId == nil then
				table.insert(notes, "Ungültiges Ziel.")
			else
				local allowed, err = canTarget(context, executorId, targetId)
				if not allowed then
					table.insert(notes, err or "Ziel abgelehnt.")
				else
					local ok, applied, message = pcall(service.Ban, service, executorId, targetId, reason, duration, "Command")
					if ok and applied == true then
						successCount += 1
					else
						table.insert(notes, ok and tostring(message) or ("Ban fehlgeschlagen: " .. tostring(applied)))
					end
				end
			end
		end
		return summarize(notes, successCount, #targets, "Ban")
	end,
}

Definitions[#Definitions + 1] = {
	Name = "unban",
	Aliases = { "ub" },
	Category = "Player",
	Description = "Hebt einen Ban über die UserId oder einen Offline-Deskriptor auf.",
	Permission = Constants.Permissions.PlayerBan,
	Args = {
		{ Name = "target", Type = "player", Required = true, Description = "Zielspieler oder UserId" },
		{ Name = "reason", Type = "string", Required = false, Default = "Ban aufgehoben", Rest = true, Description = "Grund" },
	},
	Run = function(context: any, args: any)
		local executorId = executorIdOf(context)
		local targetId = userIdOf(args.target)
		if executorId == nil or targetId == nil then
			return false, "Ungültige Spielerkennung."
		end
		local service = tryService(context, "BanService")
		if service == nil or type(service.Unban) ~= "function" then
			return false, "BanService ist nicht verfügbar."
		end
		local allowed, err = canTarget(context, executorId, targetId)
		if not allowed then
			return false, err or "Ziel abgelehnt."
		end
		local ok, applied, message = pcall(service.Unban, service, executorId, targetId,
			reasonOf(args.reason, "Ban aufgehoben"), "Command")
		if not ok then
			return false, "Unban fehlgeschlagen: " .. tostring(applied)
		end
		return applied == true, Util.truncate(tostring(message), 500)
	end,
}

Definitions[#Definitions + 1] = {
	Name = "tempban",
	Aliases = { "tb" },
	Category = "Player",
	Description = "Bannt einen oder mehrere Spieler für eine endliche Dauer.",
	Permission = Constants.Permissions.PlayerBan,
	Args = {
		{ Name = "targets", Type = "players", Required = true, Description = "Zielspieler" },
		{ Name = "duration", Type = "duration", Required = true, Description = "Endliche Dauer" },
		{ Name = "reason", Type = "string", Required = false, Default = "Kein Grund angegeben", Rest = true, Description = "Grund" },
	},
	Run = function(context: any, args: any)
		local executorId = executorIdOf(context)
		if executorId == nil then
			return false, "Ungültige Spielerkennung."
		end
		if type(args.duration) ~= "number" or args.duration <= 0 then
			return false, "Ein temporärer Ban benötigt eine endliche Dauer."
		end
		local service = tryService(context, "BanService")
		if service == nil or type(service.Ban) ~= "function" then
			return false, "BanService ist nicht verfügbar."
		end
		local targets = type(args.targets) == "table" and args.targets or {}
		local reason = reasonOf(args.reason, "Kein Grund angegeben")
		local notes: { string } = {}
		local successCount = 0
		for _, target in ipairs(targets) do
			local targetId = userIdOf(target)
			if targetId == nil then
				table.insert(notes, "Ungültiges Ziel.")
			else
				local allowed, err = canTarget(context, executorId, targetId)
				if not allowed then
					table.insert(notes, err or "Ziel abgelehnt.")
				else
					local ok, applied, message = pcall(service.Ban, service, executorId, targetId,
						reason, args.duration, "Command")
					if ok and applied == true then
						successCount += 1
					else
						table.insert(notes, ok and tostring(message) or ("Ban fehlgeschlagen: " .. tostring(applied)))
					end
				end
			end
		end
		return summarize(notes, successCount, #targets, "Tempban")
	end,
}

Definitions[#Definitions + 1] = {
	Name = "warn",
	Aliases = { "w" },
	Category = "Player",
	Description = "Verwarnt einen oder mehrere Spieler dauerhaft in der History.",
	Permission = Constants.Permissions.ModerationWarn,
	Args = {
		{ Name = "targets", Type = "players", Required = true, Description = "Zielspieler" },
		{ Name = "reason", Type = "string", Required = true, Rest = true, Description = "Grund der Verwarnung" },
	},
	Run = function(context: any, args: any)
		local executorId = executorIdOf(context)
		if executorId == nil then
			return false, "Ungültige Spielerkennung."
		end
		local service = tryService(context, "WarnService")
		if service == nil or type(service.Warn) ~= "function" then
			return false, "WarnService ist nicht verfügbar."
		end
		local reason = reasonOf(args.reason, "Kein Grund angegeben")
		local targets = type(args.targets) == "table" and args.targets or {}
		local notes: { string } = {}
		local successCount = 0
		for _, target in ipairs(targets) do
			local targetId = userIdOf(target)
			if targetId == nil then
				table.insert(notes, "Ungültiges Ziel.")
			else
				local allowed, err = canTarget(context, executorId, targetId)
				if not allowed then
					table.insert(notes, err or "Ziel abgelehnt.")
				else
					local ok, applied, message = pcall(service.Warn, service, executorId, targetId, reason, "Command")
					if ok and applied == true then
						successCount += 1
					else
						table.insert(notes, ok and tostring(message) or ("Warnung fehlgeschlagen: " .. tostring(applied)))
					end
				end
			end
		end
		return summarize(notes, successCount, #targets, "Warnung")
	end,
}

Definitions[#Definitions + 1] = {
	Name = "mute",
	Aliases = { "m" },
	Category = "Player",
	Description = "Schaltet einen oder mehrere Spieler für eine Dauer oder dauerhaft stumm.",
	Permission = Constants.Permissions.ModerationMute,
	Args = {
		{ Name = "targets", Type = "players", Required = true, Description = "Zielspieler" },
		{ Name = "duration", Type = "duration", Required = false, Description = "Dauer oder perm" },
		{ Name = "reason", Type = "string", Required = false, Default = "Kein Grund angegeben", Rest = true, Description = "Grund" },
	},
	Run = function(context: any, args: any)
		local executorId = executorIdOf(context)
		if executorId == nil then
			return false, "Ungültige Spielerkennung."
		end
		local service = tryService(context, "MuteService")
		if service == nil or type(service.Mute) ~= "function" then
			return false, "MuteService ist nicht verfügbar."
		end
		local duration = args.duration
		if duration ~= nil and (type(duration) ~= "number" or duration <= 0) then
			return false, "Ungültige Mute-Dauer."
		end
		local targets = type(args.targets) == "table" and args.targets or {}
		local reason = reasonOf(args.reason, "Kein Grund angegeben")
		local notes: { string } = {}
		local successCount = 0
		for _, target in ipairs(targets) do
			local targetId = userIdOf(target)
			if targetId == nil then
				table.insert(notes, "Ungültiges Ziel.")
			else
				local allowed, err = canTarget(context, executorId, targetId)
				if not allowed then
					table.insert(notes, err or "Ziel abgelehnt.")
				else
					local ok, applied, message = pcall(service.Mute, service, executorId, targetId,
						duration, reason, "Command")
					if ok and applied == true then
						successCount += 1
					else
						table.insert(notes, ok and tostring(message) or ("Mute fehlgeschlagen: " .. tostring(applied)))
					end
				end
			end
		end
		return summarize(notes, successCount, #targets, "Mute")
	end,
}

Definitions[#Definitions + 1] = {
	Name = "unmute",
	Aliases = { "um" },
	Category = "Player",
	Description = "Hebt die Stummschaltung für einen oder mehrere Spieler auf.",
	Permission = Constants.Permissions.ModerationMute,
	Args = {
		{ Name = "targets", Type = "players", Required = true, Description = "Zielspieler" },
		{ Name = "reason", Type = "string", Required = false, Default = "Mute aufgehoben", Rest = true, Description = "Grund" },
	},
	Run = function(context: any, args: any)
		local executorId = executorIdOf(context)
		if executorId == nil then
			return false, "Ungültige Spielerkennung."
		end
		local service = tryService(context, "MuteService")
		if service == nil or type(service.Unmute) ~= "function" then
			return false, "MuteService ist nicht verfügbar."
		end
		local targets = type(args.targets) == "table" and args.targets or {}
		local reason = reasonOf(args.reason, "Mute aufgehoben")
		local notes: { string } = {}
		local successCount = 0
		for _, target in ipairs(targets) do
			local targetId = userIdOf(target)
			if targetId == nil then
				table.insert(notes, "Ungültiges Ziel.")
			else
				local allowed, err = canTarget(context, executorId, targetId)
				if not allowed then
					table.insert(notes, err or "Ziel abgelehnt.")
				else
					local ok, applied, message = pcall(service.Unmute, service, executorId, targetId, reason, "Command")
					if ok and applied == true then
						successCount += 1
					else
						table.insert(notes, ok and tostring(message) or ("Unmute fehlgeschlagen: " .. tostring(applied)))
					end
				end
			end
		end
		return summarize(notes, successCount, #targets, "Unmute")
	end,
}

Definitions[#Definitions + 1] = {
	Name = "freeze",
	Aliases = { "fz" },
	Category = "Player",
	Description = "Friert einen oder mehrere Spieler serverseitig ein.",
	Permission = Constants.Permissions.PlayerManage,
	Args = {
		{ Name = "targets", Type = "players", Required = true, Description = "Zielspieler" },
	},
	Run = function(context: any, args: any)
		local executorId = executorIdOf(context)
		if executorId == nil then
			return false, "Ungültige Spielerkennung."
		end
		local targets = type(args.targets) == "table" and args.targets or {}
		local notes: { string } = {}
		local successCount = 0
		for _, target in ipairs(targets) do
			local player = playerOf(target)
			local targetId = userIdOf(target)
			if player == nil or targetId == nil then
				table.insert(notes, "Offline-Ziele können nicht eingefroren werden.")
			else
				local allowed, err = canTarget(context, executorId, targetId)
				if not allowed then
					table.insert(notes, err or "Ziel abgelehnt.")
				else
					local ok, message = freezeTarget(context, player)
					if ok then
						successCount += 1
					else
						table.insert(notes, tostring(message))
					end
				end
			end
		end
		return summarize(notes, successCount, #targets, "Freeze")
	end,
}

Definitions[#Definitions + 1] = {
	Name = "unfreeze",
	Aliases = { "ufz" },
	Category = "Player",
	Description = "Gibt eingefrorene Spieler wieder frei und stellt ihre Bewegung wieder her.",
	Permission = Constants.Permissions.PlayerManage,
	Args = {
		{ Name = "targets", Type = "players", Required = true, Description = "Zielspieler" },
	},
	Run = function(context: any, args: any)
		local executorId = executorIdOf(context)
		if executorId == nil then
			return false, "Ungültige Spielerkennung."
		end
		local targets = type(args.targets) == "table" and args.targets or {}
		local notes: { string } = {}
		local successCount = 0
		for _, target in ipairs(targets) do
			local player = playerOf(target)
			local targetId = userIdOf(target)
			if player == nil or targetId == nil then
				table.insert(notes, "Offline-Ziele können nicht freigegeben werden.")
			else
				local allowed, err = canTarget(context, executorId, targetId)
				if not allowed then
					table.insert(notes, err or "Ziel abgelehnt.")
				else
					local ok, message = unfreezeTarget(context, player)
					if ok then
						successCount += 1
					else
						table.insert(notes, tostring(message))
					end
				end
			end
		end
		return summarize(notes, successCount, #targets, "Unfreeze")
	end,
}

Definitions[#Definitions + 1] = {
	Name = "bring",
	Aliases = { "br" },
	Category = "Player",
	Description = "Holt Zielspieler zum ausführenden Administrator.",
	Permission = Constants.Permissions.PlayerTeleport,
	Args = {
		{ Name = "targets", Type = "players", Required = true, Description = "Zielspieler" },
	},
	Run = function(context: any, args: any)
		local executor = playerOf(context.Executor)
		local executorId = executorIdOf(context)
		if executor == nil or executorId == nil then
			return false, "Der ausführende Spieler ist nicht online."
		end
		local executorRoot = executor.Character ~= nil and executor.Character:FindFirstChild("HumanoidRootPart") or nil
		if executorRoot == nil or not executorRoot:IsA("BasePart") then
			return false, "Kein gültiger Character beim ausführenden Spieler."
		end
		local targets = type(args.targets) == "table" and args.targets or {}
		local notes: { string } = {}
		local successCount = 0
		local slot = 1
		for _, target in ipairs(targets) do
			local player = playerOf(target)
			local targetId = userIdOf(target)
			if player == nil or targetId == nil then
				table.insert(notes, "Offline-Ziele können nicht teleportiert werden.")
			elseif targetId == executorId then
				table.insert(notes, "Der ausführende Spieler wurde übersprungen.")
			else
				local allowed, err = canTarget(context, executorId, targetId)
				if not allowed then
					table.insert(notes, err or "Ziel abgelehnt.")
				else
					local offset = ((slot - 1) % 5) * 3
					local destination = executorRoot.CFrame + Vector3.new(offset, 0, 3)
					local ok, teleportErr = teleportPlayer(context, player, destination)
					if ok then
						successCount += 1
						slot += 1
					else
						table.insert(notes, tostring(teleportErr))
					end
				end
			end
		end
		return summarize(notes, successCount, #targets, "Bring")
	end,
}

Definitions[#Definitions + 1] = {
	Name = "goto",
	Aliases = { "gt" },
	Category = "Player",
	Description = "Teleportiert den ausführenden Spieler zu einem Zielspieler.",
	Permission = Constants.Permissions.PlayerTeleport,
	Args = {
		{ Name = "target", Type = "player", Required = true, Description = "Zielspieler" },
	},
	Run = function(context: any, args: any)
		local executor = playerOf(context.Executor)
		local executorId = executorIdOf(context)
		if executor == nil or executorId == nil then
			return false, "Der ausführende Spieler ist nicht online."
		end
		local target = playerOf(args.target)
		local targetId = userIdOf(args.target)
		if target == nil or targetId == nil then
			return false, "Das Ziel ist nicht online."
		end
		local allowed, err = canTarget(context, executorId, targetId)
		if not allowed then
			return false, err or "Ziel abgelehnt."
		end
		local targetRoot = target.Character ~= nil and target.Character:FindFirstChild("HumanoidRootPart") or nil
		if targetRoot == nil or not targetRoot:IsA("BasePart") then
			return false, "Das Ziel hat keinen gültigen Character."
		end
		local ok, teleportErr = teleportPlayer(context, executor, targetRoot.CFrame + Vector3.new(0, 2, 0))
		if not ok then
			return false, tostring(teleportErr)
		end
		return true, "Zu " .. labelOf(args.target) .. " teleportiert."
	end,
}

Definitions[#Definitions + 1] = {
	Name = "teleport",
	Aliases = { "tp" },
	Category = "Player",
	Description = "Teleportiert ein Ziel zu Koordinaten oder zu einem Spieler.",
	Permission = Constants.Permissions.PlayerTeleport,
	Args = {
		{ Name = "target", Type = "player", Required = true, Description = "Zielspieler" },
		{ Name = "destination", Type = "string", Required = true, Rest = true, Description = "x,y,z oder Spielername" },
	},
	Run = function(context: any, args: any)
		local executorId = executorIdOf(context)
		if executorId == nil then
			return false, "Ungültige Spielerkennung."
		end
		local target = playerOf(args.target)
		local targetId = userIdOf(args.target)
		if target == nil or targetId == nil then
			return false, "Das Ziel ist nicht online."
		end
		local allowed, err = canTarget(context, executorId, targetId)
		if not allowed then
			return false, err or "Ziel abgelehnt."
		end
		local destinationText = type(args.destination) == "string" and args.destination or ""
		local coordinates = string.split(destinationText, ",")
		local destination: CFrame? = nil
		if #coordinates == 3 then
			local x = tonumber(coordinates[1])
			local y = tonumber(coordinates[2])
			local z = tonumber(coordinates[3])
			if x ~= nil and y ~= nil and z ~= nil
				and x == x and y == y and z == z
				and math.abs(x) <= 100000 and math.abs(y) <= 100000 and math.abs(z) <= 100000 then
				destination = CFrame.new(x, y, z)
			end
		end
		if destination == nil then
			local playerService = tryService(context, "PlayerService")
			if playerService == nil or type(playerService.FindPlayers) ~= "function" then
				return false, "Ziel konnte nicht aufgelöst werden."
			end
			local ok, found = pcall(playerService.FindPlayers, playerService, destinationText, context.Executor)
			if not ok or type(found) ~= "table" or #found ~= 1 then
				return false, "Der Zielort ist nicht eindeutig."
			end
			local destinationPlayer = playerOf(found[1])
			if destinationPlayer == nil then
				return false, "Der Zielspieler ist nicht online."
			end
			local destinationRoot = destinationPlayer.Character ~= nil
				and destinationPlayer.Character:FindFirstChild("HumanoidRootPart") or nil
			if destinationRoot == nil or not destinationRoot:IsA("BasePart") then
				return false, "Der Zielspieler hat keinen gültigen Character."
			end
			destination = destinationRoot.CFrame + Vector3.new(0, 2, 0)
		end
		local ok, teleportErr = teleportPlayer(context, target, destination)
		if not ok then
			return false, tostring(teleportErr)
		end
		return true, labelOf(args.target) .. " wurde teleportiert."
	end,
}

Definitions[#Definitions + 1] = {
	Name = "respawn",
	Aliases = { "rs" },
	Category = "Player",
	Description = "Lädt den Character eines oder mehrerer Spieler neu.",
	Permission = Constants.Permissions.PlayerManage,
	Args = {
		{ Name = "targets", Type = "players", Required = true, Description = "Zielspieler" },
	},
	Run = function(context: any, args: any)
		local executorId = executorIdOf(context)
		if executorId == nil then
			return false, "Ungültige Spielerkennung."
		end
		local targets = type(args.targets) == "table" and args.targets or {}
		local notes: { string } = {}
		local successCount = 0
		for _, target in ipairs(targets) do
			local player = playerOf(target)
			local targetId = userIdOf(target)
			if player == nil or targetId == nil then
				table.insert(notes, "Offline-Ziele können nicht neu geladen werden.")
			else
				local allowed, err = canTarget(context, executorId, targetId)
				if not allowed then
					table.insert(notes, err or "Ziel abgelehnt.")
				else
					local ok, loadErr = pcall(function()
						player:LoadCharacter()
					end)
					if ok then
						successCount += 1
					else
						table.insert(notes, "Respawn fehlgeschlagen: " .. tostring(loadErr))
					end
				end
			end
		end
		return summarize(notes, successCount, #targets, "Respawn")
	end,
}

Definitions[#Definitions + 1] = {
	Name = "spectate",
	Aliases = { "spec" },
	Category = "Player",
	Description = "Setzt oder beendet die Zuschaueransicht des ausführenden Spielers.",
	Permission = Constants.Permissions.AdminPanel,
	Args = {
		{ Name = "target", Type = "string", Required = false, Default = "off", Rest = true, Description = "Zielspieler oder off" },
	},
	Run = function(context: any, args: any)
		local executor = playerOf(context.Executor)
		if executor == nil then
			return false, "Der ausführende Spieler ist nicht online."
		end
		local remote = tryService(context, "RemoteService")
		if remote == nil or type(remote.Push) ~= "function" then
			return false, "RemoteService ist nicht verfügbar."
		end
		local raw = type(args.target) == "string" and args.target or "off"
		local lower = string.lower(raw)
		if lower == "off" or lower == "stop" or lower == "none" or lower == "clear" then
			pcall(remote.Push, remote, executor, Constants.Channels.Spectate, { targetUserId = nil })
			return true, "Zuschaueransicht beendet."
		end
		local targetId: number? = nil
		local numeric = tonumber(raw)
		if numeric ~= nil and numeric % 1 == 0 and numeric > 0 then
			targetId = numeric
		else
			local playerService = tryService(context, "PlayerService")
			if playerService ~= nil and type(playerService.FindPlayers) == "function" then
				local ok, found = pcall(playerService.FindPlayers, playerService, raw, executor)
				if ok and type(found) == "table" and #found == 1 then
					targetId = userIdOf(found[1])
				end
			end
		end
		if targetId == nil then
			return false, "Zielspieler nicht eindeutig."
		end
		if Players:GetPlayerByUserId(targetId) == nil then
			return false, "Der Zielspieler ist nicht online."
		end
		pcall(remote.Push, remote, executor, Constants.Channels.Spectate, { targetUserId = targetId })
		return true, "Zuschaueransicht auf UserId " .. tostring(targetId) .. " gesetzt."
	end,
}

return Definitions
]=])
add("ServerScriptService/Headcraft/Commands/Definitions/Server", "ModuleScript", [=[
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
]=])
add("ServerScriptService/Headcraft/Commands/Definitions/Utility", "ModuleScript", [=[
--!nonstrict
-- Hilfecommands. Sie lesen nur die CommandRegistry und sind für jeden Spieler
-- verfügbar. Die Registry liefert bereits die für den Nutzer erlaubten Commands.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Headcraft.Shared
local Util = require(Shared.Utilities.Util)

local Definitions = {}
local MAX_LISTED = 50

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

local function executorIdOf(context: any): number?
	if type(context) ~= "table" then
		return nil
	end
	local id = context.ExecutorId
	if type(id) == "number" and id % 1 == 0 and id > 0 then
		return id
	end
	if typeof(context.Executor) == "Instance" and context.Executor:IsA("Player") then
		return context.Executor.UserId
	end
	return nil
end

local function allowedCommands(context: any): { any }?
	local executorId = executorIdOf(context)
	if executorId == nil then
		return nil
	end
	local registry = tryService(context, "CommandRegistry")
	if registry == nil or type(registry.GetForUser) ~= "function" then
		return nil
	end
	local ok, commands = pcall(registry.GetForUser, registry, executorId)
	if not ok or type(commands) ~= "table" then
		return nil
	end
	return commands
end

local function describe(definition: any): string
	if type(definition) ~= "table" then
		return "Unbekannter Command."
	end
	local aliases = type(definition.Aliases) == "table" and definition.Aliases or {}
	local args = type(definition.Args) == "table" and definition.Args or {}
	local parts: { string } = {}
	for _, alias in ipairs(aliases) do
		if #parts >= 6 then
			break
		end
		if type(alias) == "string" then
			table.insert(parts, alias)
		end
	end
	local text = tostring(definition.Name)
	if #parts > 0 then
		text = text .. " (" .. table.concat(parts, ", ") .. ")"
	end
	text = text .. " — " .. tostring(definition.Description or "Keine Beschreibung verfügbar.")
	if #args > 0 then
		local argNames: { string } = {}
		for _, arg in ipairs(args) do
			if #argNames >= 8 then
				break
			end
			if type(arg) == "table" and type(arg.Name) == "string" then
				table.insert(argNames, arg.Name .. ":" .. tostring(arg.Type or "string"))
			end
		end
		if #argNames > 0 then
			text = text .. " | Argumente: " .. table.concat(argNames, ", ")
		end
	end
	return text
end

Definitions[#Definitions + 1] = {
	Name = "help",
	Aliases = { "h" },
	Category = "Utility",
	Description = "Zeigt die erlaubten Commands oder die Details eines einzelnen Commands.",
	Args = {
		{ Name = "command", Type = "command", Required = false, Description = "Commandname oder Alias" },
	},
	Run = function(context: any, args: any)
		local commands = allowedCommands(context)
		if commands == nil then
			return false, "Die Command-Liste ist nicht verfügbar."
		end
		if args.command ~= nil then
			local name = type(args.command) == "string" and string.lower(args.command) or ""
			local found = nil
			for _, definition in ipairs(commands) do
				if type(definition) == "table" and type(definition.Name) == "string"
					and string.lower(definition.Name) == name then
					found = definition
					break
				end
			end
			if found == nil then
				return false, "Du hast keinen Zugriff auf diesen Command."
			end
			return true, describe(found), found
		end
		local lines: { string } = {}
		for _, definition in ipairs(commands) do
			if #lines >= MAX_LISTED then
				break
			end
			table.insert(lines, describe(definition))
		end
		local message = #commands .. " verfügbare Command(s)."
		if #lines > 0 then
			message = message .. "\n" .. table.concat(lines, "\n")
		end
		return true, Util.truncate(message, 500), { commands = commands }
	end,
}

Definitions[#Definitions + 1] = {
	Name = "cmds",
	Aliases = { "commands" },
	Category = "Utility",
	Description = "Listet alle für dich erlaubten Commands, optional nach Kategorie gefiltert.",
	Args = {
		{ Name = "category", Type = "string", Required = false, Description = "Kategorie, z. B. Player oder Moderation" },
	},
	Run = function(context: any, args: any)
		local commands = allowedCommands(context)
		if commands == nil then
			return false, "Die Command-Liste ist nicht verfügbar."
		end
		local category = type(args.category) == "string" and string.lower(args.category) or ""
		local filtered: { any } = {}
		for _, definition in ipairs(commands) do
			if type(definition) == "table" then
				if category == "" or string.lower(tostring(definition.Category or "")) == category then
					table.insert(filtered, definition)
				end
			end
		end
		table.sort(filtered, function(left, right)
			return tostring(left.Name) < tostring(right.Name)
		end)
		local lines: { string } = {}
		for _, definition in ipairs(filtered) do
			if #lines >= MAX_LISTED then
				break
			end
			table.insert(lines, tostring(definition.Name))
		end
		local message = tostring(#filtered) .. " Command(s)"
		if category ~= "" then
			message = message .. " in " .. category
		end
		message = message .. "."
		if #lines > 0 then
			message = message .. "\n" .. table.concat(lines, ", ")
		end
		return true, Util.truncate(message, 500), { commands = filtered }
	end,
}

return Definitions
]=])
add("ServerScriptService/Headcraft/Commands/PermissionChecker", "ModuleScript", [=[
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
]=])
add("ServerScriptService/Headcraft/Commands/TypeRegistry", "ModuleScript", [=[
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
]=])
add("ServerScriptService/Headcraft/Configuration", "ModuleScript", [=[
--!strict
-- Serverseitige Konfiguration. Diese Tabelle wird nie an Clients repliziert.
return {
	-- Projekt-ID aus /setuproblox bzw. dem Headcraft-Dashboard (Format prj_ + 12 Hex-Zeichen).
	-- Die Projekt-ID ist kein Geheimnis und allein kein Zugangsnachweis.
	ProjectId = "YOUR_PROJECT_ID",
	Credentials = {
		-- API-Key (hcr_…) gehört in den Roblox Secrets Store (Creator Hub → Experience → Secrets),
		-- NIE in ein Skript. Hier steht nur der Name des Secrets.
		SecretName = "headcraft_api_key",
		-- Nur für Tests in Studio, wird außerhalb von Studio ignoriert. Vor dem Veröffentlichen leeren.
		FallbackApiKey = nil,
		-- Signing Secret (hcs_…) – nur nötig, wenn im Dashboard "Signatur erzwingen" aktiv ist.
		-- Bleibt serverseitig (diese Datei wird nie repliziert). Leer lassen, wenn nicht benötigt.
		SigningSecret = nil,
	},
	Backend = {
		Enabled = true,
		-- Alternative: "https://headcraft.cloud/headcraft-bot/api/roblox/v1"
		BaseURL = "https://api.headcraft.cloud/roblox/v1",
		-- Pfad, unter dem hc-api die Routen intern sieht (Teil der X-Signature-Berechnung).
		SignaturePathPrefix = "/api/roblox/v1",
		TimeoutSeconds = 10,
		MaxRetries = 3,
		SyncIntervalSeconds = 15, -- Queues (Moderation, Detections, Events, Sessions) senden
		HeartbeatSeconds = 30,
		CommandPollSeconds = 10, -- Remote-Commands aus dem Dashboard abholen
		ConfigRefreshSeconds = 300,
		DetectionBatchSize = 25, -- maximale Einträge je Queue und Durchlauf
		MaxQueue = 500,
		-- Welche der 11 Event-Typen zusätzlich an POST /events gehen. Join/Leave, Moderation und
		-- Detections meldet das Framework bereits über eigene Routen – dort nur bei Bedarf aktivieren.
		Events = {
			ServerStarted = true, ServerShutdown = true, ConfigurationUpdated = true, ProjectConnected = true,
			PlayerJoined = false, PlayerLeft = false, PlayerBanned = false, PlayerWarned = false,
			PlayerKicked = false, PlayerDetected = false, AntiCheatTriggered = false,
		},
	},
	AntiCheat = {
		Enabled = true,
		DetectionMode = "Monitor",
		AutomaticActions = false,
		RiskDecayPerMinute = 2,
		Thresholds = {
			Log = 0,
			NotifyAdmin = 10,
			Warn = 20,
			Kick = 40,
			TempBan = 70,
			Ban = 100,
		},
		Actions = {
			Log = { Enabled = true },
			NotifyAdmin = { Enabled = true, CooldownSeconds = 15 },
			Warn = { Enabled = true, CooldownSeconds = 60 },
			Kick = { Enabled = true, CooldownSeconds = 120 },
			TempBan = { Enabled = true, CooldownSeconds = 300, DurationSeconds = 86400 },
			Ban = { Enabled = true, CooldownSeconds = 600 },
		},
		Modules = {
			Speed = { Enabled = true },
			Fly = { Enabled = true },
			Noclip = { Enabled = true },
			Teleport = { Enabled = true },
			Jump = { Enabled = true },
			Humanoid = { Enabled = true },
			Physics = { Enabled = true },
			Remote = { Enabled = true },
			-- Strict = true erst aktivieren, wenn das Spiel jede Tool-Vergabe über
			-- DetectionManager:AllowTool(player, toolName) meldet – sonst Fehlalarme bei StarterPack-Tools.
			Tool = { Enabled = true, Strict = false },
			Character = { Enabled = true },
			Pattern = { Enabled = true },
			-- StrictMovers = true nur, wenn das Spiel eigene BodyMover/Constraints im Character mit
			-- InstanceDetection:Authorize markiert. Der Netzwerk-Ownership-Scan ist immer aktiv.
			Instance = { Enabled = true, StrictMovers = false },
		},
	},
	Admin = {
		Enabled = true,
		Prefix = ";",
	},
	Interface = {
		Enabled = true,
		Theme = "Dark",
	},
	Logging = {
		Level = "Info",
		MaxEntries = 1000,
	},
}
]=])
add("ServerScriptService/Headcraft/Configuration/Ranks", "ModuleScript", [=[
--!strict
-- Rangquellen der Serverkonfiguration.
-- Priorität bei der Auflösung: Backend-Sync > DataStore (Headcraft_Ranks) > diese Datei.
-- Der Platzbesitzer (game.CreatorId bzw. Gruppenbesitzer) ist unabhängig davon immer Owner.
--
-- Beispiele:
--   UserIds = { [1234567] = "Admin" },
--   Groups = { { GroupId = 123456, MinRank = 250, Rank = "HeadAdmin" } },
--   Roles = {
--       { Name = "Builder", Priority = 55, Inherits = { "Player" }, Permissions = { "Admin.Panel" }, Color = "#38BDF8" },
--   },

type GroupRankRule = {
	GroupId: number,
	MinRank: number,
	Rank: string,
}

type RoleDefinition = {
	Name: string,
	Priority: number,
	Inherits: { string }?,
	Permissions: { string },
	Color: string,
}

local Ranks = {
	-- Feste UserId-Zuweisungen. Schlüssel dürfen Zahl oder String sein.
	UserIds = {} :: { [any]: string },

	-- Gruppen-Ränge: erreicht ein Spieler mindestens MinRank, erhält er Rank.
	Groups = {} :: { GroupRankRule },

	-- Zusätzliche benutzerdefinierte Rollen (werden beim Start geladen und persistiert).
	Roles = {} :: { [string]: RoleDefinition },
}

return Ranks
]=])
add("ServerScriptService/Headcraft/Core/AdminRequests", "ModuleScript", [=[
--!nonstrict
-- AdminRequests: registriert die Request-Aktionen der Admin-Oberfläche
-- (GetBootstrap, GetOverview, GetPlayers, GetRoles, GetLogs, GetSettings,
-- UpdateSetting) und pflegt den Activity-Feed. Alle Aktionen laufen über
-- RemoteService, damit Validierung, Rate-Limits und Permission-Gate greifen.

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Headcraft.Shared
local Constants = require(Shared.Constants)
local Ring = require(Shared.Utilities.Ring)
local Util = require(Shared.Utilities.Util)
local Maid = require(Shared.Utilities.Maid)

local AdminRequests = {
	Name = "AdminRequests",
	Dependencies = {},
}

local ACTIVITY_CAPACITY = 200
local OVERVIEW_ACTIVITY_LIMIT = 30
local DETECTION_WINDOW_SECONDS = 3600
local SETTINGS_STORE = "Headcraft_Settings"
local SETTINGS_KEY = "Overrides"

-- Nur diese Pfade dürfen über die UI geändert werden.
local SETTINGS: { [string]: any } = {
	["AntiCheat.Enabled"] = { type = "boolean", antiCheat = true },
	["AntiCheat.DetectionMode"] = { type = "enum", values = { Monitor = true, Enforce = true }, antiCheat = true },
	["AntiCheat.AutomaticActions"] = { type = "boolean", antiCheat = true },
	["AntiCheat.Thresholds.Log"] = { type = "number", min = 0, max = 10000, antiCheat = true },
	["AntiCheat.Thresholds.NotifyAdmin"] = { type = "number", min = 0, max = 10000, antiCheat = true },
	["AntiCheat.Thresholds.Warn"] = { type = "number", min = 0, max = 10000, antiCheat = true },
	["AntiCheat.Thresholds.Kick"] = { type = "number", min = 0, max = 10000, antiCheat = true },
	["AntiCheat.Thresholds.TempBan"] = { type = "number", min = 0, max = 10000, antiCheat = true },
	["AntiCheat.Thresholds.Ban"] = { type = "number", min = 0, max = 10000, antiCheat = true },
	["Admin.Enabled"] = { type = "boolean" },
	["Admin.Prefix"] = { type = "string", minLength = 1, maxLength = 5 },
	["Interface.Enabled"] = { type = "boolean" },
	["Interface.Theme"] = { type = "enum", values = { Dark = true, Light = true } },
	["Logging.Level"] = { type = "enum", values = { Debug = true, Info = true, Warn = true, Error = true } },
	["Backend.Enabled"] = { type = "boolean" },
}

local framework: any
local maid: any

local function setPath(root: any, path: string, value: any)
	local parts = string.split(path, ".")
	local node = root
	for index = 1, #parts - 1 do
		local key = parts[index]
		if type(node[key]) ~= "table" then
			node[key] = {}
		end
		node = node[key]
	end
	node[parts[#parts]] = value
end

local function validateSetting(path: string, value: any): (boolean, string?)
	local spec = SETTINGS[path]
	if spec == nil then
		return false, "Dieser Einstellungspfad ist nicht erlaubt."
	end
	if spec.type == "boolean" then
		if type(value) ~= "boolean" then
			return false, "Für diesen Pfad wird ein Boolean erwartet."
		end
	elseif spec.type == "string" then
		if type(value) ~= "string" then
			return false, "Für diesen Pfad wird ein Text erwartet."
		end
		if spec.minLength ~= nil and #value < spec.minLength then
			return false, "Der Text ist zu kurz."
		end
		if spec.maxLength ~= nil and #value > spec.maxLength then
			return false, "Der Text ist zu lang."
		end
	elseif spec.type == "number" then
		if type(value) ~= "number" or value ~= value then
			return false, "Für diesen Pfad wird eine Zahl erwartet."
		end
		if spec.min ~= nil and value < spec.min then
			return false, "Die Zahl ist zu klein."
		end
		if spec.max ~= nil and value > spec.max then
			return false, "Die Zahl ist zu groß."
		end
	elseif spec.type == "enum" then
		if type(value) ~= "string" or not spec.values[value] then
			return false, "Ungültiger Wert für diesen Pfad."
		end
	else
		return false, "Unbekannter Einstellungstyp."
	end
	return true
end

function AdminRequests:Init(currentFramework: any)
	framework = currentFramework
	maid = Maid.new()
	self._activity = Ring.new(ACTIVITY_CAPACITY)
	self._overrides = {}
	self._startTime = os.time()
end

function AdminRequests:Start()
	self:_loadSettings()
	self:_connectActivity()

	local remote = framework and framework:TryGetService("RemoteService")
	if remote == nil then
		framework.Log:Warn("AdminRequests", "RemoteService fehlt – Admin-Anfragen sind deaktiviert.")
		return
	end

	remote:OnRequest("GetBootstrap", nil, function(player: Player)
		return self:_getBootstrap(player)
	end)
	remote:OnRequest("GetOverview", Constants.Permissions.AdminPanel, function(player: Player)
		return self:_getOverview(player)
	end)
	remote:OnRequest("GetPlayers", Constants.Permissions.AdminPanel, function(player: Player)
		return self:_getPlayers(player)
	end)
	remote:OnRequest("GetRoles", Constants.Permissions.AdminPanel, function(player: Player)
		return self:_getRoles(player)
	end)
	remote:OnRequest("GetLogs", Constants.Permissions.LogsView, function(player: Player, args: any)
		return self:_getLogs(player, args)
	end)
	remote:OnRequest("GetSettings", Constants.Permissions.AdminPanel, function(player: Player)
		return self:_getSettings(player)
	end)
	remote:OnRequest("UpdateSetting", Constants.Permissions.ServerManage, function(player: Player, args: any)
		return self:_updateSetting(player, args)
	end)
end

function AdminRequests:_loadSettings()
	local dataService = framework and framework:TryGetService("DataService")
	if dataService == nil then
		return
	end
	local success, fetchOk, stored = pcall(function()
		return dataService:Get(SETTINGS_STORE, SETTINGS_KEY)
	end)
	if not success or not fetchOk or type(stored) ~= "table" then
		return
	end
	for path, value in pairs(stored) do
		if type(path) == "string" then
			local valid = validateSetting(path, value)
			if valid then
				setPath(framework.Config, path, value)
				self._overrides[path] = value
			end
		end
	end
end

function AdminRequests:_saveSettings()
	local dataService = framework and framework:TryGetService("DataService")
	if dataService == nil then
		return
	end
	local success, saved = pcall(function()
		return dataService:Set(SETTINGS_STORE, SETTINGS_KEY, Util.deepCopy(self._overrides))
	end)
	if (not success or saved ~= true) and framework ~= nil then
		framework.Log:Warn("AdminRequests", "Einstellungen konnten nicht gespeichert werden.")
	end
end

function AdminRequests:_playerLabel(userId: number): string
	local player = Players:GetPlayerByUserId(userId)
	if player ~= nil then
		return player.Name
	end
	return "UserId " .. tostring(userId)
end

function AdminRequests:_recordActivity(kind: string, message: string, userId: number?)
	local item = {
		Id = HttpService:GenerateGUID(false),
		Kind = kind,
		Message = Util.truncate(message, 300),
		Timestamp = os.time(),
		UserId = userId,
	}
	self._activity:Push(item)

	local remote = framework and framework:TryGetService("RemoteService")
	if remote ~= nil then
		remote:PushToPermission(Constants.Permissions.AdminPanel, Constants.Channels.Activity, item)
	end
end

function AdminRequests:_connectActivity()
	local eventService = framework and framework:TryGetService("EventService")
	if eventService == nil then
		return
	end

	maid:Give(eventService:Connect(Constants.Events.PlayerJoined, function(payload: any)
		if type(payload) ~= "table" then
			return
		end
		local name = type(payload.name) == "string" and payload.name or ("UserId " .. tostring(payload.userId))
		self:_recordActivity("Join", name .. " ist dem Server beigetreten.", payload.userId)
	end))

	maid:Give(eventService:Connect(Constants.Events.PlayerLeft, function(payload: any)
		if type(payload) ~= "table" then
			return
		end
		local name = type(payload.name) == "string" and payload.name or ("UserId " .. tostring(payload.userId))
		local duration = Util.formatDuration(tonumber(payload.sessionSeconds) or 0)
		self:_recordActivity("Leave", name .. " hat den Server verlassen (" .. duration .. ").", payload.userId)
	end))

	maid:Give(eventService:Connect(Constants.Events.ModerationAction, function(payload: any)
		if type(payload) ~= "table" or type(payload.action) ~= "table" then
			return
		end
		local action = payload.action
		local kind = type(action.Type) == "string" and action.Type or "Aktion"
		local reason = type(action.Reason) == "string" and action.Reason or "Kein Grund angegeben."
		local userId = tonumber(action.UserId)
		self:_recordActivity(
			"Moderation",
			string.format("%s gegen %s: %s", kind, userId ~= nil and self:_playerLabel(userId) or "unbekannt", reason),
			userId
		)
	end))

	maid:Give(eventService:Connect(Constants.Events.Detection, function(payload: any)
		if type(payload) ~= "table" or type(payload.detection) ~= "table" then
			return
		end
		local detection = payload.detection
		local userId = tonumber(detection.UserId)
		self:_recordActivity(
			"Detection",
			string.format(
				"Anti-Cheat: %s bei %s (%s)",
				tostring(detection.Category),
				userId ~= nil and self:_playerLabel(userId) or "unbekannt",
				tostring(detection.Severity)
			),
			userId
		)
	end))

	maid:Give(eventService:Connect(Constants.Events.CommandExecuted, function(payload: any)
		if type(payload) ~= "table" then
			return
		end
		local userId = tonumber(payload.userId)
		local status = payload.success == true and "erfolgreich" or "fehlgeschlagen"
		self:_recordActivity(
			"Command",
			string.format(
				"%s hat den Befehl „%s“ ausgeführt (%s).",
				userId ~= nil and self:_playerLabel(userId) or "Unbekannt",
				tostring(payload.commandName),
				status
			),
			userId
		)
	end))
end

function AdminRequests:_getBootstrap(player: Player): any
	local permissionService = framework and framework:TryGetService("PermissionService")
	local rank = { Name = "Player", Priority = 0, Color = "#9CA3AF" }
	local permissions = {}
	local isAdmin = false

	if permissionService ~= nil then
		local success, result = pcall(function()
			return permissionService:GetRank(player.UserId)
		end)
		if success and type(result) == "table" then
			rank = result
		end
		local permissionsSuccess, resolved = pcall(function()
			return permissionService:GetPermissions(player.UserId)
		end)
		if permissionsSuccess and type(resolved) == "table" then
			permissions = resolved
		end
		local adminSuccess, allowed = pcall(function()
			return permissionService:Has(player.UserId, Constants.Permissions.AdminPanel)
		end)
		isAdmin = adminSuccess and allowed == true
	end

	local config = framework.Config or {}
	local theme = "Dark"
	local prefix = ";"
	if type(config.Interface) == "table" and type(config.Interface.Theme) == "string" then
		theme = config.Interface.Theme
	end
	if type(config.Admin) == "table" and type(config.Admin.Prefix) == "string" then
		prefix = config.Admin.Prefix
	end

	return {
		isAdmin = isAdmin,
		rank = rank.Name,
		rankPriority = rank.Priority,
		rankColor = rank.Color,
		permissions = permissions,
		theme = theme,
		prefix = prefix,
		version = Constants.Version,
	}
end

function AdminRequests:_getOverview(player: Player): any
	local playerService = framework and framework:TryGetService("PlayerService")
	local permissionService = framework and framework:TryGetService("PermissionService")
	local riskManager = framework and framework:TryGetService("RiskManager")

	local sessions = {}
	if playerService ~= nil then
		local success, result = pcall(function()
			return playerService:GetSessions()
		end)
		if success and type(result) == "table" then
			sessions = result
		end
	end

	local moderatorsOnline = {}
	for _, session in ipairs(sessions) do
		local isModerator = false
		if permissionService ~= nil then
			local success, allowed = pcall(function()
				return permissionService:Has(session.userId, Constants.Permissions.AdminPanel)
			end)
			isModerator = success and allowed == true
		end
		if isModerator then
			local rankName = "Player"
			if permissionService ~= nil then
				local rankSuccess, rank = pcall(function()
					return permissionService:GetRank(session.userId)
				end)
				if rankSuccess and type(rank) == "table" then
					rankName = rank.Name
				end
			end
			table.insert(moderatorsOnline, {
				userId = session.userId,
				name = session.name,
				displayName = session.displayName,
				rank = rankName,
			})
		end
	end

	local detectionsLastHour = 0
	local detectionManager = framework and framework:TryGetService("DetectionManager")
	if detectionManager ~= nil and type(detectionManager.GetRecent) == "function" then
		local success, recent = pcall(function()
			return detectionManager:GetRecent(1000)
		end)
		if success and type(recent) == "table" then
			local cutoff = os.time() - DETECTION_WINDOW_SECONDS
			for _, detection in ipairs(recent) do
				if type(detection) == "table" and type(detection.Timestamp) == "number" and detection.Timestamp >= cutoff then
					detectionsLastHour += 1
				end
			end
		end
	end

	local recentActivity = {}
	for _, item in ipairs(self._activity:ToArray(true)) do
		if #recentActivity >= OVERVIEW_ACTIVITY_LIMIT then
			break
		end
		table.insert(recentActivity, item)
	end

	local fps = nil
	local fpsSuccess, physicsFps = pcall(function()
		return Workspace:GetRealPhysicsFPS()
	end)
	if fpsSuccess and type(physicsFps) == "number" then
		fps = math.floor(physicsFps + 0.5)
	end

	return {
		server = {
			jobId = game.JobId,
			placeId = game.PlaceId,
			uptime = math.max(0, os.time() - self._startTime),
			players = #Players:GetPlayers(),
			maxPlayers = Players.MaxPlayers,
			fps = fps,
		},
		moderatorsOnline = moderatorsOnline,
		detectionsLastHour = detectionsLastHour,
		recentActivity = recentActivity,
		riskScoresKnown = riskManager ~= nil,
	}
end

function AdminRequests:_getPlayers(player: Player): any
	local playerService = framework and framework:TryGetService("PlayerService")
	local permissionService = framework and framework:TryGetService("PermissionService")
	local riskManager = framework and framework:TryGetService("RiskManager")

	local sessions = {}
	if playerService ~= nil then
		local success, result = pcall(function()
			return playerService:GetSessions()
		end)
		if success and type(result) == "table" then
			sessions = result
		end
	end

	local list = {}
	for _, session in ipairs(sessions) do
		local rankName = "Player"
		local rankPriority = 0
		local rankColor = "#9CA3AF"
		if permissionService ~= nil then
			local success, rank = pcall(function()
				return permissionService:GetRank(session.userId)
			end)
			if success and type(rank) == "table" then
				rankName = rank.Name
				rankPriority = rank.Priority
				rankColor = rank.Color
			end
		end

		local riskScore = 0
		if riskManager ~= nil and type(riskManager.Get) == "function" then
			local success, score = pcall(function()
				return riskManager:Get(session.userId)
			end)
			if success and type(score) == "number" then
				riskScore = score
			end
		end

		table.insert(list, {
			userId = session.userId,
			name = session.name,
			displayName = session.displayName,
			joinedAt = session.joinedAt,
			accountAge = session.accountAge,
			ping = session.ping,
			frozen = session.frozen,
			muted = session.muted,
			rank = rankName,
			rankPriority = rankPriority,
			rankColor = rankColor,
			riskScore = riskScore,
		})
	end

	return list
end

function AdminRequests:_getRoles(player: Player): any
	local permissionService = framework and framework:TryGetService("PermissionService")
	if permissionService == nil then
		return { roles = {}, assignments = {} }
	end
	local rolesSuccess, roles = pcall(function()
		return permissionService:GetRoles()
	end)
	local assignmentsSuccess, assignments = pcall(function()
		return permissionService:GetAssignments()
	end)
	return {
		roles = rolesSuccess and roles or {},
		assignments = assignmentsSuccess and assignments or {},
	}
end

function AdminRequests:_getLogs(player: Player, args: any): any
	if args ~= nil and type(args) ~= "table" then
		return { ok = false, error = "Ungültige Argumente." }
	end
	args = args or {}

	local kind = args.kind
	if kind == nil then
		kind = "Admin"
	end
	if kind ~= "Admin" and kind ~= "Security" and kind ~= "System" then
		return { ok = false, error = "Unbekannte Log-Kategorie." }
	end

	local limit = args.limit
	if limit == nil then
		limit = 100
	end
	if type(limit) ~= "number" or limit % 1 ~= 0 or limit < 1 or limit > 500 then
		return { ok = false, error = "Das Limit muss zwischen 1 und 500 liegen." }
	end

	local entries = {}
	if framework ~= nil and framework.Log ~= nil then
		entries = framework.Log:Get(kind, limit)
	end
	return { kind = kind, entries = entries }
end

function AdminRequests:_getSettings(player: Player): any
	local config = framework.Config or {}

	local antiCheat = type(config.AntiCheat) == "table" and config.AntiCheat or {}
	local admin = type(config.Admin) == "table" and config.Admin or {}
	local interface = type(config.Interface) == "table" and config.Interface or {}
	local logging = type(config.Logging) == "table" and config.Logging or {}

	local status = {}
	local statusSuccess, result = pcall(function()
		return framework:GetStatus()
	end)
	if statusSuccess and type(result) == "table" then
		status = result
	end

	local backendStatus = nil
	for _, name in ipairs({ "Backend", "SyncManager", "Authentication", "APIClient" }) do
		local service = framework:TryGetService(name)
		if service ~= nil and type(service.GetStatus) == "function" then
			local success, value = pcall(function()
				return service:GetStatus()
			end)
			if success and type(value) == "table" then
				backendStatus = value
				break
			end
		end
	end

	return {
		framework = {
			version = Constants.Version,
			started = framework.Started == true,
			status = status,
		},
		antiCheat = {
			enabled = antiCheat.Enabled ~= false,
			mode = antiCheat.DetectionMode or "Monitor",
			automaticActions = antiCheat.AutomaticActions == true,
			thresholds = antiCheat.Thresholds or {},
		},
		admin = {
			enabled = admin.Enabled ~= false,
			prefix = admin.Prefix or ";",
		},
		interface = {
			enabled = interface.Enabled ~= false,
			theme = interface.Theme or "Dark",
		},
		logging = {
			level = logging.Level or "Info",
			maxEntries = logging.MaxEntries or 1000,
		},
		backend = backendStatus or { connected = false, queueSizes = {} },
		overrides = Util.deepCopy(self._overrides),
	}
end

function AdminRequests:_updateSetting(player: Player, args: any): any
	if type(args) ~= "table" then
		return { ok = false, error = "Ungültige Argumente." }
	end
	local path = args.path
	if type(path) ~= "string" or #path == 0 or #path > 64 then
		return { ok = false, error = "Ungültiger Einstellungspfad." }
	end
	local spec = SETTINGS[path]
	if spec == nil then
		return { ok = false, error = "Dieser Einstellungspfad ist nicht erlaubt." }
	end

	if spec.antiCheat then
		local permissionService = framework and framework:TryGetService("PermissionService")
		local allowed = false
		if permissionService ~= nil then
			local success, result = pcall(function()
				return permissionService:Has(player.UserId, Constants.Permissions.AntiCheatManage)
			end)
			allowed = success and result == true
		end
		if not allowed then
			return { ok = false, error = "Für Anti-Cheat-Einstellungen fehlt dir AntiCheat.Manage." }
		end
	end

	local valid, err = validateSetting(path, args.value)
	if not valid then
		return { ok = false, error = err or "Ungültiger Wert." }
	end

	setPath(framework.Config, path, args.value)
	self._overrides[path] = args.value
	self:_saveSettings()

	local eventService = framework and framework:TryGetService("EventService")
	if eventService ~= nil then
		eventService:Fire(Constants.Events.ConfigChanged, { path = path, value = args.value })
	end

	return { path = path, value = args.value }
end

function AdminRequests:Destroy()
	if maid ~= nil then
		maid:Clean()
	end
	if self._activity ~= nil then
		self._activity:Clear()
	end
end

return AdminRequests
]=])
add("ServerScriptService/Headcraft/Core/DataService", "ModuleScript", [=[
--!strict
local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local sharedRoot = ReplicatedStorage:FindFirstChild("Headcraft")
local sharedInstance = sharedRoot and sharedRoot:FindFirstChild("Shared")
if not sharedInstance then
	error("Headcraft.Shared wurde nicht gefunden.")
end
local sharedFolder: Instance = sharedInstance

local function requireShared(name: string): any
	local moduleScript: Instance? = sharedFolder
	for segment in string.gmatch(name, "[^/]+") do
		moduleScript = moduleScript and moduleScript:FindFirstChild(segment)
	end
	if not moduleScript or not moduleScript:IsA("ModuleScript") then
		error("Shared-Modul fehlt: " .. name)
	end
	return require(moduleScript)
end

local Util = requireShared("Utilities/Util")

local DataService = {
	Name = "DataService",
	Dependencies = {},
}

local framework: any
local stores: { [string]: any } = {}
local cache: { [string]: { value: any } } = {}
local memory: { [string]: { [string]: any } } = {}
local memoryMode = false

local MAX_NAME_LENGTH = 64
local MAX_KEY_LENGTH = 64
local MAX_ATTEMPTS = 3
local MAX_TABLE_ENTRIES = 5000
local MAX_DEPTH = 8

local function enableMemoryMode(reason: any)
	if memoryMode then
		return
	end
	memoryMode = true
	if framework then
		framework.Log:Warn("DataService", "DataStore nicht verfügbar – In-Memory-Fallback ist aktiv", { reason = tostring(reason) })
	end
end

local function normalizeKey(storeName: any, key: any): (boolean, any)
	if type(storeName) ~= "string" or storeName == "" or #storeName > MAX_NAME_LENGTH then
		return false, "Ungültiger Store-Name"
	end
	if type(key) == "number" and key >= 0 and key % 1 == 0 then
		key = tostring(key)
	end
	if type(key) ~= "string" or key == "" or #key > MAX_KEY_LENGTH then
		return false, "Ungültiger Schlüssel"
	end
	return true, key
end

local function cacheKey(storeName: string, key: string): string
	return storeName .. "\0" .. key
end

local function ensureBucket(storeName: string): { [string]: any }
	local bucket = memory[storeName]
	if not bucket then
		bucket = {}
		memory[storeName] = bucket
	end
	return bucket
end

local function memoryGet(storeName: string, key: string): any
	local bucket = memory[storeName]
	if not bucket then
		return nil
	end
	return bucket[key]
end

local function memorySet(storeName: string, key: string, value: any)
	ensureBucket(storeName)[key] = value
end

local function validateValue(value: any, depth: number?, seen: { [any]: boolean }): (boolean, string?)
	depth = depth or 0
	if depth > MAX_DEPTH then
		return false, "Wert ist zu tief verschachtelt"
	end
	local kind = type(value)
	if kind == "nil" or kind == "boolean" then
		return true
	end
	if kind == "number" then
		if value ~= value or math.abs(value) == math.huge then
			return false, "Ungültige Zahl im Wert"
		end
		return true
	end
	if kind == "string" then
		if #value > 1000000 then
			return false, "String im Wert ist zu lang"
		end
		return true
	end
	if kind ~= "table" then
		return false, "Nicht unterstützter Wertstyp: " .. kind
	end
	if seen[value] then
		return false, "Zyklische Tabelle im Wert"
	end
	seen[value] = true
	local count = 0
	for key, child in value do
		count += 1
		if count > MAX_TABLE_ENTRIES then
			seen[value] = nil
			return false, "Tabelle im Wert ist zu groß"
		end
		if type(key) ~= "string" and type(key) ~= "number" then
			seen[value] = nil
			return false, "Ungültiger Tabellenschlüssel im Wert"
		end
		local ok, err = validateValue(child, depth + 1, seen)
		if not ok then
			seen[value] = nil
			return false, err
		end
	end
	seen[value] = nil
	return true
end

local function getStore(storeName: string): any?
	if memoryMode then
		return nil
	end
	local store = stores[storeName]
	if store then
		return store
	end
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(storeName)
	end)
	if not ok then
		enableMemoryMode(result)
		return nil
	end
	stores[storeName] = result
	return result
end

local function hasBudget(kind: string): boolean
	if memoryMode then
		return true
	end
	local requestType = if kind == "Get"
		then Enum.DataStoreRequestType.GetAsync
		else Enum.DataStoreRequestType.SetIncrementAsync
	local ok, budget = pcall(function()
		return DataStoreService:GetRequestBudgetForRequestType(requestType)
	end)
	if not ok then
		return true
	end
	return type(budget) ~= "number" or budget > 0
end

local function callWithRetry(label: string, storeName: string, kind: string, operation: () -> any, stop: (() -> boolean)?): (boolean, any, boolean)
	local lastError: any = "Unbekannter DataStore-Fehler"
	local sawApiError = false

	for attempt = 1, MAX_ATTEMPTS do
		if not hasBudget(kind) then
			lastError = "DataStore-Budget erschöpft"
			task.wait(math.min(0.5 * attempt, 2))
			continue
		end

		local packed: { any } = table.pack(pcall(operation))
		if packed[1] == true then
			return true, packed[2], false
		end

		sawApiError = true
		lastError = packed[2]
		if stop and stop() then
			return false, packed[2], false
		end
		if attempt < MAX_ATTEMPTS then
			task.wait(math.min(0.25 * (2 ^ (attempt - 1)) + math.random() * 0.1, 2))
		end
	end

	if framework then
		framework.Log:Error("DataService", label .. " fehlgeschlagen", { store = storeName, error = tostring(lastError) })
	end
	return false, lastError, sawApiError
end

function DataService:Init(currentFramework: any)
	framework = currentFramework
end

function DataService:Get(storeName: string, key: string): (boolean, any)
	local valid, normalized = normalizeKey(storeName, key)
	if not valid then
		return false, normalized
	end
	local name = storeName :: string
	local normalizedKey = normalized :: string
	local identifier = cacheKey(name, normalizedKey)

	local cached = cache[identifier]
	if cached ~= nil then
		return true, Util.deepCopy(cached.value)
	end
	if memoryMode then
		return true, Util.deepCopy(memoryGet(name, normalizedKey))
	end

	local store = getStore(name)
	if not store then
		return true, Util.deepCopy(memoryGet(name, normalizedKey))
	end

	local ok, value, apiFailed = callWithRetry("Get", name, "Get", function()
		return store:GetAsync(normalizedKey)
	end)
	if not ok then
		if apiFailed then
			enableMemoryMode(value)
			return true, Util.deepCopy(memoryGet(name, normalizedKey))
		end
		return false, value
	end

	cache[identifier] = { value = Util.deepCopy(value) }
	return true, Util.deepCopy(value)
end

function DataService:Set(storeName: string, key: string, value: any): boolean
	local valid, normalized = normalizeKey(storeName, key)
	if not valid then
		return false
	end
	if value == nil then
		return false
	end
	local valueOk, valueError = validateValue(value, 0, {})
	if not valueOk then
		if framework then
			framework.Log:Warn("DataService", "Wert wurde nicht gespeichert", { reason = valueError })
		end
		return false
	end

	local name = storeName :: string
	local normalizedKey = normalized :: string
	local identifier = cacheKey(name, normalizedKey)
	local storedValue = Util.deepCopy(value)

	if memoryMode then
		memorySet(name, normalizedKey, storedValue)
		cache[identifier] = { value = Util.deepCopy(storedValue) }
		return true
	end

	local store = getStore(name)
	if not store then
		memorySet(name, normalizedKey, storedValue)
		cache[identifier] = { value = Util.deepCopy(storedValue) }
		return true
	end

	local ok, result, apiFailed = callWithRetry("Set", name, "Set", function()
		store:SetAsync(normalizedKey, storedValue)
	end)
	if not ok then
		if apiFailed then
			enableMemoryMode(result)
			memorySet(name, normalizedKey, storedValue)
			cache[identifier] = { value = Util.deepCopy(storedValue) }
			return true
		end
		return false
	end

	cache[identifier] = { value = Util.deepCopy(storedValue) }
	return true
end

function DataService:Update(storeName: string, key: string, transform: (any) -> any): (boolean, any)
	local valid, normalized = normalizeKey(storeName, key)
	if not valid then
		return false, normalized
	end
	if type(transform) ~= "function" then
		return false, "Update erwartet eine Funktion"
	end

	local name = storeName :: string
	local normalizedKey = normalized :: string
	local identifier = cacheKey(name, normalizedKey)

	local function applyTransform(old: any): (boolean, any)
		local ok, result = pcall(transform, Util.deepCopy(old))
		if not ok then
			return false, result
		end
		if result == nil then
			return false, "Update-Funktion darf nil nicht zurückgeben"
		end
		local valueOk, valueError = validateValue(result, 0, {})
		if not valueOk then
			return false, valueError
		end
		return true, Util.deepCopy(result)
	end

	if memoryMode then
		local ok, result = applyTransform(memoryGet(name, normalizedKey))
		if not ok then
			return false, result
		end
		memorySet(name, normalizedKey, result)
		cache[identifier] = { value = Util.deepCopy(result) }
		return true, Util.deepCopy(result)
	end

	local store = getStore(name)
	if not store then
		local ok, result = applyTransform(memoryGet(name, normalizedKey))
		if not ok then
			return false, result
		end
		memorySet(name, normalizedKey, result)
		cache[identifier] = { value = Util.deepCopy(result) }
		return true, Util.deepCopy(result)
	end

	local transformFailed = false
	local transformError: any
	local ok, result, apiFailed = callWithRetry("Update", name, "Set", function()
		return store:UpdateAsync(normalizedKey, function(old: any)
			local applied, newValue = applyTransform(old)
			if not applied then
				transformFailed = true
				transformError = newValue
				error(newValue, 0)
			end
			return newValue
		end)
	end, function()
		return transformFailed
	end)

	if transformFailed then
		return false, tostring(transformError)
	end
	if not ok then
		if apiFailed then
			enableMemoryMode(result)
			local applied, newValue = applyTransform(memoryGet(name, normalizedKey))
			if not applied then
				return false, newValue
			end
			memorySet(name, normalizedKey, newValue)
			cache[identifier] = { value = Util.deepCopy(newValue) }
			return true, Util.deepCopy(newValue)
		end
		return false, result
	end

	cache[identifier] = { value = Util.deepCopy(result) }
	return true, Util.deepCopy(result)
end

function DataService:Remove(storeName: string, key: string): boolean
	local valid, normalized = normalizeKey(storeName, key)
	if not valid then
		return false
	end
	local name = storeName :: string
	local normalizedKey = normalized :: string
	local identifier = cacheKey(name, normalizedKey)

	if memoryMode then
		memorySet(name, normalizedKey, nil)
		cache[identifier] = { value = nil }
		return true
	end

	local store = getStore(name)
	if not store then
		memorySet(name, normalizedKey, nil)
		cache[identifier] = { value = nil }
		return true
	end

	local ok, result, apiFailed = callWithRetry("Remove", name, "Set", function()
		store:RemoveAsync(normalizedKey)
	end)
	if not ok then
		if apiFailed then
			enableMemoryMode(result)
			memorySet(name, normalizedKey, nil)
			cache[identifier] = { value = nil }
			return true
		end
		return false
	end

	cache[identifier] = { value = nil }
	return true
end

function DataService:IsMemoryMode(): boolean
	return memoryMode
end

function DataService:GetCacheSize(): number
	local count = 0
	for _ in cache do
		count += 1
	end
	return count
end

function DataService:ClearCache(storeName: string?)
	if type(storeName) == "string" then
		local prefix = storeName .. "\0"
		for identifier in cache do
			if string.sub(identifier, 1, #prefix) == prefix then
				cache[identifier] = nil
			end
		end
		return
	end
	table.clear(cache)
end

function DataService:Destroy()
	table.clear(stores)
	table.clear(cache)
	table.clear(memory)
	framework = nil
end

return DataService
]=])
add("ServerScriptService/Headcraft/Core/EventService", "ModuleScript", [=[
--!strict
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local sharedRoot = ReplicatedStorage:FindFirstChild("Headcraft")
local sharedInstance = sharedRoot and sharedRoot:FindFirstChild("Shared")
if not sharedInstance then
	error("Headcraft.Shared wurde nicht gefunden.")
end
local sharedFolder: Instance = sharedInstance

local function requireShared(name: string): any
	local moduleScript: Instance? = sharedFolder
	for segment in string.gmatch(name, "[^/]+") do
		moduleScript = moduleScript and moduleScript:FindFirstChild(segment)
	end
	if not moduleScript or not moduleScript:IsA("ModuleScript") then
		error("Shared-Modul fehlt: " .. name)
	end
	return require(moduleScript)
end

local Constants = requireShared("Constants")
local Signal = requireShared("Utilities/Signal")
local Ring = requireShared("Utilities/Ring")
local Util = requireShared("Utilities/Util")

local EventService = {
	Name = "EventService",
	Dependencies = {},
}

local framework: any
local signals: { [string]: any } = {}
local connections: { any } = {}
local activity = Ring.new(200)

local DISCORD_EVENTS = {
	[Constants.Events.PlayerJoined] = true,
	[Constants.Events.PlayerLeft] = true,
	[Constants.Events.Detection] = true,
	[Constants.Events.ModerationAction] = true,
	[Constants.Events.CommandExecuted] = true,
	[Constants.Events.ServerEvent] = true,
	[Constants.Events.SecurityAlert] = true,
}

local ACTIVITY_EVENTS = {
	[Constants.Events.PlayerJoined] = true,
	[Constants.Events.PlayerLeft] = true,
	[Constants.Events.ModerationAction] = true,
	[Constants.Events.Detection] = true,
	[Constants.Events.CommandExecuted] = true,
}

local function newId(): string
	local ok, value = pcall(function()
		return HttpService:GenerateGUID(false)
	end)
	if ok and type(value) == "string" then
		return value
	end
	return string.format("activity-%d-%d", os.time(), math.random(1, 1000000000))
end

local function severityValue(value: any): number
	if type(value) == "number" then
		return value
	end
	if type(value) == "string" then
		return (Constants.Severity :: { [string]: number })[value] or -1
	end
	return -1
end

local function makeActivityItem(eventName: string, payload: { [string]: any }): any?
	local kind: string
	local message: string
	local userId: number?

	if eventName == Constants.Events.PlayerJoined then
		kind = "Join"
		userId = tonumber(payload.userId)
		message = tostring(payload.name or payload.userId or "Unbekannt") .. " ist beigetreten."
	elseif eventName == Constants.Events.PlayerLeft then
		kind = "Leave"
		userId = tonumber(payload.userId)
		message = tostring(payload.name or payload.userId or "Unbekannt") .. " hat den Server verlassen."
	elseif eventName == Constants.Events.ModerationAction then
		local record = type(payload.action) == "table" and payload.action or {}
		kind = "ModerationAction"
		userId = tonumber(record.UserId)
		message = "Moderation: " .. tostring(record.Type or "Aktion") .. " gegen " .. tostring(record.UserId or "?") .. "."
	elseif eventName == Constants.Events.Detection then
		local detection = type(payload.detection) == "table" and payload.detection or {}
		kind = "Detection"
		userId = tonumber(detection.UserId)
		message = "Anti-Cheat: " .. tostring(detection.Category or "Erkennung") .. " bei " .. tostring(detection.UserId or "?") .. "."
	elseif eventName == Constants.Events.CommandExecuted then
		kind = "CommandExecuted"
		userId = tonumber(payload.userId)
		message = "Command " .. tostring(payload.commandName or "?") .. (payload.success == true and " ausgeführt." or " fehlgeschlagen.")
	else
		return nil
	end

	return {
		Id = newId(),
		Kind = kind,
		Message = Util.truncate(message, 160),
		Timestamp = os.time(),
		UserId = userId,
	}
end

local function pushActivity(item: any)
	if not framework then
		return
	end
	local remoteService = framework:TryGetService("RemoteService")
	if remoteService and type(remoteService.PushToPermission) == "function" then
		local ok, err = pcall(remoteService.PushToPermission, remoteService, Constants.Permissions.AdminPanel, Constants.Channels.Activity, item)
		if not ok then
			framework.Log:Warn("EventService", "Aktivitäts-Push fehlgeschlagen", { error = tostring(err) })
		end
	end
end

local function forwardToDiscord(eventName: string, payload: { [string]: any })
	if not framework or not DISCORD_EVENTS[eventName] then
		return
	end
	if eventName == Constants.Events.Detection then
		local detection = type(payload.detection) == "table" and payload.detection or {}
		if severityValue(detection.Severity) < Constants.Severity.Medium then
			return
		end
	end

	local syncManager = framework:TryGetService("SyncManager")
	if syncManager and type(syncManager.QueueEvent) == "function" then
		local ok, err = pcall(syncManager.QueueEvent, syncManager, eventName, Util.deepCopy(payload))
		if not ok then
			framework.Log:Warn("EventService", "Discord-Event konnte nicht eingereiht werden", { event = eventName, error = tostring(err) })
		end
	end
end

function EventService:Init(currentFramework: any)
	framework = currentFramework
end

function EventService:Start()
	framework.Log:Info("EventService", "Event-Bus bereit", { activityCapacity = 200 })
end

function EventService:Fire(eventName: string, payload: any): boolean
	if type(eventName) ~= "string" or eventName == "" or #eventName > 64 then
		if framework then
			framework.Log:Warn("EventService", "Ungültiger Eventname verworfen", { event = tostring(eventName) })
		end
		return false
	end
	if type(payload) ~= "table" then
		if framework then
			framework.Log:Warn("EventService", "Event-Payload muss eine Tabelle sein", { event = eventName })
		end
		return false
	end

	local signal = signals[eventName]
	if not signal then
		signal = Signal.new()
		signals[eventName] = signal
	end

	if eventName == Constants.Events.SecurityAlert and framework then
		framework.Log:Write("Security", "Warn", "EventService", tostring(payload.message or "Sicherheitswarnung"), payload)
	end

	if ACTIVITY_EVENTS[eventName] then
		local item = makeActivityItem(eventName, payload)
		if item then
			activity:Push(item)
			pushActivity(item)
		end
	end

	forwardToDiscord(eventName, payload)
	signal:Fire(payload)
	return true
end

function EventService:Connect(eventName: string, fn: (payload: any) -> ()): any
	if type(eventName) ~= "string" or eventName == "" or #eventName > 64 or type(fn) ~= "function" then
		if framework then
			framework.Log:Warn("EventService", "Ungültige Event-Verbindung verworfen", { event = tostring(eventName) })
		end
		return { Disconnect = function() end }
	end

	local signal = signals[eventName]
	if not signal then
		signal = Signal.new()
		signals[eventName] = signal
	end

	local listenerCount = 0
	for _ in pairs(signal._listeners) do
		listenerCount += 1
	end
	if listenerCount >= 128 then
		if framework then
			framework.Log:Warn("EventService", "Maximale Anzahl an Zuhörern erreicht", { event = eventName })
		end
		return { Disconnect = function() end }
	end

	local inner = signal:Connect(fn)
	local wrapper: any = {}
	function wrapper:Disconnect()
		inner:Disconnect()
		for index, candidate in connections do
			if candidate == wrapper then
				table.remove(connections, index)
				break
			end
		end
	end

	table.insert(connections, wrapper)
	return wrapper
end

function EventService:GetActivity(limit: number?): { any }
	local values = activity:ToArray(true)
	if type(limit) == "number" then
		local count = math.clamp(math.floor(limit), 0, 200)
		while #values > count do
			table.remove(values)
		end
	end
	return values
end

function EventService:GetRecentActivity(limit: number?): { any }
	return self:GetActivity(limit)
end

function EventService:Destroy()
	for _, connection in table.clone(connections) do
		local ok, err = pcall(connection.Disconnect, connection)
		if not ok and framework then
			framework.Log:Warn("EventService", "Verbindung konnte nicht getrennt werden", { error = tostring(err) })
		end
	end
	table.clear(connections)
	table.clear(signals)
	activity:Clear()
	framework = nil
end

return EventService
]=])
add("ServerScriptService/Headcraft/Core/Framework", "ModuleScript", [=[
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local root = script.Parent.Parent
local sharedRoot = ReplicatedStorage:FindFirstChild("Headcraft")
local sharedInstance = sharedRoot and sharedRoot:FindFirstChild("Shared")
if not sharedInstance then
	error("Headcraft.Shared wurde nicht gefunden. Bitte das Rojo-Projekt synchronisieren.")
end
local shared: Instance = sharedInstance

local function requireShared(name: string): any
	local moduleScript: Instance? = shared
	for segment in string.gmatch(name, "[^/]+") do
		moduleScript = moduleScript and moduleScript:FindFirstChild(segment)
	end
	if not moduleScript or not moduleScript:IsA("ModuleScript") then
		error("Shared-Modul fehlt: " .. name)
	end
	return require(moduleScript)
end

local Constants = requireShared("Constants")
local Util = requireShared("Utilities/Util")
local LogModule = requireShared("Utilities/Log")

local configModule = root:FindFirstChild("Configuration")
if not configModule or not configModule:IsA("ModuleScript") then
	error("Server-Konfiguration fehlt: ServerScriptService.Headcraft.Configuration")
end

local ServerConfig = require(configModule)
local ClientConfig = requireShared("Configuration")
local Config = Util.deepMerge(ClientConfig, ServerConfig)

local maxEntries = 1000
if type(Config.Logging) == "table" and type(Config.Logging.MaxEntries) == "number" then
	maxEntries = math.clamp(math.floor(Config.Logging.MaxEntries), 1, 10000)
end

local Framework: any = {
	Version = Constants.Version,
	Started = false,
	Config = Config,
	Log = LogModule.new(maxEntries),
	_services = {},
	_status = {},
	_groups = {},
	_loader = nil,
}

function Framework:GetService(name: string): any
	if type(name) ~= "string" or name == "" then
		error("GetService erwartet einen nicht leeren Service-Namen.")
	end
	local service = self._services[name]
	if service == nil then
		error("Unbekannter Service: " .. name)
	end
	return service
end

function Framework:TryGetService(name: string): any?
	if type(name) ~= "string" or name == "" then
		return nil
	end
	return self._services[name]
end

function Framework:RegisterService(name: string, service: any, group: string?)
	if type(name) ~= "string" or name == "" or type(service) ~= "table" then
		error("RegisterService erwartet einen Namen und eine Service-Tabelle.")
	end
	self._services[name] = service
	if type(group) == "string" then
		self._groups[name] = group
	end
	if self._status[name] == nil then
		self._status[name] = "Ok"
	end
end

function Framework:SetServiceStatus(name: string, status: string)
	if type(name) ~= "string" or name == "" then
		return
	end
	local allowed = { Ok = true, Failed = true, Disabled = true }
	if allowed[status] ~= true then
		return
	end
	self._status[name] = status
end

function Framework:GetStatus(): { [string]: any }
	local result: { [string]: any } = {}
	for name, status in pairs(self._status) do
		result[name] = status
	end
	for name, service in pairs(self._services) do
		if self._groups[name] == "Backend" and type(service.GetStatus) == "function" then
			local ok, status = pcall(service.GetStatus, service)
			if ok and type(status) == "table" then
				result.Backend = Util.deepMerge(result.Backend or {}, status)
			end
		end
	end
	return result
end

function Framework:_notifyConfigChanged(path: string, value: any)
	local eventService = self:TryGetService("EventService")
	if eventService and type(eventService.Fire) == "function" then
		local ok, err = pcall(eventService.Fire, eventService, "ConfigChanged", { path = path, value = value })
		if not ok then
			self.Log:Warn("Framework", "ConfigChanged konnte nicht gefeuert werden", { error = tostring(err) })
		end
	end
end

local ALLOWED_THRESHOLDS = { Ban = true, TempBan = true, Kick = true, Warn = true, NotifyAdmin = true, Log = true }
local ALLOWED_ACTIONS = ALLOWED_THRESHOLDS
local ALLOWED_MODULES = {
	Speed = true, Fly = true, Noclip = true, Teleport = true, Jump = true, Humanoid = true,
	Physics = true, Remote = true, Tool = true, Character = true, Pattern = true, Instance = true,
}

function Framework:ApplyRemoteConfig(partial: any): boolean
	if type(partial) ~= "table" then
		return false
	end
	local changed = 0

	local function applyAntiCheat(values: any)
		if type(values) ~= "table" or type(Config.AntiCheat) ~= "table" then
			return
		end
		local target = Config.AntiCheat
		if type(values.Enabled) == "boolean" then
			target.Enabled = values.Enabled
			changed += 1
			self:_notifyConfigChanged("AntiCheat.Enabled", values.Enabled)
		end
		if values.DetectionMode == "Monitor" or values.DetectionMode == "Enforce" then
			target.DetectionMode = values.DetectionMode
			changed += 1
			self:_notifyConfigChanged("AntiCheat.DetectionMode", values.DetectionMode)
		end
		if type(values.AutomaticActions) == "boolean" then
			target.AutomaticActions = values.AutomaticActions
			changed += 1
			self:_notifyConfigChanged("AntiCheat.AutomaticActions", values.AutomaticActions)
		end
		if type(values.RiskDecayPerMinute) == "number" and values.RiskDecayPerMinute >= 0 and values.RiskDecayPerMinute <= 100 then
			target.RiskDecayPerMinute = values.RiskDecayPerMinute
			changed += 1
			self:_notifyConfigChanged("AntiCheat.RiskDecayPerMinute", values.RiskDecayPerMinute)
		end
		if type(values.Thresholds) == "table" and type(target.Thresholds) == "table" then
			for key, value in pairs(values.Thresholds) do
				if ALLOWED_THRESHOLDS[key] == true and type(value) == "number" and value >= 0 and value <= 100000 then
					target.Thresholds[key] = value
					changed += 1
					self:_notifyConfigChanged("AntiCheat.Thresholds." .. key, value)
				end
			end
		end
		if type(values.Actions) == "table" and type(target.Actions) == "table" then
			for key, action in pairs(values.Actions) do
				if ALLOWED_ACTIONS[key] == true and type(action) == "table" and type(target.Actions[key]) == "table" then
					local destination = target.Actions[key]
					if type(action.CooldownSeconds) == "number" and action.CooldownSeconds >= 5 and action.CooldownSeconds <= 3600 then
						destination.CooldownSeconds = action.CooldownSeconds
						changed += 1
						self:_notifyConfigChanged("AntiCheat.Actions." .. key .. ".CooldownSeconds", action.CooldownSeconds)
					end
					if type(action.DurationSeconds) == "number" and action.DurationSeconds >= 60 and action.DurationSeconds <= 2592000 then
						destination.DurationSeconds = action.DurationSeconds
						changed += 1
						self:_notifyConfigChanged("AntiCheat.Actions." .. key .. ".DurationSeconds", action.DurationSeconds)
					end
					if type(action.Enabled) == "boolean" then
						destination.Enabled = action.Enabled
						changed += 1
						self:_notifyConfigChanged("AntiCheat.Actions." .. key .. ".Enabled", action.Enabled)
					end
				end
			end
		end
		if type(values.Modules) == "table" and type(target.Modules) == "table" then
			for key, moduleConfig in pairs(values.Modules) do
				if ALLOWED_MODULES[key] == true and type(moduleConfig) == "table" and type(moduleConfig.Enabled) == "boolean" then
					if type(target.Modules[key]) ~= "table" then
						target.Modules[key] = {}
					end
					target.Modules[key].Enabled = moduleConfig.Enabled
					changed += 1
					self:_notifyConfigChanged("AntiCheat.Modules." .. key .. ".Enabled", moduleConfig.Enabled)
				end
			end
		end
	end

	local function applyAdmin(values: any)
		if type(values) ~= "table" or type(Config.Admin) ~= "table" then
			return
		end
		if type(values.Enabled) == "boolean" then
			Config.Admin.Enabled = values.Enabled
			changed += 1
			self:_notifyConfigChanged("Admin.Enabled", values.Enabled)
		end
		if type(values.Prefix) == "string" and #values.Prefix >= 1 and #values.Prefix <= 8 then
			Config.Admin.Prefix = values.Prefix
			changed += 1
			self:_notifyConfigChanged("Admin.Prefix", values.Prefix)
		end
	end

	local function applyInterface(values: any)
		if type(values) ~= "table" or type(Config.Interface) ~= "table" then
			return
		end
		if type(values.Enabled) == "boolean" then
			Config.Interface.Enabled = values.Enabled
			changed += 1
			self:_notifyConfigChanged("Interface.Enabled", values.Enabled)
		end
		if type(values.Theme) == "string" and #values.Theme >= 1 and #values.Theme <= 32 then
			Config.Interface.Theme = values.Theme
			changed += 1
			self:_notifyConfigChanged("Interface.Theme", values.Theme)
		end
	end

	applyAntiCheat(partial.antiCheat)
	applyAdmin(partial.admin)
	applyInterface(partial.interface)

	if changed > 0 then
		self.Log:Info("Framework", "Ferngesteuerte Konfiguration übernommen", { changes = changed })
	end
	return changed > 0
end

function Framework:Start()
	if self.Started then
		self.Log:Warn("Framework", "Start wurde mehrfach aufgerufen – zweiter Aufruf ignoriert.")
		return
	end
	self.Started = true
	local ok, loaderOrError = pcall(require, script.Parent.ModuleLoader)
	if not ok then
		self.Log:Error("Framework", "ModuleLoader konnte nicht geladen werden", { error = tostring(loaderOrError) })
		return
	end
	self._loader = loaderOrError
	local loadOk, loadError = pcall(loaderOrError.Load, loaderOrError, self)
	if not loadOk then
		self.Log:Error("Framework", "Service-Laden ist fehlgeschlagen", { error = tostring(loadError) })
	end
	self:_createDebugHook()
end

-- Debug-Schnittstelle für Studio-Werkzeuge und Tests. Liegt in ServerScriptService (wird nie repliziert),
-- daher können Clients sie weder sehen noch aufrufen. Plugins/Befehlsleiste haben einen eigenen
-- require-Cache und erreichen die laufende Instanz nur über diesen Weg.
function Framework:_createDebugHook()
	local hook = root:FindFirstChild("HeadcraftDebug")
	if hook then
		hook:Destroy()
	end
	local bindable = Instance.new("BindableFunction")
	bindable.Name = "HeadcraftDebug"
	bindable.OnInvoke = function(action: any, args: any)
		if action == "status" then
			return { started = self.Started, version = self.Version, services = self:GetStatus() }
		elseif action == "logs" then
			local category = type(args) == "table" and args.category or nil
			local limit = type(args) == "table" and tonumber(args.limit) or 100
			return self.Log:Get(category, limit)
		elseif action == "service" and type(args) == "table" and type(args.name) == "string" and type(args.method) == "string" then
			-- Ruft eine Service-Methode auf (nur für Tests in Studio)
			local RunService = game:GetService("RunService")
			if not RunService:IsStudio() then
				return { ok = false, error = "Nur in Studio verfügbar" }
			end
			local service = self:TryGetService(args.name)
			local method = service and service[args.method]
			if type(method) ~= "function" then
				return { ok = false, error = "Unbekannte Methode" }
			end
			local results = table.pack(pcall(method, service, table.unpack(args.args or {})))
			return { ok = results[1], results = { table.unpack(results, 2, results.n) } }
		end
		return { ok = false, error = "Unbekannte Debug-Aktion" }
	end
	bindable.Parent = root
end

function Framework:Destroy()
	if self._loader then
		local order = self._loader:GetOrder()
		for index = #order, 1, -1 do
			local service = self._services[order[index]]
			if service and type(service.Destroy) == "function" then
				local ok, err = pcall(service.Destroy, service)
				if not ok then
					self.Log:Warn("Framework", "Destroy eines Services ist fehlgeschlagen", { service = order[index], error = tostring(err) })
				end
			end
		end
	end
	table.clear(self._services)
	table.clear(self._status)
	table.clear(self._groups)
	self._loader = nil
	self.Started = false
end

return Framework
]=])
add("ServerScriptService/Headcraft/Core/ModuleLoader", "ModuleScript", [=[
--!strict
local root = script.Parent.Parent
local FOLDERS = { "Core", "Backend", "Commands", "Moderation", "AntiCheat" }
local MAX_DEPENDENCIES = 32

local ModuleLoader = { _loaded = false, _order = {} }

local function fail(framework, name: string, message: string)
	framework:SetServiceStatus(name, "Failed")
	framework.Log:Error("ModuleLoader", message, { service = name })
end

local function isDisabled(framework, service: any, group: string): boolean
	if service.Disabled == true then
		return true
	end
	local servicesConfig = framework.Config and framework.Config.Services
	if type(servicesConfig) == "table" and servicesConfig[service.Name] == false then
		return true
	end
	if group == "AntiCheat" then
		local antiCheat = framework.Config and framework.Config.AntiCheat
		if type(antiCheat) == "table" and antiCheat.Enabled == false then
			return true
		end
	end
	return false
end

local function collectNodes(framework): { [string]: any }
	local nodes: { [string]: any } = {}

	for _, folderName in FOLDERS do
		local folder = root:FindFirstChild(folderName)
		if not folder or not folder:IsA("Folder") then
			framework.Log:Debug("ModuleLoader", "Ordner nicht vorhanden – wird übersprungen", { folder = folderName })
			continue
		end

		for _, child in folder:GetChildren() do
			if not child:IsA("ModuleScript") then
				continue
			end
			if folderName == "Core" and (child.Name == "Framework" or child.Name == "ModuleLoader") then
				continue
			end

			local ok, service = pcall(require, child)
			if not ok then
				fail(framework, child.Name, "Service konnte nicht geladen werden: " .. tostring(service))
				continue
			end
			if type(service) ~= "table" or type(service.Name) ~= "string" or service.Name == "" or type(service.Init) ~= "function" then
				framework.Log:Debug("ModuleLoader", "Kein Service – wird übersprungen", { module = child.Name })
				continue
			end
			if service.Name ~= child.Name then
				fail(framework, child.Name, "Service-Name entspricht nicht dem Dateinamen: " .. tostring(service.Name))
				continue
			end
			if nodes[service.Name] then
				fail(framework, service.Name, "Doppelter Service-Name")
				continue
			end

			local dependencies: { string } = {}
			if type(service.Dependencies) == "table" then
				for _, dependency in service.Dependencies do
					if type(dependency) == "string" and dependency ~= "" then
						if #dependencies >= MAX_DEPENDENCIES then
							framework.Log:Warn("ModuleLoader", "Zu viele Abhängigkeiten – weitere ignoriert", { service = service.Name })
							break
						end
						table.insert(dependencies, dependency)
					else
						framework.Log:Warn("ModuleLoader", "Ungültige Abhängigkeit ignoriert", { service = service.Name })
					end
				end
			end

			if isDisabled(framework, service, folderName) then
				framework:SetServiceStatus(service.Name, "Disabled")
				framework.Log:Info("ModuleLoader", "Service ist deaktiviert", { service = service.Name })
				continue
			end

			nodes[service.Name] = {
				name = service.Name,
				service = service,
				dependencies = dependencies,
				group = folderName,
			}
		end
	end

	return nodes
end

local function topologicalOrder(framework, nodes: { [string]: any }): { string }
	local visiting: { [string]: boolean } = {}
	local visited: { [string]: boolean } = {}
	local cycleNodes: { [string]: boolean } = {}
	local order: { string } = {}

	local function visit(name: string, stack: { string })
		if visited[name] then
			return
		end
		if visiting[name] then
			local cycle: { string } = {}
			local started = false
			for _, entry in stack do
				if entry == name then
					started = true
				end
				if started then
					table.insert(cycle, entry)
				end
			end
			table.insert(cycle, name)
			for _, entry in cycle do
				cycleNodes[entry] = true
			end
			framework.Log:Error("ModuleLoader", "Abhängigkeitszyklus erkannt: " .. table.concat(cycle, " -> "))
			return
		end

		visiting[name] = true
		table.insert(stack, name)

		local dependencies: { string } = {}
		for _, dependency in nodes[name].dependencies do
			if nodes[dependency] then
				table.insert(dependencies, dependency)
			else
				framework.Log:Debug("ModuleLoader", "Optionale Abhängigkeit nicht vorhanden", { service = name, dependency = dependency })
			end
		end
		table.sort(dependencies)
		for _, dependency in dependencies do
			visit(dependency, stack)
		end

		table.remove(stack)
		visiting[name] = nil
		visited[name] = true
		table.insert(order, name)
	end

	local names: { string } = {}
	for name in nodes do
		table.insert(names, name)
	end
	table.sort(names)
	for _, name in names do
		visit(name, {})
	end

	local result: { string } = {}
	for _, name in order do
		if not cycleNodes[name] then
			table.insert(result, name)
		end
	end
	for name in cycleNodes do
		fail(framework, name, "Service wurde wegen eines Abhängigkeitszyklus nicht gestartet")
	end
	return result
end

function ModuleLoader:Load(framework: any): { string }
	if self._loaded then
		framework.Log:Warn("ModuleLoader", "Load wurde mehrfach aufgerufen – zweiter Aufruf ignoriert.")
		return table.clone(self._order)
	end
	self._loaded = true

	local nodes = collectNodes(framework)
	local order = topologicalOrder(framework, nodes)
	self._order = order

	for _, name in order do
		local node = nodes[name]
		local ok, result = pcall(node.service.Init, node.service, framework)
		if not ok or result == false then
			local reason = if ok then "Init lieferte false" else tostring(result)
			fail(framework, name, "Init fehlgeschlagen: " .. reason)
		else
			framework:RegisterService(name, node.service, node.group)
			framework:SetServiceStatus(name, "Ok")
		end
	end

	for _, name in order do
		if framework:GetStatus()[name] == "Ok" then
			local node = nodes[name]
			if type(node.service.Start) == "function" then
				task.spawn(function()
					local ok, err = pcall(node.service.Start, node.service)
					if not ok then
						fail(framework, name, "Start fehlgeschlagen: " .. tostring(err))
					end
				end)
			end
		end
	end

	framework.Log:Info("ModuleLoader", "Services initialisiert", { count = #order })
	return table.clone(order)
end

function ModuleLoader:GetOrder(): { string }
	return table.clone(self._order)
end

return ModuleLoader
]=])
return "ok"
