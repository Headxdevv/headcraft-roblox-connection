--!nonstrict
-- PlayerService: Sitzungsdaten, Join/Leave-Lebenszyklus, Bancheck und
-- Spielerauswahl für Commands und UI. Kein Loop pro Spieler.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Headcraft.Shared
local Constants = require(Shared.Constants)
local Maid = require(Shared.Utilities.Maid)
local Util = require(Shared.Utilities.Util)

local PlayerService = {
	Name = "PlayerService",
	Dependencies = {},
}

local framework: any
local maid: any

local function normalizeExecutorId(executor: any): number?
	if typeof(executor) == "Instance" and executor:IsA("Player") then
		return executor.UserId
	end
	if type(executor) == "number" and executor % 1 == 0 and executor > 0 then
		return executor
	end
	return nil
end

local function copySession(session: any): any
	return {
		userId = session.userId,
		name = session.name,
		displayName = session.displayName,
		joinedAt = session.joinedAt,
		accountAge = session.accountAge,
		ping = session.ping,
		frozen = session.frozen,
		muted = session.muted,
	}
end

function PlayerService:Init(currentFramework: any)
	framework = currentFramework
	maid = Maid.new()
	self._sessions = {}
end

function PlayerService:Start()
	maid:Give(Players.PlayerAdded:Connect(function(player: Player)
		self:_onPlayerAdded(player)
	end))
	maid:Give(Players.PlayerRemoving:Connect(function(player: Player)
		self:_onPlayerRemoving(player)
	end))

	-- Spieler, die vor dem Start des Services bereits verbunden waren.
	for _, player in ipairs(Players:GetPlayers()) do
		task.spawn(function()
			self:_onPlayerAdded(player)
		end)
	end
end

function PlayerService:_isBanned(player: Player): any?
	local banService = framework and framework:TryGetService("BanService")
	if banService == nil or type(banService.CheckBan) ~= "function" then
		return nil
	end
	local success, record = pcall(function()
		return banService:CheckBan(player.UserId)
	end)
	if success and type(record) == "table" then
		return record
	end
	return nil
end

function PlayerService:_onPlayerAdded(player: Player)
	if self._sessions[player.UserId] ~= nil then
		return
	end

	local record = self:_isBanned(player)
	if record ~= nil then
		local reason = type(record.Reason) == "string" and record.Reason ~= "" and record.Reason or "Kein Grund angegeben."
		if framework ~= nil then
			framework.Log:Write("Security", "Warn", "PlayerService", "Gebannter Spieler abgewiesen.", {
				userId = player.UserId,
				name = player.Name,
				reason = reason,
			})
		end
		if player.Parent ~= nil then
			player:Kick("Du bist von diesem Server gebannt.\nGrund: " .. Util.truncate(reason, 200))
		end
		return
	end
	self._sessions[player.UserId] = {
		userId = player.UserId,
		name = player.Name,
		displayName = player.DisplayName,
		joinedAt = os.time(),
		accountAge = player.AccountAge,
		ping = 0,
		frozen = false,
		muted = false,
	}

	local eventService = framework and framework:TryGetService("EventService")
	if eventService ~= nil then
		eventService:Fire(Constants.Events.PlayerJoined, { userId = player.UserId, name = player.Name })
	end
end

function PlayerService:_onPlayerRemoving(player: Player)
	local session = self._sessions[player.UserId]
	if session == nil then
		return
	end
	self._sessions[player.UserId] = nil

	local sessionSeconds = math.max(0, os.time() - (tonumber(session.joinedAt) or os.time()))
	local eventService = framework and framework:TryGetService("EventService")
	if eventService ~= nil then
		eventService:Fire(Constants.Events.PlayerLeft, {
			userId = player.UserId,
			name = player.Name,
			sessionSeconds = sessionSeconds,
		})
	end
end

function PlayerService:_isMuted(userId: number): boolean
	local muteService = framework and framework:TryGetService("MuteService")
	if muteService == nil or type(muteService.IsMuted) ~= "function" then
		return false
	end
	local success, muted = pcall(function()
		return muteService:IsMuted(userId)
	end)
	return success and muted == true
end

function PlayerService:GetSession(userId: number): any?
	if type(userId) ~= "number" then
		return nil
	end
	local session = self._sessions[userId]
	if session == nil then
		return nil
	end
	local player = Players:GetPlayerByUserId(userId)
	if player ~= nil then
		local success, ping = pcall(function()
			return player:GetNetworkPing()
		end)
		if success and type(ping) == "number" then
			session.ping = math.floor(ping * 1000 + 0.5)
		end
		session.muted = self:_isMuted(userId)
	end
	return copySession(session)
end

function PlayerService:GetSessions(): { any }
	local result = {}
	for _, session in pairs(self._sessions) do
		table.insert(result, self:GetSession(session.userId) or copySession(session))
	end
	table.sort(result, function(left, right)
		return (left.joinedAt or 0) < (right.joinedAt or 0)
	end)
	return result
end

function PlayerService:SetFrozen(userId: number, frozen: boolean): boolean
	local session = self._sessions[userId]
	if session == nil then
		return false
	end
	session.frozen = frozen == true
	local player = Players:GetPlayerByUserId(userId)
	local remote = framework and framework:TryGetService("RemoteService")
	if player ~= nil and remote ~= nil then
		remote:Push(player, Constants.Channels.Freeze, { frozen = session.frozen })
	end
	return true
end

function PlayerService:IsFrozen(userId: number): boolean
	local session = self._sessions[userId]
	return session ~= nil and session.frozen == true
end

function PlayerService:_hasAdminPanel(userId: number): boolean
	local permissionService = framework and framework:TryGetService("PermissionService")
	if permissionService == nil then
		return false
	end
	local success, allowed = pcall(function()
		return permissionService:Has(userId, Constants.Permissions.AdminPanel)
	end)
	return success and allowed == true
end

function PlayerService:_addUnique(list: { Player }, seen: { [number]: boolean }, player: Player?)
	if player == nil or seen[player.UserId] then
		return
	end
	seen[player.UserId] = true
	table.insert(list, player)
end

function PlayerService:_resolveToken(token: string, executorId: number?, list: { Player }, seen: { [number]: boolean })
	local trimmed = string.gsub(token, "^%s*(.-)%s*$", "%1")
	if trimmed == "" then
		return
	end
	local lower = string.lower(trimmed)

	if lower == "me" then
		if executorId ~= nil then
			self:_addUnique(list, seen, Players:GetPlayerByUserId(executorId))
		end
		return
	elseif lower == "all" then
		for _, player in ipairs(Players:GetPlayers()) do
			self:_addUnique(list, seen, player)
		end
		return
	elseif lower == "others" then
		for _, player in ipairs(Players:GetPlayers()) do
			if player.UserId ~= executorId then
				self:_addUnique(list, seen, player)
			end
		end
		return
	elseif lower == "random" then
		local candidates = {}
		for _, player in ipairs(Players:GetPlayers()) do
			if player.UserId ~= executorId then
				table.insert(candidates, player)
			end
		end
		if #candidates == 0 then
			for _, player in ipairs(Players:GetPlayers()) do
				table.insert(candidates, player)
			end
		end
		if #candidates > 0 then
			self:_addUnique(list, seen, candidates[math.random(1, #candidates)])
		end
		return
	elseif lower == "admins" or lower == "nonadmins" then
		local wantAdmins = lower == "admins"
		for _, player in ipairs(Players:GetPlayers()) do
			if self:_hasAdminPanel(player.UserId) == wantAdmins then
				self:_addUnique(list, seen, player)
			end
		end
		return
	end

	if string.sub(trimmed, 1, 1) == "@" then
		local partial = string.lower(string.sub(trimmed, 2))
		if partial == "" then
			return
		end
		for _, player in ipairs(Players:GetPlayers()) do
			if string.sub(string.lower(player.DisplayName), 1, #partial) == partial then
				self:_addUnique(list, seen, player)
			end
		end
		return
	end

	local asNumber = tonumber(trimmed)
	if asNumber ~= nil and asNumber % 1 == 0 and asNumber > 0 then
		local player = Players:GetPlayerByUserId(asNumber)
		if player ~= nil then
			self:_addUnique(list, seen, player)
			return
		end
		for _, candidate in ipairs(Players:GetPlayers()) do
			if candidate.UserId == asNumber then
				self:_addUnique(list, seen, candidate)
				return
			end
		end
	end

	local partial = lower
	for _, player in ipairs(Players:GetPlayers()) do
		if string.sub(string.lower(player.Name), 1, #partial) == partial
			or string.sub(string.lower(player.DisplayName), 1, #partial) == partial then
			self:_addUnique(list, seen, player)
		end
	end
end

function PlayerService:FindPlayers(query: string, executor: any): { Player }
	local list: { Player } = {}
	local seen: { [number]: boolean } = {}
	if type(query) ~= "string" or query == "" then
		return list
	end
	local executorId = normalizeExecutorId(executor)

	local tokens = string.split(query, ",")
	if #tokens > 1 then
		for _, token in ipairs(tokens) do
			self:_resolveToken(token, executorId, list, seen)
		end
		return list
	end

	self:_resolveToken(query, executorId, list, seen)
	return list
end

function PlayerService:Destroy()
	if maid ~= nil then
		maid:Clean()
	end
	self._sessions = {}
end

return PlayerService
