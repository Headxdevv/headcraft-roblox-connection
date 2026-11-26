--!nonstrict
local ServerStorage = game:GetService("ServerStorage")
local staging = ServerStorage:FindFirstChild("_HeadcraftPackageStaging")
assert(staging, "Paket-Staging fehlt – zuerst 01.luau ausführen")
local function add(path, className, source)
	local segments = string.split(path, "/")
	local cur = staging
	for i = 1, #segments - 1 do
		local nxt = cur:FindFirstChild(segments[i])
		if not nxt then
			nxt = Instance.new("Folder"); nxt.Name = segments[i]; nxt.Parent = cur
		end
		cur = nxt
	end
	local name = segments[#segments]
	local existing = cur:FindFirstChild(name)
	if existing and existing.ClassName ~= className then
		local inst = Instance.new(className); inst.Name = name
		for _, c in ipairs(existing:GetChildren()) do c.Parent = inst end
		existing:Destroy(); inst.Parent = cur; existing = inst
	end
	local inst = existing or Instance.new(className)
	inst.Name = name
	inst.Source = source
	inst.Parent = cur
end
add("ReplicatedStorage/Headcraft/Shared/Utilities/Log", "ModuleScript", [=[
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Signal = require(ReplicatedStorage.Headcraft.Shared.Utilities.Signal)
local Ring = require(ReplicatedStorage.Headcraft.Shared.Utilities.Ring)
local Log = {}; Log.__index = Log
function Log.new(maxEntries: number)
	return setmetatable({ _max = maxEntries, _all = Ring.new(maxEntries), _categories = {} :: {[string]: any}, Written = Signal.new() }, Log)
end
function Log:Write(category: string, level: string, tag: string, message: string, data: any?)
	category = ({Admin=true,Security=true,System=true} :: {[string]: boolean})[category] and category or "System"
	local entry = { timestamp = os.time(), category = category, level = level, tag = tag, message = message, data = data }
	self._all:Push(entry); if not self._categories[category] then self._categories[category] = Ring.new(self._max) end; self._categories[category]:Push(entry); self.Written:Fire(entry)
end
function Log:Info(tag: string, message: string, data: any?) self:Write("System", "Info", tag, message, data) end
function Log:Warn(tag: string, message: string, data: any?) self:Write("System", "Warn", tag, message, data) end
function Log:Error(tag: string, message: string, data: any?) self:Write("System", "Error", tag, message, data) end
function Log:Debug(tag: string, message: string, data: any?) self:Write("System", "Debug", tag, message, data) end
function Log:Get(category: string?, limit: number?) local source = category and self._categories[category] or self._all; if not source then return {} end; local values = source:ToArray(true); while limit and #values > limit do table.remove(values) end; return values end
function Log:Clear(category: string?) if category then self._categories[category] = Ring.new(self._max) else self._all:Clear(); table.clear(self._categories) end end
return Log
]=])
add("ReplicatedStorage/Headcraft/Shared/Utilities/Maid", "ModuleScript", [=[
--!strict
local Maid = {}; Maid.__index = Maid
function Maid.new() return setmetatable({ _tasks = {} :: {any} }, Maid) end
function Maid:Give(task: any)
	table.insert(self._tasks, task); return task
end
function Maid:Clean()
	for _, item in ipairs(self._tasks) do
		if typeof(item) == "RBXScriptConnection" then item:Disconnect()
		elseif typeof(item) == "Instance" then item:Destroy()
		elseif type(item) == "function" then item()
		elseif type(item) == "table" and type(item.Destroy) == "function" then item:Destroy()
		elseif type(item) == "table" and type(item.Disconnect) == "function" then item:Disconnect() end
	end
	table.clear(self._tasks)
end
return Maid
]=])
add("ReplicatedStorage/Headcraft/Shared/Utilities/RateLimiter", "ModuleScript", [=[
--!strict
local RateLimiter = {}; RateLimiter.__index = RateLimiter
function RateLimiter.new(limit: number, windowSeconds: number)
	assert(limit > 0 and windowSeconds > 0, "Ungültiges Rate-Limit")
	return setmetatable({ _limit = limit, _window = windowSeconds, _entries = {} :: {[any]: {number}} }, RateLimiter)
end
function RateLimiter:Check(key: any): boolean
	local now = os.clock(); local entries = self._entries[key] or {}; self._entries[key] = entries
	local first = 1; while entries[first] and now - entries[first] >= self._window do first += 1 end
	if first > 1 then for i = 1, first - 1 do table.remove(entries, 1) end end
	if #entries >= self._limit then return false end
	table.insert(entries, now)
	if math.random() < 0.02 then for candidate, values in pairs(self._entries) do if #values == 0 or now - values[#values] > self._window then self._entries[candidate] = nil end end end
	return true
end
function RateLimiter:Reset(key: any) self._entries[key] = nil end
return RateLimiter
]=])
add("ReplicatedStorage/Headcraft/Shared/Utilities/Ring", "ModuleScript", [=[
--!strict
local Ring = {}; Ring.__index = Ring
function Ring.new(capacity: number) assert(capacity > 0, "Kapazität muss positiv sein"); return setmetatable({ _capacity = capacity, _values = {} :: {any}, _next = 1, _count = 0 }, Ring) end
function Ring:Push(value: any) self._values[self._next] = value; self._next = self._next % self._capacity + 1; self._count = math.min(self._count + 1, self._capacity) end
function Ring:ToArray(newestFirst: boolean?)
	local out = {}; for i = 1, self._count do local index = (self._next - 1 - i) % self._capacity + 1; table.insert(out, self._values[index]) end
	if newestFirst == false then local n = #out; for i = 1, math.floor(n / 2) do out[i], out[n - i + 1] = out[n - i + 1], out[i] end end
	return out
end
function Ring:Clear() table.clear(self._values); self._next = 1; self._count = 0 end
function Ring:Size() return self._count end
return Ring
]=])
add("ReplicatedStorage/Headcraft/Shared/Utilities/Signal", "ModuleScript", [=[
--!strict
local Signal = {}; Signal.__index = Signal
function Signal.new()
	return setmetatable({ _listeners = {} :: {[any]: (...any) -> ()}, _destroyed = false }, Signal)
end
function Signal:Connect(fn: (...any) -> ())
	assert(type(fn) == "function", "Signal:Connect erwartet eine Funktion")
	local token = {}; self._listeners[token] = fn
	local connection = {}; function connection:Disconnect() self._signal._listeners[self._token] = nil end
	connection._signal = self; connection._token = token
	return connection
end
function Signal:Once(fn: (...any) -> ())
	local connection: any; connection = self:Connect(function(...) connection:Disconnect(); fn(...) end); return connection
end
function Signal:Fire(...: any)
	for _, fn in pairs(self._listeners) do task.spawn(fn, ...) end
end
function Signal:Wait()
	local thread = coroutine.running()
	self:Once(function(...) task.spawn(thread, ...) end)
	return coroutine.yield()
end
function Signal:DisconnectAll() table.clear(self._listeners); self._destroyed = true end
return Signal
]=])
add("ReplicatedStorage/Headcraft/Shared/Utilities/Util", "ModuleScript", [=[
--!strict
local Util = {}
function Util.deepCopy(value: any): any
	if type(value) ~= "table" then return value end
	local copy = {}; for k, v in pairs(value) do copy[Util.deepCopy(k)] = Util.deepCopy(v) end; return copy
end
function Util.deepMerge(base: table, override: table): table
	local result = Util.deepCopy(base); for key, value in pairs(override) do if type(value) == "table" and type(result[key]) == "table" then result[key] = Util.deepMerge(result[key], value) else result[key] = Util.deepCopy(value) end end; return result
end
function Util.truncate(value: string, n: number) if #value <= n then return value end; return string.sub(value, 1, math.max(0, n - 1)) .. "…" end
function Util.formatDuration(seconds: number): string
	seconds = math.max(0, math.floor(seconds)); local units = {{"w",604800},{"d",86400},{"h",3600},{"m",60},{"s",1}}; local chunks = {}
	for _, unit in ipairs(units) do local amount = math.floor(seconds / unit[2]); if amount > 0 then table.insert(chunks, tostring(amount)..unit[1]); seconds %= unit[2]; if #chunks == 2 then break end end end
	return #chunks > 0 and table.concat(chunks, " ") or "0s"
end
-- Liefert (Sekunden, gültig). "perm"/"permanent" → (nil, true); ungültige Eingabe → (nil, false).
-- Unterstützt Kombinationen wie "1d12h" und reine Sekundenangaben ("90").
function Util.parseDuration(text: string): (number?, boolean)
	if type(text) ~= "string" then return nil, false end
	text = string.lower(text)
	if text == "perm" or text == "permanent" then return nil, true end
	if string.match(text, "^%d+$") then return tonumber(text), true end
	local units = { s = 1, m = 60, h = 3600, d = 86400, w = 604800 } :: {[string]: number}
	local total, consumed = 0, 0
	for amount, unit in string.gmatch(text, "(%d+)([smhdw])") do
		total += (tonumber(amount) :: number) * units[unit]
		consumed += #amount + 1
	end
	if consumed ~= #text or total <= 0 then return nil, false end
	return total, true
end
function Util.validate(value: any, schema: any): (boolean, string?)
	if type(schema) ~= "table" or type(schema.type) ~= "string" then return false, "Ungültiges Schema" end
	if schema.type == "string" then if type(value) ~= "string" then return false, "String erwartet" end; if schema.max and #value > schema.max then return false, "String ist zu lang" end
	elseif schema.type == "number" then if type(value) ~= "number" then return false, "Zahl erwartet" end; if schema.integer and value % 1 ~= 0 then return false, "Ganze Zahl erwartet" end; if schema.min and value < schema.min then return false, "Zahl ist zu klein" end; if schema.max and value > schema.max then return false, "Zahl ist zu groß" end
	elseif schema.type == "boolean" then if type(value) ~= "boolean" then return false, "Boolean erwartet" end
	elseif schema.type == "table" then if type(value) ~= "table" then return false, "Tabelle erwartet" end; local count = 0; for _ in pairs(value) do count += 1 end; if schema.maxEntries and count > schema.maxEntries then return false, "Tabelle ist zu groß" end; for name, field in pairs(schema.fields or {}) do local ok, err = Util.validate(value[name], field); if not ok and value[name] ~= nil then return false, name .. ": " .. (err or "ungültig") end end
	else return false, "Nicht unterstützter Typ" end
	return true
end
return Util
]=])
add("ServerScriptService/Headcraft/AntiCheat/DetectionLogger", "ModuleScript", [=[
--!nonstrict
local DetectionLogger = {
	Name = "DetectionLogger",
	Dependencies = {},
}

function DetectionLogger:Init(framework)
	self._framework = framework
	self._entries = {}
	self._head = 1
	self._size = 0
	self._capacity = 1000
	self._throttle = {}
end

function DetectionLogger:_push(detection)
	self._entries[self._head] = detection
	self._head = self._head % self._capacity + 1
	self._size = math.min(self._size + 1, self._capacity)
end

function DetectionLogger:Write(detection)
	self:_push(detection)
	self._framework.Log:Write("Security", "Warn", "AntiCheat", `{detection.Category} bei {detection.UserId}`, detection)
	local key = `{detection.UserId}:{detection.Category}`
	local now = os.clock()
	local prior = self._throttle[key]
	if prior and now - prior.time < 2 then
		prior.count += 1
		return
	end
	local suppressed = prior and prior.count or 0
	self._throttle[key] = { time = now, count = 0 }
	if suppressed > 0 then detection.Metadata.SuppressedCount = suppressed end
	local eventService = self._framework:TryGetService("EventService")
	if eventService then eventService:Fire("Detection", { detection = detection }) end
	local remote = self._framework:TryGetService("RemoteService")
	if remote then remote:PushToPermission("AntiCheat.ViewDetections", "Detection", detection) end
	local sync = self._framework:TryGetService("SyncManager")
	if sync and sync.QueueDetection then sync:QueueDetection(detection) end
end

function DetectionLogger:Destroy()
	table.clear(self._entries)
	table.clear(self._throttle)
end

return DetectionLogger
]=])
add("ServerScriptService/Headcraft/AntiCheat/DetectionManager", "ModuleScript", [=[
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
	self._mode = mode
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

	if self._mode == "Enforce" then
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
]=])
add("ServerScriptService/Headcraft/AntiCheat/Detections/Character", "ModuleScript", [=[
--!strict
-- Headcraft AntiCheat — Detektion: Character
-- Vergleicht den serverseitig beobachteten Character mit einer Baseline beim
-- Spawn: fehlende/umbenannte Pflichtteile, gelöschtes Rootteil, ungewöhnliche
-- Größe bzw. Scale und veränderte Motor6D-Verbindungen.
local Players = game:GetService("Players")

local Character = {
	Name = "Character",
	Category = "Character",
}

local DEFAULTS = {
	CheckInterval = 1,
	MaxSizeFactor = 1.4,
	MaxScaleFactor = 1.5,
	JointTolerance = 0.15,
	MaxJoints = 40,
}

local function cframeDiff(current, baseline)
	local relative = current * baseline:Inverse()
	local translation = relative.Position.Magnitude
	local rx, ry, rz = relative:ToEulerAnglesXYZ()
	return translation + math.abs(rx) + math.abs(ry) + math.abs(rz)
end

function Character:Init(ctx)
	self._ctx = ctx
	self._config = ctx.Config.Modules.Character or {}
	self._severity = self._config.Severity or (ctx.Config.Severity and ctx.Config.Severity.Character) or "High"
	self._profiles = {}
	self._removeConnection = Players.PlayerRemoving:Connect(function(player)
		self._profiles[player] = nil
	end)
end

function Character:_snapshot(character)
	local root = character:FindFirstChild("HumanoidRootPart")
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local rootSize = nil
	if root and root:IsA("BasePart") then
		rootSize = root.Size
	end
	local scale = nil
	local scaleOk, observedScale = pcall(function()
		return character:GetScale()
	end)
	if scaleOk and type(observedScale) == "number" then
		scale = observedScale
	end

	local maxJoints = math.clamp(math.floor(tonumber(self._config.MaxJoints) or DEFAULTS.MaxJoints), 1, 200)
	local joints = {}
	local found = 0
	for _, object in ipairs(character:GetDescendants()) do
		if object:IsA("Motor6D") then
			found += 1
			if found <= maxJoints then
				joints[object] = {
					C0 = object.C0,
					C1 = object.C1,
					Part0 = object.Part0,
					Part1 = object.Part1,
				}
			end
		end
	end

	return {
		Character = character,
		HasRoot = root ~= nil,
		HasHumanoid = humanoid ~= nil,
		HasHead = character:FindFirstChild("Head") ~= nil,
		RootSize = rootSize,
		Scale = scale,
		Joints = joints,
	}
end

function Character:OnCharacter(player, character)
	if typeof(player) ~= "Instance" or not player:IsA("Player") or typeof(character) ~= "Instance" then
		return
	end
	self._profiles[player] = self:_snapshot(character)
end

function Character:OnHeartbeat(ctx, state, _dt)
	local cfg = self._config
	if cfg.Enabled == false then
		return
	end

	local player = state.Player
	local character = state.Character
	if not character then
		return
	end
	if type(state.GraceUntil) == "number" and os.clock() < state.GraceUntil then
		return
	end

	local profile = self._profiles[player]
	if not profile or profile.Character ~= character then
		profile = self:_snapshot(character)
		self._profiles[player] = profile
	end

	local now = os.clock()
	local interval = math.max(tonumber(cfg.CheckInterval) or DEFAULTS.CheckInterval, 0.25)
	if now - (profile.LastCheck or 0) < interval then
		return
	end
	profile.LastCheck = now
	if now - (profile.LastReport or 0) < interval then
		return
	end

	local function report(reason, confidence, extra)
		profile.LastReport = now
		local info = { Reason = reason }
		if type(extra) == "table" then
			for key, value in pairs(extra) do
				info[key] = value
			end
		end
		ctx.Report(player.UserId, "Character", self._severity, confidence, info)
	end

	local root = character:FindFirstChild("HumanoidRootPart")
	local humanoid = character:FindFirstChildOfClass("Humanoid")

	if profile.HasRoot and not root then
		report("RootMissing", 0.75, { Expected = "HumanoidRootPart" })
		return
	end
	if profile.HasHumanoid and not humanoid then
		report("HumanoidMissing", 0.7)
		return
	end
	if profile.HasHead and not character:FindFirstChild("Head") then
		report("PartMissing", 0.65, { Expected = "Head" })
		return
	end

	if profile.RootSize and root and root:IsA("BasePart") then
		local size = root.Size
		local base = profile.RootSize
		local factor = math.max(
			math.abs(size.X - base.X) / math.max(base.X, 0.01),
			math.abs(size.Y - base.Y) / math.max(base.Y, 0.01),
			math.abs(size.Z - base.Z) / math.max(base.Z, 0.01)
		)
		if factor > (tonumber(cfg.MaxSizeFactor) or DEFAULTS.MaxSizeFactor) then
			report("RootScale", 0.6, { Factor = factor, Expected = tostring(base) })
			return
		end
	end

	if profile.Scale then
		local scaleOk, scale = pcall(function()
			return character:GetScale()
		end)
		if scaleOk and type(scale) == "number" then
			local factor = math.abs(scale - profile.Scale) / math.max(math.abs(profile.Scale), 0.01)
			if factor > (tonumber(cfg.MaxScaleFactor) or DEFAULTS.MaxScaleFactor) then
				report("CharacterScale", 0.6, { Factor = factor, Expected = profile.Scale, Observed = scale })
				return
			end
		end
	end

	local tolerance = math.max(tonumber(cfg.JointTolerance) or DEFAULTS.JointTolerance, 0.01)
	for joint, baseline in pairs(profile.Joints) do
		if joint.Parent == nil or not joint:IsDescendantOf(character) then
			report("JointRemoved", 0.55, { Joint = joint.Name })
			return
		end
		if joint.Part0 ~= baseline.Part0 or joint.Part1 ~= baseline.Part1 then
			report("JointReattached", 0.5, { Joint = joint.Name })
			return
		end
		if cframeDiff(joint.C0, baseline.C0) > tolerance or cframeDiff(joint.C1, baseline.C1) > tolerance then
			report("JointModified", 0.5, { Joint = joint.Name })
			return
		end
	end

	local maxJoints = math.clamp(math.floor(tonumber(cfg.MaxJoints) or DEFAULTS.MaxJoints), 1, 200)
	local inspected = 0
	for _, object in ipairs(character:GetDescendants()) do
		if object:IsA("Motor6D") then
			inspected += 1
			if inspected > maxJoints then
				break
			end
			if profile.Joints[object] == nil then
				report("JointAdded", 0.35, { Joint = object.Name })
				return
			end
		end
	end
end

function Character:Destroy()
	if self._removeConnection then
		self._removeConnection:Disconnect()
		self._removeConnection = nil
	end
	table.clear(self._profiles)
end

return Character
]=])
add("ServerScriptService/Headcraft/AntiCheat/Detections/Fly", "ModuleScript", [=[
--!strict
-- Headcraft AntiCheat — Detektion: Fly
-- Erkannt wird Zeit in der Luft ohne Bodenkontakt (Raycast nach unten), Y-Geschwindigkeit
-- und Humanoid-Status. Schwimmen, Klettern, Sitzen sowie Ragdoll/Physik sind ausgenommen.

local Workspace = workspace

local Fly = {
	Name = "Fly",
	Category = "Fly",
}

local EXEMPT_STATES = {
	[Enum.HumanoidStateType.Swimming] = true,
	[Enum.HumanoidStateType.Climbing] = true,
	[Enum.HumanoidStateType.Seated] = true,
	[Enum.HumanoidStateType.FallingDown] = true,
	[Enum.HumanoidStateType.Physics] = true,
	[Enum.HumanoidStateType.Ragdoll] = true,
	[Enum.HumanoidStateType.Dead] = true,
}

function Fly:Init(ctx)
	self._ctx = ctx
	self._config = ctx.Config.Modules.Fly or {}
	local configSeverity = ctx.Config.Severity and ctx.Config.Severity.Fly
	self._severity = self._config.Severity or configSeverity or "High"
end

function Fly:OnCharacter(player, character)
end

function Fly:OnHeartbeat(ctx, state, dt)
	local cfg = self._config
	if cfg.Enabled == false then
		return
	end
	local player = state.Player
	local movement = ctx.MovementExceptions
	if movement and type(movement.IsExempt) == "function" and movement:IsExempt(player) then
		return
	end
	local character = state.Character
	local root = state.Root
	local humanoid = state.Humanoid
	if not character or not root or not humanoid then
		return
	end
	if type(state.GraceUntil) == "number" and os.clock() < state.GraceUntil then
		return
	end
	if humanoid.SeatPart then
		return
	end
	local hState = humanoid:GetState()
	if EXEMPT_STATES[hState] then
		return
	end

	local origin = root.Position + Vector3.new(0, 0.5, 0)
	local params = RaycastParams.new()
	params.FilterDescendantsInstances = { character }
	params.FilterType = Enum.RaycastFilterType.Exclude
	local result = Workspace:Raycast(origin, Vector3.new(0, -(cfg.RaycastDistance or 7), 0), params)
	local onGround = result ~= nil

	if onGround then
		state._FlyAirTime = 0
		return
	end

	state._FlyAirTime = (state._FlyAirTime or 0) + dt
	local airTimeLimit = cfg.AirTime or 1.2
	if state._FlyAirTime < airTimeLimit then
		return
	end

	local vy = root.AssemblyLinearVelocity.Y
	local minFallVelocity = cfg.MinFallVelocity or -8
	if vy <= minFallVelocity then
		-- Schneller Fall (z. B. nach Sprung von einem hohen Objekt) ist kein Flug.
		state._FlyAirTime = airTimeLimit * 0.5
		return
	end

	state._FlyAirTime = 0
	local bonus = vy > 0 and 0.2 or 0
	local confidence = math.clamp(0.5 + bonus, 0, 0.9)
	ctx.Report(player.UserId, "Fly", self._severity, confidence, {
		AirTime = state._FlyAirTime + dt,
		VelocityY = vy,
		PositionY = root.Position.Y,
		State = tostring(hState),
	})
end

return Fly
]=])
add("ServerScriptService/Headcraft/AntiCheat/Detections/Humanoid", "ModuleScript", [=[
--!strict
-- Headcraft AntiCheat — Detektion: Humanoid
-- WalkSpeed/JumpPower/HipHeight/PlatformStand/MaxHealth/Health-Regeneration.
-- Client-Property-Änderungen replizieren nicht (per Vertrag), daher wird die
-- physikalisch beobachtete Bewegung gewertet.

local Workspace = workspace

local Humanoid = {
	Name = "Humanoid",
	Category = "Humanoid",
}

local EXEMPT_STATES = {
	[Enum.HumanoidStateType.FallingDown] = true,
	[Enum.HumanoidStateType.Physics] = true,
	[Enum.HumanoidStateType.Ragdoll] = true,
	[Enum.HumanoidStateType.Dead] = true,
}

function Humanoid:Init(ctx)
	self._ctx = ctx
	self._config = ctx.Config.Modules.Humanoid or {}
	local configSeverity = ctx.Config.Severity and ctx.Config.Severity.Humanoid
	self._severity = self._config.Severity or configSeverity or "Medium"
end

function Humanoid:OnCharacter(player, character)
end

function Humanoid:OnHeartbeat(ctx, state, dt)
	local cfg = self._config
	if cfg.Enabled == false then
		return
	end
	local player = state.Player
	local movement = ctx.MovementExceptions
	if movement and type(movement.IsExempt) == "function" and movement:IsExempt(player) then
		return
	end
	local character = state.Character
	local root = state.Root
	local humanoid = state.Humanoid
	if not character or not root or not humanoid then
		return
	end
	if type(state.GraceUntil) == "number" and os.clock() < state.GraceUntil then
		return
	end
	if humanoid.SeatPart then
		return
	end

	local expected = state.ExpectedHumanoid or {}
	local now = os.clock()

	-- MaxHealth weicht vom erwarteten Wert ab.
	local maxHealth = humanoid.MaxHealth
	if type(maxHealth) == "number" and type(expected.MaxHealth) == "number" and maxHealth ~= expected.MaxHealth then
		ctx.Report(player.UserId, "Humanoid", self._severity, 0.4, {
			Reason = "MaxHealth",
			MaxHealth = maxHealth,
			Expected = expected.MaxHealth,
		})
	end

	-- PlatformStand ohne Sitz, Fahrzeug oder Ragdoll/Physik-Zustand.
	if humanoid.PlatformStand == true then
		local hState = humanoid:GetState()
		if not EXEMPT_STATES[hState] then
			ctx.Report(player.UserId, "Humanoid", self._severity, 0.4, {
				Reason = "PlatformStand",
				State = tostring(hState),
			})
		end
	end

	-- Health-Regeneration: physikalisch nicht plausible Heilung pro Sekunde.
	local health = humanoid.Health
	local lastHealth = state._HumanoidLastHealth
	local lastTime = state._HumanoidLastTime
	if lastHealth and lastTime and now - lastTime >= 1 then
		local regen = health - lastHealth
		if regen > (cfg.HealthRegenPerSecond or 6) then
			ctx.Report(player.UserId, "Humanoid", self._severity, 0.4, {
				Reason = "HealthRegen",
				RegenPerSecond = regen,
			})
		end
	end
	state._HumanoidLastHealth = health
	state._HumanoidLastTime = now

	-- WalkSpeed-Beobachtung (nur extreme Abweichung; das Speed-Modul deckt den Normalfall ab).
	local expectedWS = type(expected.WalkSpeed) == "number" and expected.WalkSpeed or 16
	if state.OnGround and state.GroundPart and state.GroundPart:IsA("BasePart") then
		local vel = root.AssemblyLinearVelocity - state.GroundPart.AssemblyLinearVelocity
		local horizontal = Vector3.new(vel.X, 0, vel.Z).Magnitude
		local limit = expectedWS * (1 + (cfg.SpeedTolerance or 1.0)) + 8
		if horizontal > limit and horizontal > 45 then
			ctx.Report(player.UserId, "Humanoid", self._severity, 0.5, {
				Reason = "WalkSpeed",
				ObservedSpeed = horizontal,
				Expected = expectedWS,
			})
		end
	end

	-- HipHeight im Stand: Entfernung Wurzelteil bis Boden gegen erwarteten Wert.
	if state.OnGround and state.GroundY then
		local observed = root.Position.Y - state.GroundY
		-- Erwarteter Abstand Wurzelteil-Mitte → Boden: R15 = HipHeight + halbe Root-Höhe, R6 = Beinlänge (2) + halbe Root-Höhe.
		local hum = state.Humanoid
		local hipHeight = type(expected.HipHeight) == "number" and expected.HipHeight or (hum and hum.HipHeight or 2)
		local legLength = (hum and hum.RigType == Enum.HumanoidRigType.R6) and 2 or hipHeight
		local expectedHH = legLength + root.Size.Y / 2
		local diff = math.abs(observed - expectedHH)
		if diff > (cfg.HipHeightTolerance or 2.2) then
			ctx.Report(player.UserId, "Humanoid", self._severity, 0.3, {
				Reason = "HipHeight",
				Observed = observed,
				Expected = expectedHH,
			})
		end
	end
end

return Humanoid
]=])
add("ServerScriptService/Headcraft/AntiCheat/Detections/Instance", "ModuleScript", [=[
--!strict
-- Headcraft AntiCheat — Detektion: Instance
-- Findet serverseitig sichtbare, vom Client erzeugte Bewegungsinstanzen im
-- Character sowie ungesicherte, netzwerkbesessene Teile in Spielernähe.
-- Vom Server erzeugte Instanzen tragen das Attribut/Tag HeadcraftServerInstance.
local Workspace = workspace

local InstanceDetection = {
	Name = "Instance",
	Category = "Instance",
}

local MOVER_CLASSES = {
	BodyVelocity = true,
	BodyGyro = true,
	BodyPosition = true,
	BodyForce = true,
	BodyAngularVelocity = true,
	BodyThrust = true,
	RocketPropulsion = true,
	LinearVelocity = true,
	AngularVelocity = true,
	VectorForce = true,
	AlignPosition = true,
	AlignOrientation = true,
	Torque = true,
}

local DEFAULTS = {
	CheckInterval = 1,
	MinAgeSeconds = 0.75,
	MaxDescendants = 100,
	MaxParts = 10,
	Radius = 25,
	MinSpeed = 60,
	ReportInterval = 3,
	MaxTrackedParts = 200,
	PruneInterval = 5,
}

local function isAuthorized(instance)
	if instance:HasTag("HeadcraftServerInstance") or instance:HasTag("HeadcraftServerOwned") or instance:HasTag("HeadcraftNetworkOwnerAllowed") then
		return true
	end
	if instance:GetAttribute("HeadcraftServerInstance") == true or instance:GetAttribute("HeadcraftServerOwned") == true then
		return true
	end
	return false
end

function InstanceDetection:Init(ctx)
	self._ctx = ctx
	self._config = ctx.Config.Modules.Instance or {}
	self._severity = self._config.Severity or (ctx.Config.Severity and ctx.Config.Severity.Instance) or "High"
	self._trackedParts = {}
	self._trackedCount = 0
	self._lastPrune = 0
end

-- Öffentliche API: vom Server erzeugte Instanzen vor dem Flagging schützen.
function InstanceDetection:Authorize(instance)
	if typeof(instance) ~= "Instance" then
		return false
	end
	local ok = pcall(function()
		instance:SetAttribute("HeadcraftServerInstance", true)
	end)
	return ok
end

function InstanceDetection:OnCharacter(_player, _character)
	-- Der Pro-Character-Cache wird im Heartbeat bei Wechsel erneuert.
end

function InstanceDetection:_prune(now)
	if now - self._lastPrune < (tonumber(self._config.PruneInterval) or DEFAULTS.PruneInterval) then
		return
	end
	self._lastPrune = now
	for part, record in pairs(self._trackedParts) do
		if part.Parent == nil or now - record.Last > 10 then
			self._trackedParts[part] = nil
			self._trackedCount = math.max(0, self._trackedCount - 1)
		end
	end
end

function InstanceDetection:_scanWorkspace(ctx, state, player, root, character, cfg, now)
	local radius = math.clamp(tonumber(cfg.Radius) or DEFAULTS.Radius, 4, 100)
	local maxParts = math.clamp(math.floor(tonumber(cfg.MaxParts) or DEFAULTS.MaxParts), 1, 32)
	local minSpeed = math.max(tonumber(cfg.MinSpeed) or DEFAULTS.MinSpeed, 1)
	local minAge = math.max(tonumber(cfg.MinAgeSeconds) or DEFAULTS.MinAgeSeconds, 0.1)

	local params = RaycastParams.new()
	params.FilterDescendantsInstances = { character }
	params.FilterType = Enum.RaycastFilterType.Exclude

	local ok, parts = pcall(function()
		return Workspace:GetPartBoundsInRadius(root.Position, radius, params)
	end)
	if not ok or type(parts) ~= "table" then
		return
	end

	local inspected = 0
	for _, part in ipairs(parts) do
		if inspected >= maxParts then
			break
		end
		if part:IsA("BasePart") and not part.Anchored and not part:IsDescendantOf(character) then
			inspected += 1
			if not isAuthorized(part) then
				local ownerOk, owner = pcall(function()
					return part:GetNetworkOwner()
				end)
				if ownerOk and owner == player then
					local record = self._trackedParts[part]
					if not record then
						if self._trackedCount < (tonumber(cfg.MaxTrackedParts) or DEFAULTS.MaxTrackedParts) then
							record = { Since = now, Last = now }
							self._trackedParts[part] = record
							self._trackedCount += 1
						end
					else
						record.Last = now
						local speedOk, speed = pcall(function()
							return part.AssemblyLinearVelocity.Magnitude
						end)
						if speedOk and type(speed) == "number" and speed > minSpeed and now - record.Since >= minAge
							and now - (state._InstanceReport or 0) >= (tonumber(cfg.ReportInterval) or DEFAULTS.ReportInterval) then
							state._InstanceReport = now
							ctx.Report(player.UserId, "Instance", self._severity, 0.6, {
								Reason = "ClientPart",
								Part = part:GetFullName(),
								Class = part.ClassName,
								Speed = speed,
							})
							return
						end
					end
				end
			end
		end
	end
end

function InstanceDetection:OnHeartbeat(ctx, state, _dt)
	local cfg = self._config
	if cfg.Enabled == false then
		return
	end

	local player = state.Player
	local character = state.Character
	local root = state.Root
	if not character or not root or not root:IsA("BasePart") then
		return
	end
	if type(state.GraceUntil) == "number" and os.clock() < state.GraceUntil then
		return
	end

	local now = os.clock()
	self:_prune(now)
	local interval = math.max(tonumber(cfg.CheckInterval) or DEFAULTS.CheckInterval, 0.25)
	if now - (state._InstanceLastCheck or 0) < interval then
		return
	end
	state._InstanceLastCheck = now

	if state._InstanceCharacter ~= character then
		state._InstanceCharacter = character
		state._InstanceSeen = {}
	end
	local seen = state._InstanceSeen or {}
	state._InstanceSeen = seen

	local maxDescendants = math.clamp(math.floor(tonumber(cfg.MaxDescendants) or DEFAULTS.MaxDescendants), 1, 400)
	local minAge = math.max(tonumber(cfg.MinAgeSeconds) or DEFAULTS.MinAgeSeconds, 0.1)
	local inspected = 0
	-- Client-erzeugte Instanzen replizieren nicht zum Server: Jeder Mover, den der Server im Character sieht,
	-- wurde vom Spiel erzeugt. Die Prüfung ist daher nur aktiv, wenn das Spiel seine eigenen Mover über
	-- InstanceDetection:Authorize markiert (Modules.Instance.StrictMovers = true). Exploit-Bewegung durch
	-- lokale Mover erkennen Speed/Fly/Physics anhand der beobachteten Bewegung.
	local characterObjects = if cfg.StrictMovers == true then character:GetDescendants() else {}
	for _, object in ipairs(characterObjects) do
		inspected += 1
		if inspected > maxDescendants then
			break
		end
		if MOVER_CLASSES[object.ClassName] and not isAuthorized(object) then
			local record = seen[object]
			if not record then
				seen[object] = { Since = now }
			elseif now - record.Since >= minAge and now - (state._InstanceReport or 0) >= (tonumber(cfg.ReportInterval) or DEFAULTS.ReportInterval) then
				record.Since = now
				state._InstanceReport = now
				local enabledOk, enabled = pcall(function()
					return object.Enabled
				end)
				ctx.Report(player.UserId, "Instance", self._severity, 0.6, {
					Reason = "ClientBodyMover",
					Instance = object:GetFullName(),
					Class = object.ClassName,
					Enabled = enabledOk and enabled or nil,
				})
			end
		end
	end

	for object in pairs(seen) do
		if object.Parent == nil or not object:IsDescendantOf(character) then
			seen[object] = nil
		end
	end

	self:_scanWorkspace(ctx, state, player, root, character, cfg, now)
end

function InstanceDetection:Destroy()
	table.clear(self._trackedParts)
	self._trackedCount = 0
end

return InstanceDetection
]=])
add("ServerScriptService/Headcraft/AntiCheat/Detections/Jump", "ModuleScript", [=[
--!strict
-- Headcraft AntiCheat — Detektion: Jump
-- Infinite Jump: Hoehengewinn in der Luft ohne Bodenkontakt.
-- JumpPower/JumpHeight-Manipulation: beobachtete Sprunghoehe gegen erwartete Werte.

local Workspace = workspace

local Jump = {
	Name = "Jump",
	Category = "Jump",
}

local EXEMPT_STATES = {
	[Enum.HumanoidStateType.FallingDown] = true,
	[Enum.HumanoidStateType.Physics] = true,
	[Enum.HumanoidStateType.Ragdoll] = true,
	[Enum.HumanoidStateType.Dead] = true,
}

local function expectedJumpHeight(expected, gravity)
	if type(expected.JumpHeight) == "number" and expected.JumpHeight > 0 then
		return expected.JumpHeight
	end
	if type(expected.JumpPower) == "number" and expected.JumpPower > 0 and type(gravity) == "number" and gravity > 0 then
		return (expected.JumpPower * expected.JumpPower) / (2 * gravity)
	end
	return 7.2
end

function Jump:Init(ctx)
	self._ctx = ctx
	self._config = ctx.Config.Modules.Jump or {}
	local configSeverity = ctx.Config.Severity and ctx.Config.Severity.Jump
	self._severity = self._config.Severity or configSeverity or "Medium"
end

function Jump:OnCharacter(player, character)
end

function Jump:OnHeartbeat(ctx, state, dt)
	local cfg = self._config
	if cfg.Enabled == false then
		return
	end
	local player = state.Player
	local movement = ctx.MovementExceptions
	if movement and type(movement.IsExempt) == "function" and movement:IsExempt(player) then
		return
	end
	local character = state.Character
	local root = state.Root
	local humanoid = state.Humanoid
	if not character or not root or not humanoid then
		return
	end
	if type(state.GraceUntil) == "number" and os.clock() < state.GraceUntil then
		return
	end
	if humanoid.SeatPart then
		return
	end
	local hState = humanoid:GetState()
	if EXEMPT_STATES[hState] then
		return
	end

	local expected = state.ExpectedHumanoid or {}
	local gravity = Workspace.Gravity
	local expHeight = expectedJumpHeight(expected, gravity)
	local jumpTolerance = cfg.JumpHeightTolerance or 0.3
	local extraHeight = cfg.MaxExtraHeight or 1.5
	local landingLimit = expHeight * (1 + jumpTolerance) + 1
	local midAirLimit = expHeight * 2 + extraHeight

	local nowY = root.Position.Y
	local onGround = state.OnGround

	if onGround then
		if state._JumpWasInAir then
			-- Gerade gelandet: Ueberhoehte Sprunghoehe bei Rueckkehr auf Startniveau.
			local groundY = state._JumpGroundY or nowY
			local apex = state._JumpApexY or nowY
			local gained = apex - groundY
			if math.abs(nowY - groundY) <= 2.5 and gained > landingLimit then
				ctx.Report(player.UserId, "Jump", self._severity, 0.6, {
					Reason = "JumpPowerManipulation",
					GainedHeight = gained,
					Expected = expHeight,
				})
			end
		end
		state._JumpWasInAir = false
		state._JumpGroundY = nowY
		state._JumpApexY = nowY
	else
		if not state._JumpWasInAir then
			state._JumpWasInAir = true
			state._JumpGroundY = nowY
			state._JumpApexY = nowY
		end
		if nowY > (state._JumpApexY or nowY) then
			state._JumpApexY = nowY
		end
		local gained = nowY - (state._JumpGroundY or nowY)
		if gained > midAirLimit then
			ctx.Report(player.UserId, "Jump", self._severity, 0.65, {
				Reason = "InfiniteJump",
				GainedHeight = gained,
				Expected = expHeight,
			})
			state._JumpApexY = nowY
			state._JumpGroundY = nowY
		end
	end
end

return Jump
]=])
add("ServerScriptService/Headcraft/AntiCheat/Detections/Noclip", "ModuleScript", [=[
--!strict
-- Headcraft AntiCheat — Detektion: Noclip
-- Raycast zwischen letzter und aktueller Position gegen kollidierende Geometrie.
-- Ausgenommen: Character selbst und Teile mit Tag „HeadcraftNoclipIgnore“.

local Workspace = workspace

local Noclip = {
	Name = "Noclip",
	Category = "Noclip",
}

local function isIgnoredPart(part, character)
	if part:IsDescendantOf(character) then
		return true
	end
	if part:HasTag("HeadcraftNoclipIgnore") then
		return true
	end
	return false
end

function Noclip:Init(ctx)
	self._ctx = ctx
	self._config = ctx.Config.Modules.Noclip or {}
	local configSeverity = ctx.Config.Severity and ctx.Config.Severity.Noclip
	self._severity = self._config.Severity or configSeverity or "High"
end

function Noclip:OnCharacter(player, character)
end

function Noclip:OnHeartbeat(ctx, state, dt)
	local cfg = self._config
	if cfg.Enabled == false then
		return
	end
	local player = state.Player
	local movement = ctx.MovementExceptions
	if movement and type(movement.IsExempt) == "function" and movement:IsExempt(player) then
		return
	end
	local character = state.Character
	local root = state.Root
	if not character or not root then
		return
	end
	if type(state.GraceUntil) == "number" and os.clock() < state.GraceUntil then
		return
	end
	if state.Humanoid and state.Humanoid.SeatPart then
		return
	end

	local now = os.clock()
	local lastPos = state._NoclipLastPosition
	if not lastPos then
		state._NoclipLastPosition = root.Position
		state._NoclipLastTime = now
		return
	end

	local dir = root.Position - lastPos
	local dist = dir.Magnitude
	if dist <= 0.05 then
		state._NoclipLastTime = now
		return
	end
	if dist > (cfg.MaxCheckDistance or 14) then
		-- Zu weit für eine Geh-Prüfung; das Teleport-Modul ist zuständig.
		state._NoclipLastPosition = root.Position
		state._NoclipLastTime = now
		return
	end

	local params = RaycastParams.new()
	params.FilterDescendantsInstances = { character }
	params.FilterType = Enum.RaycastFilterType.Exclude
	local result = Workspace:Raycast(lastPos, dir, params)

	if result then
		local part = result.Instance
		if not isIgnoredPart(part, character) then
			local solid = false
			if part:IsA("BasePart") then
				solid = part.CanCollide == true
			else
				solid = true -- Terrain ist immer kollidierend
			end
			if solid then
				local dirUnit = dir / dist
				local dot = math.abs(result.Normal:Dot(dirUnit))
				if dot < 0.55 then
					-- Seiten-Treffer (Wand). Kopfober-Treffer (Treppe/Aufzug) werden ignoriert.
					local confidence = math.clamp(0.5 + dist / 200, 0, 0.9)
					ctx.Report(player.UserId, "Noclip", self._severity, confidence, {
						Distance = dist,
						Hit = part:GetFullName(),
						Material = part:IsA("BasePart") and tostring(part.Material) or "Terrain",
					})
				end
			end
		end
	end

	state._NoclipLastPosition = root.Position
	state._NoclipLastTime = now
end

return Noclip
]=])
add("ServerScriptService/Headcraft/AntiCheat/Detections/Pattern", "ModuleScript", [=[
--!strict
-- Headcraft AntiCheat — Detektion: Pattern
-- Statistische Auffälligkeit über Zeit: mehrere kleine, einzeln unauffällige
-- Verstöße aus unterschiedlichen Kategorien innerhalb eines Zeitfensters.
-- Die Quelle ist der Ringpuffer des DetectionManager; Pattern-Erkennungen und
-- Client-Indizien zählen nicht, damit keine Rückkopplung entsteht.
local Pattern = {
	Name = "Pattern",
	Category = "Pattern",
}

local DEFAULTS = {
	CheckInterval = 5,
	WindowSeconds = 90,
	Lookback = 200,
	MinViolations = 4,
	MinCategories = 2,
	MaxConfidence = 0.6,
	ReportInterval = 30,
}

function Pattern:Init(ctx)
	self._ctx = ctx
	self._config = ctx.Config.Modules.Pattern or {}
	self._severity = self._config.Severity or (ctx.Config.Severity and ctx.Config.Severity.Pattern) or "Low"
end

function Pattern:OnCharacter(_player, _character)
	-- Zeitbasierte Auswertung; kein eigener Character-Zustand nötig.
end

function Pattern:OnHeartbeat(ctx, state, _dt)
	local cfg = self._config
	if cfg.Enabled == false then
		return
	end

	local player = state.Player
	if type(state.GraceUntil) == "number" and os.clock() < state.GraceUntil then
		return
	end

	local nowClock = os.clock()
	local interval = math.max(tonumber(cfg.CheckInterval) or DEFAULTS.CheckInterval, 1)
	if nowClock - (state._PatternLastCheck or 0) < interval then
		return
	end
	state._PatternLastCheck = nowClock
	if nowClock - (state._PatternLastReport or 0) < math.max(tonumber(cfg.ReportInterval) or DEFAULTS.ReportInterval, 5) then
		return
	end

	local framework = ctx.Framework
	if not framework or type(framework.TryGetService) ~= "function" then
		return
	end
	local ok, manager = pcall(function()
		return framework:TryGetService("DetectionManager")
	end)
	if not ok or not manager or type(manager.GetRecent) ~= "function" then
		return
	end

	local lookback = math.clamp(math.floor(tonumber(cfg.Lookback) or DEFAULTS.Lookback), 10, 1000)
	local okList, list = pcall(function()
		return manager:GetRecent(lookback, player.UserId)
	end)
	if not okList or type(list) ~= "table" then
		return
	end

	local now = workspace:GetServerTimeNow()
	local window = math.max(tonumber(cfg.WindowSeconds) or DEFAULTS.WindowSeconds, 10)
	local maxConfidence = math.clamp(tonumber(cfg.MaxConfidence) or DEFAULTS.MaxConfidence, 0, 1)

	local count = 0
	local categories = {}
	for _, detection in ipairs(list) do
		if type(detection) == "table" and type(detection.Timestamp) == "number" then
			if detection.Category ~= "Pattern" and detection.Category ~= "ClientReport" then
				if now - detection.Timestamp >= 0 and now - detection.Timestamp <= window then
					local confidence = tonumber(detection.Confidence) or 1
					if confidence <= maxConfidence then
						count += 1
						categories[detection.Category] = (categories[detection.Category] or 0) + 1
					end
				end
			end
		end
	end

	local distinct = 0
	local top = {}
	for category, amount in pairs(categories) do
		distinct += 1
		table.insert(top, { Category = category, Count = amount })
		if #top > 32 then
			break
		end
	end
	table.sort(top, function(a, b)
		return a.Count > b.Count
	end)

	if count < math.clamp(math.floor(tonumber(cfg.MinViolations) or DEFAULTS.MinViolations), 2, 100)
		or distinct < math.clamp(math.floor(tonumber(cfg.MinCategories) or DEFAULTS.MinCategories), 1, 12) then
		return
	end

	state._PatternLastReport = nowClock
	ctx.Report(player.UserId, "Pattern", self._severity, 0.45, {
		WindowSeconds = window,
		Violations = count,
		Categories = distinct,
		Top = top,
	})
end

return Pattern
]=])
add("ServerScriptService/Headcraft/AntiCheat/Detections/Physics", "ModuleScript", [=[
--!strict
-- Headcraft AntiCheat — Detektion: Physics
-- Wertet serverseitig beobachtbare Physik-Zustände aus: unplausible
-- Assembly-Geschwindigkeiten, Fling-Spitzen und missbrauchte Netzwerk-Ownership
-- an ungesicherten Teilen in der Nähe des Characters. Vom Client gesendete Werte
-- werden nicht verwendet; Ausnahmen laufen über MovementExceptions.
local Workspace = workspace

local Physics = {
	Name = "Physics",
	Category = "Physics",
}

local DEFAULTS = {
	MaxLinearSpeed = 120,
	MaxAngularSpeed = 25,
	SpeedSamples = 3,
	FlingDelta = 140,
	MinFlingSpeed = 60,
	NetworkRadius = 28,
	NetworkMaxParts = 8,
	NetworkMaxSpeed = 90,
	ScanInterval = 1,
	ReportInterval = 1.5,
}

local EXEMPT_STATES = {
	[Enum.HumanoidStateType.FallingDown] = true,
	[Enum.HumanoidStateType.Physics] = true,
	[Enum.HumanoidStateType.Ragdoll] = true,
	[Enum.HumanoidStateType.Swimming] = true,
}

local function isSecured(part)
	if part:HasTag("HeadcraftNoclipIgnore") or part:HasTag("HeadcraftNetworkOwnerAllowed") then
		return true
	end
	if part:GetAttribute("HeadcraftServerOwned") == true or part:GetAttribute("HeadcraftServerInstance") == true then
		return true
	end
	return false
end

function Physics:Init(ctx)
	self._ctx = ctx
	self._config = ctx.Config.Modules.Physics or {}
	self._severity = self._config.Severity or (ctx.Config.Severity and ctx.Config.Severity.Physics) or "High"
end

function Physics:OnCharacter(_player, _character)
	-- Der Zustand liegt im DetectionManager; Samples werden im Heartbeat erneuert.
end

function Physics:_scanNetworkOwnership(ctx, state, player, root, character, cfg, now)
	local radius = math.clamp(tonumber(cfg.NetworkRadius) or DEFAULTS.NetworkRadius, 4, 80)
	local maxParts = math.clamp(math.floor(tonumber(cfg.NetworkMaxParts) or DEFAULTS.NetworkMaxParts), 1, 32)
	local maxSpeed = math.max(tonumber(cfg.NetworkMaxSpeed) or DEFAULTS.NetworkMaxSpeed, 1)

	local params = RaycastParams.new()
	params.FilterDescendantsInstances = { character }
	params.FilterType = Enum.RaycastFilterType.Exclude

	local ok, parts = pcall(function()
		return Workspace:GetPartBoundsInRadius(root.Position, radius, params)
	end)
	if not ok or type(parts) ~= "table" then
		return
	end

	local checked = 0
	for _, part in ipairs(parts) do
		if checked >= maxParts then
			break
		end
		if part:IsA("BasePart") and not part.Anchored and not part:IsDescendantOf(character) then
			checked += 1
			if not isSecured(part) then
				local ownerOk, owner = pcall(function()
					return part:GetNetworkOwner()
				end)
				if ownerOk and owner == player then
					local speedOk, speed = pcall(function()
						return part.AssemblyLinearVelocity.Magnitude
					end)
					if speedOk and type(speed) == "number" and speed > maxSpeed then
						local last = state._PhysicsNetworkReport or 0
						if now - last >= (tonumber(cfg.ReportInterval) or DEFAULTS.ReportInterval) then
							state._PhysicsNetworkReport = now
							ctx.Report(player.UserId, "Physics", self._severity, 0.65, {
								Reason = "NetworkOwnership",
								Part = part:GetFullName(),
								Speed = speed,
								Limit = maxSpeed,
							})
						end
						return
					end
				end
			end
		end
	end
end

function Physics:OnHeartbeat(ctx, state, _dt)
	local cfg = self._config
	if cfg.Enabled == false then
		return
	end

	local player = state.Player
	local movement = ctx.MovementExceptions
	if movement and type(movement.IsExempt) == "function" and movement:IsExempt(player) then
		return
	end

	local character = state.Character
	local root = state.Root
	local humanoid = state.Humanoid
	if not character or not root or not root:IsA("BasePart") or not humanoid then
		return
	end
	if type(state.GraceUntil) == "number" and os.clock() < state.GraceUntil then
		return
	end
	if humanoid.SeatPart then
		return
	end
	local hState = humanoid:GetState()
	if EXEMPT_STATES[hState] then
		return
	end

	local now = os.clock()
	local reportInterval = math.max(tonumber(cfg.ReportInterval) or DEFAULTS.ReportInterval, 0.2)

	local velocity = root.AssemblyLinearVelocity
	if state.OnGround and state.GroundPart and state.GroundPart:IsA("BasePart") then
		velocity = velocity - state.GroundPart.AssemblyLinearVelocity
	end
	local speed = velocity.Magnitude
	local angular = root.AssemblyAngularVelocity.Magnitude

	local expectedSpeed = 16
	if state.ExpectedHumanoid and type(state.ExpectedHumanoid.WalkSpeed) == "number" then
		expectedSpeed = state.ExpectedHumanoid.WalkSpeed
	end
	expectedSpeed = math.max(expectedSpeed, 0.1)

	local maxLinear = math.max(tonumber(cfg.MaxLinearSpeed) or DEFAULTS.MaxLinearSpeed, expectedSpeed * 3)
	local maxAngular = math.max(tonumber(cfg.MaxAngularSpeed) or DEFAULTS.MaxAngularSpeed, 1)

	if speed > maxLinear or angular > maxAngular then
		state._PhysicsSpeedSamples = (state._PhysicsSpeedSamples or 0) + 1
	else
		state._PhysicsSpeedSamples = 0
	end

	local needSamples = math.clamp(math.floor(tonumber(cfg.SpeedSamples) or DEFAULTS.SpeedSamples), 1, 20)
	if state._PhysicsSpeedSamples >= needSamples and now - (state._PhysicsReport or 0) >= reportInterval then
		state._PhysicsReport = now
		state._PhysicsSpeedSamples = 0
		ctx.Report(player.UserId, "Physics", self._severity, 0.6, {
			Reason = "ExcessiveVelocity",
			Speed = speed,
			AngularSpeed = angular,
			MaxLinear = maxLinear,
			MaxAngular = maxAngular,
		})
	end

	local previous = state._PhysicsLastVelocity
	if previous then
		local delta = (velocity - previous).Magnitude
		local flingDelta = math.max(tonumber(cfg.FlingDelta) or DEFAULTS.FlingDelta, 1)
		local minFling = math.max(tonumber(cfg.MinFlingSpeed) or DEFAULTS.MinFlingSpeed, 1)
		if delta > flingDelta and speed > minFling and now - (state._PhysicsFlingReport or 0) >= reportInterval then
			state._PhysicsFlingReport = now
			ctx.Report(player.UserId, "Physics", self._severity, 0.75, {
				Reason = "Fling",
				Delta = delta,
				Speed = speed,
				Ping = state.Ping,
			})
		end
	end
	state._PhysicsLastVelocity = velocity

	local scanInterval = math.max(tonumber(cfg.ScanInterval) or DEFAULTS.ScanInterval, 0.25)
	if now - (state._PhysicsLastScan or 0) >= scanInterval then
		state._PhysicsLastScan = now
		self:_scanNetworkOwnership(ctx, state, player, root, character, cfg, now)
	end
end

return Physics
]=])
add("ServerScriptService/Headcraft/AntiCheat/Detections/Remote", "ModuleScript", [=[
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
]=])
add("ServerScriptService/Headcraft/AntiCheat/Detections/Speed", "ModuleScript", [=[
--!strict
-- Headcraft AntiCheat — Detektion: Speed
-- Prueft horizontale Distanz pro Zeit gegen den erlaubten WalkSpeed plus Toleranz.
-- Die Erlaubnis kommt vom Server (ExpectedHumanoid / Defaults), nicht vom Client.

local Workspace = workspace

local Speed = {
	Name = "Speed",
	Category = "Speed",
}

local EXEMPT_STATES = {
	[Enum.HumanoidStateType.FallingDown] = true,
	[Enum.HumanoidStateType.Physics] = true,
	[Enum.HumanoidStateType.Ragdoll] = true,
}

function Speed:Init(ctx)
	self._ctx = ctx
	self._config = ctx.Config.Modules.Speed or {}
	local configSeverity = ctx.Config.Severity and ctx.Config.Severity.Speed
	self._severity = self._config.Severity or configSeverity or "Medium"
end

function Speed:OnCharacter(player, character)
	-- Kein pro-Character-Zustand noetig; der State im DetectionManager traegt die Positionen.
end

function Speed:OnHeartbeat(ctx, state, dt)
	local cfg = self._config
	if cfg.Enabled == false then
		return
	end
	local player = state.Player
	local movement = ctx.MovementExceptions
	if movement and type(movement.IsExempt) == "function" and movement:IsExempt(player) then
		return
	end
	local character = state.Character
	local root = state.Root
	local humanoid = state.Humanoid
	if not character or not root or not humanoid then
		return
	end
	if type(state.GraceUntil) == "number" and os.clock() < state.GraceUntil then
		return
	end
	if humanoid.SeatPart then
		return
	end
	local hState = humanoid:GetState()
	if EXEMPT_STATES[hState] then
		return
	end
	if not state.LastPosition or not state.LastTime then
		return
	end

	local now = os.clock()
	local dtReal = now - state.LastTime
	if dtReal <= 0 or dtReal > 2 then
		return
	end

	local pos = root.Position
	local dist = (pos - state.LastPosition).Magnitude

	-- Geschwindigkeit relativ zum Boden (Plattformen/Fahrzeuge werden abgezogen)
	local vel = root.AssemblyLinearVelocity
	if state.GroundPart and state.GroundPart:IsA("BasePart") then
		vel = vel - state.GroundPart.AssemblyLinearVelocity
	end
	local horizontal = Vector3.new(vel.X, 0, vel.Z).Magnitude

	local expected = 16
	if state.ExpectedHumanoid and type(state.ExpectedHumanoid.WalkSpeed) == "number" then
		expected = state.ExpectedHumanoid.WalkSpeed
	end
	expected = math.max(expected, 0.1)

	local tolerance = (cfg.ToleranceStuds or 6) + expected * (cfg.ToleranceFactor or 0.12)
	local ping = type(state.Ping) == "number" and state.Ping or 0
	local pingStuds = expected * math.clamp(ping, 0, 1)
	local allowedPerTick = expected * dtReal + tolerance + pingStuds
	local maxSpeed = cfg.MaxSpeedStuds or 120

	local violated = false
	local info = {}

	if horizontal > maxSpeed then
		violated = true
		info.Reason = "MaxSpeed"
		info.ObservedSpeed = horizontal
		info.Limit = maxSpeed
	elseif dist > allowedPerTick and dist > 1 then
		violated = true
		info.Reason = "Speed"
		info.Distance = dist
		info.Allowed = allowedPerTick
		info.WalkSpeed = expected
		info.Ping = ping
	end

	if not violated then
		return
	end

	local confidence = math.clamp((self._ctx.Config.ConfidenceBase or 0.5), 0, (self._ctx.Config.ConfidenceMax or 0.95))
	ctx.Report(player.UserId, "Speed", self._severity, confidence, info)
end

return Speed
]=])
add("ServerScriptService/Headcraft/AntiCheat/Detections/Teleport", "ModuleScript", [=[
--!strict
-- Headcraft AntiCheat — Detektion: Teleport
-- Sprung > X Studs in einem Sample ohne MovementException.

local Teleport = {
	Name = "Teleport",
	Category = "Teleport",
}

function Teleport:Init(ctx)
	self._ctx = ctx
	self._config = ctx.Config.Modules.Teleport or {}
	local configSeverity = ctx.Config.Severity and ctx.Config.Severity.Teleport
	self._severity = self._config.Severity or configSeverity or "High"
end

function Teleport:OnCharacter(player, character)
end

function Teleport:OnHeartbeat(ctx, state, dt)
	local cfg = self._config
	if cfg.Enabled == false then
		return
	end
	local player = state.Player
	local movement = ctx.MovementExceptions
	if movement and type(movement.IsExempt) == "function" and movement:IsExempt(player, "Teleport") then
		return
	end
	local character = state.Character
	local root = state.Root
	local humanoid = state.Humanoid
	if not character or not root or not humanoid then
		return
	end
	if type(state.GraceUntil) == "number" and os.clock() < state.GraceUntil then
		return
	end
	if humanoid.SeatPart then
		return
	end
	if not state.LastPosition or not state.LastTime then
		return
	end

	local now = os.clock()
	local dtReal = now - state.LastTime
	if dtReal <= 0 then
		return
	end

	local dist = (root.Position - state.LastPosition).Magnitude
	local maxStuds = cfg.MaxStuds or 70
	if dist > maxStuds then
		local confidence = math.clamp(0.7 + (dist - maxStuds) / 300, 0, 0.99)
		ctx.Report(player.UserId, "Teleport", self._severity, confidence, {
			Distance = dist,
			Dt = dtReal,
			MaxStuds = maxStuds,
		})
	end
end

return Teleport
]=])
add("ServerScriptService/Headcraft/AntiCheat/Detections/Tool", "ModuleScript", [=[
--!strict
-- Headcraft AntiCheat — Detektion: Tool
-- Erkennt Tools im Character oder Backpack, die nicht vom Server vergeben wurden.
-- Der Server tagt vergebene Tools (Attribut/Tag) und kann Namen zusätzlich über
-- DetectionManager:AllowTool freigeben. Geprüft wird nur der Observed-Zustand.
local Players = game:GetService("Players")

local Tool = {
	Name = "Tool",
	Category = "Tool",
}

local SERVER_ATTRIBUTE = "HeadcraftServerTool"
local OWNER_ATTRIBUTE = "HeadcraftServerToolOwner"
local SERVER_TAG = "HeadcraftServerTool"

local DEFAULTS = {
	CheckInterval = 1,
	MinAgeSeconds = 1.5,
	MaxTools = 32,
}

function Tool:Init(ctx)
	self._ctx = ctx
	self._config = ctx.Config.Modules.Tool or {}
	self._severity = self._config.Severity or (ctx.Config.Severity and ctx.Config.Severity.Tool) or "Medium"
	self._granted = {}
	self._removeConnection = Players.PlayerRemoving:Connect(function(player)
		self._granted[player.UserId] = nil
	end)
end

-- Vergibt ein Tool serverseitig: wird getaggt und der Name freigeschaltet.
function Tool:Grant(player, tool)
	if not (typeof(player) == "Instance" and player:IsA("Player")) then
		return false, "ungültiger Spieler"
	end
	if typeof(tool) ~= "Instance" or not tool:IsA("Tool") then
		return false, "ungültiges Tool"
	end
	local ok = pcall(function()
		tool:SetAttribute(SERVER_ATTRIBUTE, true)
		tool:SetAttribute(OWNER_ATTRIBUTE, player.UserId)
	end)
	if not ok then
		return false, "Tool konnte nicht getaggt werden"
	end
	self:_allowName(player.UserId, tool.Name)
	return true
end

function Tool:Allow(player, toolName)
	if not (typeof(player) == "Instance" and player:IsA("Player")) then
		return false
	end
	if type(toolName) ~= "string" or #toolName == 0 or #toolName > 200 then
		return false
	end
	self:_allowName(player.UserId, toolName)
	return true
end

function Tool:_allowName(userId, toolName)
	self._granted[userId] = self._granted[userId] or {}
	self._granted[userId][toolName] = true
	local framework = self._ctx.Framework
	if framework and type(framework.TryGetService) == "function" then
		local ok, manager = pcall(function()
			return framework:TryGetService("DetectionManager")
		end)
		if ok and manager and type(manager.AllowTool) == "function" then
			pcall(function()
				manager:AllowTool(self._ctx.Players and self._ctx.Players:GetPlayerByUserId(userId), toolName)
			end)
		end
	end
end

function Tool:_isAuthorized(tool, player)
	if tool:GetAttribute(SERVER_ATTRIBUTE) == true then
		return true
	end
	if tool:GetAttribute(OWNER_ATTRIBUTE) == player.UserId then
		return true
	end
	if tool:HasTag(SERVER_TAG) then
		return true
	end
	local granted = self._granted[player.UserId]
	if granted and granted[tool.Name] == true then
		return true
	end
	local names = self._config.AllowedNames
	if type(names) == "table" and names[tool.Name] == true then
		return true
	end
	return false
end

function Tool:OnCharacter(_player, _character)
	-- Pro-Character-Cache liegt im State und wird beim Wechsel zurückgesetzt.
end

function Tool:OnHeartbeat(ctx, state, _dt)
	local cfg = self._config
	-- Opt-in: Clients können keine Tools erzeugen, die zum Server replizieren. Jedes Tool, das der Server
	-- sieht, stammt also vom Spiel (StarterPack, Shop, Pickup). Sinnvoll ist die Prüfung nur, wenn das
	-- Spiel alle Vergaben über Tool:Grant / DetectionManager:AllowTool meldet → Modules.Tool.Strict = true.
	if cfg.Enabled == false or cfg.Strict ~= true then
		return
	end

	local player = state.Player
	local character = state.Character
	local backpack = player.Backpack
	if not character or not backpack then
		return
	end
	if type(state.GraceUntil) == "number" and os.clock() < state.GraceUntil then
		return
	end

	local now = os.clock()
	local interval = math.max(tonumber(cfg.CheckInterval) or DEFAULTS.CheckInterval, 0.25)
	if now - (state._ToolLastCheck or 0) < interval then
		return
	end
	state._ToolLastCheck = now

	if state._ToolCharacter ~= character then
		state._ToolCharacter = character
		state._ToolSeen = {}
	end
	local seen = state._ToolSeen or {}
	state._ToolSeen = seen

	local maxTools = math.clamp(math.floor(tonumber(cfg.MaxTools) or DEFAULTS.MaxTools), 1, 128)
	local minAge = math.max(tonumber(cfg.MinAgeSeconds) or DEFAULTS.MinAgeSeconds, 0.1)
	local checked = 0

	local function examine(container, location)
		for _, child in ipairs(container:GetChildren()) do
			if checked >= maxTools then
				return
			end
			if child:IsA("Tool") then
				checked += 1
				if self:_isAuthorized(child, player) then
					seen[child] = nil
				else
					local record = seen[child]
					if not record then
						seen[child] = { Since = now }
					elseif now - record.Since >= minAge then
						record.Since = now
						ctx.Report(player.UserId, "Tool", self._severity, 0.5, {
							Reason = "UnauthorizedTool",
							Tool = child.Name,
							Class = child.ClassName,
							Location = location,
						})
					end
				end
			end
		end
	end

	examine(character, "Character")
	examine(backpack, "Backpack")

	for tool in pairs(seen) do
		if tool.Parent ~= character and tool.Parent ~= backpack then
			seen[tool] = nil
		end
	end
end

function Tool:Destroy()
	if self._removeConnection then
		self._removeConnection:Disconnect()
		self._removeConnection = nil
	end
	table.clear(self._granted)
end

return Tool
]=])
add("ServerScriptService/Headcraft/AntiCheat/MovementExceptions", "ModuleScript", [=[
--!nonstrict
-- Legitime Bewegungsänderungen werden ausschließlich serverseitig registriert.
local Players = game:GetService("Players")

local MovementExceptions = {
	Name = "MovementExceptions",
	Dependencies = {},
}

local VALID_KINDS = { Teleport = true, Launch = true, Vehicle = true, Knockback = true, Custom = true }

function MovementExceptions:Init(framework)
	self._framework = framework
	self._entries = {}
	self._connections = {}
	self._connections.playerRemoving = Players.PlayerRemoving:Connect(function(player)
		self._entries[player] = nil
	end)
end

function MovementExceptions:Grant(player, kind, seconds, data)
	if not (typeof(player) == "Instance" and player:IsA("Player")) then
		return false, "Ungültiger Spieler"
	end
	if not VALID_KINDS[kind] then
		return false, "Ungültige Ausnahmeart"
	end
	if type(seconds) ~= "number" or seconds <= 0 or seconds > 120 then
		return false, "Ungültige Dauer"
	end
	local expiresAt = os.clock() + seconds
	local entries = self._entries[player] or {}
	entries[kind] = { expiresAt = expiresAt, data = data }
	self._entries[player] = entries
	local character = player.Character
	if character then
		character:SetAttribute("HeadcraftMovementException", expiresAt)
	end
	return true
end

function MovementExceptions:IsExempt(player, kind)
	if not (typeof(player) == "Instance" and player:IsA("Player")) then
		return false
	end
	local now = os.clock()
	local character = player.Character
	if character then
		local attribute = character:GetAttribute("HeadcraftMovementException")
		if type(attribute) == "number" and attribute > now then
			return true
		end
	end
	local entries = self._entries[player]
	if not entries then
		return false
	end
	local found = false
	for entryKind, entry in entries do
		if entry.expiresAt <= now then
			entries[entryKind] = nil
		elseif kind == nil or kind == entryKind then
			found = true
		end
	end
	return found
end

function MovementExceptions:Teleport(player, cframe)
	if not (typeof(player) == "Instance" and player:IsA("Player")) or typeof(cframe) ~= "CFrame" then
		return false, "Ungültige Teleportdaten"
	end
	local character = player.Character
	if not character then
		return false, "Kein Character vorhanden"
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if not (root and root:IsA("BasePart")) then
		return false, "Kein HumanoidRootPart vorhanden"
	end
	self:Grant(player, "Teleport", 2, { destination = cframe.Position })
	root.CFrame = cframe
	return true
end

function MovementExceptions:Destroy()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
	table.clear(self._entries)
end

return MovementExceptions
]=])
add("ServerScriptService/Headcraft/AntiCheat/RiskManager", "ModuleScript", [=[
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
]=])
add("ServerScriptService/Headcraft/Backend/APIClient", "ModuleScript", [=[
--!strict
-- Technische HTTP-Schicht zum Headcraft-Backend (hc-api, /api/roblox/v1).
-- Zuständig nur für URL, Header-Authentifizierung, Signatur, JSON, Retry, Circuit-Breaker und lokales
-- Rate-Limit – keine fachlichen Entscheidungen.
--
-- Authentifizierung je Request (siehe docs/BACKENDS_AND_HMAC_SCHEMA.md §3.3):
--   X-Project-Id, X-Api-Key, X-Timestamp (Unix-Sekunden), X-Nonce (≥ 12 Zeichen, pro Versuch neu),
--   optional X-Signature (HMAC-SHA256), Idempotency-Key für Schreibzugriffe (über Retries stabil).
-- Der API-Key kommt als Roblox-Secret-Objekt aus Authentication und wird nie gelesen oder geloggt.

local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RateLimiter = require(ReplicatedStorage.Headcraft.Shared.Utilities.RateLimiter)
local Crypto = require(script.Parent.Crypto)

local APIClient = {
	Name = "APIClient",
	Dependencies = {},
}

local framework: any
local rateLimiter: any = RateLimiter.new(400, 60) -- Roblox erlaubt 500 HTTP-Requests pro Minute und Server

local baseURL = "https://api.headcraft.cloud/roblox/v1"
local signaturePathPrefix = "/api/roblox/v1" -- Pfad, den hc-api intern sieht (für X-Signature)
local consecutiveFailures = 0
local circuitOpenUntil = 0
local probePending = false
local inFlight = 0
local lastSuccess = 0
local lastError: string? = nil
local lastErrorCode: string? = nil
local lastLatencyMs = 0
local totalRequests = 0
local running = true

local ALLOWED_METHODS: { [string]: boolean } = { GET = true, POST = true, PATCH = true, PUT = true, DELETE = true }
local WRITE_METHODS: { [string]: boolean } = { POST = true, PATCH = true, PUT = true, DELETE = true }
local RETRYABLE_STATUS: { [number]: boolean } = { [408] = true, [429] = true, [500] = true, [502] = true, [503] = true, [504] = true }
local CIRCUIT_FAILURES = 5
local CIRCUIT_OPEN_SECONDS = 60

local function clampNumber(value: any, fallback: number, minimum: number, maximum: number): number
	local number = tonumber(value)
	if number == nil or number ~= number or math.abs(number) == math.huge then
		return fallback
	end
	return math.clamp(number, minimum, maximum)
end

local function truncate(value: any, limit: number): string
	local text = value == nil and "" or tostring(value)
	if #text <= limit then
		return text
	end
	return string.sub(text, 1, math.max(0, limit - 1)) .. "…"
end

local function httpEnabled(): boolean
	local ok, enabled = pcall(function()
		return HttpService.HttpEnabled
	end)
	return ok and enabled == true
end

local function newNonce(): string
	return (string.gsub(HttpService:GenerateGUID(false), "-", ""))
end

local function validPath(path: any): boolean
	return type(path) == "string" and path ~= "" and #path <= 512 and string.sub(path, 1, 1) == "/"
		and not string.find(path, "%c") and not string.find(path, "..", 1, true)
end

-- RequestAsync in eigenem Thread mit hartem Timeout: Ein hängender Endpunkt blockiert nie den Server.
local function requestWithTimeout(options: any, timeout: number): (boolean, any)
	local thread = coroutine.running()
	local settled = false
	local function finish(ok: boolean, value: any)
		if settled then
			return
		end
		settled = true
		if coroutine.status(thread) == "suspended" then
			task.spawn(thread, ok, value)
		end
	end
	task.spawn(function()
		local ok, response = pcall(function()
			return HttpService:RequestAsync(options)
		end)
		finish(ok, response)
	end)
	task.delay(timeout, function()
		finish(false, "Timeout nach " .. tostring(timeout) .. " Sekunden")
	end)
	return coroutine.yield()
end

local function decodeBody(body: any): any
	if type(body) ~= "string" or body == "" then
		return {}
	end
	local ok, decoded = pcall(function()
		return HttpService:JSONDecode(body)
	end)
	return ok and decoded or nil
end

local function headerValue(headers: any, name: string): string?
	if type(headers) ~= "table" then
		return nil
	end
	for key, value in pairs(headers) do
		if type(key) == "string" and string.lower(key) == name then
			return tostring(value)
		end
	end
	return nil
end

local function backoffSeconds(attempt: number): number
	return math.clamp(math.min(8, 0.5 * (2 ^ math.max(0, attempt - 1))) + math.random() * 0.25, 0.1, 8)
end

local function recordFailure(path: string, reason: string, code: string?)
	consecutiveFailures += 1
	lastError = truncate(reason, 300)
	lastErrorCode = code
	if framework then
		framework.Log:Warn("APIClient", "Backend-Anfrage fehlgeschlagen", { path = path, reason = lastError, code = code })
	end
	if consecutiveFailures >= CIRCUIT_FAILURES and circuitOpenUntil <= os.clock() then
		circuitOpenUntil = os.clock() + CIRCUIT_OPEN_SECONDS
		probePending = false
		if framework then
			framework.Log:Error("APIClient", "Circuit-Breaker geöffnet", { seconds = CIRCUIT_OPEN_SECONDS, failures = consecutiveFailures })
		end
	end
end

local function recordSuccess()
	consecutiveFailures = 0
	circuitOpenUntil = 0
	probePending = false
	lastSuccess = os.time()
	lastError = nil
	lastErrorCode = nil
end

local function circuitState(): string
	if circuitOpenUntil <= os.clock() then
		return "closed"
	end
	if probePending then
		return "open"
	end
	probePending = true
	return "half"
end

function APIClient:Init(currentFramework: any)
	framework = currentFramework
	local backend = type(currentFramework.Config) == "table" and type(currentFramework.Config.Backend) == "table"
		and currentFramework.Config.Backend or {}
	-- Altes Format: BaseURL ".../roblox" + Version "v1"; neues Format: BaseURL bereits inkl. "/v1".
	local base = type(backend.BaseURL) == "string" and backend.BaseURL or baseURL
	base = string.gsub(base, "/+$", "")
	if type(backend.Version) == "string" and backend.Version ~= "" and not string.find(base, "/v%d+$") then
		base ..= "/" .. string.gsub(backend.Version, "^/+", "")
	end
	baseURL = base
	if type(backend.SignaturePathPrefix) == "string" and string.sub(backend.SignaturePathPrefix, 1, 1) == "/" then
		signaturePathPrefix = string.gsub(backend.SignaturePathPrefix, "/+$", "")
	end
end

function APIClient:Start()
	if not httpEnabled() then
		if framework then
			framework.Log:Error("APIClient", "HttpService.HttpEnabled ist false – Backend bleibt deaktiviert, das Spiel läuft weiter.")
			framework:SetServiceStatus(self.Name, "Disabled")
		end
		return
	end
	if framework then
		framework.Log:Info("APIClient", "HTTP-Schicht bereit", { base = baseURL })
	end
end

function APIClient:GetBaseURL(): string
	return baseURL
end

-- Pfad eines projektbezogenen Endpunkts, z. B. ProjectPath("/servers/heartbeat").
function APIClient:ProjectPath(suffix: string): string
	local projectId = framework and framework.Config and framework.Config.ProjectId or ""
	return "/projects/" .. HttpService:UrlEncode(tostring(projectId)) .. suffix
end

-- method: GET/POST/PATCH/PUT/DELETE · path: relativ zur Basis-URL (".../roblox/v1"), darf "?query" enthalten
-- body: Tabelle oder nil · options: { noAuth?, timeoutOverride?, idempotencyKey?, maxRetries? }
-- Rückgabe: ok, data (dekodierte Antwort oder Fehlertext), statusCode, errorCode (Backend-Fehlercode)
function APIClient:Request(method: any, path: any, body: any?, optionsAny: any?): (boolean, any, number, string?)
	if not running then
		return false, "APIClient wurde beendet", 0, "STOPPED"
	end
	if not httpEnabled() then
		return false, "HTTP Requests sind in diesem Experience deaktiviert", 0, "HTTP_DISABLED"
	end
	local options: any = type(optionsAny) == "table" and optionsAny or {}
	local httpMethod = type(method) == "string" and string.upper(method) or ""
	if not ALLOWED_METHODS[httpMethod] then
		return false, "HTTP-Methode nicht erlaubt: " .. httpMethod, 0, "INVALID_METHOD"
	end
	if not validPath(path) then
		return false, "Ungültiger API-Pfad", 0, "INVALID_PATH"
	end
	if body ~= nil and type(body) ~= "table" then
		return false, "Request-Body muss eine Tabelle sein", 0, "INVALID_BODY"
	end

	if not rateLimiter:Check("global") then
		return false, "Lokales Rate-Limit (400/min) erreicht", 429, "LOCAL_RATE_LIMIT"
	end
	local circuit = circuitState()
	if circuit == "open" or (circuit == "half" and inFlight > 0) then
		return false, "Circuit-Breaker ist offen", 503, "CIRCUIT_OPEN"
	end

	-- Credentials (nicht-yieldend; das Secret-Objekt verlässt diese Funktion nur als Header-Wert)
	local apiKey: any = nil
	local signingSecret: string? = nil
	local projectId = tostring(framework and framework.Config and framework.Config.ProjectId or "")
	if options.noAuth ~= true then
		local authentication = framework and framework:TryGetService("Authentication")
		if authentication and type(authentication.GetApiKey) == "function" then
			local ok, value = pcall(authentication.GetApiKey, authentication)
			apiKey = ok and value or nil
		end
		if authentication and type(authentication.GetSigningSecret) == "function" then
			local ok, value = pcall(authentication.GetSigningSecret, authentication)
			signingSecret = ok and type(value) == "string" and value or nil
		end
		if apiKey == nil then
			return false, "Kein API-Key verfügbar", 401, "NO_CREDENTIALS"
		end
		if not string.match(projectId, "^prj_%x+$") then
			return false, "ServerConfig.ProjectId ist nicht gesetzt", 0, "NO_PROJECT_ID"
		end
	end

	local bodyText = body ~= nil and Crypto.canonicalJson(body) or ""
	local idempotencyKey: string? = nil
	if WRITE_METHODS[httpMethod] then
		idempotencyKey = type(options.idempotencyKey) == "string" and options.idempotencyKey or HttpService:GenerateGUID(false)
	end
	local cleanPath = signaturePathPrefix .. (string.split(path, "?")[1])

	local backend = type(framework and framework.Config and framework.Config.Backend) == "table" and framework.Config.Backend or {}
	local timeout = clampNumber(options.timeoutOverride or backend.TimeoutSeconds, 10, 1, 30)
	local maxRetries = math.floor(clampNumber(options.maxRetries or backend.MaxRetries, 3, 0, 5))

	local attempt = 0
	while attempt <= maxRetries do
		attempt += 1
		-- Timestamp und Nonce pro Versuch neu (Replay-Schutz: dieselbe Nonce wird mit 409 abgelehnt)
		local timestamp = tostring(math.floor(workspace:GetServerTimeNow()))
		local nonce = newNonce()
		local headers: { [string]: any } = {}
		if bodyText ~= "" then
			headers["Content-Type"] = "application/json"
		end
		if options.noAuth ~= true then
			headers["X-Project-Id"] = projectId
			headers["X-Api-Key"] = apiKey
			headers["X-Timestamp"] = timestamp
			headers["X-Nonce"] = nonce
			if signingSecret then
				headers["X-Signature"] = Crypto.signRequest(signingSecret, timestamp, nonce, httpMethod, cleanPath, bodyText)
			end
		end
		if idempotencyKey then
			headers["Idempotency-Key"] = idempotencyKey
		end

		local startedAt = os.clock()
		inFlight += 1
		local ok, response = requestWithTimeout({
			Url = baseURL .. path,
			Method = httpMethod,
			Headers = headers,
			Body = bodyText ~= "" and bodyText or nil,
		}, timeout)
		inFlight -= 1
		lastLatencyMs = math.floor((os.clock() - startedAt) * 1000 + 0.5)
		totalRequests += 1

		if not ok or type(response) ~= "table" then
			recordFailure(path, tostring(response), "NETWORK")
			if attempt > maxRetries then
				return false, tostring(response), 0, "NETWORK"
			end
			task.wait(backoffSeconds(attempt))
			continue
		end

		local status = math.floor(clampNumber(response.StatusCode, 0, 0, 599))
		local data = decodeBody(response.Body)
		if response.Success == true and status >= 200 and status < 300 then
			if data == nil then
				recordFailure(path, "Antwort ist kein gültiges JSON", "INVALID_RESPONSE")
				return false, "Antwort ist kein gültiges JSON", status, "INVALID_RESPONSE"
			end
			recordSuccess()
			return true, data, status, nil
		end

		-- Fehler-Envelope: { ok = false, error = { code, message, retryable }, requestId }
		local errorInfo = type(data) == "table" and type(data.error) == "table" and data.error or {}
		local code = type(errorInfo.code) == "string" and errorInfo.code or ("HTTP_" .. status)
		local message = type(errorInfo.message) == "string" and errorInfo.message or truncate(response.StatusMessage, 120)
		local reason = string.format("HTTP %d %s: %s", status, code, message)
		recordFailure(path, reason, code)

		-- 409 NONCE_REPLAY: mit neuer Nonce sofort erneut versuchen (passiert nur bei Uhr-/Retry-Kollisionen)
		local retryable = RETRYABLE_STATUS[status] == true or errorInfo.retryable == true or code == "NONCE_REPLAY"
		if not retryable or attempt > maxRetries then
			if (status == 401 or status == 403) and framework then
				local authentication = framework:TryGetService("Authentication")
				if authentication and type(authentication.ReportRejected) == "function" then
					pcall(authentication.ReportRejected, authentication, code, message)
				end
			end
			return false, reason, status, code
		end
		local retryAfter = tonumber(headerValue(response.Headers, "retry-after"))
		task.wait(retryAfter and math.clamp(retryAfter, 0, 60) or backoffSeconds(attempt))
	end
	return false, "Anfrage fehlgeschlagen", 0, "EXHAUSTED"
end

function APIClient:GetDiagnostics(): { [string]: any }
	return {
		circuitOpen = circuitOpenUntil > os.clock(),
		consecutiveFailures = consecutiveFailures,
		lastSuccess = lastSuccess,
		lastError = lastError,
		lastErrorCode = lastErrorCode,
		latencyMs = lastLatencyMs,
		totalRequests = totalRequests,
		baseURL = baseURL,
	}
end

function APIClient:IsCircuitOpen(): boolean
	return circuitOpenUntil > os.clock()
end

function APIClient:Destroy()
	running = false
	framework = nil
end

return APIClient
]=])
add("ServerScriptService/Headcraft/Backend/Authentication", "ModuleScript", [=[
--!strict
-- Credentials und Verbindungsprüfung für das Headcraft-Backend.
--   • API-Key: Roblox Secrets Store (HttpService:GetSecret(Credentials.SecretName)). Das Secret-Objekt wird
--     direkt als Header-Wert genutzt; sein Inhalt ist für Luau nicht lesbar und wird nie geloggt.
--     Nur in Studio: optional Credentials.FallbackApiKey (nie in veröffentlichten Places verwenden).
--   • Signing Secret (optional, nur nötig bei config.security.requireSignature = true): Credentials.SigningSecret.
--     Ein Roblox-Secret kann dafür nicht genutzt werden, weil HMAC den Klartext braucht – der Wert liegt daher
--     ausschließlich in der Server-Konfiguration (ServerScriptService, wird nie repliziert).
--   • Verbindungsprüfung: POST /auth/verify. Es gibt keinen Session-Token; jeder Request authentifiziert sich selbst.

local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")

local Authentication = {
	Name = "Authentication",
	Dependencies = { "APIClient" },
}

local REJECTED_RETRY_SECONDS = 300 -- falscher/widerrufener Key: selten erneut prüfen statt das Backend zu fluten
local MAX_RETRY_SECONDS = 120

local framework: any
local credentials: { [string]: any } = {}
local apiKey: any = nil
local serverId = ""
local connected = false
local state = "Idle"
local lastSuccess = 0
local lastError: string? = nil
local failures = 0
local retryAt = 0
local running = true
local verifying = false
local missingLogged = false

local function httpEnabled(): boolean
	local ok, enabled = pcall(function()
		return HttpService.HttpEnabled
	end)
	return ok and enabled == true
end

local function resolveApiKey(): any
	if apiKey ~= nil then
		return apiKey
	end
	local secretName = type(credentials.SecretName) == "string" and credentials.SecretName or "headcraft_api_key"
	local ok, secret = pcall(function()
		return HttpService:GetSecret(secretName)
	end)
	if ok and secret ~= nil then
		apiKey = secret
		return apiKey
	end
	if RunService:IsStudio() and type(credentials.FallbackApiKey) == "string"
		and string.match(credentials.FallbackApiKey, "^hcr_%x+_%x+$") then
		apiKey = credentials.FallbackApiKey
		if framework then
			framework.Log:Warn("Authentication", "Studio-Fallback-API-Key aktiv – vor dem Veröffentlichen entfernen und den Secrets Store nutzen.")
		end
		return apiKey
	end
	if framework and not missingLogged then
		missingLogged = true
		framework.Log:Error("Authentication", "Kein API-Key im Secrets Store – Backend deaktiviert, das Spiel läuft weiter.", { secretName = secretName })
	end
	return nil
end

function Authentication:Init(currentFramework: any)
	framework = currentFramework
	local config = type(currentFramework.Config) == "table" and currentFramework.Config or {}
	credentials = type(config.Credentials) == "table" and config.Credentials or {}
	serverId = game.JobId ~= "" and game.JobId or ("studio-" .. HttpService:GenerateGUID(false))
end

function Authentication:Start()
	if not httpEnabled() then
		state = "HttpDisabled"
		lastError = "HTTP Requests sind in diesem Experience deaktiviert"
		if framework then
			framework.Log:Error("Authentication", "HttpService.HttpEnabled ist false – Backend bleibt aus.")
			framework:SetServiceStatus(self.Name, "Disabled")
		end
		return
	end
	if resolveApiKey() == nil then
		state = "NoCredentials"
		lastError = "Kein API-Key vorhanden"
		if framework then
			framework:SetServiceStatus(self.Name, "Disabled")
		end
		return
	end
	while running do
		if not connected and os.clock() >= retryAt and not verifying then
			self:Verify()
		end
		task.wait(connected and 30 or math.clamp(retryAt - os.clock(), 1, 30))
	end
end

-- Für APIClient (nicht yieldend): Secret-Objekt bzw. Studio-Fallback-String
function Authentication:GetApiKey(): any
	return resolveApiKey()
end

function Authentication:GetSigningSecret(): string?
	local secret = credentials.SigningSecret
	if type(secret) == "string" and string.match(secret, "^hcs_%x+$") then
		return secret
	end
	return nil
end

function Authentication:GetServerId(): string
	return serverId
end

function Authentication:IsConnected(): boolean
	return connected
end

-- Prüft Credentials, Timestamp, Nonce, Signatur und Projektstatus beim Backend.
function Authentication:Verify(): boolean
	local client = framework and framework:TryGetService("APIClient")
	if not client then
		state = "Failed"
		lastError = "APIClient ist nicht verfügbar"
		retryAt = os.clock() + 10
		return false
	end
	verifying = true
	state = "Verifying"
	local ok, data, status, code = client:Request("POST", "/auth/verify", {
		serverId = serverId,
		placeId = tostring(game.PlaceId),
		universeId = tostring(game.GameId),
		isStudio = RunService:IsStudio(),
		frameworkVersion = framework and framework.Version or "1.0.0",
	})
	verifying = false

	if ok then
		connected = true
		state = "Connected"
		failures = 0
		lastSuccess = os.time()
		lastError = nil
		if framework then
			framework:SetServiceStatus(self.Name, "Ok")
			framework.Log:Info("Authentication", "Backend-Verbindung bestätigt", { status = status, serverId = serverId })
			local eventService = framework:TryGetService("EventService")
			if eventService then
				eventService:Fire("BackendConnected", { serverId = serverId })
			end
		end
		return true
	end

	connected = false
	failures += 1
	lastError = tostring(data)
	if status == 401 or status == 403 then
		state = "Rejected"
		retryAt = os.clock() + REJECTED_RETRY_SECONDS
	else
		state = "Failed"
		retryAt = os.clock() + math.min(MAX_RETRY_SECONDS, 2 ^ math.min(failures, 7))
	end
	if framework then
		framework.Log:Warn("Authentication", "Backend-Verbindung fehlgeschlagen", {
			status = status, code = code, reason = lastError, retryIn = math.floor(retryAt - os.clock()),
		})
	end
	return false
end

-- Wird vom APIClient bei 401/403 gemeldet (Key widerrufen/rotiert, Projekt pausiert).
function Authentication:ReportRejected(code: string?, message: string?)
	if not connected and state == "Rejected" then
		return
	end
	connected = false
	state = "Rejected"
	lastError = string.format("%s: %s", tostring(code), tostring(message))
	retryAt = os.clock() + REJECTED_RETRY_SECONDS
	if framework then
		framework.Log:Error("Authentication", "Backend lehnt die Zugangsdaten ab", { code = code })
	end
end

function Authentication:GetAuthStatus(): { [string]: any }
	return {
		state = state,
		connected = connected,
		serverId = serverId,
		lastSuccess = lastSuccess,
		lastError = lastError,
		failures = failures,
		signing = self:GetSigningSecret() ~= nil,
	}
end

function Authentication:Destroy()
	running = false
	apiKey = nil
	connected = false
	state = "Destroyed"
	framework = nil
end

return Authentication
]=])
add("ServerScriptService/Headcraft/Backend/Crypto", "ModuleScript", [=[
--!strict
-- Kryptographie für das Headcraft-Backend (nur Server, liegt in ServerScriptService):
--   • SHA-256 und HMAC-SHA256 in reinem Luau (Roblox bietet kein natives HMAC)
--   • canonicalJson(): exakt das Kanonisierungsschema des Backends (@hc/shared → canonicalizeJson):
--       - Objekte: Keys alphabetisch sortiert, keine Leerzeichen
--       - Arrays: Elemente in Reihenfolge
--       - Primitive wie JSON.stringify
--     Der Request-Body wird als genau dieser Text gesendet. Der Server parst ihn, kanonisiert erneut und
--     erhält denselben Text – deshalb ist die Signatur auch hinter dem JSON-umschreibenden Proxy stabil.
-- Kein Service (keine Init-Funktion): Der ModuleLoader überspringt dieses Modul.

local Crypto = {}

local MOD = 4294967296 -- 2^32

local K = {
	0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
	0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
	0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
	0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
	0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
	0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
	0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
	0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
}

local band, bor, bxor, bnot, rrotate, rshift = bit32.band, bit32.bor, bit32.bxor, bit32.bnot, bit32.rrotate, bit32.rshift

-- Liefert den SHA-256-Digest als 32-Byte-Binärstring.
local function sha256Raw(message: string): string
	local length = #message
	local padding = 64 - ((length + 9) % 64)
	if padding == 64 then
		padding = 0
	end
	local bitLength = length * 8
	local padded = message .. "\128" .. string.rep("\0", padding)
		.. string.pack(">I4I4", math.floor(bitLength / MOD), bitLength % MOD)

	local h0, h1, h2, h3 = 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a
	local h4, h5, h6, h7 = 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19
	local w = table.create(64, 0)

	for chunk = 1, #padded, 64 do
		for i = 1, 16 do
			w[i] = string.unpack(">I4", padded, chunk + (i - 1) * 4)
		end
		for i = 17, 64 do
			local v15, v2 = w[i - 15], w[i - 2]
			local s0 = bxor(rrotate(v15, 7), rrotate(v15, 18), rshift(v15, 3))
			local s1 = bxor(rrotate(v2, 17), rrotate(v2, 19), rshift(v2, 10))
			w[i] = (w[i - 16] + s0 + w[i - 7] + s1) % MOD
		end

		local a, b, c, d, e, f, g, h = h0, h1, h2, h3, h4, h5, h6, h7
		for i = 1, 64 do
			local S1 = bxor(rrotate(e, 6), rrotate(e, 11), rrotate(e, 25))
			local ch = bxor(band(e, f), band(bnot(e), g))
			local temp1 = (h + S1 + ch + K[i] + w[i]) % MOD
			local S0 = bxor(rrotate(a, 2), rrotate(a, 13), rrotate(a, 22))
			local maj = bxor(band(a, b), band(a, c), band(b, c))
			local temp2 = (S0 + maj) % MOD
			h, g, f, e = g, f, e, (d + temp1) % MOD
			d, c, b, a = c, b, a, (temp1 + temp2) % MOD
		end

		h0, h1, h2, h3 = (h0 + a) % MOD, (h1 + b) % MOD, (h2 + c) % MOD, (h3 + d) % MOD
		h4, h5, h6, h7 = (h4 + e) % MOD, (h5 + f) % MOD, (h6 + g) % MOD, (h7 + h) % MOD
	end

	return string.pack(">I4I4I4I4I4I4I4I4", h0, h1, h2, h3, h4, h5, h6, h7)
end

local function toHex(raw: string): string
	return (string.gsub(raw, ".", function(char)
		return string.format("%02x", string.byte(char))
	end))
end

function Crypto.sha256Hex(message: string): string
	return toHex(sha256Raw(message))
end

function Crypto.hmacSha256Hex(key: string, message: string): string
	if #key > 64 then
		key = sha256Raw(key)
	end
	key ..= string.rep("\0", 64 - #key)
	local inner = string.gsub(key, ".", function(char)
		return string.char(bxor(string.byte(char), 0x36))
	end)
	local outer = string.gsub(key, ".", function(char)
		return string.char(bxor(string.byte(char), 0x5c))
	end)
	return toHex(sha256Raw(outer .. sha256Raw(inner .. message)))
end

-- ---------------------------------------------------------------------------------- kanonisches JSON

local ESCAPES = { ['"'] = '\\"', ["\\"] = "\\\\", ["\b"] = "\\b", ["\f"] = "\\f", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }

-- Wie JSON.stringify: nur ", \ und Steuerzeichen < 0x20 werden escaped, Unicode bleibt roh (UTF-8).
local function encodeString(value: string): string
	if utf8.len(value) == nil then
		-- Ungültiges UTF-8 würde der Server beim Parsen ersetzen → Signatur passt nicht mehr. Nur ASCII behalten.
		value = string.gsub(value, "[\128-\255]", "?")
	end
	return '"' .. string.gsub(value, '[%c"\\]', function(char)
		local escaped = ESCAPES[char]
		if escaped then
			return escaped
		end
		local byte = string.byte(char)
		if byte < 0x20 then
			return string.format("\\u%04x", byte)
		end
		return char -- 0x7F (DEL) lässt JSON.stringify unverändert
	end) .. '"'
end

-- Zahlen so ausgeben, wie JSON.stringify denselben Wert ausgeben würde (der Server parst unseren Text
-- und kanonisiert ihn erneut – beide Texte müssen identisch sein).
local function encodeNumber(value: number): string
	if value ~= value or value == math.huge or value == -math.huge then
		return "null" -- JSON.stringify(NaN/Infinity) = null
	end
	if value == math.floor(value) and math.abs(value) < 1e15 then
		return string.format("%d", value)
	end
	if math.abs(value) >= 1e15 then
		return string.format("%d", math.floor(value))
	end
	-- Nachkommazahlen auf 6 Stellen runden, Nullen am Ende entfernen (0.9 → "0.9", nie Exponentschreibweise)
	local text = string.format("%.6f", value)
	text = string.gsub(text, "0+$", "")
	text = string.gsub(text, "%.$", "")
	if text == "-0" then
		text = "0"
	end
	return text
end

local function isArray(value: { [any]: any }): boolean
	local count = 0
	for key in value do
		if type(key) ~= "number" or key < 1 or key % 1 ~= 0 then
			return false
		end
		count += 1
	end
	return count == #value
end

local function encode(value: any, depth: number): string
	if depth > 32 then
		error("canonicalJson: zu tief verschachtelt")
	end
	local kind = type(value)
	if kind == "nil" then
		return "null"
	elseif kind == "boolean" then
		return value and "true" or "false"
	elseif kind == "number" then
		return encodeNumber(value)
	elseif kind == "string" then
		return encodeString(value)
	elseif kind == "table" then
		-- Leere Tabellen werden (wie HttpService:JSONEncode) als [] ausgegeben.
		if next(value) == nil or isArray(value) then
			local parts = table.create(#value)
			for index = 1, #value do
				parts[index] = encode(value[index], depth + 1)
			end
			return "[" .. table.concat(parts, ",") .. "]"
		end
		local keys = {}
		for key in value do
			table.insert(keys, tostring(key))
		end
		table.sort(keys)
		local parts = table.create(#keys)
		for index, key in ipairs(keys) do
			local item = value[key]
			if item == nil then
				item = value[tonumber(key)]
			end
			parts[index] = encodeString(key) .. ":" .. encode(item, depth + 1)
		end
		return "{" .. table.concat(parts, ",") .. "}"
	end
	error("canonicalJson: nicht unterstützter Typ " .. kind)
end

-- Body-Text für Requests und Signatur. nil bzw. leere Tabelle → "" (wie das Backend für leere Bodies).
function Crypto.canonicalJson(value: any): string
	if value == nil or (type(value) == "table" and next(value) == nil) or value == "" then
		return ""
	end
	return encode(value, 0)
end

-- X-Signature = hex(HMAC-SHA256(signingSecret, "${timestamp}.${nonce}.${METHOD}.${cleanPath}.${sha256(body)}"))
function Crypto.signRequest(signingSecret: string, timestamp: string, nonce: string, method: string, cleanPath: string, body: string): string
	local payload = table.concat({ timestamp, nonce, string.upper(method), cleanPath, Crypto.sha256Hex(body) }, ".")
	return Crypto.hmacSha256Hex(signingSecret, payload)
end

return Crypto
]=])
add("ServerScriptService/Headcraft/Backend/SyncManager", "ModuleScript", [=[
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
]=])
add("ServerScriptService/Headcraft/Backend/UpdateManager", "ModuleScript", [=[
--!strict
-- Versionsprüfung gegen das Backend (GET /projects/:projectId/version) und Meldung der installierten
-- Version (POST /projects/:projectId/version/report). Ein Pflicht-Update wird als Failed-Status und im Log
-- sichtbar, beendet den Server aber nicht eigenmächtig.

local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local UpdateManager = {
	Name = "UpdateManager",
	Dependencies = { "APIClient", "Authentication" },
}

local CHECK_INTERVAL = 1800

local framework: any
local running = true
local current = "1.0.0"
local latest: string? = nil
local minimum: string? = nil
local changelogUrl: string? = nil
local critical = false
local outdated = false
local updateRequired = false
local lastChecked = 0
local lastError: string? = nil

local function parseVersion(value: any): { number }?
	if type(value) ~= "string" then
		return nil
	end
	local major, minor, patch = string.match(value, "^v?(%d+)%.(%d+)%.(%d+)")
	if not major then
		return nil
	end
	return { tonumber(major) :: number, tonumber(minor) :: number, tonumber(patch) :: number }
end

local function compareVersions(left: string, right: string): number?
	local a, b = parseVersion(left), parseVersion(right)
	if not a or not b then
		return nil
	end
	for index = 1, 3 do
		if a[index] ~= b[index] then
			return a[index] < b[index] and -1 or 1
		end
	end
	return 0
end

local function field(source: any, ...: string): any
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

local function connected(): boolean
	local authentication = framework and framework:TryGetService("Authentication")
	return authentication ~= nil and authentication:IsConnected() == true
end

function UpdateManager:Init(currentFramework: any)
	framework = currentFramework
	current = tostring(currentFramework.Version or "1.0.0")
end

function UpdateManager:Start()
	local backend = type(framework.Config.Backend) == "table" and framework.Config.Backend or {}
	local httpOk, enabled = pcall(function()
		return HttpService.HttpEnabled
	end)
	if backend.Enabled ~= true or not httpOk or enabled ~= true then
		framework:SetServiceStatus(self.Name, "Disabled")
		return
	end
	while running do
		if connected() then
			self:CheckVersion()
			task.wait(CHECK_INTERVAL)
		else
			task.wait(15)
		end
	end
end

function UpdateManager:GetVersionInfo(): { [string]: any }
	return {
		current = current, latest = latest, minimum = minimum, changelogUrl = changelogUrl,
		critical = critical, outdated = outdated, updateRequired = updateRequired,
		lastChecked = lastChecked, lastError = lastError,
	}
end

function UpdateManager:CheckVersion(): boolean
	local client = framework:TryGetService("APIClient")
	if not client then
		return false
	end
	local ok, data, status = client:Request("GET", client:ProjectPath("/version?current=" .. HttpService:UrlEncode(current)), nil, { maxRetries = 1 })
	if not ok or type(data) ~= "table" then
		lastError = tostring(data)
		framework.Log:Warn("UpdateManager", "Versionscheck fehlgeschlagen", { reason = lastError, status = status })
		return false
	end
	local info = type(data.data) == "table" and data.data or data
	latest = field(info, "latest", "latestVersion", "frameworkVersion")
	minimum = field(info, "minimum", "minimumVersion", "minVersion")
	local url = field(info, "changelogUrl", "changelog")
	changelogUrl = type(url) == "string" and string.sub(url, 1, 500) or nil
	critical = field(info, "critical", "mandatory") == true
	lastChecked = os.time()
	lastError = nil

	local latestCmp = type(latest) == "string" and compareVersions(current, latest) or nil
	local minimumCmp = type(minimum) == "string" and compareVersions(current, minimum) or nil
	outdated = latestCmp ~= nil and latestCmp < 0
	updateRequired = (minimumCmp ~= nil and minimumCmp < 0) or (critical and outdated)
		or field(info, "compatible") == false

	if updateRequired then
		framework:SetServiceStatus(self.Name, "Failed")
		framework.Log:Error("UpdateManager", "Diese Version ist nicht mehr zulässig – bitte den Installer erneut ausführen.", {
			current = current, latest = latest, minimum = minimum,
		})
	else
		framework:SetServiceStatus(self.Name, "Ok")
		if outdated then
			framework.Log:Warn("UpdateManager", "Eine neuere Version ist verfügbar", { current = current, latest = latest })
		end
	end
	return true
end

-- Meldet Framework- und Modulversionen (installierte Version aus dem Installer-Attribut).
function UpdateManager:ReportVersion(): boolean
	local client = framework:TryGetService("APIClient")
	local authentication = framework:TryGetService("Authentication")
	if not client or not authentication then
		return false
	end
	local root = ServerScriptService:FindFirstChild("Headcraft")
	local modules = {}
	for name, state in pairs(framework:GetStatus()) do
		if type(state) == "string" then
			modules[name] = state
		end
	end
	local ok = client:Request("POST", client:ProjectPath("/version/report"), {
		serverId = authentication:GetServerId(),
		placeId = tostring(game.PlaceId),
		frameworkVersion = current,
		installedVersion = root and root:GetAttribute("HeadcraftVersion") or current,
		sharedVersion = require(ReplicatedStorage.Headcraft.Shared.Constants).Version,
		modules = modules,
	}, { maxRetries = 1 })
	return ok == true
end

function UpdateManager:Destroy()
	running = false
	framework = nil
end

return UpdateManager
]=])
add("ServerScriptService/Headcraft/Bootstrap", "Script", [=[
--!strict
local root = script.Parent

-- Als Paket (z. B. aus der Toolbox) liegt das Framework zunächst im Workspace.
-- Es startet erst, wenn der Ordner in ServerScriptService verschoben wurde.
if not script:IsDescendantOf(game:GetService("ServerScriptService")) then
	return
end

if root:GetAttribute("HeadcraftStarted") == true then
	return
end
root:SetAttribute("HeadcraftStarted", true)

local ok, FrameworkOrError = pcall(function()
	return require(root.Core.Framework)
end)
if not ok then
	warn("Headcraft: Framework konnte nicht geladen werden: " .. tostring(FrameworkOrError))
	return
end

local startOk, startError = pcall(FrameworkOrError.Start, FrameworkOrError)
if not startOk then
	warn("Headcraft: Start fehlgeschlagen: " .. tostring(startError))
end
]=])
add("ServerScriptService/Headcraft/Commands/CommandExecutor", "ModuleScript", [=[
--!nonstrict
-- Führt Commands serverseitig aus: Parsing, Rechte, Argumenttypen, pcall,
-- History, Admin-Log und CommandExecuted-Event. Client-Eingaben bleiben
-- überall untrusted und werden erneut geprüft.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Headcraft.Shared
local Constants = require(Shared.Constants)
local Ring = require(Shared.Utilities.Ring)
local Util = require(Shared.Utilities.Util)
local Maid = require(Shared.Utilities.Maid)

local CommandExecutor = {
	Name = "CommandExecutor",
	Dependencies = { "CommandParser", "TypeRegistry", "PermissionChecker", "CommandRegistry" },
}

local HISTORY_GLOBAL = 100
local HISTORY_USER = 20
local MAX_ARGS = 20
local MAX_TEXT = 500
local SOURCES = { Chat = true, UI = true, Console = true, Test = true }

local function hasPermissionRequirement(permission: any): boolean
	if permission == nil or permission == "" then
		return false
	end
	if type(permission) == "table" then
		return #permission > 0
	end
	return true
end

local framework: any
local maid: any
local globalHistory = Ring.new(HISTORY_GLOBAL)
local userHistory: { [number]: any } = {}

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

local function normalizeExecutorId(value: any): number?
	if typeof(value) == "Instance" and value:IsA("Player") then
		return value.UserId
	end
	if type(value) == "number" and value % 1 == 0 and value > 0 then
		return value
	end
	return nil
end

local function makeResult(success: boolean, message: string, data: any?): any
	return {
		success = success,
		message = Util.truncate(message, 500),
		data = data,
	}
end

local function recordHistory(executorId: number, commandName: string, rawText: string,
	success: boolean, message: string, source: string)
	local entry = {
		userId = executorId,
		commandName = commandName,
		rawText = rawText,
		success = success,
		message = message,
		source = source,
		timestamp = os.time(),
	}
	globalHistory:Push(entry)
	local ring = userHistory[executorId]
	if ring == nil then
		ring = Ring.new(HISTORY_USER)
		userHistory[executorId] = ring
	end
	ring:Push(entry)
end

local function writeLog(level: string, commandName: string, message: string, data: any)
	if framework == nil or type(framework.Log) ~= "table" or type(framework.Log.Write) ~= "function" then
		return
	end
	local ok, err = pcall(function()
		framework.Log:Write("Admin", level, commandName, Util.truncate(message, 400), data)
	end)
	if not ok and type(framework.Log.Warn) == "function" then
		pcall(function()
			framework.Log:Warn("CommandExecutor", "Admin-Log fehlgeschlagen", { error = tostring(err) })
		end)
	end
end

local function fireEvent(executorId: number, commandName: string, rawText: string,
	success: boolean, message: string)
	local eventService = getService("EventService")
	if eventService == nil or type(eventService.Fire) ~= "function" then
		return
	end
	pcall(function()
		eventService:Fire(Constants.Events.CommandExecuted, {
			userId = executorId,
			commandName = commandName,
			rawText = rawText,
			success = success,
			message = message,
		})
	end)
end

local function pushChatResult(player: Player?, success: boolean, message: string, alreadyReplied: boolean)
	if alreadyReplied or player == nil then
		return
	end
	local remote = getService("RemoteService")
	if remote == nil or type(remote.Push) ~= "function" then
		return
	end
	pcall(function()
		remote:Push(player, Constants.Channels.Toast, {
			kind = success and "success" or "error",
			title = "Command",
			message = Util.truncate(message, 400),
		})
	end)
end

function CommandExecutor:Init(currentFramework: any)
	framework = currentFramework
	maid = Maid.new()
	maid:Give(Players.PlayerRemoving:Connect(function(player: Player)
		userHistory[player.UserId] = nil
	end))
end

function CommandExecutor:Execute(executorValue: any, text: any, sourceValue: any): any
	local executorId = normalizeExecutorId(executorValue)
	if executorId == nil then
		return makeResult(false, "Ungültige Spielerkennung.")
	end
	if type(text) ~= "string" or #text == 0 or #text > MAX_TEXT then
		return makeResult(false, "Der Befehl ist ungültig oder zu lang.")
	end
	local source = (type(sourceValue) == "string" and SOURCES[sourceValue] == true) and sourceValue or "Console"

	local parser = getService("CommandParser")
	if parser == nil or type(parser.Parse) ~= "function" then
		return makeResult(false, "Das Befehlssystem ist noch nicht bereit.")
	end
	local parseOk, parsed = pcall(parser.Parse, parser, text)
	if not parseOk or type(parsed) ~= "table" or type(parsed.name) ~= "string" or parsed.name == "" then
		return makeResult(false, "Der Befehl konnte nicht gelesen werden.")
	end

	local registry = getService("CommandRegistry")
	if registry == nil or type(registry.Get) ~= "function" then
		return makeResult(false, "Das Befehlssystem ist noch nicht bereit.")
	end
	local lookupOk, definition = pcall(registry.Get, registry, parsed.name)
	if not lookupOk or type(definition) ~= "table" or type(definition.Run) ~= "function" then
		return makeResult(false, "Unbekannter Command: " .. parsed.name)
	end
	local commandName = type(definition.Name) == "string" and definition.Name or parsed.name

	-- Rechteprüfung ausschließlich serverseitig; ein fehlender Checker sperrt
	-- alle Commands mitPermission-Anforderung (fail closed).
	local checker = getService("PermissionChecker")
	if checker ~= nil and type(checker.CanExecuteCommand) == "function" then
		local checkOk, allowed, reason = pcall(checker.CanExecuteCommand, checker, executorId, definition)
		if not checkOk then
			return makeResult(false, "Die Berechtigung konnte nicht geprüft werden.")
		end
		if allowed ~= true then
			local message = type(reason) == "string" and reason or "Dir fehlt die Berechtigung für diesen Befehl."
			recordHistory(executorId, commandName, text, false, message, source)
			writeLog("Warn", commandName, message, { userId = executorId, source = source })
			fireEvent(executorId, commandName, text, false, message)
			return makeResult(false, message)
		end
	elseif hasPermissionRequirement(definition.Permission) then
		return makeResult(false, "Das Berechtigungssystem ist nicht verfügbar.")
	end

	local executorPlayer = Players:GetPlayerByUserId(executorId)
	local replies: { string } = {}
	local context = {
		Executor = executorPlayer,
		ExecutorId = executorId,
		Framework = framework,
		Source = source,
		PermissionChecker = checker,
		Reply = function(value: any)
			local message = tostring(value or "")
			table.insert(replies, message)
			if source ~= "Chat" then
				return
			end
			local remote = getService("RemoteService")
			if remote == nil or type(remote.Push) ~= "function" then
				return
			end
			pcall(function()
				remote:Push(executorPlayer, Constants.Channels.Toast, {
					kind = "info",
					title = "Command",
					message = Util.truncate(message, 400),
				})
			end)
		end,
	}

	-- Argumente nach Definition auflösen. Rest-Argumente werden zu einem
	-- String zusammengefügt (Anführungszeichen hat der Parser schon entfernt).
	local typeRegistry = getService("TypeRegistry")
	local rawArgs = type(parsed.rawArgs) == "table" and parsed.rawArgs or {}
	local argDefinitions = type(definition.Args) == "table" and definition.Args or {}
	if #argDefinitions > MAX_ARGS then
		return makeResult(false, "Dieser Command hat zu viele Argumente.")
	end

	local args: { [string]: any } = {}
	-- Token-Zeiger statt fester Position: Ein optionales Argument, dessen Token nicht zum Typ passt,
	-- wird übersprungen und das Token dem nächsten Argument überlassen
	-- (z. B. "ban Spieler Spam im Chat" → keine Dauer, Grund "Spam im Chat").
	local cursor = 1
	for index, argDef in ipairs(argDefinitions) do
		if type(argDef) == "table" and type(argDef.Name) == "string" and argDef.Name ~= "" then
			local raw = nil
			if argDef.Rest == true then
				local parts = {}
				for tokenIndex = cursor, #rawArgs do
					table.insert(parts, tostring(rawArgs[tokenIndex]))
				end
				if #parts > 0 then
					raw = table.concat(parts, " ")
				end
				cursor = #rawArgs + 1
			else
				raw = rawArgs[cursor]
				local hasLaterArgs = argDefinitions[index + 1] ~= nil
				if raw ~= nil and argDef.Required ~= true and hasLaterArgs and typeRegistry ~= nil then
					local optionalType = typeRegistry:Get(type(argDef.Type) == "string" and argDef.Type or "string")
					if optionalType ~= nil and type(optionalType.Parse) == "function" then
						local callOk, fits = pcall(optionalType.Parse, raw, context)
						if not callOk or fits ~= true then
							raw = nil -- passt nicht → Argument auslassen, Token bleibt für das nächste
						end
					end
				end
				if raw ~= nil then
					cursor += 1
				end
			end

			if raw == nil then
				if argDef.Required == true then
					local message = "Fehlendes Argument: " .. argDef.Name .. "."
					recordHistory(executorId, commandName, text, false, message, source)
					writeLog("Warn", commandName, message, { userId = executorId, source = source })
					fireEvent(executorId, commandName, text, false, message)
					return makeResult(false, message)
				end
				args[argDef.Name] = argDef.Default
				continue
			end

			local typeName = type(argDef.Type) == "string" and argDef.Type or "string"
			local argType = nil
			if typeRegistry ~= nil and type(typeRegistry.Get) == "function" then
				argType = typeRegistry:Get(typeName)
			end
			if argType == nil or type(argType.Parse) ~= "function" then
				local message = "Unbekannter Argumenttyp: " .. typeName
				recordHistory(executorId, commandName, text, false, message, source)
				writeLog("Error", commandName, message, { userId = executorId, source = source })
				fireEvent(executorId, commandName, text, false, message)
				return makeResult(false, message)
			end

			-- Typ-Funktionen haben die Signatur Parse(raw, context) (CONTRACT §7), kein Methodenaufruf.
			local callOk, parseOk, value = pcall(argType.Parse, raw, context)
			if not callOk then
				local message = "Argument " .. argDef.Name .. " konnte nicht gelesen werden."
				recordHistory(executorId, commandName, text, false, message, source)
				writeLog("Error", commandName, message, { userId = executorId, source = source, error = tostring(parseOk) })
				fireEvent(executorId, commandName, text, false, message)
				return makeResult(false, message)
			end
			if parseOk ~= true then
				local message = type(value) == "string" and value or ("Ungültiges Argument: " .. argDef.Name)
				recordHistory(executorId, commandName, text, false, message, source)
				writeLog("Warn", commandName, message, { userId = executorId, source = source })
				fireEvent(executorId, commandName, text, false, message)
				return makeResult(false, message)
			end
			args[argDef.Name] = value
		end
	end

	local runOk, success, message, data = pcall(definition.Run, context, args)
	if not runOk then
		local detail = "Command " .. commandName .. " ist fehlgeschlagen: " .. Util.truncate(tostring(success), 200)
		recordHistory(executorId, commandName, text, false, detail, source)
		writeLog("Error", commandName, detail, { userId = executorId, source = source, error = tostring(success) })
		fireEvent(executorId, commandName, text, false, detail)
		pushChatResult(source == "Chat" and executorPlayer or nil, false, detail, #replies > 0)
		return makeResult(false, detail)
	end

	local finalMessage = type(message) == "string" and message
		or (success == true and "Command ausgeführt." or "Der Command wurde abgelehnt.")
	finalMessage = Util.truncate(finalMessage, 500)
	recordHistory(executorId, commandName, text, success == true, finalMessage, source)
	writeLog(success == true and "Info" or "Warn", commandName, finalMessage, { userId = executorId, source = source })
	fireEvent(executorId, commandName, text, success == true, finalMessage)
	pushChatResult(source == "Chat" and executorPlayer or nil, success == true, finalMessage, #replies > 0)
	return makeResult(success == true, finalMessage, data)
end

function CommandExecutor:GetHistory(limit: number?): { any }
	local values = globalHistory:ToArray(true)
	if type(limit) == "number" then
		local count = math.clamp(math.floor(limit), 0, HISTORY_GLOBAL)
		while #values > count do
			table.remove(values)
		end
	end
	return values
end

function CommandExecutor:GetUserHistory(userId: number, limit: number?): { any }
	if type(userId) ~= "number" then
		return {}
	end
	local ring = userHistory[userId]
	if ring == nil then
		return {}
	end
	local values = ring:ToArray(true)
	if type(limit) == "number" then
		local count = math.clamp(math.floor(limit), 0, HISTORY_USER)
		while #values > count do
			table.remove(values)
		end
	end
	return values
end

function CommandExecutor:Destroy()
	if maid ~= nil then
		maid:Clean()
	end
	table.clear(userHistory)
	globalHistory:Clear()
	framework = nil
end

return CommandExecutor
]=])
add("ServerScriptService/Headcraft/Commands/CommandParser", "ModuleScript", [=[
--!strict
-- CommandParser: zerlegt Befehlstexte in Name und Argumente.
-- Die Tokenisierung arbeitet bytegenau: UTF-8-Sequenzen bleiben erhalten und
-- ungültige Bytes vom Client erzeugen keinen Fehler (kein utf8.codes).

local CommandParser = {
	Name = "CommandParser",
	Dependencies = {},
}

type ParsedCommand = {
	name: string,
	rawArgs: { string },
}

local DEFAULT_PREFIX = ";"
local MAX_PREFIX = 8
local MAX_TEXT = 500
local MAX_TOKENS = 50

local framework: any = nil
local fallbackPrefix: string = DEFAULT_PREFIX

local function trim(value: string): string
	return (string.gsub(value, "^%s*(.-)%s*$", "%1"))
end

local function isWhitespace(byte: number): boolean
	return byte == 0x20 or (byte >= 0x09 and byte <= 0x0D)
end

-- Bytes statt Codepoints: 0x22 (") und 0x5C (\) kommen in UTF-8-
-- Fortsetzungsbytes (0x80..0xBF) nie vor, die Erkennung bleibt also korrekt.
local function tokenize(text: string): { string }
	local tokens: { string } = {}
	local buffer: { string } = {}
	local quoted = false
	local escaped = false
	local hasContent = false

	local function finishToken()
		if hasContent then
			table.insert(tokens, table.concat(buffer))
			table.clear(buffer)
			hasContent = false
		end
	end

	local length = #text
	if length > MAX_TEXT then
		return tokens
	end
	local index = 1
	while index <= length do
		if #tokens >= MAX_TOKENS then
			break
		end
		local byte = string.byte(text, index)
		if escaped then
			table.insert(buffer, string.sub(text, index, index))
			escaped = false
			hasContent = true
		elseif byte == 0x5C then
			escaped = true
			hasContent = true
		elseif byte == 0x22 then
			quoted = not quoted
			hasContent = true
		elseif not quoted and isWhitespace(byte) then
			finishToken()
		else
			table.insert(buffer, string.sub(text, index, index))
			hasContent = true
		end
		index += 1
	end
	if escaped then
		table.insert(buffer, "\\")
		hasContent = true
	end
	finishToken()
	return tokens
end

function CommandParser:Init(currentFramework: any)
	framework = currentFramework
end

-- Präfix wird bei jedem Aufruf gelesen, damit eine Änderung über
-- Framework:ApplyRemoteConfig sofort wirkt.
function CommandParser:GetPrefix(): string
	if framework ~= nil and type(framework.Config) == "table" then
		local admin = framework.Config.Admin
		if type(admin) == "table" and type(admin.Prefix) == "string" then
			local value = admin.Prefix
			if #value >= 1 and #value <= MAX_PREFIX then
				fallbackPrefix = value
			end
		end
	end
	return fallbackPrefix
end

function CommandParser:SetPrefix(value: any): boolean
	if type(value) ~= "string" or #value < 1 or #value > MAX_PREFIX then
		return false
	end
	fallbackPrefix = value
	if framework ~= nil and type(framework.Config) == "table" then
		local admin = framework.Config.Admin
		if type(admin) == "table" then
			admin.Prefix = value
		end
	end
	return true
end

function CommandParser:HasPrefix(text: string): boolean
	if type(text) ~= "string" then
		return false
	end
	local prefix = self:GetPrefix()
	if prefix == "" then
		return false
	end
	return string.sub(trim(text), 1, #prefix) == prefix
end

-- Präfix ist optional: UI-Konsolen senden ohne Präfix, Chat mit Präfix.
function CommandParser:Parse(text: string): ParsedCommand?
	if type(text) ~= "string" or #text > MAX_TEXT then
		return nil
	end
	local body = trim(text)
	if body == "" then
		return nil
	end
	local prefix = self:GetPrefix()
	if prefix ~= "" and string.sub(body, 1, #prefix) == prefix then
		body = string.sub(body, #prefix + 1)
	end
	local tokens = tokenize(body)
	local name = tokens[1]
	if name == nil or name == "" then
		return nil
	end
	table.remove(tokens, 1)
	return { name = string.lower(name), rawArgs = tokens }
end

function CommandParser:Tokenize(text: string): { string }
	if type(text) ~= "string" then
		return {}
	end
	return tokenize(text)
end

return CommandParser
]=])
return "ok"
