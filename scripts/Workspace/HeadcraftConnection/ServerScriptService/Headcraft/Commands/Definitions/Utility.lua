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
	if type(definition.Premium) == "string" then
		text = text .. " [Premium]"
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
