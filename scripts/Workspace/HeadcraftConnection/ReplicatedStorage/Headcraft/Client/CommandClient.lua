--!nonstrict
-- Clientseitiger Wrapper um die Headcraft-Remotes. Alle Eingaben werden begrenzt,
-- bevor sie den Server erreichen; der Server bleibt trotzdem autoritativ.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Signal = require(ReplicatedStorage.Headcraft.Shared.Utilities.Signal)
local Util = require(ReplicatedStorage.Headcraft.Shared.Utilities.Util)
local Constants = require(ReplicatedStorage.Headcraft.Shared.Constants)

local CommandClient = {}
CommandClient.__index = CommandClient

local MAX_STRING = 500
local MAX_ENTRIES = 50
local MAX_DEPTH = 3
local DEFAULT_TIMEOUT = 8
local MAX_PUSH_LISTENERS = 32
local REPORT_KINDS = {
	UiError = true,
	InputAnomaly = true,
	DetectionSeen = true,
}

local function finiteNumber(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

-- Kopiert nur wertebasierte, flache genug Strukturen. Zyklen werden abgewiesen.
local function sanitize(value: any, depth: number, seen: { [any]: boolean }): (boolean, any?, string?)
	if depth > MAX_DEPTH then
		return false, nil, "Daten sind zu tief verschachtelt."
	end
	if type(value) == "string" then
		if #value > MAX_STRING then
			return false, nil, "String ist zu lang."
		end
		return true, value
	elseif type(value) == "number" then
		if not finiteNumber(value) then
			return false, nil, "Ungültige Zahl."
		end
		return true, value
	elseif type(value) == "boolean" then
		return true, value
	elseif type(value) == "table" then
		if seen[value] then
			return false, nil, "Zyklische Daten sind nicht erlaubt."
		end
		seen[value] = true
		local count = 0
		local out = {}
		for key, child in pairs(value) do
			if type(key) ~= "string" and type(key) ~= "number" then
				seen[value] = nil
				return false, nil, "Ungültiger Tabellenschlüssel."
			end
			if finiteNumber(key) and (key < -1e12 or key > 1e12) then
				seen[value] = nil
				return false, nil, "Ungültiger Tabellenschlüssel."
			end
			count += 1
			if count > MAX_ENTRIES then
				seen[value] = nil
				return false, nil, "Tabelle ist zu groß."
			end
			local ok, cleaned, err = sanitize(child, depth + 1, seen)
			if not ok then
				seen[value] = nil
				return false, nil, err
			end
			out[key] = cleaned
		end
		seen[value] = nil
		return true, out
	end
	return false, nil, "Ungültiger Datentyp."
end

local function copyBounded(value: any, maxEntries: number, maxString: number, maxDepth: number): any?
	if type(value) ~= "table" or maxDepth <= 0 then
		return nil
	end
	local out = {}
	local count = 0
	for key, child in pairs(value) do
		if type(key) ~= "string" and type(key) ~= "number" then
			return nil
		end
		count += 1
		if count > maxEntries then
			return nil
		end
		if type(child) == "string" then
			if #child > maxString then
				return nil
			end
			out[key] = child
		elseif type(child) == "number" or type(child) == "boolean" then
			if not finiteNumber(child) and type(child) == "number" then
				return nil
			end
			out[key] = child
		elseif type(child) == "table" then
			local nested = copyBounded(child, maxEntries, maxString, maxDepth - 1)
			if nested == nil then
				return nil
			end
			out[key] = nested
		else
			return nil
		end
	end
	return out
end

-- RemoteFunctions können ohne Antwort hängen bleiben; der Aufruf wird daher
-- mit einem festen Zeitfenster abgesichert und nie mehrfach zurückgegeben.
local function invoke(remote: RemoteFunction, timeout: number, ...): (boolean, any?)
	local arguments = table.pack(...)
	local done = Signal.new()
	task.spawn(function()
		local ok, result = pcall(function()
			return remote:InvokeServer(table.unpack(arguments, 1, arguments.n))
		end)
		done:Fire(ok, result)
	end)
	local timer = task.delay(timeout, function()
		done:Fire(false, "Zeitüberschreitung beim Serveraufruf.")
	end)
	local ok, result = done:Wait()
	task.cancel(timer)
	done:DisconnectAll()
	return ok, result
end

function CommandClient.WaitForRemotes(timeout: number?, attempts: number?): Folder?
	local waitTime = timeout or 4
	local tries = math.clamp(attempts or 3, 1, 8)
	for _ = 1, tries do
		local headcraft = ReplicatedStorage:FindFirstChild("Headcraft")
		if headcraft then
			local existingRemotes = headcraft:FindFirstChild("Remotes")
			if existingRemotes and existingRemotes:IsA("Folder")
				and existingRemotes:FindFirstChild(Constants.RemoteNames.Request)
				and existingRemotes:FindFirstChild(Constants.RemoteNames.Push) then
				return existingRemotes
			end
		end
		local ok, folder = pcall(function()
			local headcraftFolder = ReplicatedStorage:WaitForChild("Headcraft", waitTime)
			return headcraftFolder:WaitForChild("Remotes", waitTime)
		end)
		if ok and folder and folder:IsA("Folder") then
			return folder
		end
	end
	return nil
end

function CommandClient.new(remotes: Folder): CommandClient?
	if not remotes or not remotes:IsA("Folder") then
		return nil
	end

	local names = Constants.RemoteNames
	local found = {}
	for _, name in pairs(names) do
		local remote = remotes:FindFirstChild(name)
		if not remote then
			local ok, waited = pcall(function()
				return remotes:WaitForChild(name, 3)
			end)
			remote = ok and waited or nil
		end
		if not remote then
			return nil
		end
		found[name] = remote
	end

	local self = setmetatable({
		_remotes = remotes,
		_request = found[names.Request],
		_command = found[names.Command],
		_autocomplete = found[names.Autocomplete],
		_push = found[names.Push],
		_clientReport = found[names.ClientReport],
		_channels = {},
		_listenerCounts = {},
		_lastReport = -1e9,
	}, CommandClient)

	self._pushConnection = self._push.OnClientEvent:Connect(function(channel: any, payload: any)
		if type(channel) ~= "string" or #channel == 0 or #channel > 64 then
			return
		end
		if type(payload) ~= "table" then
			return
		end
		local signal = self._channels[channel]
		if signal then
			signal:Fire(payload)
		end
	end)

	return self
end

function CommandClient:Request(action: string, args: table?, timeout: number?): (boolean, any?)
	if type(action) ~= "string" or #action == 0 or #action > 64 then
		return false, "Ungültige Request-Aktion."
	end
	local payload = {}
	if args ~= nil then
		local ok, cleaned, err = sanitize(args, 1, {})
		if not ok then
			return false, err or "Ungültige Request-Argumente."
		end
		payload = cleaned :: table
	end

	local ok, response = invoke(self._request, timeout or DEFAULT_TIMEOUT, action, payload)
	if not ok then
		return false, tostring(response)
	end
	if type(response) ~= "table" or type(response.ok) ~= "boolean" then
		return false, "Ungültige Antwort vom Server."
	end
	if response.ok then
		return true, response.data
	end
	return false, tostring(response.error or "Der Server hat die Anfrage abgelehnt.")
end

function CommandClient:Command(text: string): any
	if type(text) ~= "string" or #text == 0 or #text > MAX_STRING then
		return { success = false, message = "Ungültiger Command-Text." }
	end
	local ok, response = invoke(self._command, DEFAULT_TIMEOUT, text)
	if not ok then
		return { success = false, message = tostring(response) }
	end
	if type(response) ~= "table" or type(response.success) ~= "boolean" then
		return { success = false, message = "Ungültige Command-Antwort vom Server." }
	end
	return {
		success = response.success,
		message = tostring(response.message or ""),
		data = response.data,
	}
end

function CommandClient:Autocomplete(text: string): { suggestions: { any } }
	if type(text) ~= "string" or #text > MAX_STRING then
		return { suggestions = {} }
	end
	local ok, response = invoke(self._autocomplete, 4, text)
	if not ok or type(response) ~= "table" or type(response.suggestions) ~= "table" then
		return { suggestions = {} }
	end
	local suggestions = {}
	for _, entry in pairs(response.suggestions) do
		if #suggestions >= MAX_ENTRIES then
			break
		end
		if type(entry) == "table" and type(entry.text) == "string" and #entry.text <= MAX_STRING then
			table.insert(suggestions, {
				text = entry.text,
				display = type(entry.display) == "string" and Util.truncate(entry.display, MAX_STRING) or entry.text,
				description = type(entry.description) == "string" and Util.truncate(entry.description, MAX_STRING) or nil,
			})
		end
	end
	return { suggestions = suggestions }
end

function CommandClient:OnPush(channel: string, fn: (payload: table) -> ()): any
	if type(channel) ~= "string" or #channel == 0 or #channel > 64 or type(fn) ~= "function" then
		return { Disconnect = function() end }
	end
	if (self._listenerCounts[channel] or 0) >= MAX_PUSH_LISTENERS then
		return { Disconnect = function() end }
	end
	local signal = self._channels[channel]
	if not signal then
		signal = Signal.new()
		self._channels[channel] = signal
	end
	self._listenerCounts[channel] = (self._listenerCounts[channel] or 0) + 1
	local connection = signal:Connect(function(payload: table)
		local ok, err = pcall(fn, payload)
		if not ok then
			warn("[Headcraft] Push-Listener fehlgeschlagen:", tostring(err))
		end
	end)
	local count = self._listenerCounts[channel]
	return {
		Disconnect = function()
			if count ~= self._listenerCounts[channel] then
				return
			end
			connection:Disconnect()
			self._listenerCounts[channel] = math.max(0, (self._listenerCounts[channel] or 1) - 1)
		end,
	}
end

-- Nur Indizien, nie automatische Sanktionen. Maximal ein Report pro 30 Sekunden.
function CommandClient:Report(kind: string, data: table?): boolean
	if type(kind) ~= "string" or not REPORT_KINDS[kind] then
		return false
	end
	local now = os.clock()
	if now - self._lastReport < 30 then
		return false
	end
	local payload = data and copyBounded(data, 8, 120, 2) or {}
	if payload == nil then
		return false
	end
	self._lastReport = now
	pcall(function()
		self._clientReport:FireServer(kind, payload)
	end)
	return true
end

function CommandClient:Destroy()
	if self._pushConnection then
		self._pushConnection:Disconnect()
		self._pushConnection = nil
	end
	for _, signal in pairs(self._channels) do
		signal:DisconnectAll()
	end
	table.clear(self._channels)
	table.clear(self._listenerCounts)
end

return CommandClient
