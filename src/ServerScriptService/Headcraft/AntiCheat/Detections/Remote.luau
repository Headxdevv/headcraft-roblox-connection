--!strict
-- Headcraft AntiCheat — Detektion: Remote
-- Beobachtet zwei Quellen: (1) SecurityAlert-Events des RemoteService bei
-- Ratenlimit-/Validierungsverstößen und (2) explizit registrierte Spiel-Remotes
-- über WatchRemote. Einzelmeldungen sind Indizien, erst die Häufung zählt.
-- Die Headcraft-eigenen Remotes werden nicht überschrieben.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Headcraft"):WaitForChild("Shared")
local RateLimiter = require(Shared:WaitForChild("Utilities"):WaitForChild("RateLimiter"))
local Util = require(Shared:WaitForChild("Utilities"):WaitForChild("Util"))

local Remote = {
	Name = "Remote",
	Category = "Remote",
}

local DEFAULTS = {
	AlertWindow = 10,
	AlertThreshold = 3,
	ReportInterval = 2,
	MaxArgs = 32,
	MaxAlerts = 200,
	RateLimit = { Limit = 30, Window = 10 },
}

local ALERT_KINDS = {
	RemoteAbuse = true,
	InvalidRemoteArguments = true,
	RemoteInvalidArguments = true,
}

function Remote:Init(ctx)
	self._ctx = ctx
	self._config = ctx.Config.Modules.Remote or {}
	self._severity = self._config.Severity or (ctx.Config.Severity and ctx.Config.Severity.Remote) or "Medium"
	self._alerts = {}
	self._watched = {}
	self._eventConnection = nil
	self._lastPrune = 0

	self._removeConnection = Players.PlayerRemoving:Connect(function(player)
		self._alerts[player.UserId] = nil
	end)
end

function Remote:_report(userId, kind, count, metadata)
	local now = os.clock()
	local entry = self._alerts[userId]
	if not entry then
		entry = { Count = 0, First = now, Last = now, Reported = 0 }
		self._alerts[userId] = entry
	end
	entry.Count += 1
	entry.Last = now

	local window = math.max(tonumber(self._config.AlertWindow) or DEFAULTS.AlertWindow, 1)
	if now - entry.First > window then
		entry.Count = 1
		entry.First = now
	end

	local threshold = math.clamp(math.floor(tonumber(self._config.AlertThreshold) or DEFAULTS.AlertThreshold), 1, 50)
	if entry.Count < threshold then
		return
	end
	if now - entry.Reported < (tonumber(self._config.ReportInterval) or DEFAULTS.ReportInterval) then
		return
	end
	local events = count or entry.Count
	entry.Reported = now
	entry.Count = 0
	entry.First = now

	local info = {
		Reason = kind or "RemoteAbuse",
		Events = events,
		WindowSeconds = window,
		Threshold = threshold,
	}
	if type(metadata) == "table" then
		for key, value in pairs(metadata) do
			info[key] = value
		end
	end
	self._ctx.Report(userId, "Remote", self._severity, 0.65, info)
end

-- Wird von EventService ("SecurityAlert") und von Spielcode genutzt.
function Remote:ReportAbuse(playerOrUserId, kind, metadata)
	local userId
	if type(playerOrUserId) == "number" then
		userId = playerOrUserId
	elseif typeof(playerOrUserId) == "Instance" and playerOrUserId:IsA("Player") then
		userId = playerOrUserId.UserId
	end
	if type(userId) ~= "number" then
		return false
	end
	if type(kind) ~= "string" or not ALERT_KINDS[kind] then
		kind = "RemoteAbuse"
	end
	self:_report(userId, kind, nil, metadata)
	return true
end

function Remote:_onAlert(payload)
	if type(payload) ~= "table" then
		return
	end
	local kind = payload.kind
	if type(kind) ~= "string" or not ALERT_KINDS[kind] then
		return
	end
	local userId = tonumber(payload.userId)
	if not userId or userId < 1 then
		return
	end
	self:_report(userId, kind, nil, { Detail = tostring(payload.message or ""):sub(1, 200) })
end

function Remote:OnHeartbeat(_ctx, _state, _dt)
	if self._config.Enabled == false then
		return
	end
	local now = os.clock()
	if now - self._lastPrune >= 5 then
		self._lastPrune = now
		for userId, entry in pairs(self._alerts) do
			if now - entry.Last > 60 then
				self._alerts[userId] = nil
			end
		end
		local limit = math.clamp(math.floor(tonumber(self._config.MaxAlerts) or DEFAULTS.MaxAlerts), 10, 1000)
		while true do
			local count = 0
			for _ in pairs(self._alerts) do
				count += 1
			end
			if count <= limit then
				break
			end
			for userId in pairs(self._alerts) do
				self._alerts[userId] = nil
				break
			end
		end
	end
	if self._eventConnection then
		return
	end
	local framework = self._ctx.Framework
	if not framework or type(framework.TryGetService) ~= "function" then
		return
	end
	local ok, eventService = pcall(function()
		return framework:TryGetService("EventService")
	end)
	if not ok or not eventService or type(eventService.Connect) ~= "function" then
		return
	end
	self._eventConnection = eventService:Connect("SecurityAlert", function(payload)
		self:_onAlert(payload)
	end)
end

function Remote:_inspect(player, remote, entry, args)
	local userId = player and player.UserId or nil
	if type(userId) ~= "number" then
		return false
	end

	if not entry.Limiter:Check(userId) then
		self._ctx.Report(userId, "Remote", self._severity, 0.7, {
			Reason = "RateLimit",
			Remote = remote:GetFullName(),
			Limit = entry.Limit,
			Window = entry.Window,
		})
		return false
	end

	local maxArgs = math.clamp(math.floor(tonumber(entry.MaxArgs) or DEFAULTS.MaxArgs), 0, DEFAULTS.MaxArgs)
	if #args > maxArgs then
		self._ctx.Report(userId, "Remote", self._severity, 0.6, {
			Reason = "TooManyArguments",
			Remote = remote:GetFullName(),
			Given = #args,
			Max = maxArgs,
		})
		return false
	end

	for index, arg in ipairs(args) do
		local field = entry.Schema[tostring(index)] or entry.Schema[index]
		if type(field) == "table" then
			local valid, err = Util.validate(arg, field)
			if not valid then
				self._ctx.Report(userId, "Remote", self._severity, 0.55, {
					Reason = "InvalidRemoteArguments",
					Remote = remote:GetFullName(),
					Argument = index,
					Error = tostring(err or "ungültig"):sub(1, 200),
				})
				return false
			end
		end
	end
	return true
end

-- Optional: Spiel-Remotes überwachen. Schema: { MaxArgs = n, [1] = {type="string", max=500}, ... }.
-- rateLimit: { Limit = 30, Window = 10 }. Bereits gesetzte OnServerInvoke-Handler
-- werden ausgeführt, aber nur bei gültigen Argumenten (Passthrough schaltet das ab).
function Remote:WatchRemote(remote, schema, rateLimit)
	if typeof(remote) ~= "Instance" or not (remote:IsA("RemoteEvent") or remote:IsA("RemoteFunction")) then
		return false, "remote muss ein RemoteEvent oder RemoteFunction sein"
	end
	if self._watched[remote] then
		return false, "Remote wird bereits beobachtet"
	end

	local rate = type(rateLimit) == "table" and rateLimit or {}
	local limit = math.clamp(math.floor(tonumber(rate.Limit) or DEFAULTS.RateLimit.Limit), 1, 1000)
	local window = math.max(tonumber(rate.Window) or DEFAULTS.RateLimit.Window, 1)
	local entry = {
		Schema = type(schema) == "table" and schema or {},
		MaxArgs = type(schema) == "table" and tonumber(schema.MaxArgs) or nil,
		Limiter = RateLimiter.new(limit, window),
		Limit = limit,
		Window = window,
		Connections = {},
		PreviousInvoke = nil,
		Passthrough = rate.Passthrough == true,
	}

	if remote:IsA("RemoteEvent") then
		table.insert(entry.Connections, remote.OnServerEvent:Connect(function(player, ...)
			self:_inspect(player, remote, entry, { ... })
		end))
	else
		entry.PreviousInvoke = remote.OnServerInvoke
		entry.Handler = function(player, ...)
			local allowed = self:_inspect(player, remote, entry, { ... })
			if not allowed and not entry.Passthrough then
				return nil
			end
			if type(entry.PreviousInvoke) == "function" then
				return entry.PreviousInvoke(player, ...)
			end
			return nil
		end
		remote.OnServerInvoke = entry.Handler
	end

	self._watched[remote] = entry
	return true
end

function Remote:StopWatching(remote)
	local entry = self._watched[remote]
	if not entry then
		return false
	end
	for _, connection in ipairs(entry.Connections) do
		connection:Disconnect()
	end
	if remote:IsA("RemoteFunction") and remote.OnServerInvoke == entry.Handler then
		remote.OnServerInvoke = entry.PreviousInvoke
	end
	self._watched[remote] = nil
	return true
end

function Remote:Destroy()
	if self._eventConnection then
		self._eventConnection:Disconnect()
		self._eventConnection = nil
	end
	if self._removeConnection then
		self._removeConnection:Disconnect()
		self._removeConnection = nil
	end
	for remote, entry in pairs(self._watched) do
		for _, connection in ipairs(entry.Connections) do
			connection:Disconnect()
		end
		if remote:IsA("RemoteFunction") and remote.OnServerInvoke == entry.Handler then
			remote.OnServerInvoke = entry.PreviousInvoke
		end
	end
	table.clear(self._watched)
	table.clear(self._alerts)
end

return Remote
