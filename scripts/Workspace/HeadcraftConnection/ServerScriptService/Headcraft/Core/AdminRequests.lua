--!nonstrict
-- AdminRequests: registriert die Request-Aktionen der Admin-Oberfläche
-- (GetBootstrap, GetOverview, GetPlayers, GetRoles, GetLogs, GetSettings,
-- UpdateSetting) und pflegt den Activity-Feed. Alle Aktionen laufen über
-- RemoteService, damit Validierung, Rate-Limits und Permission-Gate greifen.

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Headcraft.Shared
local Constants = require(Shared.Constants)
local Ring = require(Shared.Utilities.Ring)
local Util = require(Shared.Utilities.Util)
local Maid = require(Shared.Utilities.Maid)

local AdminRequests = {
	Name = "AdminRequests",
	Dependencies = {},
}

local ACTIVITY_CAPACITY = 200
local OVERVIEW_ACTIVITY_LIMIT = 30
local DETECTION_WINDOW_SECONDS = 3600
local SETTINGS_STORE = "Headcraft_Settings"
local SETTINGS_KEY = "Overrides"

-- Nur diese Pfade dürfen über die UI geändert werden.
local SETTINGS: { [string]: any } = {
	["AntiCheat.Enabled"] = { type = "boolean", antiCheat = true },
	["AntiCheat.DetectionMode"] = { type = "enum", values = { Monitor = true, Enforce = true }, antiCheat = true },
	["AntiCheat.AutomaticActions"] = { type = "boolean", antiCheat = true },
	["AntiCheat.Thresholds.Log"] = { type = "number", min = 0, max = 10000, antiCheat = true },
	["AntiCheat.Thresholds.NotifyAdmin"] = { type = "number", min = 0, max = 10000, antiCheat = true },
	["AntiCheat.Thresholds.Warn"] = { type = "number", min = 0, max = 10000, antiCheat = true },
	["AntiCheat.Thresholds.Kick"] = { type = "number", min = 0, max = 10000, antiCheat = true },
	["AntiCheat.Thresholds.TempBan"] = { type = "number", min = 0, max = 10000, antiCheat = true },
	["AntiCheat.Thresholds.Ban"] = { type = "number", min = 0, max = 10000, antiCheat = true },
	["Admin.Enabled"] = { type = "boolean" },
	["Admin.Prefix"] = { type = "string", minLength = 1, maxLength = 5 },
	["Interface.Enabled"] = { type = "boolean" },
	["Interface.Theme"] = { type = "enum", values = { Dark = true, Light = true } },
	["Logging.Level"] = { type = "enum", values = { Debug = true, Info = true, Warn = true, Error = true } },
	["Backend.Enabled"] = { type = "boolean" },
}

local framework: any
local maid: any

local function setPath(root: any, path: string, value: any)
	local parts = string.split(path, ".")
	local node = root
	for index = 1, #parts - 1 do
		local key = parts[index]
		if type(node[key]) ~= "table" then
			node[key] = {}
		end
		node = node[key]
	end
	node[parts[#parts]] = value
end

local function validateSetting(path: string, value: any): (boolean, string?)
	local spec = SETTINGS[path]
	if spec == nil then
		return false, "Dieser Einstellungspfad ist nicht erlaubt."
	end
	if spec.type == "boolean" then
		if type(value) ~= "boolean" then
			return false, "Für diesen Pfad wird ein Boolean erwartet."
		end
	elseif spec.type == "string" then
		if type(value) ~= "string" then
			return false, "Für diesen Pfad wird ein Text erwartet."
		end
		if spec.minLength ~= nil and #value < spec.minLength then
			return false, "Der Text ist zu kurz."
		end
		if spec.maxLength ~= nil and #value > spec.maxLength then
			return false, "Der Text ist zu lang."
		end
	elseif spec.type == "number" then
		if type(value) ~= "number" or value ~= value then
			return false, "Für diesen Pfad wird eine Zahl erwartet."
		end
		if spec.min ~= nil and value < spec.min then
			return false, "Die Zahl ist zu klein."
		end
		if spec.max ~= nil and value > spec.max then
			return false, "Die Zahl ist zu groß."
		end
	elseif spec.type == "enum" then
		if type(value) ~= "string" or not spec.values[value] then
			return false, "Ungültiger Wert für diesen Pfad."
		end
	else
		return false, "Unbekannter Einstellungstyp."
	end
	return true
end

function AdminRequests:Init(currentFramework: any)
	framework = currentFramework
	maid = Maid.new()
	self._activity = Ring.new(ACTIVITY_CAPACITY)
	self._overrides = {}
	self._startTime = os.time()
end

function AdminRequests:Start()
	self:_loadSettings()
	self:_connectActivity()

	local remote = framework and framework:TryGetService("RemoteService")
	if remote == nil then
		framework.Log:Warn("AdminRequests", "RemoteService fehlt – Admin-Anfragen sind deaktiviert.")
		return
	end

	remote:OnRequest("GetBootstrap", nil, function(player: Player)
		return self:_getBootstrap(player)
	end)
	remote:OnRequest("GetOverview", Constants.Permissions.AdminPanel, function(player: Player)
		return self:_getOverview(player)
	end)
	remote:OnRequest("GetPlayers", Constants.Permissions.AdminPanel, function(player: Player)
		return self:_getPlayers(player)
	end)
	remote:OnRequest("GetRoles", Constants.Permissions.AdminPanel, function(player: Player)
		return self:_getRoles(player)
	end)
	remote:OnRequest("GetLogs", Constants.Permissions.LogsView, function(player: Player, args: any)
		return self:_getLogs(player, args)
	end)
	remote:OnRequest("GetSettings", Constants.Permissions.AdminPanel, function(player: Player)
		return self:_getSettings(player)
	end)
	remote:OnRequest("UpdateSetting", Constants.Permissions.ServerManage, function(player: Player, args: any)
		return self:_updateSetting(player, args)
	end)
	remote:OnRequest("GetPremium", Constants.Permissions.AdminPanel, function(player: Player)
		return self:_getPremium(player)
	end)
	remote:OnRequest("PromptPremium", Constants.Permissions.AdminPanel, function(player: Player, args: any)
		return self:_promptPremium(player, args)
	end)
end

function AdminRequests:_loadSettings()
	local dataService = framework and framework:TryGetService("DataService")
	if dataService == nil then
		return
	end
	local success, fetchOk, stored = pcall(function()
		return dataService:Get(SETTINGS_STORE, SETTINGS_KEY)
	end)
	if not success or not fetchOk or type(stored) ~= "table" then
		return
	end
	for path, value in pairs(stored) do
		if type(path) == "string" then
			local valid = validateSetting(path, value)
			if valid then
				setPath(framework.Config, path, value)
				self._overrides[path] = value
			end
		end
	end
end

function AdminRequests:_saveSettings()
	local dataService = framework and framework:TryGetService("DataService")
	if dataService == nil then
		return
	end
	local success, saved = pcall(function()
		return dataService:Set(SETTINGS_STORE, SETTINGS_KEY, Util.deepCopy(self._overrides))
	end)
	if (not success or saved ~= true) and framework ~= nil then
		framework.Log:Warn("AdminRequests", "Einstellungen konnten nicht gespeichert werden.")
	end
end

function AdminRequests:_playerLabel(userId: number): string
	local player = Players:GetPlayerByUserId(userId)
	if player ~= nil then
		return player.Name
	end
	return "UserId " .. tostring(userId)
end

function AdminRequests:_recordActivity(kind: string, message: string, userId: number?)
	local item = {
		Id = HttpService:GenerateGUID(false),
		Kind = kind,
		Message = Util.truncate(message, 300),
		Timestamp = os.time(),
		UserId = userId,
	}
	self._activity:Push(item)

	local remote = framework and framework:TryGetService("RemoteService")
	if remote ~= nil then
		remote:PushToPermission(Constants.Permissions.AdminPanel, Constants.Channels.Activity, item)
	end
end

function AdminRequests:_connectActivity()
	local eventService = framework and framework:TryGetService("EventService")
	if eventService == nil then
		return
	end

	maid:Give(eventService:Connect(Constants.Events.PlayerJoined, function(payload: any)
		if type(payload) ~= "table" then
			return
		end
		local name = type(payload.name) == "string" and payload.name or ("UserId " .. tostring(payload.userId))
		self:_recordActivity("Join", name .. " ist dem Server beigetreten.", payload.userId)
	end))

	maid:Give(eventService:Connect(Constants.Events.PlayerLeft, function(payload: any)
		if type(payload) ~= "table" then
			return
		end
		local name = type(payload.name) == "string" and payload.name or ("UserId " .. tostring(payload.userId))
		local duration = Util.formatDuration(tonumber(payload.sessionSeconds) or 0)
		self:_recordActivity("Leave", name .. " hat den Server verlassen (" .. duration .. ").", payload.userId)
	end))

	maid:Give(eventService:Connect(Constants.Events.ModerationAction, function(payload: any)
		if type(payload) ~= "table" or type(payload.action) ~= "table" then
			return
		end
		local action = payload.action
		local kind = type(action.Type) == "string" and action.Type or "Aktion"
		local reason = type(action.Reason) == "string" and action.Reason or "Kein Grund angegeben."
		local userId = tonumber(action.UserId)
		self:_recordActivity(
			"Moderation",
			string.format("%s gegen %s: %s", kind, userId ~= nil and self:_playerLabel(userId) or "unbekannt", reason),
			userId
		)
	end))

	maid:Give(eventService:Connect(Constants.Events.Detection, function(payload: any)
		if type(payload) ~= "table" or type(payload.detection) ~= "table" then
			return
		end
		local detection = payload.detection
		local userId = tonumber(detection.UserId)
		self:_recordActivity(
			"Detection",
			string.format(
				"Anti-Cheat: %s bei %s (%s)",
				tostring(detection.Category),
				userId ~= nil and self:_playerLabel(userId) or "unbekannt",
				tostring(detection.Severity)
			),
			userId
		)
	end))

	maid:Give(eventService:Connect(Constants.Events.CommandExecuted, function(payload: any)
		if type(payload) ~= "table" then
			return
		end
		local userId = tonumber(payload.userId)
		local status = payload.success == true and "erfolgreich" or "fehlgeschlagen"
		self:_recordActivity(
			"Command",
			string.format(
				"%s hat den Befehl „%s“ ausgeführt (%s).",
				userId ~= nil and self:_playerLabel(userId) or "Unbekannt",
				tostring(payload.commandName),
				status
			),
			userId
		)
	end))
end

function AdminRequests:_getBootstrap(player: Player): any
	local permissionService = framework and framework:TryGetService("PermissionService")
	local rank = { Name = "Player", Priority = 0, Color = "#9CA3AF" }
	local permissions = {}
	local isAdmin = false

	if permissionService ~= nil then
		local success, result = pcall(function()
			return permissionService:GetRank(player.UserId)
		end)
		if success and type(result) == "table" then
			rank = result
		end
		local permissionsSuccess, resolved = pcall(function()
			return permissionService:GetPermissions(player.UserId)
		end)
		if permissionsSuccess and type(resolved) == "table" then
			permissions = resolved
		end
		local adminSuccess, allowed = pcall(function()
			return permissionService:Has(player.UserId, Constants.Permissions.AdminPanel)
		end)
		isAdmin = adminSuccess and allowed == true
	end

	local config = framework.Config or {}
	local theme = "Dark"
	local prefix = ";"
	if type(config.Interface) == "table" and type(config.Interface.Theme) == "string" then
		theme = config.Interface.Theme
	end
	if type(config.Admin) == "table" and type(config.Admin.Prefix) == "string" then
		prefix = config.Admin.Prefix
	end

	return {
		isAdmin = isAdmin,
		rank = rank.Name,
		rankPriority = rank.Priority,
		rankColor = rank.Color,
		permissions = permissions,
		theme = theme,
		prefix = prefix,
		version = Constants.Version,
	}
end

function AdminRequests:_getOverview(player: Player): any
	local playerService = framework and framework:TryGetService("PlayerService")
	local permissionService = framework and framework:TryGetService("PermissionService")
	local riskManager = framework and framework:TryGetService("RiskManager")

	local sessions = {}
	if playerService ~= nil then
		local success, result = pcall(function()
			return playerService:GetSessions()
		end)
		if success and type(result) == "table" then
			sessions = result
		end
	end

	local moderatorsOnline = {}
	for _, session in ipairs(sessions) do
		local isModerator = false
		if permissionService ~= nil then
			local success, allowed = pcall(function()
				return permissionService:Has(session.userId, Constants.Permissions.AdminPanel)
			end)
			isModerator = success and allowed == true
		end
		if isModerator then
			local rankName = "Player"
			if permissionService ~= nil then
				local rankSuccess, rank = pcall(function()
					return permissionService:GetRank(session.userId)
				end)
				if rankSuccess and type(rank) == "table" then
					rankName = rank.Name
				end
			end
			table.insert(moderatorsOnline, {
				userId = session.userId,
				name = session.name,
				displayName = session.displayName,
				rank = rankName,
			})
		end
	end

	local detectionsLastHour = 0
	local detectionManager = framework and framework:TryGetService("DetectionManager")
	if detectionManager ~= nil and type(detectionManager.GetRecent) == "function" then
		local success, recent = pcall(function()
			return detectionManager:GetRecent(1000)
		end)
		if success and type(recent) == "table" then
			local cutoff = os.time() - DETECTION_WINDOW_SECONDS
			for _, detection in ipairs(recent) do
				if type(detection) == "table" and type(detection.Timestamp) == "number" and detection.Timestamp >= cutoff then
					detectionsLastHour += 1
				end
			end
		end
	end

	local recentActivity = {}
	for _, item in ipairs(self._activity:ToArray(true)) do
		if #recentActivity >= OVERVIEW_ACTIVITY_LIMIT then
			break
		end
		table.insert(recentActivity, item)
	end

	local fps = nil
	local fpsSuccess, physicsFps = pcall(function()
		return Workspace:GetRealPhysicsFPS()
	end)
	if fpsSuccess and type(physicsFps) == "number" then
		fps = math.floor(physicsFps + 0.5)
	end

	return {
		server = {
			jobId = game.JobId,
			placeId = game.PlaceId,
			uptime = math.max(0, os.time() - self._startTime),
			players = #Players:GetPlayers(),
			maxPlayers = Players.MaxPlayers,
			fps = fps,
		},
		moderatorsOnline = moderatorsOnline,
		detectionsLastHour = detectionsLastHour,
		recentActivity = recentActivity,
		riskScoresKnown = riskManager ~= nil,
	}
end

function AdminRequests:_getPlayers(player: Player): any
	local playerService = framework and framework:TryGetService("PlayerService")
	local permissionService = framework and framework:TryGetService("PermissionService")
	local riskManager = framework and framework:TryGetService("RiskManager")

	local sessions = {}
	if playerService ~= nil then
		local success, result = pcall(function()
			return playerService:GetSessions()
		end)
		if success and type(result) == "table" then
			sessions = result
		end
	end

	local list = {}
	for _, session in ipairs(sessions) do
		local rankName = "Player"
		local rankPriority = 0
		local rankColor = "#9CA3AF"
		if permissionService ~= nil then
			local success, rank = pcall(function()
				return permissionService:GetRank(session.userId)
			end)
			if success and type(rank) == "table" then
				rankName = rank.Name
				rankPriority = rank.Priority
				rankColor = rank.Color
			end
		end

		local riskScore = 0
		if riskManager ~= nil and type(riskManager.Get) == "function" then
			local success, score = pcall(function()
				return riskManager:Get(session.userId)
			end)
			if success and type(score) == "number" then
				riskScore = score
			end
		end

		table.insert(list, {
			userId = session.userId,
			name = session.name,
			displayName = session.displayName,
			joinedAt = session.joinedAt,
			accountAge = session.accountAge,
			ping = session.ping,
			frozen = session.frozen,
			muted = session.muted,
			rank = rankName,
			rankPriority = rankPriority,
			rankColor = rankColor,
			riskScore = riskScore,
		})
	end

	return list
end

function AdminRequests:_getRoles(player: Player): any
	local permissionService = framework and framework:TryGetService("PermissionService")
	if permissionService == nil then
		return { roles = {}, assignments = {} }
	end
	local rolesSuccess, roles = pcall(function()
		return permissionService:GetRoles()
	end)
	local assignmentsSuccess, assignments = pcall(function()
		return permissionService:GetAssignments()
	end)
	return {
		roles = rolesSuccess and roles or {},
		assignments = assignmentsSuccess and assignments or {},
	}
end

function AdminRequests:_getLogs(player: Player, args: any): any
	if args ~= nil and type(args) ~= "table" then
		return { ok = false, error = "Ungültige Argumente." }
	end
	args = args or {}

	local kind = args.kind
	if kind == nil then
		kind = "Admin"
	end
	if kind ~= "Admin" and kind ~= "Security" and kind ~= "System" then
		return { ok = false, error = "Unbekannte Log-Kategorie." }
	end

	local limit = args.limit
	if limit == nil then
		limit = 100
	end
	if type(limit) ~= "number" or limit % 1 ~= 0 or limit < 1 or limit > 500 then
		return { ok = false, error = "Das Limit muss zwischen 1 und 500 liegen." }
	end

	local entries = {}
	if framework ~= nil and framework.Log ~= nil then
		entries = framework.Log:Get(kind, limit)
	end
	return { kind = kind, entries = entries }
end

function AdminRequests:_getSettings(player: Player): any
	local config = framework.Config or {}

	local antiCheat = type(config.AntiCheat) == "table" and config.AntiCheat or {}
	local admin = type(config.Admin) == "table" and config.Admin or {}
	local interface = type(config.Interface) == "table" and config.Interface or {}
	local logging = type(config.Logging) == "table" and config.Logging or {}

	local status = {}
	local statusSuccess, result = pcall(function()
		return framework:GetStatus()
	end)
	if statusSuccess and type(result) == "table" then
		status = result
	end

	local backendStatus = nil
	for _, name in ipairs({ "Backend", "SyncManager", "Authentication", "APIClient" }) do
		local service = framework:TryGetService(name)
		if service ~= nil and type(service.GetStatus) == "function" then
			local success, value = pcall(function()
				return service:GetStatus()
			end)
			if success and type(value) == "table" then
				backendStatus = value
				break
			end
		end
	end

	return {
		framework = {
			version = Constants.Version,
			started = framework.Started == true,
			status = status,
		},
		antiCheat = {
			enabled = antiCheat.Enabled ~= false,
			mode = antiCheat.DetectionMode or "Monitor",
			automaticActions = antiCheat.AutomaticActions == true,
			thresholds = antiCheat.Thresholds or {},
		},
		admin = {
			enabled = admin.Enabled ~= false,
			prefix = admin.Prefix or ";",
		},
		interface = {
			enabled = interface.Enabled ~= false,
			theme = interface.Theme or "Dark",
		},
		logging = {
			level = logging.Level or "Info",
			maxEntries = logging.MaxEntries or 1000,
		},
		backend = backendStatus or { connected = false, queueSizes = {} },
		premium = self:_getPremium(player),
		overrides = Util.deepCopy(self._overrides),
	}
end

function AdminRequests:_getPremium(player: Player): any
	local premium = framework and framework:TryGetService("PremiumService")
	if premium == nil then
		return { available = false, features = {} }
	end
	local ok, status = pcall(premium.GetStatus, premium)
	if not ok or type(status) ~= "table" then
		return { available = false, features = {} }
	end
	status.available = true
	status.isOwner = status.ownerId ~= nil and player.UserId == status.ownerId
	return status
end

function AdminRequests:_promptPremium(player: Player, args: any): any
	if type(args) ~= "table" or type(args.feature) ~= "string" or #args.feature > 40 then
		return { ok = false, error = "Ungültige Premium-Funktion." }
	end
	local premium = framework and framework:TryGetService("PremiumService")
	if premium == nil then
		return { ok = false, error = "PremiumService ist nicht verfügbar." }
	end
	local opened, message = premium:Prompt(player, args.feature)
	if not opened then
		return { ok = false, error = message }
	end
	return { message = message }
end

function AdminRequests:_updateSetting(player: Player, args: any): any
	if type(args) ~= "table" then
		return { ok = false, error = "Ungültige Argumente." }
	end
	local path = args.path
	if type(path) ~= "string" or #path == 0 or #path > 64 then
		return { ok = false, error = "Ungültiger Einstellungspfad." }
	end
	local spec = SETTINGS[path]
	if spec == nil then
		return { ok = false, error = "Dieser Einstellungspfad ist nicht erlaubt." }
	end

	if spec.antiCheat then
		local permissionService = framework and framework:TryGetService("PermissionService")
		local allowed = false
		if permissionService ~= nil then
			local success, result = pcall(function()
				return permissionService:Has(player.UserId, Constants.Permissions.AntiCheatManage)
			end)
			allowed = success and result == true
		end
		if not allowed then
			return { ok = false, error = "Für Anti-Cheat-Einstellungen fehlt dir AntiCheat.Manage." }
		end
	end

	local valid, err = validateSetting(path, args.value)
	if not valid then
		return { ok = false, error = err or "Ungültiger Wert." }
	end

	-- Enforce und automatische Aktionen sind Headcraft Premium (Anti-Cheat Enforce).
	local wantsEnforce = (path == "AntiCheat.DetectionMode" and args.value == "Enforce")
		or (path == "AntiCheat.AutomaticActions" and args.value == true)
	if wantsEnforce then
		local premium = framework:TryGetService("PremiumService")
		if premium == nil or not premium:Has("AntiCheatEnforce") then
			return { ok = false, error = premium and premium:LockedMessage("AntiCheatEnforce") or "Premium ist nicht verfügbar." }
		end
	end
	if path == "AntiCheat.DetectionMode" then
		local manager = framework:TryGetService("DetectionManager")
		if manager ~= nil and type(manager.SetMode) == "function" then
			pcall(manager.SetMode, manager, args.value)
		end
	end

	setPath(framework.Config, path, args.value)
	self._overrides[path] = args.value
	self:_saveSettings()

	local eventService = framework and framework:TryGetService("EventService")
	if eventService ~= nil then
		eventService:Fire(Constants.Events.ConfigChanged, { path = path, value = args.value })
	end

	return { path = path, value = args.value }
end

function AdminRequests:Destroy()
	if maid ~= nil then
		maid:Clean()
	end
	if self._activity ~= nil then
		self._activity:Clear()
	end
end

return AdminRequests
