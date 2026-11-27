--!strict
-- Headcraft AntiCheat — Paket C_anticheat (Teil C1)
-- DetectionManager: zentraler Heartbeat, ladet Detections/*, verwaltet Meldungen,
-- Whitelist, Modus (Monitor/Enforce), sanfte Korrektur und Admin-Anfragen.
-- RiskManager, MovementExceptions, DetectionLogger sowie RemoteService/DataService
-- werden ueber framework:TryGetService angebunden; das Paket laedt auch allein.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local Workspace = workspace

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Headcraft"):WaitForChild("Shared")
local Util = require(Shared:WaitForChild("Utilities"):WaitForChild("Util"))
local Constants = require(Shared:WaitForChild("Constants"))
local Ring = require(Shared:WaitForChild("Utilities"):WaitForChild("Ring"))
local RateLimiter = require(Shared:WaitForChild("Utilities"):WaitForChild("RateLimiter"))

local DetectionManager = {
	Name = "DetectionManager",
	Dependencies = {},
}

-- Standardkonfiguration. Fehlende Werte aus framework.Config.AntiCheat werden hiermit ergaenzt.
local DEFAULTS = {
	Enabled = true,
	DetectionMode = "Monitor", -- "Monitor" | "Enforce"
	AutomaticActions = false,
	HeartbeatInterval = 0.25,
	BatchSize = 25,
	GraceSeconds = 3,
	DefaultWalkSpeed = 16,
	DefaultJumpPower = 50,
	DefaultJumpHeight = 7.2,
	DefaultHipHeight = 2,
	DefaultMaxHealth = 100,
	MaxRecentDetections = 1000,
	ConfidenceBase = 0.5,
	ConfidencePerRepeat = 0.1,
	ConfidenceMax = 0.95,
	ViolationTtlSeconds = 60,
	Severity = {
		Speed = "Medium", Fly = "High", Noclip = "High", Teleport = "High",
		Jump = "Medium", Humanoid = "Medium", Physics = "High", Remote = "Medium",
		Tool = "Medium", Character = "High", Pattern = "Low", Instance = "High",
		ClientReport = "Low",
	},
	Modules = {
		Speed = { Enabled = true, ToleranceStuds = 6, ToleranceFactor = 0.12, MaxSpeedStuds = 120, Correct = true },
		Fly = { Enabled = true, AirTime = 1.2, RaycastDistance = 7, MinFallVelocity = -8, Correct = true },
		Noclip = { Enabled = true, MaxCheckDistance = 14, Correct = true },
		Teleport = { Enabled = true, MaxStuds = 70, Correct = true },
		Jump = { Enabled = true, MaxExtraHeight = 1.5, JumpHeightTolerance = 0.3, Correct = true },
		Humanoid = { Enabled = true, SpeedTolerance = 1.0, HealthRegenPerSecond = 6, HipHeightTolerance = 2.2, Correct = false },
	},
	Thresholds = { Log = 0, NotifyAdmin = 20, Warn = 60, Kick = 140, TempBan = 300, Ban = 700 },
	Actions = {
		NotifyAdmin = { CooldownSeconds = 30 },
		Warn = { CooldownSeconds = 60 },
		Kick = { CooldownSeconds = 120 },
		TempBan = { CooldownSeconds = 300, DurationSeconds = 86400 },
		Ban = { CooldownSeconds = 600 },
	},
}

local VALID_MODES = { Monitor = true, Enforce = true }
local VALID_SEVERITY = { Information = true, Low = true, Medium = true, High = true, Critical = true }

function DetectionManager:Init(framework)
	self._framework = framework

	local userConfig = nil
	if framework.Config and type(framework.Config.AntiCheat) == "table" then
		userConfig = framework.Config.AntiCheat
	end
	self._config = Util.deepMerge(Util.deepCopy(DEFAULTS), userConfig)
	self._enabled = self._config.Enabled == true
	self._mode = self._config.DetectionMode
	if not VALID_MODES[self._mode] then
		self._mode = "Monitor"
	end

	self._detectionModules = {}
	self._playerStates = {}
	self._playerConnections = {}
	self._lifecycleConns = {}
	self._watchedRemotes = {}
	self._whitelist = {}
	self._recent = Ring.new(self._config.MaxRecentDetections)
	self._byId = {}
	self._idOrder = {}
	self._accumulator = 0
	self._batchIndex = 0
	self._heartbeatConn = nil
	self._running = false

	local ctx = {
		Framework = framework,
		Report = function(userId, category, severity, confidence, metadata)
			return self:Report(userId, category, severity, confidence, metadata)
		end,
		ReportRemote = function(playerOrUserId, kind, metadata)
			return self:ReportRemote(playerOrUserId, kind, metadata)
		end,
		Config = self._config,
		MovementExceptions = framework:TryGetService("MovementExceptions"),
		Players = Players,
	}
	self._ctx = ctx

	self:_loadDetectionModules(ctx)
end

function DetectionManager:_loadDetectionModules(ctx)
	local antiCheatFolder = script.Parent
	if not antiCheatFolder then
		return
	end
	local detections = antiCheatFolder:FindFirstChild("Detections")
	if not detections then
		return
	end
	local modules = {}
	for _, child in ipairs(detections:GetChildren()) do
		if child:IsA("ModuleScript") then
			local ok, module = pcall(require, child)
			if ok and type(module) == "table" and module.Name and type(module.Init) == "function" then
				local initOk, initErr = pcall(function()
					module:Init(ctx)
				end)
				if not initOk then
					self._framework.Log:Warn("AntiCheat", `Detektionsmodul „{tostring(module.Name)}“ konnte nicht initialisiert werden: {tostring(initErr)}`)
				else
					table.insert(modules, module)
				end
			end
		end
	end
	table.sort(modules, function(a, b)
		return tostring(a.Name) < tostring(b.Name)
	end)
	self._detectionModules = modules
	self._framework.Log:Info("AntiCheat", string.format("%d Detektionsmodule geladen", #modules))
end

function DetectionManager:Start()
	local remoteService = self._framework:TryGetService("RemoteService")
	if remoteService then
		remoteService:OnRequest("GetDetections", Constants.Permissions.AntiCheatViewDetections, function(player, args)
			return self:_handleGetDetections(player, args)
		end)
		remoteService:OnRequest("GetRiskScores", Constants.Permissions.AntiCheatViewDetections, function(player, args)
			return self:_handleGetRiskScores(player, args)
		end)
		remoteService:OnRequest("GetWhitelist", Constants.Permissions.AntiCheatViewDetections, function(player, args)
			return self:_handleGetWhitelist(player, args)
		end)
		remoteService:OnRequest("SetWhitelist", Constants.Permissions.AntiCheatManage, function(player, args)
			return self:_handleSetWhitelist(player, args)
		end)
		remoteService:OnClientReport(function(player, kind, data)
			self:_handleClientReport(player, kind, data)
		end)
	else
		self._framework.Log:Warn("AntiCheat", "RemoteService nicht verfuegbar – Admin-Anfragen und ClientReport sind deaktiviert")
	end

	self:_loadWhitelist()

	for _, player in ipairs(Players:GetPlayers()) do
		self:_setupPlayer(player)
	end
	self._lifecycleConns = {
		Players.PlayerAdded:Connect(function(player)
			self:_setupPlayer(player)
		end),
		Players.PlayerRemoving:Connect(function(player)
			self:_removePlayer(player)
		end),
	}

	if self._enabled then
		self:_startHeartbeat()
	end
	self._running = true
	self._framework.Log:Info("AntiCheat", string.format("AntiCheat gestartet (Modus: %s, Enabled: %s)", self._mode, tostring(self._enabled)))
end

function DetectionManager:_loadWhitelist()
	local dataService = self._framework:TryGetService("DataService")
	if not dataService then
		return
	end
	local ok, okFetched, value = pcall(function()
		return dataService:Get("Headcraft_Settings", "AntiCheatWhitelist")
	end)
	-- DataService:Get liefert (erfolgreich, wert)
	ok = ok and okFetched == true
	if ok and type(value) == "table" then
		for key, _ in pairs(value) do
			local id = tonumber(key)
			if id then
				self._whitelist[id] = true
			end
		end
	end
end

function DetectionManager:_saveWhitelist()
	local dataService = self._framework:TryGetService("DataService")
	if not dataService then
		return
	end
	local copy = {}
	for id in pairs(self._whitelist) do
		copy[tostring(id)] = true
	end
	pcall(function()
		dataService:Set("Headcraft_Settings", "AntiCheatWhitelist", copy)
	end)
end

function DetectionManager:_setupPlayer(player)
	local state = {
		Player = player,
		UserId = player.UserId,
		Character = nil,
		Root = nil,
		Humanoid = nil,
		LastPosition = nil,
		LastTime = nil,
		LastGoodPosition = nil,
		OnGround = false,
		GroundPart = nil,
		GroundY = nil,
		GroundVelocity = Vector3.new(0, 0, 0),
		Ping = 0,
		GraceUntil = 0,
		ExpectedHumanoid = self:_defaultExpected(),
		Violations = {},
	}
	self._playerStates[player] = state

	local connections = {}
	connections.CharacterAdded = player.CharacterAdded:Connect(function(character)
		self:_onCharacterAdded(player, character)
	end)
	connections.CharacterRemoving = player.CharacterRemoving:Connect(function(character)
		self:_onCharacterRemoving(player, character)
	end)
	self._playerConnections[player] = connections

	if player.Character then
		self:_onCharacterAdded(player, player.Character)
	end
end

function DetectionManager:_removePlayer(player)
	local connections = self._playerConnections[player]
	if connections then
		for _, connection in pairs(connections) do
			if type(connection) == "table" and type(connection.Disconnect) == "function" then
				connection:Disconnect()
			end
		end
		self._playerConnections[player] = nil
	end
	self._playerStates[player] = nil
end

function DetectionManager:_onCharacterAdded(player, character)
	local state = self._playerStates[player]
	if not state then
		return
	end
	state.Character = character
	state.GraceUntil = os.clock() + (self._config.GraceSeconds or 3)

	local root = character:FindFirstChild("HumanoidRootPart")
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	state.Root = root
	state.Humanoid = humanoid

	if root and root:IsA("BasePart") then
		state.LastGoodPosition = root.Position
		state.LastPosition = root.Position
		state.LastTime = os.clock()
	end

	for _, module in ipairs(self._detectionModules) do
		if type(module.OnCharacter) == "function" then
			pcall(function()
				module:OnCharacter(player, character)
			end)
		end
	end
end

function DetectionManager:_onCharacterRemoving(player, character)
	local state = self._playerStates[player]
	if not state then
		return
	end
	state.Character = nil
	state.Root = nil
	state.Humanoid = nil
	state.LastPosition = nil
	state.LastTime = nil
end

function DetectionManager:_defaultExpected()
	return {
		WalkSpeed = self._config.DefaultWalkSpeed,
		JumpPower = self._config.DefaultJumpPower,
		JumpHeight = self._config.DefaultJumpHeight,
		HipHeight = self._config.DefaultHipHeight,
		MaxHealth = self._config.DefaultMaxHealth,
	}
end

function DetectionManager:_startHeartbeat()
	if self._heartbeatConn then
		self._heartbeatConn:Disconnect()
	end
	self._heartbeatConn = RunService.Heartbeat:Connect(function(dt)
		if not self._running or not self._enabled then
			return
		end
		self._accumulator += dt
		local interval = self._config.HeartbeatInterval
		while self._accumulator >= interval do
			self._accumulator -= interval
			self:_tick(interval)
		end
	end)
end

function DetectionManager:_tick(dt)
	local allPlayers = Players:GetPlayers()
	local count = #allPlayers
	if count == 0 then
		return
	end
	local batchSize = math.clamp(math.floor(self._config.BatchSize or 25), 1, count)
	self._batchIndex = ((self._batchIndex - 1) % count) + 1
	local start = self._batchIndex
	local processed = 0
	local now = os.clock()

	for i = 0, batchSize - 1 do
		local player = allPlayers[((start - 1 + i) % count) + 1]
		processed += 1
		local ok, state = pcall(function()
			return self:_buildState(player, now)
		end)
		if not ok or not state then
			continue
		end
		for _, module in ipairs(self._detectionModules) do
			local moduleName = tostring(module.Name)
			local cfg = self._config.Modules[moduleName] or {}
			if cfg.Enabled ~= false then
				local modOk, modErr = pcall(function()
					module:OnHeartbeat(self._ctx, state, dt)
				end)
				if not modOk then
					self._framework.Log:Warn("AntiCheat", `Fehler in Detektionsmodul „{moduleName}“: {tostring(modErr)}`)
				end
			end
		end
	end

	self._batchIndex = ((start - 1 + processed) % count) + 1
end

function DetectionManager:_buildState(player, now)
	local state = self._playerStates[player]
	if not state then
		return nil
	end

	local character = player.Character
	state.Character = character
	if not character then
		state.Root = nil
		state.Humanoid = nil
		return state
	end

	local root = state.Root
	if not (root and root:IsA("BasePart") and root:IsDescendantOf(character)) then
		root = character:FindFirstChild("HumanoidRootPart")
		state.Root = root
	end

	local humanoid = state.Humanoid
	if not (humanoid and humanoid:IsA("Humanoid") and humanoid:IsDescendantOf(character)) then
		humanoid = character:FindFirstChildOfClass("Humanoid")
		state.Humanoid = humanoid
	end

	state.Ping = player:GetNetworkPing()

	-- Bodenkontakt per Raycast nach unten (Plattformen werden fuer Geschwindigkeits-Abzug erkannt)
	local onGround, groundPart, groundY, groundVelocity = self:_getGround(root, character)
	state.OnGround = onGround
	state.GroundPart = groundPart
	state.GroundY = groundY
	state.GroundVelocity = groundVelocity or Vector3.new(0, 0, 0)

	-- Positions-Basis: Letzte Position wird zur letzten guten Position, dann aktuelle als neue letzte.
	if root and root:IsA("BasePart") then
		state.LastGoodPosition = state.LastPosition
		state.LastPosition = root.Position
		state.LastTime = now
	end

	return state
end

function DetectionManager:_getGround(root, character)
	if not (root and root:IsA("BasePart")) then
		return false, nil, nil, nil
	end
	local origin = root.Position + Vector3.new(0, 0.5, 0)
	local params = RaycastParams.new()
	params.FilterDescendantsInstances = { character }
	params.FilterType = Enum.RaycastFilterType.Exclude
	local result = Workspace:Raycast(origin, Vector3.new(0, -5, 0), params)
	if result then
		local part = result.Instance
		if part:IsA("BasePart") then
			if part.CanCollide then
				return true, part, result.Position.Y, part.AssemblyLinearVelocity
			end
			return false, nil, nil, nil
		end
		-- Terrain ist immer kollidierend
		return true, part, result.Position.Y, Vector3.new(0, 0, 0)
	end
	return false, nil, nil, nil
end

-- Oeffentliche API ----------------------------------------------------------

function DetectionManager:IsWhitelisted(userId)
	return self._whitelist[userId] == true
end

function DetectionManager:SetWhitelisted(userId, whitelisted)
	if type(userId) ~= "number" then
		return false, "Ungueltige UserId"
	end
	whitelisted = whitelisted == true
	if whitelisted then
		self._whitelist[userId] = true
	else
		self._whitelist[userId] = nil
	end
	self:_saveWhitelist()
	return true
end

function DetectionManager:SetExpectedHumanoid(player, props)
	if not (typeof(player) == "Instance" and player:IsA("Player")) then
		return false, "Ungueltiger Spieler"
	end
	if type(props) ~= "table" then
		return false, "Ungueltige Eigenschaften"
	end
	local state = self._playerStates[player]
	if not state then
		return false, "Spielerzustand nicht vorhanden"
	end
	state.ExpectedHumanoid = Util.deepMerge(self:_defaultExpected(), props)
	return true
end

function DetectionManager:AllowTool(player, toolName)
	if not (typeof(player) == "Instance" and player:IsA("Player")) then
		return false
	end
	if type(toolName) ~= "string" or #toolName == 0 then
		return false
	end
	self._allowedTools = self._allowedTools or {}
	self._allowedTools[player.UserId] = self._allowedTools[player.UserId] or {}
	self._allowedTools[player.UserId][toolName] = true
	return true
end

function DetectionManager:GetMode()
	return self._mode
end

function DetectionManager:SetMode(mode)
	if mode ~= "Monitor" and mode ~= "Enforce" then
		return false, "Ungueltiger Modus"
	end
	if mode == "Enforce" then
		local premium = self._framework:TryGetService("PremiumService")
		if premium == nil or not premium:Has("AntiCheatEnforce") then
			return false, premium and premium:LockedMessage("AntiCheatEnforce") or "Premium ist nicht verfuegbar."
		end
	end
	self._mode = mode
	-- RiskManager liest den Modus aus der Konfiguration, daher beide Stellen synchron halten.
	if type(self._framework.Config) == "table" and type(self._framework.Config.AntiCheat) == "table" then
		self._framework.Config.AntiCheat.DetectionMode = mode
	end
	return true
end

function DetectionManager:SetEnabled(enabled)
	self._enabled = enabled == true
	if self._enabled and not self._heartbeatConn then
		self:_startHeartbeat()
	end
	if not self._enabled and self._heartbeatConn then
		self._heartbeatConn:Disconnect()
		self._heartbeatConn = nil
	end
end

function DetectionManager:GetStatus()
	local moduleInfo = {}
	for _, module in ipairs(self._detectionModules) do
		local moduleName = tostring(module.Name)
		local cfg = self._config.Modules[moduleName] or {}
		table.insert(moduleInfo, {
			Name = moduleName,
			Category = module.Category,
			Enabled = cfg.Enabled ~= false,
		})
	end
	local whitelistCount = 0
	for _ in pairs(self._whitelist) do
		whitelistCount += 1
	end
	local antiCheatConfig = self._framework.Config and self._framework.Config.AntiCheat or {}
	return {
		Enabled = self._enabled,
		Mode = self._mode,
		AutomaticActions = antiCheatConfig.AutomaticActions == true,
		HeartbeatInterval = self._config.HeartbeatInterval,
		Modules = moduleInfo,
		DetectionsRecent = self._recent:Size(),
		Whitelisted = whitelistCount,
		Running = self._running,
	}
end

function DetectionManager:GetRecent(limit, userId)
	local all = self._recent:ToArray(true)
	if type(userId) == "number" then
		local filtered = {}
		for _, detection in ipairs(all) do
			if detection.UserId == userId then
				table.insert(filtered, detection)
			end
		end
		all = filtered
	end
	if type(limit) == "number" and limit > 0 then
		local out = {}
		for i = 1, math.min(limit, #all) do
			table.insert(out, all[i])
		end
		return out
	end
	return all
end

function DetectionManager:GetById(id)
	return self._byId[tostring(id)]
end

function DetectionManager:Report(userId, category, severity, confidence, metadata)
	if type(userId) ~= "number" then
		return nil
	end
	if self:IsWhitelisted(userId) then
		return nil
	end
	if type(category) ~= "string" or #category == 0 then
		return nil
	end
	if not VALID_SEVERITY[severity] then
		severity = "Low"
	end
	confidence = math.clamp(tonumber(confidence) or 0, 0, 1)

	local player = Players:GetPlayerByUserId(userId)
	local state = player and self._playerStates[player]
	if state then
		local violations = state.Violations[category]
		if not violations then
			violations = { Count = 0, LastTime = 0 }
			state.Violations[category] = violations
		end
		local now = os.clock()
		if violations.LastTime and now - violations.LastTime > (self._config.ViolationTtlSeconds or 60) then
			violations.Count = 0
		end
		violations.Count += 1
		violations.LastTime = now
		confidence = math.min(confidence + (violations.Count - 1) * (self._config.ConfidencePerRepeat or 0.1), self._config.ConfidenceMax or 0.95)
	end

	local riskManager = self._framework:TryGetService("RiskManager")
	local risk = 0
	if riskManager and type(riskManager.ScoreFor) == "function" then
		risk = riskManager:ScoreFor(severity, confidence)
	end

	local detection = {
		Id = HttpService:GenerateGUID(false),
		UserId = userId,
		Category = category,
		Severity = severity,
		Confidence = confidence,
		RiskScore = risk,
		Timestamp = Workspace:GetServerTimeNow(),
		Metadata = {},
	}
	if type(metadata) == "table" then
		for key, value in pairs(metadata) do
			detection.Metadata[key] = value
		end
	end

	self._recent:Push(detection)
	self._byId[detection.Id] = detection
	table.insert(self._idOrder, detection.Id)
	if #self._idOrder > 2000 then
		local oldId = table.remove(self._idOrder, 1)
		self._byId[oldId] = nil
	end

	local logger = self._framework:TryGetService("DetectionLogger")
	if logger then
		logger:Write(detection)
	end

	if riskManager then
		riskManager:Add(userId, risk)
		riskManager:Evaluate(userId, detection, self:IsWhitelisted(userId))
	end

	local premium = self._framework:TryGetService("PremiumService")
	if self._mode == "Enforce" and premium ~= nil and premium:Has("AntiCheatEnforce") then
		local moduleCfg = self._config.Modules[category] or {}
		if moduleCfg.Correct == true and player then
			self:_correct(player, detection)
		end
	end

	return detection
end

function DetectionManager:ReportRemote(playerOrUserId, kind, metadata)
	local userId = nil
	if type(playerOrUserId) == "number" then
		userId = playerOrUserId
	elseif typeof(playerOrUserId) == "Instance" and playerOrUserId:IsA("Player") then
		userId = playerOrUserId.UserId
	end
	if not userId then
		return nil
	end
	local severity, confidence
	if kind == "RemoteAbuse" then
		severity, confidence = "High", 0.7
	elseif kind == "InvalidRemoteArguments" then
		severity, confidence = "Medium", 0.5
	else
		severity, confidence = "Medium", 0.5
	end
	return self:Report(userId, "Remote", severity, confidence, metadata or {})
end

function DetectionManager:_correct(player, detection)
	local state = self._playerStates[player]
	if not state then
		return
	end
	local lastGood = state.LastGoodPosition
	if not lastGood then
		return
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not (root and root:IsA("BasePart")) then
		return
	end
	local movement = self._framework:TryGetService("MovementExceptions")
	if movement and type(movement.Grant) == "function" then
		movement:Grant(player, "Teleport", 2, { Source = "AntiCheatCorrection", Category = detection.Category })
	end
	pcall(function()
		root.CFrame = CFrame.new(lastGood)
	end)
	self._framework.Log:Info("AntiCheat", `Sanfte Korrektur fuer {player.Name} ({player.UserId}) nach {detection.Category}`)
end

function DetectionManager:WatchRemote(remote, schema, rateLimit)
	if not (remote:IsA("RemoteEvent") or remote:IsA("RemoteFunction")) then
		return false, "remote muss ein RemoteEvent oder RemoteFunction sein"
	end
	if self._watchedRemotes[remote] then
		return false, "Remote wird bereits beobachtet"
	end
	local cfg = type(rateLimit) == "table" and rateLimit or {}
	local entry = {
		Remote = remote,
		Schema = type(schema) == "table" and schema or {},
		RateLimiter = RateLimiter.new(cfg.Limit or 30, cfg.Window or 10),
		Connections = {},
	}
	local function handler(player, ...)
		self:_onRemoteUsed(player, remote, entry, { ... })
	end
	if remote:IsA("RemoteEvent") then
		table.insert(entry.Connections, remote.OnServerEvent:Connect(handler))
	else
		remote.OnServerInvoke = handler
	end
	self._watchedRemotes[remote] = entry
	return true
end

function DetectionManager:_onRemoteUsed(player, remote, entry, args)
	if not entry.RateLimiter:Check(player) then
		self:Report(player.UserId, "Remote", "High", 0.7, {
			Remote = remote:GetFullName(),
			Reason = "RateLimit",
		})
		return
	end
	local schema = entry.Schema
	if type(schema) == "table" then
		local maxArgs = schema.MaxArgs
		if type(maxArgs) == "number" and #args > maxArgs then
			self:Report(player.UserId, "Remote", "Medium", 0.6, {
				Remote = remote:GetFullName(),
				Reason = "TooManyArguments",
				Given = #args,
				Max = maxArgs,
			})
			return
		end
		for i, arg in ipairs(args) do
			local field = schema[tostring(i)] or schema[i]
			if type(field) == "table" then
				local ok, err = Util.validate(arg, field)
				if not ok then
					self:Report(player.UserId, "Remote", "Medium", 0.6, {
						Remote = remote:GetFullName(),
						Reason = "InvalidArgument",
						Arg = i,
						Error = err,
					})
					return
				end
			end
		end
	end
end

-- Request-Aktionen (ueber RemoteService:OnRequest registriert) -------------

function DetectionManager:_handleGetDetections(player, args)
	args = args or {}
	local ok, err = Util.validate(args, {
		type = "table",
		maxEntries = 5,
		fields = {
			userId = { type = "number" },
			category = { type = "string", max = 100 },
			limit = { type = "number", integer = true, min = 1, max = 1000 },
		},
	})
	if not ok then
		return { ok = false, error = err or "Ungueltige Argumente" }
	end
	local results = self:GetRecent(args.limit, args.userId)
	return { ok = true, data = results }
end

function DetectionManager:_handleGetRiskScores(player, args)
	local riskManager = self._framework:TryGetService("RiskManager")
	local scores = riskManager and riskManager:GetAll() or {}
	return { ok = true, data = scores }
end

function DetectionManager:_handleGetWhitelist(player, args)
	local list = {}
	for id in pairs(self._whitelist) do
		table.insert(list, id)
	end
	table.sort(list)
	return { ok = true, data = list }
end

function DetectionManager:_handleSetWhitelist(player, args)
	args = args or {}
	local ok, err = Util.validate(args, {
		type = "table",
		maxEntries = 5,
		fields = {
			userId = { type = "number" },
			whitelisted = { type = "boolean" },
		},
	})
	if not ok then
		return { ok = false, error = err or "Ungueltige Argumente" }
	end
	local setOk = self:SetWhitelisted(args.userId, args.whitelisted)
	if not setOk then
		return { ok = false, error = "Whitelist konnte nicht gesetzt werden" }
	end
	return { ok = true, data = { userId = args.userId, whitelisted = args.whitelisted == true } }
end

function DetectionManager:_handleClientReport(player, kind, data)
	if not (typeof(player) == "Instance" and player:IsA("Player")) then
		return
	end
	if type(kind) ~= "string" or #kind == 0 then
		return
	end
	local confidence = 0.3
	if type(data) == "table" and type(data.Confidence) == "number" then
		confidence = math.clamp(data.Confidence, 0, 0.3)
	end
	if confidence <= 0 then
		return
	end
	local metadata = { Kind = kind, Source = "ClientReport" }
	if type(data) == "table" then
		local copy = {}
		for key, value in pairs(data) do
			if key ~= "Confidence" then
				copy[key] = value
			end
		end
		metadata.Data = copy
	end
	self:Report(player.UserId, "ClientReport", "Low", confidence, metadata)
end

function DetectionManager:Destroy()
	if self._heartbeatConn then
		self._heartbeatConn:Disconnect()
		self._heartbeatConn = nil
	end
	for _, connection in ipairs(self._lifecycleConns) do
		connection:Disconnect()
	end
	self._lifecycleConns = {}
	for _, connections in pairs(self._playerConnections) do
		for _, connection in pairs(connections) do
			if type(connection) == "table" and type(connection.Disconnect) == "function" then
				connection:Disconnect()
			end
		end
	end
	table.clear(self._playerStates)
	table.clear(self._playerConnections)
	table.clear(self._watchedRemotes)
	table.clear(self._whitelist)
	table.clear(self._byId)
	table.clear(self._idOrder)
	self._running = false
end

return DetectionManager
