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
