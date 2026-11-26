--!nonstrict
-- Einziger Datenfluss zwischen Roblox-Server und Headcraft-Backend (hc-api /api/roblox/v1/projects/:projectId/…).
-- Routen und Header: docs/BACKENDS_AND_HMAC_SCHEMA.md, docs/roblox-connection-ops.md.
--
--   Heartbeat ............ POST /servers/heartbeat              (alle Backend.HeartbeatSeconds)
--   Remote-Commands ...... GET  /commands?serverId=…            (alle Backend.CommandPollSeconds) + POST /commands/:id/ack
--   Join/Leave ........... POST /players/session                (Join sofort → activeBan/activeMute werden durchgesetzt)
--   Moderation ........... POST /moderation                     (Queue, Idempotency-Key = Record-Id)
--   Detections ........... POST /detections                     (Queue, Idempotency-Key = Detection-Id)
--   Events ............... POST /events                         (nur die 11 Backend-Typen, siehe EVENT_TYPES)
--   Konfiguration ........ GET  /config                         (Start + alle Backend.ConfigRefreshSeconds)
--   Version .............. POST /version/report                 (einmal nach Verbindungsaufbau)
--   Server-Ende .......... POST /servers/:serverId/shutdown     (BindToClose)
-- Moderationsaktionen mit Source "Backend" stammen aus dem Backend selbst und werden nicht zurückgesendet.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Stats = game:GetService("Stats")

local Constants = require(ReplicatedStorage.Headcraft.Shared.Constants)

local SyncManager = {
	Name = "SyncManager",
	Dependencies = { "APIClient", "Authentication", "EventService" },
}

-- Die 11 Event-Typen, die POST /events annimmt.
local EVENT_TYPES = {
	PlayerJoined = true, PlayerLeft = true, PlayerBanned = true, PlayerWarned = true, PlayerKicked = true,
	PlayerDetected = true, AntiCheatTriggered = true, ServerStarted = true, ServerShutdown = true,
	ConfigurationUpdated = true, ProjectConnected = true,
}
-- Standard: nur Ereignisse, die das Backend nicht schon aus anderen Routen ableitet (Session, Moderation,
-- Detections erzeugen dort eigene Einträge). Über Backend.Events.<Typ> = true/false anpassbar.
local DEFAULT_EVENTS = {
	ServerStarted = true, ServerShutdown = true, ConfigurationUpdated = true, ProjectConnected = true,
	PlayerJoined = false, PlayerLeft = false, PlayerBanned = false, PlayerWarned = false, PlayerKicked = false,
	PlayerDetected = false, AntiCheatTriggered = false,
}
local MODERATION_ACTIONS = {
	Ban = "ban", TempBan = "tempban", Unban = "unban", Warn = "warn", Kick = "kick", Mute = "mute", Unmute = "unmute",
}
local DEFAULT_SEVERITY_MAP = { Information = "info", Low = "low", Medium = "medium", High = "high", Critical = "critical" }
local MAX_COMMANDS_PER_POLL = 20

local framework
local running = true
local startedAt = os.clock()
local serverId = ""
local connections = {}
local boundClose = false
local flushing = false
local shuttingDown = false
local versionReported = false
local lastSuccess = 0
local lastError = nil
local handledCommands = {} -- commandId → os.clock(), verhindert doppelte Ausführung bei erneutem Poll
local currentFps = 0

local settings = {
	maxQueue = 500, batchSize = 25, syncInterval = 15, heartbeatInterval = 30,
	commandPollInterval = 10, configRefreshInterval = 300, events = DEFAULT_EVENTS, severityMap = DEFAULT_SEVERITY_MAP,
}

local queues = { events = {}, detections = {}, moderation = {}, sessions = {} }
local dropped = { events = 0, detections = 0, moderation = 0, sessions = 0 }

local function getService(name)
	return framework and framework:TryGetService(name) or nil
end

local function api()
	return getService("APIClient")
end

local function isConnected(): boolean
	local authentication = getService("Authentication")
	return authentication ~= nil and authentication:IsConnected() == true
end

local function log(level, message, data)
	if framework then
		framework.Log[level](framework.Log, "SyncManager", message, data)
	end
end

local function isoTime(unixSeconds: number?): string
	return DateTime.fromUnixTimestamp(math.floor(unixSeconds or os.time())):ToIsoDate()
end

local function placeId(): string
	return tostring(game.PlaceId)
end

-- Begrenzt Tiefe, Größe und Typen aller Werte aus anderen Modulen (Zyklen werden abgeschnitten).
local function sanitize(value, depth, counter, seen)
	if depth > 4 or counter.count > 200 then
		return nil
	end
	local kind = type(value)
	if kind == "boolean" then
		return value
	elseif kind == "number" then
		return (value == value and math.abs(value) ~= math.huge) and value or nil
	elseif kind == "string" then
		return #value > 1000 and string.sub(value, 1, 1000) or value
	elseif kind == "userdata" or kind == "vector" then
		return tostring(value) -- Vector3, CFrame, EnumItem … als Text
	elseif kind ~= "table" or seen[value] then
		return nil
	end
	seen[value] = true
	local output = {}
	for key, child in pairs(value) do
		counter.count += 1
		if counter.count > 200 then
			break
		end
		if type(key) == "string" or type(key) == "number" then
			local cleaned = sanitize(child, depth + 1, counter, seen)
			if cleaned ~= nil then
				output[key] = cleaned
			end
		end
	end
	seen[value] = nil
	return output
end

local function clean(value)
	return sanitize(value, 0, { count = 0 }, {})
end

local function push(queueName, item)
	local queue = queues[queueName]
	if #queue >= settings.maxQueue then
		table.remove(queue, 1)
		dropped[queueName] += 1
	end
	table.insert(queue, item)
	if #queue >= settings.batchSize and not flushing and isConnected() then
		task.spawn(function()
			SyncManager:Flush(false)
		end)
	end
end

-- Antwortobjekte können je nach Route direkt oder unter data/result liegen.
local function unwrap(data)
	if type(data) ~= "table" then
		return {}
	end
	if type(data.data) == "table" then
		return data.data
	end
	if type(data.result) == "table" then
		return data.result
	end
	return data
end

local function field(source, ...)
	if type(source) ~= "table" then
		return nil
	end
	for _, name in ipairs({ ... }) do
		if source[name] ~= nil then
			return source[name]
		end
	end
	return nil
end

-- ------------------------------------------------------------------------------------------ Einreichen

-- Interne Eventnamen (EventService) bzw. Backend-Typen → POST /events.
function SyncManager:QueueEvent(name, payload)
	if type(name) ~= "string" or type(payload) ~= "table" then
		return false
	end
	local eventType = name
	if name == Constants.Events.ModerationAction then
		local record = type(payload.action) == "table" and payload.action or {}
		if record.Source == "Backend" then
			return false
		end
		eventType = ({ Ban = "PlayerBanned", TempBan = "PlayerBanned", Warn = "PlayerWarned", Kick = "PlayerKicked" })[record.Type]
	elseif name == Constants.Events.Detection then
		local detection = type(payload.detection) == "table" and payload.detection or {}
		local severity = Constants.Severity[detection.Severity] or 0
		eventType = severity >= Constants.Severity.High and "AntiCheatTriggered" or "PlayerDetected"
	end
	if not eventType or not EVENT_TYPES[eventType] or settings.events[eventType] ~= true then
		return false
	end
	local data = clean(payload) or {}
	local userId = field(data, "userId", "UserId")
		or (type(data.action) == "table" and data.action.UserId)
		or (type(data.detection) == "table" and data.detection.UserId)
	push("events", {
		id = HttpService:GenerateGUID(false),
		body = {
			type = eventType,
			serverId = serverId,
			placeId = placeId(),
			userId = userId and tostring(userId) or nil,
			data = data,
			occurredAt = isoTime(),
		},
	})
	return true
end

function SyncManager:QueueDetection(detection)
	if type(detection) ~= "table" or type(detection.UserId) ~= "number" then
		return false
	end
	local player = Players:GetPlayerByUserId(detection.UserId)
	local id = type(detection.Id) == "string" and detection.Id or HttpService:GenerateGUID(false)
	push("detections", {
		id = id,
		body = {
			detectionId = id,
			serverId = serverId,
			placeId = placeId(),
			userId = tostring(detection.UserId),
			playerName = player and player.Name or nil,
			category = type(detection.Category) == "string" and detection.Category or "Unknown",
			severity = settings.severityMap[detection.Severity] or "info",
			confidence = math.clamp(tonumber(detection.Confidence) or 0, 0, 1),
			riskScore = math.clamp(tonumber(detection.RiskScore) or 0, 0, 100000),
			metadata = clean(detection.Metadata) or {},
			detectedAt = isoTime(tonumber(detection.Timestamp)),
		},
	})
	return true
end

function SyncManager:QueueModeration(record)
	if type(record) ~= "table" or type(record.UserId) ~= "number" or record.Source == "Backend" then
		return false
	end
	local action = MODERATION_ACTIONS[record.Type]
	if not action then
		return false
	end
	local id = type(record.Id) == "string" and record.Id or HttpService:GenerateGUID(false)
	local expiresAt = tonumber(record.ExpiresAt)
	local timestamp = tonumber(record.Timestamp) or os.time()
	push("moderation", {
		id = id,
		body = {
			action = action,
			userId = tostring(record.UserId),
			reason = type(record.Reason) == "string" and string.sub(record.Reason, 1, 500) or "",
			durationSec = expiresAt and math.max(0, math.floor(expiresAt - timestamp)) or nil,
			moderatorId = tostring(tonumber(record.ModeratorId) or 0),
			source = type(record.Source) == "string" and record.Source or "Command",
			serverId = serverId,
			placeId = placeId(),
			reference = id,
		},
	})
	return true
end

-- ------------------------------------------------------------------------------------------ Spieler

-- Maßgeblich sind die Booleans banned/muted (Antwort von /players/session bzw. moderationState).
-- activeBan/activeMute sendet das Backend bei jedem Spieler mit – ohne Sanktion als leeres Objekt {}.
local function sanctionState(data, flag, detailField)
	local moderationState = type(data.moderationState) == "table" and data.moderationState or {}
	local active = data[flag] == true or moderationState[flag] == true
	local player = type(data.player) == "table" and data.player or {}
	local details = field(data, detailField) or player[detailField]
	if type(details) ~= "table" or next(details) == nil then
		details = nil
	end
	return active, details or {}
end

local function applyActiveSanctions(player, response)
	local data = unwrap(response)
	local banned, ban = sanctionState(data, "banned", "activeBan")
	if banned and player.Parent then
		local reason = string.sub(tostring(field(ban, "reason", "Reason") or "Du bist in diesem Spiel gesperrt."), 1, 300)
		-- Restlaufzeit aus expiresAt (ISO oder Unix) bzw. durationSec; nil = permanent
		local remaining = nil
		local expiresAt = field(ban, "expiresAt", "ExpiresAt")
		if type(expiresAt) == "string" then
			local ok, dt = pcall(DateTime.fromIsoDate, expiresAt)
			remaining = ok and dt and dt.UnixTimestamp - os.time() or nil
		elseif type(expiresAt) == "number" then
			remaining = (expiresAt > 1e11 and expiresAt / 1000 or expiresAt) - os.time()
		elseif tonumber(field(ban, "durationSec")) then
			remaining = tonumber(field(ban, "durationSec"))
		end
		if remaining ~= nil and remaining <= 0 then
			return -- bereits abgelaufen, Backend hat den Status nur noch nicht aktualisiert
		end
		-- Über die Roblox Ban API (Players:BanAsync via BanService): Roblox blockiert danach jeden Join selbst,
		-- der Ban erscheint im Creator Hub unter Moderation → Bans. Source "Backend" → nicht zurückgesendet.
		local banService = getService("BanService")
		local applied = false
		if banService then
			local ok, success = pcall(banService.Ban, banService, 0, player.UserId, reason,
				remaining and math.max(60, math.floor(remaining)) or nil, "Backend")
			applied = ok and success == true
		end
		log("Info", "Aktiver Backend-Ban über die Roblox Ban API angewendet", { userId = player.UserId, applied = applied })
		if not applied and player.Parent then
			player:Kick("Headcraft Moderation: " .. reason)
		end
		return
	end
	local muted, mute = sanctionState(data, "muted", "activeMute")
	if muted then
		local muteService = getService("MuteService")
		if muteService and not muteService:IsMuted(player.UserId) then
			local expiresAt = field(mute, "expiresAt", "ExpiresAt")
			local remaining = nil
			if type(expiresAt) == "string" then
				local ok, dt = pcall(DateTime.fromIsoDate, expiresAt)
				remaining = ok and dt and math.max(1, dt.UnixTimestamp - os.time()) or nil
			elseif type(expiresAt) == "number" then
				remaining = math.max(1, (expiresAt > 1e11 and expiresAt / 1000 or expiresAt) - os.time())
			end
			pcall(muteService.Mute, muteService, 0, player.UserId, remaining, tostring(field(mute, "reason", "Reason") or "Backend"), "Backend")
		end
	end
end

local function sessionBody(userId, name, displayName, action)
	return {
		serverId = serverId,
		placeId = placeId(),
		userId = tostring(userId),
		username = name,
		displayName = displayName,
		action = action,
	}
end

local function onPlayerJoined(payload)
	if type(payload) ~= "table" or type(payload.userId) ~= "number" then
		return
	end
	local player = Players:GetPlayerByUserId(payload.userId)
	if not player then
		return
	end
	local body = sessionBody(player.UserId, player.Name, player.DisplayName, "join")
	if not isConnected() then
		push("sessions", { id = HttpService:GenerateGUID(false), body = body })
		return
	end
	task.spawn(function()
		local ok, data = api():Request("POST", api():ProjectPath("/players/session"), body, { timeoutOverride = 8, maxRetries = 1 })
		if ok then
			applyActiveSanctions(player, data)
		else
			push("sessions", { id = HttpService:GenerateGUID(false), body = body })
		end
	end)
end

local function onPlayerLeft(payload)
	if type(payload) ~= "table" or type(payload.userId) ~= "number" then
		return
	end
	push("sessions", {
		id = HttpService:GenerateGUID(false),
		body = sessionBody(payload.userId, payload.name or "", payload.name or "", "leave"),
	})
end

-- ------------------------------------------------------------------------------------------ Senden

-- Arbeitet bis zu batchSize Einträge einer Queue ab. Nicht wiederholbare Fehler (z. B. 400 VALIDATION_ERROR)
-- verwerfen den Eintrag, damit eine fehlerhafte Nachricht die Queue nicht dauerhaft blockiert.
local function drain(queueName, path, deadline)
	local client = api()
	local sent = 0
	while sent < settings.batchSize and #queues[queueName] > 0 and os.clock() < deadline do
		if client:IsCircuitOpen() then
			return
		end
		local item = queues[queueName][1]
		local ok, data, status = client:Request("POST", client:ProjectPath(path), item.body, {
			idempotencyKey = item.id,
			timeoutOverride = math.clamp(deadline - os.clock(), 1, 8),
		})
		if ok then
			table.remove(queues[queueName], 1)
			sent += 1
			lastSuccess = os.time()
			lastError = nil
		elseif status >= 400 and status < 500 and status ~= 408 and status ~= 429 and status ~= 401 and status ~= 403 then
			table.remove(queues[queueName], 1)
			dropped[queueName] += 1
			lastError = tostring(data)
			log("Warn", "Eintrag vom Backend abgelehnt und verworfen", { queue = queueName, status = status, reason = tostring(data) })
		else
			lastError = tostring(data)
			return
		end
	end
end

function SyncManager:Flush(force)
	if flushing or not running or not isConnected() then
		return false
	end
	flushing = true
	local deadline = os.clock() + (force and 20 or 12)
	local ok, err = pcall(function()
		drain("sessions", "/players/session", deadline)
		drain("moderation", "/moderation", deadline)
		drain("detections", "/detections", deadline)
		drain("events", "/events", deadline)
	end)
	flushing = false
	if not ok then
		log("Error", "Flush fehlgeschlagen", { error = tostring(err) })
	end
	return ok
end

function SyncManager:Heartbeat()
	if not isConnected() then
		return false
	end
	local playerList = {}
	for _, player in ipairs(Players:GetPlayers()) do
		table.insert(playerList, { userId = tostring(player.UserId), username = player.Name, displayName = player.DisplayName })
	end
	local ok, data = api():Request("POST", api():ProjectPath("/servers/heartbeat"), {
		serverId = serverId,
		placeId = placeId(),
		universeId = tostring(game.GameId),
		playerCount = #playerList,
		maxPlayers = Players.MaxPlayers,
		frameworkVersion = framework and framework.Version or "1.0.0",
		uptimeSec = math.floor(os.clock() - startedAt),
		players = playerList,
		metrics = {
			fps = currentFps,
			memoryMb = math.floor(Stats:GetTotalMemoryUsageMb() * 10 + 0.5) / 10,
		},
	}, { maxRetries = 1 })
	if ok then
		lastSuccess = os.time()
		lastError = nil
	else
		lastError = "Heartbeat fehlgeschlagen: " .. tostring(data)
	end
	return ok
end

-- ------------------------------------------------------------------------------------------ Remote-Commands

-- Ziel per UserId; ersatzweise per Spielername (Feld "target"), solange der Spieler auf diesem Server ist.
local function targetUserId(data)
	local id = tonumber(field(data, "userId", "targetUserId", "UserId"))
	if id then
		return id
	end
	local target = field(data, "target")
	if tonumber(target) then
		return tonumber(target)
	end
	if type(target) == "string" then
		local player = Players:FindFirstChild(target)
		return player and player:IsA("Player") and player.UserId or nil
	end
	return nil
end

local function durationSeconds(data)
	local seconds = tonumber(field(data, "durationSec", "durationSeconds", "duration"))
	return seconds and seconds > 0 and math.floor(seconds) or nil
end

local function reasonOf(data)
	local reason = field(data, "reason", "Reason")
	return type(reason) == "string" and string.sub(reason, 1, 500) or "Aktion aus dem Headcraft-Dashboard"
end

local function characterHumanoid(userId)
	local player = userId and Players:GetPlayerByUserId(userId)
	local character = player and player.Character
	return character and character:FindFirstChildOfClass("Humanoid")
end

local function runModeration(serviceName, method, ...)
	local service = getService(serviceName)
	if not service then
		return false, serviceName .. " ist nicht geladen"
	end
	local ok, success, message = pcall(service[method], service, ...)
	if not ok then
		return false, tostring(success)
	end
	return success ~= false, message
end

local shutdownLock = false

-- Jeder Handler gibt (erfolgreich, Meldung) zurück. Moderator 0 = Systemaktion, Source "Backend".
local COMMAND_HANDLERS = {
	kick = function(d) return runModeration("KickService", "Kick", 0, targetUserId(d), reasonOf(d), "Backend") end,
	ban = function(d) return runModeration("BanService", "Ban", 0, targetUserId(d), reasonOf(d), durationSeconds(d), "Backend") end,
	tempban = function(d)
		local seconds = durationSeconds(d)
		if not seconds then
			return false, "tempban ohne gültige Dauer"
		end
		return runModeration("BanService", "Ban", 0, targetUserId(d), reasonOf(d), seconds, "Backend")
	end,
	unban = function(d) return runModeration("BanService", "Unban", 0, targetUserId(d), reasonOf(d), "Backend") end,
	warn = function(d) return runModeration("WarnService", "Warn", 0, targetUserId(d), reasonOf(d), "Backend") end,
	mute = function(d) return runModeration("MuteService", "Mute", 0, targetUserId(d), durationSeconds(d), reasonOf(d), "Backend") end,
	unmute = function(d) return runModeration("MuteService", "Unmute", 0, targetUserId(d), reasonOf(d), "Backend") end,
	announce = function(d)
		local message = field(d, "message", "text")
		if type(message) ~= "string" or message == "" then
			return false, "announce ohne Nachricht"
		end
		local remote = getService("RemoteService")
		if not remote then
			return false, "RemoteService fehlt"
		end
		remote:PushAll(Constants.Channels.Announcement, { message = string.sub(message, 1, 300), from = "Dashboard" })
		return true, "Ankündigung gesendet"
	end,
	setrank = function(d)
		local userId, rank = targetUserId(d), field(d, "rank", "role")
		local permissions = getService("PermissionService")
		if not userId or type(rank) ~= "string" or not permissions then
			return false, "setrank benötigt userId und rank"
		end
		return permissions:ApplyBackendSync({ assignments = { { userId = userId, rank = rank } } })
	end,
	kill = function(d)
		local humanoid = characterHumanoid(targetUserId(d))
		if not humanoid then
			return false, "Spieler ist nicht auf diesem Server"
		end
		humanoid.Health = 0
		return true, "Spieler getötet"
	end,
	heal = function(d)
		local humanoid = characterHumanoid(targetUserId(d))
		if not humanoid then
			return false, "Spieler ist nicht auf diesem Server"
		end
		humanoid.Health = humanoid.MaxHealth
		return true, "Spieler geheilt"
	end,
	settime = function(d)
		local value = field(d, "time", "clockTime", "value")
		local hours = tonumber(value)
		if not hours and type(value) == "string" then
			local h, m = string.match(value, "^(%d+):(%d+)$")
			hours = h and (tonumber(h) + tonumber(m) / 60) or nil
		end
		if not hours then
			return false, "settime ohne gültige Uhrzeit"
		end
		Lighting.ClockTime = math.clamp(hours, 0, 24)
		return true, "Uhrzeit gesetzt"
	end,
	setgravity = function(d)
		local gravity = tonumber(field(d, "gravity", "value"))
		if not gravity then
			return false, "setgravity ohne Wert"
		end
		workspace.Gravity = math.clamp(gravity, 0, 1000)
		return true, "Gravitation gesetzt"
	end,
	cleanup = function()
		-- Entfernt herumliegende Tools und Accessoires, die keinem Character gehören.
		local removed = 0
		for _, child in ipairs(workspace:GetChildren()) do
			if child:IsA("Tool") or child:IsA("Accessory") then
				child:Destroy()
				removed += 1
			end
		end
		return true, removed .. " Objekte entfernt"
	end,
	shutdown = function(d)
		local message = "Der Server wird von der Administration neu gestartet."
		if type(field(d, "reason", "message")) == "string" then
			message = string.sub(field(d, "reason", "message"), 1, 200)
		end
		shutdownLock = true
		for _, player in ipairs(Players:GetPlayers()) do
			player:Kick(message)
		end
		return true, "Server wird geschlossen"
	end,
}
COMMAND_HANDLERS.permban = COMMAND_HANDLERS.ban
COMMAND_HANDLERS.addrole = COMMAND_HANDLERS.setrank
COMMAND_HANDLERS.removerole = function(d)
	local userId = targetUserId(d)
	local permissions = getService("PermissionService")
	if not userId or not permissions then
		return false, "removerole benötigt userId"
	end
	return permissions:ApplyBackendSync({ assignments = { { userId = userId } } })
end

function SyncManager:PollCommands()
	if not isConnected() then
		return
	end
	local client = api()
	local ok, data = client:Request("GET", client:ProjectPath("/commands?serverId=" .. HttpService:UrlEncode(serverId)), nil, { maxRetries = 0 })
	if not ok then
		return
	end
	local list = unwrap(data)
	list = type(list.commands) == "table" and list.commands or (type(list.items) == "table" and list.items) or list
	if type(list) ~= "table" then
		return
	end
	local processed = 0
	for _, command in ipairs(list) do
		if processed >= MAX_COMMANDS_PER_POLL then
			break
		end
		local commandId = field(command, "commandId", "id", "_id")
		local commandType = field(command, "type", "command", "action")
		if type(commandId) == "string" and type(commandType) == "string" and not handledCommands[commandId] then
			processed += 1
			handledCommands[commandId] = os.clock()
			local handler = COMMAND_HANDLERS[string.lower(commandType)]
			-- Backend-Format: userId/target auf oberster Ebene, Details (durationSec, reason, rank …) in payload
			local rawPayload = field(command, "payload", "data", "args")
			local payload = type(rawPayload) == "table" and table.clone(rawPayload) or {}
			for _, key in ipairs({ "userId", "target", "reason", "durationSec", "rank", "role", "message" }) do
				if payload[key] == nil and command[key] ~= nil then
					payload[key] = command[key]
				end
			end
			local success, message = false, "Unbekannter Command-Typ: " .. commandType
			if handler then
				local called, result, detail = pcall(handler, payload)
				success, message = called and result ~= false, called and (detail or result) or result
			end
			log(success and "Info" or "Warn", "Remote-Command " .. commandType, { id = commandId, success = success, message = tostring(message) })
			-- Das Ack-Schema ist im Backend nicht dokumentiert: status ist der dokumentierte Wert (done/failed),
			-- success/ok/error decken die üblichen Alternativen ab, damit ein Fehlschlag nicht als "done" erscheint.
			local text = string.sub(tostring(message or ""), 1, 300)
			client:Request("POST", client:ProjectPath("/commands/" .. HttpService:UrlEncode(commandId) .. "/ack"), {
				status = success and "done" or "failed",
				success = success,
				ok = success,
				result = text,
				message = text,
				error = (not success) and text or nil,
				serverId = serverId,
			}, { idempotencyKey = "ack-" .. commandId, maxRetries = 2 })
		end
	end
	-- Erledigte IDs nach 10 Minuten vergessen (Speicher begrenzen)
	for id, at in pairs(handledCommands) do
		if os.clock() - at > 600 then
			handledCommands[id] = nil
		end
	end
end

-- ------------------------------------------------------------------------------------------ Konfiguration

-- Übersetzt camelCase-Felder des Backends in die Schlüssel von Framework:ApplyRemoteConfig.
local function normalizeAntiCheat(source)
	if type(source) ~= "table" then
		return nil
	end
	local modules = nil
	if type(source.modules) == "table" or type(source.Modules) == "table" then
		modules = {}
		for name, value in pairs(source.modules or source.Modules) do
			if type(name) == "string" and type(value) == "table" then
				modules[string.upper(string.sub(name, 1, 1)) .. string.sub(name, 2)] = { Enabled = field(value, "enabled", "Enabled") }
			end
		end
	end
	return {
		Enabled = field(source, "enabled", "Enabled"),
		DetectionMode = (function()
			local mode = field(source, "detectionMode", "mode", "DetectionMode")
			if type(mode) ~= "string" then
				return nil
			end
			mode = string.lower(mode)
			return mode == "enforce" and "Enforce" or (mode == "monitor" and "Monitor" or nil)
		end)(),
		AutomaticActions = field(source, "automaticActions", "autoActions", "AutomaticActions"),
		Modules = modules,
	}
end

function SyncManager:FetchConfig()
	if not isConnected() then
		return false
	end
	local ok, data = api():Request("GET", api():ProjectPath("/config"), nil, { maxRetries = 1 })
	if not ok then
		lastError = "Konfiguration konnte nicht geladen werden: " .. tostring(data)
		return false
	end
	local config = unwrap(data)
	config = type(config.config) == "table" and config.config or config
	local partial = { antiCheat = normalizeAntiCheat(config.antiCheat or config.AntiCheat) }
	local applied = framework:ApplyRemoteConfig(partial)
	-- Keine Änderung ist kein Fehler (leere oder unveränderte Konfiguration)
	lastSuccess = os.time()
	if applied then
		log("Info", "Backend-Konfiguration übernommen")
	end
	return true
end

-- ------------------------------------------------------------------------------------------ Status

function SyncManager:GetStatus()
	local authentication = getService("Authentication")
	local client = api()
	local authStatus = authentication and authentication:GetAuthStatus() or {}
	local diagnostics = client and client:GetDiagnostics() or {}
	local updateManager = getService("UpdateManager")
	return {
		connected = authStatus.connected == true,
		state = authStatus.state or "Idle",
		serverId = serverId,
		signing = authStatus.signing == true,
		lastSuccess = math.max(lastSuccess, diagnostics.lastSuccess or 0),
		lastError = lastError or diagnostics.lastError or authStatus.lastError,
		lastErrorCode = diagnostics.lastErrorCode,
		circuitOpen = diagnostics.circuitOpen == true,
		latencyMs = diagnostics.latencyMs or 0,
		baseURL = diagnostics.baseURL,
		queueSizes = {
			events = #queues.events, detections = #queues.detections,
			moderation = #queues.moderation, sessions = #queues.sessions,
		},
		dropped = table.clone(dropped),
		update = updateManager and updateManager:GetVersionInfo() or nil,
	}
end

-- ------------------------------------------------------------------------------------------ Lebenszyklus

function SyncManager:Init(currentFramework)
	framework = currentFramework
	running = true
	startedAt = os.clock()
	local backend = type(currentFramework.Config and currentFramework.Config.Backend) == "table" and currentFramework.Config.Backend or {}
	settings.maxQueue = math.floor(math.clamp(tonumber(backend.MaxQueue) or 500, 10, 5000))
	settings.batchSize = math.floor(math.clamp(tonumber(backend.DetectionBatchSize) or 25, 1, 100))
	settings.syncInterval = math.clamp(tonumber(backend.SyncIntervalSeconds) or 15, 5, 3600)
	settings.heartbeatInterval = math.clamp(tonumber(backend.HeartbeatSeconds) or 30, 10, 3600)
	settings.commandPollInterval = math.clamp(tonumber(backend.CommandPollSeconds) or 10, 5, 600)
	settings.configRefreshInterval = math.clamp(tonumber(backend.ConfigRefreshSeconds) or 300, 60, 3600)
	settings.events = table.clone(DEFAULT_EVENTS)
	if type(backend.Events) == "table" then
		for name, enabled in pairs(backend.Events) do
			if EVENT_TYPES[name] and type(enabled) == "boolean" then
				settings.events[name] = enabled
			end
		end
	end
	settings.severityMap = type(backend.SeverityMap) == "table" and backend.SeverityMap or DEFAULT_SEVERITY_MAP
end

local function every(interval, fn)
	task.spawn(function()
		while running do
			task.wait(interval)
			if running and not shuttingDown then
				local ok, err = pcall(fn)
				if not ok then
					log("Error", "Periodische Aufgabe fehlgeschlagen", { error = tostring(err) })
				end
			end
		end
	end)
end

function SyncManager:Start()
	local backend = type(framework.Config.Backend) == "table" and framework.Config.Backend or {}
	local httpOk, httpEnabled = pcall(function()
		return HttpService.HttpEnabled
	end)
	local authentication = getService("Authentication")
	if backend.Enabled ~= true or not httpOk or httpEnabled ~= true then
		log("Error", "Backend ist deaktiviert – Spiel läuft ohne Synchronisation weiter.", { configured = backend.Enabled == true, httpEnabled = httpEnabled })
		framework:SetServiceStatus(self.Name, "Disabled")
		return
	end
	serverId = authentication and authentication:GetServerId() or game.JobId

	local frames, sampleStart = 0, os.clock()
	table.insert(connections, RunService.Heartbeat:Connect(function()
		frames += 1
		local now = os.clock()
		if now - sampleStart >= 1 then
			currentFps = math.floor(frames / (now - sampleStart) + 0.5)
			frames, sampleStart = 0, now
		end
	end))
	table.insert(connections, Players.PlayerAdded:Connect(function(player)
		if shutdownLock then
			player:Kick("Der Server wird gerade geschlossen.")
		end
	end))

	local eventService = getService("EventService")
	if eventService then
		table.insert(connections, eventService:Connect(Constants.Events.PlayerJoined, onPlayerJoined))
		table.insert(connections, eventService:Connect(Constants.Events.PlayerLeft, onPlayerLeft))
		table.insert(connections, eventService:Connect(Constants.Events.ModerationAction, function(payload)
			if type(payload) == "table" then
				self:QueueModeration(payload.action)
			end
		end))
		table.insert(connections, eventService:Connect(Constants.Events.ConfigChanged, function(payload)
			self:QueueEvent("ConfigurationUpdated", payload)
		end))
		-- Erst nach bestätigter Verbindung: Start-Ereignisse, Konfiguration, Version, wartende Spieler
		table.insert(connections, eventService:Connect("BackendConnected", function()
			task.spawn(function()
				self:QueueEvent("ProjectConnected", { serverId = serverId })
				self:QueueEvent("ServerStarted", { serverId = serverId, maxPlayers = Players.MaxPlayers })
				self:FetchConfig()
				if not versionReported then
					local updateManager = getService("UpdateManager")
					if updateManager then
						versionReported = updateManager:ReportVersion()
					end
				end
				-- Spieler, die vor der Verbindung beigetreten sind, nachträglich prüfen. Wartende Join-Einträge
				-- entfernen, damit der Join nicht zusätzlich aus der Queue ein zweites Mal gesendet wird.
				for index = #queues.sessions, 1, -1 do
					if queues.sessions[index].body.action == "join" then
						table.remove(queues.sessions, index)
					end
				end
				for _, player in ipairs(Players:GetPlayers()) do
					onPlayerJoined({ userId = player.UserId })
				end
				self:Heartbeat()
				self:Flush(false)
			end)
		end))
	end

	if not boundClose then
		boundClose = true
		game:BindToClose(function()
			shuttingDown = true
			if not isConnected() then
				return
			end
			for _, player in ipairs(Players:GetPlayers()) do
				onPlayerLeft({ userId = player.UserId, name = player.Name })
			end
			self:QueueEvent("ServerShutdown", { serverId = serverId })
			self:Flush(true)
			api():Request("POST", api():ProjectPath("/servers/" .. HttpService:UrlEncode(serverId) .. "/shutdown"),
				{ reason = "BindToClose", serverId = serverId }, { maxRetries = 0, timeoutOverride = 5 })
		end)
	end

	every(settings.syncInterval, function() self:Flush(false) end)
	every(settings.heartbeatInterval, function() self:Heartbeat() end)
	every(settings.commandPollInterval, function() self:PollCommands() end)
	every(settings.configRefreshInterval, function() self:FetchConfig() end)
end

function SyncManager:Destroy()
	running = false
	for _, connection in ipairs(connections) do
		pcall(function()
			connection:Disconnect()
		end)
	end
	table.clear(connections)
	for name in pairs(queues) do
		table.clear(queues[name])
	end
	table.clear(handledCommands)
	framework = nil
end

return SyncManager
