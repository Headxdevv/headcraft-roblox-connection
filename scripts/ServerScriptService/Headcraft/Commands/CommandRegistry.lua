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

local function premiumUnlocked(feature: any): boolean?
	if type(feature) ~= "string" then
		return nil
	end
	local premium = getService("PremiumService")
	if premium == nil or type(premium.Has) ~= "function" then
		return false
	end
	local ok, result = pcall(premium.Has, premium, feature)
	return ok and result == true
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
			Premium = type(definition.Premium) == "string" and definition.Premium or nil,
			PremiumUnlocked = premiumUnlocked(definition.Premium),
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
