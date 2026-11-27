--!nonstrict
-- Premium "Cross-Server": Ankündigungen, Kicks und eine Serverliste über alle Server des Spiels.
-- Läuft über MessagingService. Sender und Empfänger prüfen beide die Premium-Funktion,
-- der Empfänger prüft bei Kicks zusätzlich Rechte und Ranghierarchie über KickService.

local Players = game:GetService("Players")
local MessagingService = game:GetService("MessagingService")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Headcraft.Shared
local Constants = require(Shared.Constants)
local Util = require(Shared.Utilities.Util)

local CrossServerService = {
	Name = "CrossServerService",
	Dependencies = { "PremiumService", "RemoteService", "KickService", "ServerLockService" },
}

local FEATURE = "CrossServer"
local TOPIC = "Headcraft_CrossServer_v1"
local MAX_MESSAGE = 400
local MAX_REASON = 200
local LIST_WAIT_SECONDS = 3
local MAX_SERVERS = 50

local framework: any
local subscription: RBXScriptConnection? = nil
local pending: { [string]: { any } } = {}
local startedAt = os.time()

local function getService(name: string): any?
	if framework == nil or type(framework.TryGetService) ~= "function" then
		return nil
	end
	return framework:TryGetService(name)
end

local function premiumActive(): boolean
	local premium = getService("PremiumService")
	return premium ~= nil and premium:Has(FEATURE)
end

local function lockedMessage(): string
	local premium = getService("PremiumService")
	return premium and premium:LockedMessage(FEATURE) or "Premium ist nicht verfügbar."
end

local function writeLog(level: string, message: string, data: any)
	if framework ~= nil and type(framework.Log) == "table" then
		pcall(function()
			framework.Log:Write("Admin", level, "CrossServer", message, data)
		end)
	end
end

local function publish(payload: any): (boolean, string?)
	payload.job = game.JobId
	local ok, encoded = pcall(HttpService.JSONEncode, HttpService, payload)
	if not ok then
		return false, "Nachricht konnte nicht kodiert werden."
	end
	local sent, err = pcall(MessagingService.PublishAsync, MessagingService, TOPIC, encoded)
	if not sent then
		return false, "MessagingService ist nicht erreichbar: " .. Util.truncate(tostring(err), 120)
	end
	return true, nil
end

local function serverInfo(): any
	local lock = getService("ServerLockService")
	return {
		job = game.JobId,
		players = #Players:GetPlayers(),
		maxPlayers = Players.MaxPlayers,
		uptime = math.max(0, os.time() - startedAt),
		placeVersion = game.PlaceVersion,
		locked = lock ~= nil and lock:IsLocked() or false,
	}
end

local function handleMessage(message: any)
	if not premiumActive() then
		return
	end
	local data = type(message) == "table" and message.Data or nil
	if type(data) ~= "string" or #data > 1000 then
		return
	end
	local ok, payload = pcall(HttpService.JSONDecode, HttpService, data)
	if not ok or type(payload) ~= "table" or type(payload.kind) ~= "string" then
		return
	end

	if payload.kind == "announce" then
		if payload.job == game.JobId or type(payload.message) ~= "string" then
			return
		end
		local remote = getService("RemoteService")
		if remote ~= nil then
			pcall(remote.PushAll, remote, Constants.Channels.Announcement, {
				message = Util.truncate(payload.message, MAX_MESSAGE),
				from = type(payload.from) == "string" and Util.truncate(payload.from, 40) or "System",
			})
		end
	elseif payload.kind == "kick" then
		local targetId = tonumber(payload.userId)
		local moderatorId = tonumber(payload.by)
		if targetId == nil or moderatorId == nil or Players:GetPlayerByUserId(targetId) == nil then
			return
		end
		local kickService = getService("KickService")
		if kickService == nil then
			return
		end
		local reason = type(payload.reason) == "string" and Util.truncate(payload.reason, MAX_REASON) or ""
		local kicked, result = kickService:Kick(moderatorId, targetId, reason, "CrossServer")
		writeLog(kicked and "Info" or "Warn", "Globaler Kick verarbeitet", {
			userId = targetId, moderatorId = moderatorId, result = result,
		})
	elseif payload.kind == "ping" then
		-- Der eigene Server steht schon in der Liste; MessagingService liefert eigene Nachrichten mit.
		if type(payload.request) ~= "string" or payload.job == game.JobId then
			return
		end
		local reply = serverInfo()
		reply.kind = "pong"
		reply.request = payload.request
		publish(reply)
	elseif payload.kind == "pong" then
		local list = type(payload.request) == "string" and pending[payload.request] or nil
		if list ~= nil and #list < MAX_SERVERS then
			table.insert(list, {
				job = type(payload.job) == "string" and payload.job or "?",
				players = tonumber(payload.players) or 0,
				maxPlayers = tonumber(payload.maxPlayers) or 0,
				uptime = tonumber(payload.uptime) or 0,
				placeVersion = tonumber(payload.placeVersion) or 0,
				locked = payload.locked == true,
			})
		end
	end
end

function CrossServerService:Init(currentFramework: any)
	framework = currentFramework
end

function CrossServerService:Start()
	local ok, result = pcall(MessagingService.SubscribeAsync, MessagingService, TOPIC, handleMessage)
	if ok then
		subscription = result
	else
		writeLog("Warn", "Cross-Server-Abo fehlgeschlagen", { error = tostring(result) })
	end
end

function CrossServerService:Announce(fromName: string, message: any): (boolean, string)
	if not premiumActive() then
		return false, lockedMessage()
	end
	local text = type(message) == "string" and Util.truncate(message, MAX_MESSAGE) or ""
	if text == "" then
		return false, "Die Ankündigung darf nicht leer sein."
	end
	local remote = getService("RemoteService")
	if remote ~= nil then
		pcall(remote.PushAll, remote, Constants.Channels.Announcement, { message = text, from = fromName })
	end
	local sent, err = publish({ kind = "announce", message = text, from = Util.truncate(fromName, 40) })
	if not sent then
		return false, "Nur auf diesem Server angekündigt. " .. tostring(err)
	end
	return true, "Ankündigung an alle Server gesendet."
end

function CrossServerService:Kick(executorId: number, targetId: number, reason: any): (boolean, string)
	if not premiumActive() then
		return false, lockedMessage()
	end
	local permissionService = getService("PermissionService")
	if permissionService == nil or not permissionService:CanTarget(executorId, targetId) then
		return false, "Du kannst nur Spieler mit einem niedrigeren Rang kicken."
	end
	local text = type(reason) == "string" and Util.truncate(reason, MAX_REASON) or ""
	if Players:GetPlayerByUserId(targetId) ~= nil then
		local kickService = getService("KickService")
		if kickService == nil then
			return false, "KickService ist nicht verfügbar."
		end
		return kickService:Kick(executorId, targetId, text, "CrossServer")
	end
	local sent, err = publish({ kind = "kick", userId = targetId, by = executorId, reason = text })
	if not sent then
		return false, tostring(err)
	end
	writeLog("Info", "Globaler Kick gesendet", { userId = targetId, moderatorId = executorId })
	return true, "Kick an alle Server gesendet. Ist der Spieler online, wird er gekickt."
end

function CrossServerService:ListServers(): (boolean, string, any?)
	if not premiumActive() then
		return false, lockedMessage(), nil
	end
	local request = HttpService:GenerateGUID(false)
	local list = { serverInfo() }
	list[1].current = true
	pending[request] = list
	local sent, err = publish({ kind = "ping", request = request })
	if sent then
		task.wait(LIST_WAIT_SECONDS)
	end
	pending[request] = nil
	local total = 0
	for _, entry in ipairs(list) do
		total += entry.players
	end
	local message = string.format("%d Server, %d Spieler insgesamt.", #list, total)
	if not sent then
		message = message .. " Andere Server nicht erreichbar: " .. tostring(err)
	end
	return true, message, { servers = list }
end

function CrossServerService:Destroy()
	if subscription ~= nil then
		subscription:Disconnect()
		subscription = nil
	end
	table.clear(pending)
	framework = nil
end

return CrossServerService
