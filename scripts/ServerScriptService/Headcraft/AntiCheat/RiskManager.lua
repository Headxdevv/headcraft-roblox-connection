--!nonstrict
local Players = game:GetService("Players")

local RiskManager = {
	Name = "RiskManager",
	Dependencies = {},
}

local SEVERITY_SCORES = {
	Information = 1,
	Low = 3,
	Medium = 8,
	High = 18,
	Critical = 40,
}

function RiskManager:Init(framework)
	self._framework = framework
	self._scores = {}
	self._actionTimes = {}
	self._connections = {
		Players.PlayerRemoving:Connect(function(player)
			self._scores[player.UserId] = nil
			self._actionTimes[player.UserId] = nil
		end),
	}
end

function RiskManager:_decay(entry)
	local now = os.clock()
	local elapsedMinutes = math.max(0, now - entry.updatedAt) / 60
	local antiCheat = self._framework.Config.AntiCheat or {}
	local decay = tonumber(antiCheat.RiskDecayPerMinute) or 2
	entry.score = math.max(0, entry.score - elapsedMinutes * decay)
	entry.updatedAt = now
	return entry.score
end

function RiskManager:Add(userId, score)
	if type(userId) ~= "number" or type(score) ~= "number" or score <= 0 then
		return self:Get(userId)
	end
	local entry = self._scores[userId] or { score = 0, updatedAt = os.clock() }
	self:_decay(entry)
	entry.score = math.clamp(entry.score + score, 0, 10000)
	entry.updatedAt = os.clock()
	self._scores[userId] = entry
	return entry.score
end

function RiskManager:Get(userId)
	local entry = self._scores[userId]
	if not entry then
		return 0
	end
	return self:_decay(entry)
end

function RiskManager:Set(userId, score)
	if type(userId) ~= "number" or type(score) ~= "number" then
		return false
	end
	self._scores[userId] = { score = math.clamp(score, 0, 10000), updatedAt = os.clock() }
	return true
end

function RiskManager:Reset(userId)
	self._scores[userId] = nil
	self._actionTimes[userId] = nil
	return true
end

function RiskManager:GetAll()
	local result = {}
	for userId in self._scores do
		result[userId] = self:Get(userId)
	end
	return result
end

function RiskManager:ScoreFor(severity, confidence)
	return (SEVERITY_SCORES[severity] or 1) * math.clamp(tonumber(confidence) or 0, 0, 1)
end

function RiskManager:Evaluate(userId, detection, whitelisted)
	if whitelisted then
		return
	end
	local antiCheat = self._framework.Config.AntiCheat or {}
	if antiCheat.DetectionMode ~= "Enforce" or antiCheat.AutomaticActions ~= true then
		return
	end
	local thresholds = antiCheat.Thresholds or {}
	local actions = antiCheat.Actions or {}
	local score = self:Get(userId)
	local ordered = { "Ban", "TempBan", "Kick", "Warn", "NotifyAdmin", "Log" }
	for _, action in ordered do
		local threshold = tonumber(thresholds[action])
		if threshold and score >= threshold then
			self:_performAction(userId, action, detection, actions[action])
			break
		end
	end
end

function RiskManager:_performAction(userId, action, detection, actionConfig)
	local cooldown = type(actionConfig) == "table" and tonumber(actionConfig.CooldownSeconds) or 60
	cooldown = math.clamp(cooldown or 60, 5, 3600)
	local key = `{userId}:{action}`
	local now = os.clock()
	if (self._actionTimes[key] or 0) + cooldown > now then
		return
	end
	self._actionTimes[key] = now
	local reason = `AntiCheat: {detection.Category} erkannt`
	if action == "NotifyAdmin" then
		local remote = self._framework:TryGetService("RemoteService")
		if remote then remote:PushToPermission("AntiCheat.ViewDetections", "Detection", detection) end
	elseif action == "Warn" then
		local service = self._framework:TryGetService("WarnService")
		if service then service:Warn(0, userId, reason, "AntiCheat") end
	elseif action == "Kick" then
		local service = self._framework:TryGetService("KickService")
		if service then service:Kick(0, userId, reason, "AntiCheat") end
	elseif action == "TempBan" or action == "Ban" then
		local service = self._framework:TryGetService("BanService")
		if service then
			local duration = if action == "TempBan" then (type(actionConfig) == "table" and tonumber(actionConfig.DurationSeconds) or 86400) else nil
			service:Ban(0, userId, reason, duration, "AntiCheat")
		end
	end
end

function RiskManager:Destroy()
	for _, connection in self._connections do connection:Disconnect() end
	table.clear(self._connections)
	table.clear(self._scores)
	table.clear(self._actionTimes)
end

return RiskManager
