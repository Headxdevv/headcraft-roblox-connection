--!nonstrict
-- RemoteService: einzige Schnittstelle zwischen Client und Server.
-- Jeder Eingang wird typgeprüft, größenbegrenzt, ratenbegrenzt und – falls
-- gefordert – serverseitig gegen eine Permission geprüft. Alles, was vom
-- Client kommt, gilt als nicht vertrauenswürdig.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")

local Shared = ReplicatedStorage.Headcraft.Shared
local Constants = require(Shared.Constants)
local RateLimiter = require(Shared.Utilities.RateLimiter)
local Maid = require(Shared.Utilities.Maid)

local RemoteService = {
	Name = "RemoteService",
	Dependencies = {},
}

-- Grenzen für Client-Eingaben laut Vertrag (§3).
local INPUT_LIMITS = {
	maxString = 500,
	maxEntries = 50,
	maxDepth = 3,
}

-- Grenzen für Server-Pushes (etwas großzügiger, aber weiterhin begrenzt).
local PUSH_LIMITS = {
	maxString = 4000,
	maxEntries = 200,
	maxDepth = 6,
	maxBytes = 60000,
}

-- Ratenbegrenzung pro Spieler.
local RATE_LIMITS = {
	Command = { limit = 10, window = 10 },
	Request = { limit = 30, window = 10 },
	Autocomplete = { limit = 20, window = 5 },
	ClientReport = { limit = 20, window = 10 },
}

local ALLOWED_CHANNELS: { [string]: boolean } = {}
for _, channel in pairs(Constants.Channels) do
	ALLOWED_CHANNELS[channel] = true
end

local framework: any
local maid: any

local function validateValue(value: any, depth: number, limits: any): (boolean, string?)
	local valueType = type(value)
	if valueType == "nil" then
		return true
	elseif valueType == "string" then
		if #value > limits.maxString then
			return false, "Text überschreitet das Größenlimit."
		end
	elseif valueType == "number" or valueType == "boolean" then
		return true
	elseif valueType == "table" then
		if depth >= limits.maxDepth then
			return false, "Tabelle ist zu tief verschachtelt."
		end
		local count = 0
		for key, child in pairs(value) do
			count += 1
			if count > limits.maxEntries then
				return false, "Tabelle enthält zu viele Einträge."
			end
			local keyType = type(key)
			if keyType ~= "string" and keyType ~= "number" then
				return false, "Ungültiger Tabellenschlüssel."
			end
			local ok, err = validateValue(child, depth + 1, limits)
			if not ok then
				return false, err
			end
		end
	else
		return false, "Nicht unterstützter Datentyp."
	end
	return true
end

function RemoteService:Init(currentFramework: any)
	framework = currentFramework
	maid = Maid.new()

	self._requests = {}
	self._commandHandler = nil
	self._autocompleteHandler = nil
	self._clientReportHandler = nil

	self._limiters = {}
	for name, settings in pairs(RATE_LIMITS) do
		self._limiters[name] = RateLimiter.new(settings.limit, settings.window)
	end

	local headcraft = ReplicatedStorage:FindFirstChild("Headcraft")
	if headcraft == nil then
		headcraft = Instance.new("Folder")
		headcraft.Name = "Headcraft"
		headcraft.Parent = ReplicatedStorage
	end

	local remotes = headcraft:FindFirstChild("Remotes")
	if remotes == nil then
		remotes = Instance.new("Folder")
		remotes.Name = "Remotes"
		remotes.Parent = headcraft
	end
	self._remotes = remotes

	local function ensure(className: string, name: string)
		local instance = remotes:FindFirstChild(name)
		if instance ~= nil and not instance:IsA(className) then
			instance:Destroy()
			instance = nil
		end
		if instance == nil then
			instance = Instance.new(className)
			instance.Name = name
			instance.Parent = remotes
		end
		return instance
	end

	self._commandRemote = ensure("RemoteFunction", Constants.RemoteNames.Command)
	self._requestRemote = ensure("RemoteFunction", Constants.RemoteNames.Request)
	self._autocompleteRemote = ensure("RemoteFunction", Constants.RemoteNames.Autocomplete)
	self._pushRemote = ensure("RemoteEvent", Constants.RemoteNames.Push)
	self._clientReportRemote = ensure("RemoteEvent", Constants.RemoteNames.ClientReport)

	self:_bindRemotes()

	maid:Give(Players.PlayerRemoving:Connect(function(player: Player)
		for _, limiter in pairs(self._limiters) do
			limiter:Reset(player.UserId)
		end
	end))
end

function RemoteService:_bindRemotes()
	local self_ = self

	self._requestRemote.OnServerInvoke = function(player: Player, action: any, args: any)
		return self_:_handleRequest(player, action, args)
	end

	self._commandRemote.OnServerInvoke = function(player: Player, text: any)
		return self_:_handleCommand(player, text)
	end

	self._autocompleteRemote.OnServerInvoke = function(player: Player, text: any)
		return self_:_handleAutocomplete(player, text)
	end

	maid:Give(self._clientReportRemote.OnServerEvent:Connect(function(player: Player, kind: any, data: any)
		self_:_handleClientReport(player, kind, data)
	end))
end

function RemoteService:_reportAbuse(player: Player, kind: string, detail: string?)
	if framework == nil then
		return
	end
	local eventService = framework:TryGetService("EventService")
	if eventService ~= nil then
		eventService:Fire(Constants.Events.SecurityAlert, {
			userId = player.UserId,
			kind = "RemoteAbuse",
			message = "Client hat das Limit für " .. kind .. " überschritten.",
			data = { remote = kind, detail = detail },
		})
	end
	local detectionManager = framework:TryGetService("DetectionManager")
	if detectionManager ~= nil and type(detectionManager.Report) == "function" then
		pcall(function()
			detectionManager:Report(player.UserId, "Remote", "Low", 0.3, {
				Remote = kind,
				Detail = detail or "Rate-Limit",
			})
		end)
	end
end

function RemoteService:_checkRate(kind: string, player: Player): boolean
	local limiter = self._limiters[kind]
	if limiter == nil then
		return true
	end
	if not limiter:Check(player.UserId) then
		self:_reportAbuse(player, kind, "Rate-Limit")
		return false
	end
	return true
end

function RemoteService:OnRequest(action: string, permission: string?, handler: (Player, any) -> any): boolean
	if type(action) ~= "string" or #action == 0 or #action > 64 or not string.match(action, "^[%w_]+$") then
		if framework ~= nil then
			framework.Log:Warn("RemoteService", "Ungültiger Aktionsname für OnRequest abgelehnt.")
		end
		return false
	end
	if type(handler) ~= "function" then
		if framework ~= nil then
			framework.Log:Warn("RemoteService", "OnRequest benötigt eine Handler-Funktion.")
		end
		return false
	end
	if permission ~= nil and (type(permission) ~= "string" or #permission == 0) then
		if framework ~= nil then
			framework.Log:Warn("RemoteService", "Ungültige Permission für OnRequest abgelehnt.")
		end
		return false
	end
	if self._requests[action] ~= nil and framework ~= nil then
		framework.Log:Warn("RemoteService", "Aktion " .. action .. " wird überschrieben.")
	end
	self._requests[action] = { permission = permission, handler = handler }
	return true
end

function RemoteService:OnCommand(handler: (Player, string) -> any)
	if type(handler) ~= "function" then
		if framework ~= nil then
			framework.Log:Warn("RemoteService", "OnCommand benötigt eine Handler-Funktion.")
		end
		return false
	end
	self._commandHandler = handler
	return true
end

function RemoteService:OnAutocomplete(handler: (Player, string) -> any)
	if type(handler) ~= "function" then
		if framework ~= nil then
			framework.Log:Warn("RemoteService", "OnAutocomplete benötigt eine Handler-Funktion.")
		end
		return false
	end
	self._autocompleteHandler = handler
	return true
end

function RemoteService:OnClientReport(handler: (Player, string, any) -> ())
	if type(handler) ~= "function" then
		if framework ~= nil then
			framework.Log:Warn("RemoteService", "OnClientReport benötigt eine Handler-Funktion.")
		end
		return false
	end
	self._clientReportHandler = handler
	return true
end

function RemoteService:_handleRequest(player: Player, action: any, args: any)
	if not self:_checkRate("Request", player) then
		return { ok = false, error = "Zu viele Anfragen. Bitte warte einen Moment." }
	end
	if type(action) ~= "string" or #action == 0 or #action > 64 then
		return { ok = false, error = "Ungültige Aktion." }
	end
	if args ~= nil then
		if type(args) ~= "table" then
			self:_reportAbuse(player, "Request", "Ungültiges Argumentformat")
			return { ok = false, error = "Ungültige Argumente." }
		end
		local ok, err = validateValue(args, 0, INPUT_LIMITS)
		if not ok then
			self:_reportAbuse(player, "Request", err)
			return { ok = false, error = err or "Ungültige Argumente." }
		end
	end

	local entry = self._requests[action]
	if entry == nil then
		return { ok = false, error = "Unbekannte Aktion." }
	end

	if entry.permission ~= nil then
		local permissionService = framework and framework:TryGetService("PermissionService")
		if permissionService == nil then
			return { ok = false, error = "Das Berechtigungssystem ist nicht verfügbar." }
		end
		local allowed = false
		local success, result = pcall(function()
			return permissionService:Has(player, entry.permission)
		end)
		if success then
			allowed = result == true
		end
		if not allowed then
			if framework ~= nil then
				framework.Log:Write("Security", "Warn", "RemoteService", "Permission verweigert: " .. action, {
					userId = player.UserId,
					permission = entry.permission,
				})
			end
			return { ok = false, error = "Keine Berechtigung." }
		end
	end

	local success, result = pcall(entry.handler, player, args)
	if not success then
		if framework ~= nil then
			framework.Log:Error("RemoteService", "Handler für " .. action .. " fehlgeschlagen: " .. tostring(result))
		end
		return { ok = false, error = "Anfrage fehlgeschlagen." }
	end

	-- Handler dürfen einen bereits geformten Fehler zurückgeben.
	if type(result) == "table" and result.ok == false and type(result.error) == "string" then
		return result
	end

	local encoded, encodeErr = pcall(function()
		return HttpService:JSONEncode({ data = result })
	end)
	if not encoded then
		if framework ~= nil then
			framework.Log:Error("RemoteService", "Antwort für " .. action .. " ist nicht serialisierbar: " .. tostring(encodeErr))
		end
		return { ok = false, error = "Antwort konnte nicht übertragen werden." }
	end

	return { ok = true, data = result }
end

function RemoteService:_handleCommand(player: Player, text: any)
	if not self:_checkRate("Command", player) then
		return { success = false, message = "Zu viele Befehle. Bitte warte einen Moment." }
	end
	if type(text) ~= "string" or #text == 0 or #text > INPUT_LIMITS.maxString then
		self:_reportAbuse(player, "Command", "Ungültiger Befehlstext")
		return { success = false, message = "Der Befehl ist ungültig oder zu lang." }
	end
	local handler = self._commandHandler
	if handler == nil then
		return { success = false, message = "Das Befehlssystem ist noch nicht bereit." }
	end

	local success, result = pcall(handler, player, text)
	if not success then
		if framework ~= nil then
			framework.Log:Error("RemoteService", "Command-Handler fehlgeschlagen: " .. tostring(result))
		end
		return { success = false, message = "Der Befehl konnte nicht ausgeführt werden." }
	end
	if type(result) ~= "table" or type(result.success) ~= "boolean" or type(result.message) ~= "string" then
		return { success = false, message = "Ungültige Antwort des Befehlssystems." }
	end
	return result
end

function RemoteService:_handleAutocomplete(player: Player, text: any)
	if not self:_checkRate("Autocomplete", player) then
		return { suggestions = {} }
	end
	if type(text) ~= "string" or #text > INPUT_LIMITS.maxString then
		return { suggestions = {} }
	end
	local handler = self._autocompleteHandler
	if handler == nil then
		return { suggestions = {} }
	end

	local success, result = pcall(handler, player, text)
	if not success then
		if framework ~= nil then
			framework.Log:Warn("RemoteService", "Autocomplete-Handler fehlgeschlagen: " .. tostring(result))
		end
		return { suggestions = {} }
	end
	if type(result) ~= "table" or type(result.suggestions) ~= "table" then
		return { suggestions = {} }
	end

	local suggestions = {}
	for _, item in ipairs(result.suggestions) do
		if #suggestions >= 50 then
			break
		end
		if type(item) == "table" and type(item.text) == "string" and type(item.display) == "string" then
			if #item.text <= 200 and #item.display <= 200 then
				local description = nil
				if type(item.description) == "string" then
					description = string.sub(item.description, 1, 200)
				end
				table.insert(suggestions, { text = item.text, display = item.display, description = description })
			end
		end
	end
	return { suggestions = suggestions }
end

function RemoteService:_handleClientReport(player: Player, kind: any, data: any)
	if not self:_checkRate("ClientReport", player) then
		return
	end
	if type(kind) ~= "string" or #kind == 0 or #kind > 64 then
		self:_reportAbuse(player, "ClientReport", "Ungültiger Meldungstyp")
		return
	end
	if type(data) ~= "table" then
		self:_reportAbuse(player, "ClientReport", "Ungültige Meldedaten")
		return
	end
	local ok, err = validateValue(data, 0, INPUT_LIMITS)
	if not ok then
		self:_reportAbuse(player, "ClientReport", err)
		return
	end
	local handler = self._clientReportHandler
	if handler == nil then
		return
	end
	local success, handlerErr = pcall(handler, player, kind, data)
	if not success and framework ~= nil then
		framework.Log:Warn("RemoteService", "ClientReport-Handler fehlgeschlagen: " .. tostring(handlerErr))
	end
end

function RemoteService:_validatePushPayload(channel: string, payload: any): boolean
	if not ALLOWED_CHANNELS[channel] then
		if framework ~= nil then
			framework.Log:Warn("RemoteService", "Unbekannter Push-Kanal abgelehnt: " .. tostring(channel))
		end
		return false
	end
	if type(payload) ~= "table" then
		return false
	end
	local ok, err = validateValue(payload, 0, PUSH_LIMITS)
	if not ok then
		if framework ~= nil then
			framework.Log:Warn("RemoteService", "Push-Payload für " .. channel .. " abgelehnt: " .. tostring(err))
		end
		return false
	end
	local encoded, json = pcall(function()
		return HttpService:JSONEncode(payload)
	end)
	if not encoded or type(json) ~= "string" or #json > PUSH_LIMITS.maxBytes then
		if framework ~= nil then
			framework.Log:Warn("RemoteService", "Push-Payload für " .. channel .. " ist zu groß.")
		end
		return false
	end
	return true
end

function RemoteService:Push(player: Player, channel: string, payload: any)
	if player == nil or not player:IsA("Player") then
		return
	end
	if player.Parent == nil then
		return
	end
	if type(channel) ~= "string" or not self:_validatePushPayload(channel, payload) then
		return
	end
	self._pushRemote:FireClient(player, channel, payload)
end

function RemoteService:PushToPermission(permission: string, channel: string, payload: any)
	if type(permission) ~= "string" or #permission == 0 then
		return
	end
	if type(channel) ~= "string" or not self:_validatePushPayload(channel, payload) then
		return
	end
	local permissionService = framework and framework:TryGetService("PermissionService")
	if permissionService == nil then
		return
	end
	for _, player in ipairs(Players:GetPlayers()) do
		local allowed = false
		local success, result = pcall(function()
			return permissionService:Has(player, permission)
		end)
		if success then
			allowed = result == true
		end
		if allowed then
			self._pushRemote:FireClient(player, channel, payload)
		end
	end
end

function RemoteService:PushAll(channel: string, payload: any)
	if type(channel) ~= "string" or not self:_validatePushPayload(channel, payload) then
		return
	end
	for _, player in ipairs(Players:GetPlayers()) do
		self._pushRemote:FireClient(player, channel, payload)
	end
end

function RemoteService:Destroy()
	if maid ~= nil then
		maid:Clean()
	end
	if self._requestRemote ~= nil then
		self._requestRemote.OnServerInvoke = nil
	end
	if self._commandRemote ~= nil then
		self._commandRemote.OnServerInvoke = nil
	end
	if self._autocompleteRemote ~= nil then
		self._autocompleteRemote.OnServerInvoke = nil
	end
	self._requests = {}
	self._commandHandler = nil
	self._autocompleteHandler = nil
	self._clientReportHandler = nil
end

return RemoteService
