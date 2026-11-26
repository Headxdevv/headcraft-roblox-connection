--!nonstrict
-- MuteService: Stummschaltung über TextChatService.ShouldDeliverCallback.
-- Der Callback wird auf allen bestehenden und später erstellten TextChannels
-- installiert. Bei Legacy-Chat bleibt nur ein serverseitiger Beobachtungs-
-- Pfad (Legacy-ChatService stellt keinen Zustell-Hook bereit).
-- Aktive Mutes werden im DataStore gespeichert, damit sie einen Serverwechsel
-- überstehen.

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextChatService = game:GetService("TextChatService")

local Shared = ReplicatedStorage.Headcraft.Shared
local Constants = require(Shared.Constants)
local Maid = require(Shared.Utilities.Maid)
local Util = require(Shared.Utilities.Util)

local MuteService = {
	Name = "MuteService",
	Dependencies = { "DataService", "EventService" },
}

local STORE = "Headcraft_Settings"
local KEY_MUTES = "Mutes"
local MAX_MUTES = 200
local MAX_REASON = 500
local MAX_DURATION = 315360000 -- 10 Jahre.
local LEGACY_NOTICE_COOLDOWN = 5

local framework: any
local maid: any
local muted: { [number]: number } = {} -- UserId → Ablaufzeit (math.huge = permanent)
local installedChannels: { [any]: boolean } = {}
local previousCallbacks: { [any]: any } = {}
local chatConnections: { [number]: any } = {}
local lastLegacyNotice: { [number]: number } = {}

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

local function newId(): string
	local ok, value = pcall(function()
		return HttpService:GenerateGUID(false)
	end)
	if ok and type(value) == "string" and value ~= "" then
		return value
	end
	return string.format("mute-%d-%d", os.time(), math.random(1, 0x7FFFFFFF))
end

local function normalizeUserId(value: any): number?
	if typeof(value) == "Instance" and value:IsA("Player") then
		local id = value.UserId
		if type(id) == "number" and id % 1 == 0 and id > 0 then
			return id
		end
		return nil
	end
	local kind = type(value)
	if kind == "number" then
		if value % 1 == 0 and value > 0 and value < 1e15 then
			return value
		end
		return nil
	end
	if kind == "string" and value ~= "" and #value <= 64 then
		local number = tonumber(value)
		if number ~= nil and number % 1 == 0 and number > 0 and number < 1e15 then
			return number
		end
	end
	return nil
end

local function resolveUserId(value: any): number?
	local direct = normalizeUserId(value)
	if direct ~= nil then
		return direct
	end
	if type(value) ~= "string" or value == "" or #value > 50 then
		return nil
	end
	local ok, id = pcall(function()
		return Players:GetUserIdFromNameAsync(value)
	end)
	if ok and type(id) == "number" and id % 1 == 0 and id > 0 then
		return id
	end
	return nil
end

local function normalizeModeratorId(value: any): number?
	if value == 0 then
		return 0
	end
	return normalizeUserId(value)
end

local ALLOWED_SOURCE = { Command = true, AntiCheat = true, Backend = true, UI = true }

local function normalizeSource(value: any): string
	if type(value) == "string" and ALLOWED_SOURCE[value] then
		return value
	end
	return "Command"
end

local function makeRecord(recordType: string, userId: number, moderatorId: number,
	reason: any, expiresAt: number?, source: any): any
	local text = type(reason) == "string" and reason or "Kein Grund angegeben."
	if text == "" then
		text = "Kein Grund angegeben."
	end
	return {
		Id = newId(),
		Type = recordType,
		UserId = userId,
		ModeratorId = moderatorId,
		Reason = Util.truncate(text, MAX_REASON),
		Timestamp = os.time(),
		ExpiresAt = expiresAt,
		Source = normalizeSource(source),
	}
end

local function isValidRecord(record: any, userId: number): boolean
	return type(record) == "table"
		and (record.Type == "Mute" or record.Type == "Unmute")
		and type(record.UserId) == "number" and record.UserId == userId
		and type(record.Timestamp) == "number"
end

local function isActive(record: any): boolean
	if type(record) ~= "table" or record.Type ~= "Mute" then
		return false
	end
	return type(record.ExpiresAt) ~= "number" or record.ExpiresAt > os.time()
end

local function currentPrefix(): string
	local config = framework ~= nil and framework.Config or nil
	local admin = type(config) == "table" and config.Admin or nil
	local prefix = type(admin) == "table" and admin.Prefix or nil
	if type(prefix) ~= "string" or prefix == "" then
		return ";"
	end
	return prefix
end

local function hasAdminPanel(userId: number): boolean
	local permissionService = getService("PermissionService")
	if permissionService == nil then
		return false
	end
	local ok, allowed = pcall(function()
		return permissionService:Has(userId, Constants.Permissions.AdminPanel)
	end)
	return ok and allowed == true
end

local function canTarget(moderatorId: number, userId: number): (boolean, string?)
	if moderatorId == 0 then
		return true
	end
	local permissionService = getService("PermissionService")
	if permissionService == nil then
		return false, "Das Berechtigungssystem ist nicht verfügbar."
	end
	local okPermission, allowed = pcall(function()
		return permissionService:Has(moderatorId, Constants.Permissions.ModerationMute)
	end)
	if not okPermission or allowed ~= true then
		return false, "Dir fehlt die Berechtigung " .. Constants.Permissions.ModerationMute .. "."
	end
	local okTarget, canHit = pcall(function()
		return permissionService:CanTarget(moderatorId, userId)
	end)
	if not okTarget or canHit ~= true then
		return false, "Du darfst dieses Ziel nicht bearbeiten."
	end
	return true
end

local function publish(record: any)
	local eventService = getService("EventService")
	if eventService ~= nil then
		pcall(function()
			eventService:Fire(Constants.Events.ModerationAction, { action = record })
		end)
	end
	if framework ~= nil and framework.Log ~= nil then
		framework.Log:Write("Admin", "Info", "MuteService",
			string.format("%s gegen UserId %d: %s", tostring(record.Type), record.UserId, tostring(record.Reason)),
			{ userId = record.UserId, moderatorId = record.ModeratorId, source = record.Source })
	end
end

local function addHistory(record: any)
	local history = getService("HistoryService")
	if history ~= nil and type(history.Add) == "function" then
		pcall(function()
			history:Add(record)
		end)
	end
end

local function notifyTarget(userId: number, title: string, message: string)
	local player = Players:GetPlayerByUserId(userId)
	local remote = getService("RemoteService")
	if player ~= nil and player.Parent ~= nil and remote ~= nil then
		pcall(function()
			remote:Push(player, Constants.Channels.Toast, {
				kind = "warning", title = title, message = Util.truncate(message, 300),
			})
		end)
	end
end

-- Teilt dem betroffenen Spieler den Mute-Zustand mit, damit sein Client die Chat-Oberfläche
-- ab- bzw. wieder einschaltet. Rein kosmetisch: Die Zustellung blockiert der Server unabhängig davon
-- über ShouldDeliverCallback, ein manipulierter Client kann also trotzdem nicht chatten.
local function pushMuteState(userId: number)
	local player = Players:GetPlayerByUserId(userId)
	local remote = getService("RemoteService")
	if player == nil or player.Parent == nil or remote == nil then
		return
	end
	local expires = muted[userId]
	local active = expires ~= nil and expires > os.time()
	pcall(function()
		remote:Push(player, Constants.Channels.Mute, {
			muted = active,
			-- Restlaufzeit statt Zeitstempel: Client-Uhren sind nicht verlässlich. -1 = dauerhaft.
			remainingSeconds = active and (expires == math.huge and -1 or math.max(0, expires - os.time())) or 0,
		})
	end)
end

-- Plant das automatische Aufheben eines zeitlich begrenzten Mutes. Greift nur, wenn der Mute in der
-- Zwischenzeit nicht verlängert, ersetzt oder aufgehoben wurde (Vergleich der Ablaufzeit).
local function scheduleExpiry(userId: number, expiresAt: number)
	if expiresAt == math.huge then
		return
	end
	task.delay(math.max(0, expiresAt - os.time()) + 0.5, function()
		if muted[userId] == expiresAt then
			muted[userId] = nil
			pushMuteState(userId)
			notifyTarget(userId, "Stummschaltung abgelaufen", "Du kannst wieder am Chat teilnehmen.")
		end
	end)
end

local function field(message: any, name: string): any
	if message == nil then
		return nil
	end
	local ok, value = pcall(function()
		if name == "UserId" then
			-- TextChatMessage trägt den Absender in TextSource (TextSource.UserId), nicht direkt.
			local source = message.TextSource
			return source and source.UserId or nil
		elseif name == "Text" then
			return message.Text
		end
		return nil
	end)
	if ok then
		return value
	end
	return nil
end

function MuteService:Init(currentFramework: any)
	framework = currentFramework
	maid = Maid.new()
	muted = {}
	installedChannels = {}
	previousCallbacks = {}
	chatConnections = {}
	lastLegacyNotice = {}
end

function MuteService:Start()
	local dataService = getService("DataService")
	if dataService ~= nil then
		local ok, okFetched, stored = pcall(function()
			return dataService:Get(STORE, KEY_MUTES)
		end)
		-- DataService:Get liefert (erfolgreich, wert)
		ok = ok and okFetched == true
		if ok and type(stored) == "table" then
			for _, record in ipairs(stored) do
				if type(record) == "table" and type(record.UserId) == "number" and isActive(record) then
					muted[record.UserId] = type(record.ExpiresAt) == "number" and record.ExpiresAt or math.huge
					scheduleExpiry(record.UserId, muted[record.UserId])
				end
			end
		end
	end

	-- Gemutete Spieler bekommen beim Betreten (und bereits anwesende sofort) den Zustand gepusht.
	-- Kurze Verzögerung, damit der Client seinen Push-Empfänger verbunden hat.
	maid:Give(Players.PlayerAdded:Connect(function(player: Player)
		if self:IsMuted(player.UserId) then
			task.delay(3, pushMuteState, player.UserId)
		end
	end))
	for _, player in ipairs(Players:GetPlayers()) do
		if self:IsMuted(player.UserId) then
			task.delay(3, pushMuteState, player.UserId)
		end
	end

	-- TextChannels legt TextChatService beim Serverstart selbst an – kurz darauf warten, sonst würde
	-- fälschlich der Legacy-Modus gewählt. Bei LegacyChatService existiert der Ordner nie.
	local success, channels = pcall(function()
		if TextChatService.ChatVersion == Enum.ChatVersion.LegacyChatService then
			return nil
		end
		return TextChatService:WaitForChild("TextChannels", 10)
	end)
	if success and typeof(channels) == "Instance" then
		maid:Give(channels.ChildAdded:Connect(function(child: Instance)
			self:_installChannel(child)
		end))
		maid:Give(channels.ChildRemoved:Connect(function(child: Instance)
			installedChannels[child] = nil
			previousCallbacks[child] = nil
		end))
		for _, child in ipairs(channels:GetChildren()) do
			self:_installChannel(child)
		end
	end

	local legacy = not success or typeof(channels) ~= "Instance"
	if not legacy then
		local okVersion, version = pcall(function()
			return TextChatService.ChatVersion
		end)
		if okVersion and Enum.ChatVersion ~= nil and version == Enum.ChatVersion.LegacyChatService then
			legacy = true
		end
	end
	if legacy then
		self:_startLegacyFallback()
	end

	if framework ~= nil and framework.Log ~= nil then
		framework.Log:Info("MuteService", "Chat-Filter installiert", { legacyFallback = legacy })
	end
end

function MuteService:_installChannel(channel: Instance)
	if typeof(channel) ~= "Instance" or not channel:IsA("TextChannel") then
		return
	end
	if installedChannels[channel] then
		return
	end

	local previous = nil
	local okRead, value = pcall(function()
		return channel.ShouldDeliverCallback
	end)
	if okRead and type(value) == "function" then
		previous = value
	end

	local selfRef = self
	local callback = function(textChatMessage: any, targetTextChannel: any): boolean
		if previous ~= nil then
			local okPrevious, previousResult = pcall(previous, textChatMessage, targetTextChannel)
			if okPrevious and previousResult == false then
				return false
			end
		end
		return selfRef:_shouldDeliver(textChatMessage)
	end

	local okSet, err = pcall(function()
		channel.ShouldDeliverCallback = callback
	end)
	if not okSet then
		if framework ~= nil and framework.Log ~= nil then
			framework.Log:Warn("MuteService", "ShouldDeliverCallback konnte nicht gesetzt werden", {
				channel = channel.Name, error = tostring(err),
			})
		end
		return
	end

	installedChannels[channel] = true
	previousCallbacks[channel] = previous or false
end

function MuteService:_shouldDeliver(textChatMessage: any): boolean
	local userId = field(textChatMessage, "UserId")
	if type(userId) ~= "number" or userId <= 0 then
		return true
	end
	if self:IsMuted(userId) then
		return false
	end

	local text = field(textChatMessage, "Text")
	if type(text) ~= "string" then
		return true
	end
	local trimmed = string.gsub(text, "^%s+", "")
	local prefix = currentPrefix()
	local isCommand = string.sub(text, 1, #prefix) == prefix
		or string.sub(trimmed, 1, #prefix) == prefix
	if isCommand and hasAdminPanel(userId) then
		return false
	end
	return true
end

function MuteService:_startLegacyFallback()
	maid:Give(Players.PlayerAdded:Connect(function(player: Player)
		self:_watchPlayer(player)
	end))
	maid:Give(Players.PlayerRemoving:Connect(function(player: Player)
		local connection = chatConnections[player.UserId]
		if connection ~= nil then
			connection:Disconnect()
			chatConnections[player.UserId] = nil
		end
		lastLegacyNotice[player.UserId] = nil
	end))
	for _, player in ipairs(Players:GetPlayers()) do
		self:_watchPlayer(player)
	end
end

function MuteService:_watchPlayer(player: Player)
	if chatConnections[player.UserId] ~= nil then
		return
	end
	chatConnections[player.UserId] = player.Chatted:Connect(function(message: string)
		self:_observeLegacyChat(player.UserId, message)
	end)
end

function MuteService:_observeLegacyChat(userId: number, message: string)
	if type(message) ~= "string" then
		return
	end
	local hidden = self:IsMuted(userId)
	if not hidden then
		local trimmed = string.gsub(message, "^%s+", "")
		local prefix = currentPrefix()
		if (string.sub(message, 1, #prefix) == prefix or string.sub(trimmed, 1, #prefix) == prefix)
			and hasAdminPanel(userId) then
			hidden = true
		end
	end
	if not hidden then
		return
	end
	local now = os.clock()
	if (lastLegacyNotice[userId] or 0) + LEGACY_NOTICE_COOLDOWN > now then
		return
	end
	lastLegacyNotice[userId] = now

	if framework ~= nil and framework.Log ~= nil then
		framework.Log:Write("Admin", "Warn", "MuteService",
			"Legacy-Chat: Nachricht eines stummen/admins MIT Admin.Panel konnte nicht serverseitig unterdrückt werden.",
			{ userId = userId, message = Util.truncate(message, 120) })
	end
	local remote = getService("RemoteService")
	if remote ~= nil then
		pcall(function()
			remote:PushToPermission(Constants.Permissions.AdminPanel, Constants.Channels.Toast, {
				kind = "warning",
				title = "Legacy-Chat",
				message = "UserId " .. tostring(userId) .. " hat eine Nachricht gesendet, die nicht zur Steuerung zugestellt werden konnte.",
			})
		end)
	end
end

function MuteService:IsMuted(userId: number): boolean
	local id = normalizeUserId(userId)
	if id == nil then
		return false
	end
	local expires = muted[id]
	if expires == nil then
		return false
	end
	if expires <= os.time() then
		muted[id] = nil
		return false
	end
	return true
end

function MuteService:GetMutes(): { any }
	local dataService = getService("DataService")
	if dataService == nil then
		return {}
	end
	local ok, okFetched, stored = pcall(function()
		return dataService:Get(STORE, KEY_MUTES)
	end)
	-- DataService:Get liefert (erfolgreich, wert)
	ok = ok and okFetched == true
	if not ok or type(stored) ~= "table" then
		return {}
	end
	local result = {}
	for _, record in ipairs(stored) do
		if isValidRecord(record, record.UserId) and isActive(record) then
			table.insert(result, Util.deepCopy(record))
		end
		if #result >= MAX_MUTES then
			break
		end
	end
	return result
end

function MuteService:Mute(moderatorId: any, userId: any, durationSeconds: any,
	reason: any, source: any): (boolean, string)
	-- Ohne Dauerangabe gilt der erste Text als Grund („mute <Ziel> <Grund>“).
	if type(durationSeconds) == "string" and reason == nil then
		reason = durationSeconds
		durationSeconds = nil
	end
	local targetId = resolveUserId(userId)
	if targetId == nil then
		return false, "Ungültiges Ziel."
	end
	local modId = normalizeModeratorId(moderatorId)
	if modId == nil then
		return false, "Ungültige Moderator-ID."
	end

	local duration: number? = nil
	if durationSeconds ~= nil then
		if type(durationSeconds) ~= "number" or durationSeconds ~= durationSeconds
			or durationSeconds <= 0 or durationSeconds > MAX_DURATION then
			return false, "Ungültige Mute-Dauer."
		end
		duration = math.floor(durationSeconds)
	end

	local allowed, denyReason = canTarget(modId, targetId)
	if not allowed then
		return false, denyReason or "Keine Berechtigung."
	end

	local dataService = getService("DataService")
	if dataService == nil then
		return false, "Der Datenspeicher ist nicht verfügbar."
	end

	local now = os.time()
	local expiresAt = duration ~= nil and now + duration or nil
	local record = makeRecord("Mute", targetId, modId, reason, expiresAt, source)
	local ok, err = pcall(function()
		local updated, updateError = dataService:Update(STORE, KEY_MUTES, function(old: any)
			local list = type(old) == "table" and old or {}
			local clean = {}
			for _, entry in ipairs(list) do
				if isValidRecord(entry, entry.UserId) and entry.UserId ~= targetId and isActive(entry) then
					table.insert(clean, Util.deepCopy(entry))
				end
			end
			table.insert(clean, record)
			while #clean > MAX_MUTES do
				table.remove(clean, 1)
			end
			return clean
		end)
		if not updated then
			error(updateError, 0)
		end
	end)
	if not ok then
		return false, "Mute konnte nicht gespeichert werden: " .. tostring(err)
	end

	muted[targetId] = expiresAt or math.huge
	scheduleExpiry(targetId, muted[targetId])
	addHistory(record)
	publish(record)
	pushMuteState(targetId)
	local label = duration ~= nil and (" für " .. Util.formatDuration(duration)) or " dauerhaft"
	notifyTarget(targetId, "Stummschaltung", "Du wurdest" .. label .. " stummgeschaltet. Grund: " .. record.Reason)
	return true, "Spieler " .. tostring(targetId) .. label .. " stummgeschaltet."
end

function MuteService:Unmute(moderatorId: any, userId: any, reason: any, source: any): (boolean, string)
	local targetId = resolveUserId(userId)
	if targetId == nil then
		return false, "Ungültiges Ziel."
	end
	local modId = normalizeModeratorId(moderatorId)
	if modId == nil then
		return false, "Ungültige Moderator-ID."
	end
	local allowed, denyReason = canTarget(modId, targetId)
	if not allowed then
		return false, denyReason or "Keine Berechtigung."
	end
	if not self:IsMuted(targetId) then
		return false, "Spieler " .. tostring(targetId) .. " ist nicht stummgeschaltet."
	end

	local dataService = getService("DataService")
	if dataService == nil then
		return false, "Der Datenspeicher ist nicht verfügbar."
	end
	local ok, err = pcall(function()
		local updated, updateError = dataService:Update(STORE, KEY_MUTES, function(old: any)
			local list = type(old) == "table" and old or {}
			local clean = {}
			for _, entry in ipairs(list) do
				if isValidRecord(entry, entry.UserId) and entry.UserId ~= targetId and isActive(entry) then
					table.insert(clean, Util.deepCopy(entry))
				end
			end
			return clean
		end)
		if not updated then
			error(updateError, 0)
		end
	end)
	if not ok then
		return false, "Unmute konnte nicht gespeichert werden: " .. tostring(err)
	end

	muted[targetId] = nil
	local record = makeRecord("Unmute", targetId, modId, reason, nil, source)
	addHistory(record)
	publish(record)
	pushMuteState(targetId)
	notifyTarget(targetId, "Stummschaltung aufgehoben", "Du kannst wieder am Chat teilnehmen.")
	return true, "Stummschaltung für UserId " .. tostring(targetId) .. " aufgehoben."
end

function MuteService:Destroy()
	if maid ~= nil then
		maid:Clean()
	end
	for channel, previous in pairs(previousCallbacks) do
		pcall(function()
			if previous == false then
				channel.ShouldDeliverCallback = nil
			else
				channel.ShouldDeliverCallback = previous
			end
		end)
	end
	table.clear(installedChannels)
	table.clear(previousCallbacks)
	table.clear(chatConnections)
	table.clear(lastLegacyNotice)
	table.clear(muted)
	framework = nil
end

return MuteService
