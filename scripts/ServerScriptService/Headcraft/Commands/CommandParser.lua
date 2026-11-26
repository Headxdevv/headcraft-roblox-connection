--!strict
-- CommandParser: zerlegt Befehlstexte in Name und Argumente.
-- Die Tokenisierung arbeitet bytegenau: UTF-8-Sequenzen bleiben erhalten und
-- ungültige Bytes vom Client erzeugen keinen Fehler (kein utf8.codes).

local CommandParser = {
	Name = "CommandParser",
	Dependencies = {},
}

type ParsedCommand = {
	name: string,
	rawArgs: { string },
}

local DEFAULT_PREFIX = ";"
local MAX_PREFIX = 8
local MAX_TEXT = 500
local MAX_TOKENS = 50

local framework: any = nil
local fallbackPrefix: string = DEFAULT_PREFIX

local function trim(value: string): string
	return (string.gsub(value, "^%s*(.-)%s*$", "%1"))
end

local function isWhitespace(byte: number): boolean
	return byte == 0x20 or (byte >= 0x09 and byte <= 0x0D)
end

-- Bytes statt Codepoints: 0x22 (") und 0x5C (\) kommen in UTF-8-
-- Fortsetzungsbytes (0x80..0xBF) nie vor, die Erkennung bleibt also korrekt.
local function tokenize(text: string): { string }
	local tokens: { string } = {}
	local buffer: { string } = {}
	local quoted = false
	local escaped = false
	local hasContent = false

	local function finishToken()
		if hasContent then
			table.insert(tokens, table.concat(buffer))
			table.clear(buffer)
			hasContent = false
		end
	end

	local length = #text
	if length > MAX_TEXT then
		return tokens
	end
	local index = 1
	while index <= length do
		if #tokens >= MAX_TOKENS then
			break
		end
		local byte = string.byte(text, index)
		if escaped then
			table.insert(buffer, string.sub(text, index, index))
			escaped = false
			hasContent = true
		elseif byte == 0x5C then
			escaped = true
			hasContent = true
		elseif byte == 0x22 then
			quoted = not quoted
			hasContent = true
		elseif not quoted and isWhitespace(byte) then
			finishToken()
		else
			table.insert(buffer, string.sub(text, index, index))
			hasContent = true
		end
		index += 1
	end
	if escaped then
		table.insert(buffer, "\\")
		hasContent = true
	end
	finishToken()
	return tokens
end

function CommandParser:Init(currentFramework: any)
	framework = currentFramework
end

-- Präfix wird bei jedem Aufruf gelesen, damit eine Änderung über
-- Framework:ApplyRemoteConfig sofort wirkt.
function CommandParser:GetPrefix(): string
	if framework ~= nil and type(framework.Config) == "table" then
		local admin = framework.Config.Admin
		if type(admin) == "table" and type(admin.Prefix) == "string" then
			local value = admin.Prefix
			if #value >= 1 and #value <= MAX_PREFIX then
				fallbackPrefix = value
			end
		end
	end
	return fallbackPrefix
end

function CommandParser:SetPrefix(value: any): boolean
	if type(value) ~= "string" or #value < 1 or #value > MAX_PREFIX then
		return false
	end
	fallbackPrefix = value
	if framework ~= nil and type(framework.Config) == "table" then
		local admin = framework.Config.Admin
		if type(admin) == "table" then
			admin.Prefix = value
		end
	end
	return true
end

function CommandParser:HasPrefix(text: string): boolean
	if type(text) ~= "string" then
		return false
	end
	local prefix = self:GetPrefix()
	if prefix == "" then
		return false
	end
	return string.sub(trim(text), 1, #prefix) == prefix
end

-- Präfix ist optional: UI-Konsolen senden ohne Präfix, Chat mit Präfix.
function CommandParser:Parse(text: string): ParsedCommand?
	if type(text) ~= "string" or #text > MAX_TEXT then
		return nil
	end
	local body = trim(text)
	if body == "" then
		return nil
	end
	local prefix = self:GetPrefix()
	if prefix ~= "" and string.sub(body, 1, #prefix) == prefix then
		body = string.sub(body, #prefix + 1)
	end
	local tokens = tokenize(body)
	local name = tokens[1]
	if name == nil or name == "" then
		return nil
	end
	table.remove(tokens, 1)
	return { name = string.lower(name), rawArgs = tokens }
end

function CommandParser:Tokenize(text: string): { string }
	if type(text) ~= "string" then
		return {}
	end
	return tokenize(text)
end

return CommandParser
