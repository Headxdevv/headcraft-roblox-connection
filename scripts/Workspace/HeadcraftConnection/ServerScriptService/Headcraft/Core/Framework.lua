--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local root = script.Parent.Parent
local sharedRoot = ReplicatedStorage:FindFirstChild("Headcraft")
local sharedInstance = sharedRoot and sharedRoot:FindFirstChild("Shared")
if not sharedInstance then
	error("Headcraft.Shared wurde nicht gefunden. Bitte das Rojo-Projekt synchronisieren.")
end
local shared: Instance = sharedInstance

local function requireShared(name: string): any
	local moduleScript: Instance? = shared
	for segment in string.gmatch(name, "[^/]+") do
		moduleScript = moduleScript and moduleScript:FindFirstChild(segment)
	end
	if not moduleScript or not moduleScript:IsA("ModuleScript") then
		error("Shared-Modul fehlt: " .. name)
	end
	return require(moduleScript)
end

local Constants = requireShared("Constants")
local Util = requireShared("Utilities/Util")
local LogModule = requireShared("Utilities/Log")

local configModule = root:FindFirstChild("Configuration")
if not configModule or not configModule:IsA("ModuleScript") then
	error("Server-Konfiguration fehlt: ServerScriptService.Headcraft.Configuration")
end

local ServerConfig = require(configModule)
local ClientConfig = requireShared("Configuration")
local Config = Util.deepMerge(ClientConfig, ServerConfig)

local maxEntries = 1000
if type(Config.Logging) == "table" and type(Config.Logging.MaxEntries) == "number" then
	maxEntries = math.clamp(math.floor(Config.Logging.MaxEntries), 1, 10000)
end

local Framework: any = {
	Version = Constants.Version,
	Started = false,
	Config = Config,
	Log = LogModule.new(maxEntries),
	_services = {},
	_status = {},
	_groups = {},
	_loader = nil,
}

function Framework:GetService(name: string): any
	if type(name) ~= "string" or name == "" then
		error("GetService erwartet einen nicht leeren Service-Namen.")
	end
	local service = self._services[name]
	if service == nil then
		error("Unbekannter Service: " .. name)
	end
	return service
end

function Framework:TryGetService(name: string): any?
	if type(name) ~= "string" or name == "" then
		return nil
	end
	return self._services[name]
end

function Framework:RegisterService(name: string, service: any, group: string?)
	if type(name) ~= "string" or name == "" or type(service) ~= "table" then
		error("RegisterService erwartet einen Namen und eine Service-Tabelle.")
	end
	self._services[name] = service
	if type(group) == "string" then
		self._groups[name] = group
	end
	if self._status[name] == nil then
		self._status[name] = "Ok"
	end
end

function Framework:SetServiceStatus(name: string, status: string)
	if type(name) ~= "string" or name == "" then
		return
	end
	local allowed = { Ok = true, Failed = true, Disabled = true }
	if allowed[status] ~= true then
		return
	end
	self._status[name] = status
end

function Framework:GetStatus(): { [string]: any }
	local result: { [string]: any } = {}
	for name, status in pairs(self._status) do
		result[name] = status
	end
	for name, service in pairs(self._services) do
		if self._groups[name] == "Backend" and type(service.GetStatus) == "function" then
			local ok, status = pcall(service.GetStatus, service)
			if ok and type(status) == "table" then
				result.Backend = Util.deepMerge(result.Backend or {}, status)
			end
		end
	end
	return result
end

function Framework:_notifyConfigChanged(path: string, value: any)
	local eventService = self:TryGetService("EventService")
	if eventService and type(eventService.Fire) == "function" then
		local ok, err = pcall(eventService.Fire, eventService, "ConfigChanged", { path = path, value = value })
		if not ok then
			self.Log:Warn("Framework", "ConfigChanged konnte nicht gefeuert werden", { error = tostring(err) })
		end
	end
end

local ALLOWED_THRESHOLDS = { Ban = true, TempBan = true, Kick = true, Warn = true, NotifyAdmin = true, Log = true }
local ALLOWED_ACTIONS = ALLOWED_THRESHOLDS
local ALLOWED_MODULES = {
	Speed = true, Fly = true, Noclip = true, Teleport = true, Jump = true, Humanoid = true,
	Physics = true, Remote = true, Tool = true, Character = true, Pattern = true, Instance = true,
}

function Framework:ApplyRemoteConfig(partial: any): boolean
	if type(partial) ~= "table" then
		return false
	end
	local changed = 0

	local function applyAntiCheat(values: any)
		if type(values) ~= "table" or type(Config.AntiCheat) ~= "table" then
			return
		end
		local target = Config.AntiCheat
		if type(values.Enabled) == "boolean" then
			target.Enabled = values.Enabled
			changed += 1
			self:_notifyConfigChanged("AntiCheat.Enabled", values.Enabled)
		end
		if values.DetectionMode == "Monitor" or values.DetectionMode == "Enforce" then
			target.DetectionMode = values.DetectionMode
			changed += 1
			self:_notifyConfigChanged("AntiCheat.DetectionMode", values.DetectionMode)
		end
		if type(values.AutomaticActions) == "boolean" then
			target.AutomaticActions = values.AutomaticActions
			changed += 1
			self:_notifyConfigChanged("AntiCheat.AutomaticActions", values.AutomaticActions)
		end
		if type(values.RiskDecayPerMinute) == "number" and values.RiskDecayPerMinute >= 0 and values.RiskDecayPerMinute <= 100 then
			target.RiskDecayPerMinute = values.RiskDecayPerMinute
			changed += 1
			self:_notifyConfigChanged("AntiCheat.RiskDecayPerMinute", values.RiskDecayPerMinute)
		end
		if type(values.Thresholds) == "table" and type(target.Thresholds) == "table" then
			for key, value in pairs(values.Thresholds) do
				if ALLOWED_THRESHOLDS[key] == true and type(value) == "number" and value >= 0 and value <= 100000 then
					target.Thresholds[key] = value
					changed += 1
					self:_notifyConfigChanged("AntiCheat.Thresholds." .. key, value)
				end
			end
		end
		if type(values.Actions) == "table" and type(target.Actions) == "table" then
			for key, action in pairs(values.Actions) do
				if ALLOWED_ACTIONS[key] == true and type(action) == "table" and type(target.Actions[key]) == "table" then
					local destination = target.Actions[key]
					if type(action.CooldownSeconds) == "number" and action.CooldownSeconds >= 5 and action.CooldownSeconds <= 3600 then
						destination.CooldownSeconds = action.CooldownSeconds
						changed += 1
						self:_notifyConfigChanged("AntiCheat.Actions." .. key .. ".CooldownSeconds", action.CooldownSeconds)
					end
					if type(action.DurationSeconds) == "number" and action.DurationSeconds >= 60 and action.DurationSeconds <= 2592000 then
						destination.DurationSeconds = action.DurationSeconds
						changed += 1
						self:_notifyConfigChanged("AntiCheat.Actions." .. key .. ".DurationSeconds", action.DurationSeconds)
					end
					if type(action.Enabled) == "boolean" then
						destination.Enabled = action.Enabled
						changed += 1
						self:_notifyConfigChanged("AntiCheat.Actions." .. key .. ".Enabled", action.Enabled)
					end
				end
			end
		end
		if type(values.Modules) == "table" and type(target.Modules) == "table" then
			for key, moduleConfig in pairs(values.Modules) do
				if ALLOWED_MODULES[key] == true and type(moduleConfig) == "table" and type(moduleConfig.Enabled) == "boolean" then
					if type(target.Modules[key]) ~= "table" then
						target.Modules[key] = {}
					end
					target.Modules[key].Enabled = moduleConfig.Enabled
					changed += 1
					self:_notifyConfigChanged("AntiCheat.Modules." .. key .. ".Enabled", moduleConfig.Enabled)
				end
			end
		end
	end

	local function applyAdmin(values: any)
		if type(values) ~= "table" or type(Config.Admin) ~= "table" then
			return
		end
		if type(values.Enabled) == "boolean" then
			Config.Admin.Enabled = values.Enabled
			changed += 1
			self:_notifyConfigChanged("Admin.Enabled", values.Enabled)
		end
		if type(values.Prefix) == "string" and #values.Prefix >= 1 and #values.Prefix <= 8 then
			Config.Admin.Prefix = values.Prefix
			changed += 1
			self:_notifyConfigChanged("Admin.Prefix", values.Prefix)
		end
	end

	local function applyInterface(values: any)
		if type(values) ~= "table" or type(Config.Interface) ~= "table" then
			return
		end
		if type(values.Enabled) == "boolean" then
			Config.Interface.Enabled = values.Enabled
			changed += 1
			self:_notifyConfigChanged("Interface.Enabled", values.Enabled)
		end
		if type(values.Theme) == "string" and #values.Theme >= 1 and #values.Theme <= 32 then
			Config.Interface.Theme = values.Theme
			changed += 1
			self:_notifyConfigChanged("Interface.Theme", values.Theme)
		end
	end

	applyAntiCheat(partial.antiCheat)
	applyAdmin(partial.admin)
	applyInterface(partial.interface)

	if changed > 0 then
		self.Log:Info("Framework", "Ferngesteuerte Konfiguration übernommen", { changes = changed })
	end
	return changed > 0
end

function Framework:Start()
	if self.Started then
		self.Log:Warn("Framework", "Start wurde mehrfach aufgerufen – zweiter Aufruf ignoriert.")
		return
	end
	self.Started = true
	local ok, loaderOrError = pcall(require, script.Parent.ModuleLoader)
	if not ok then
		self.Log:Error("Framework", "ModuleLoader konnte nicht geladen werden", { error = tostring(loaderOrError) })
		return
	end
	self._loader = loaderOrError
	local loadOk, loadError = pcall(loaderOrError.Load, loaderOrError, self)
	if not loadOk then
		self.Log:Error("Framework", "Service-Laden ist fehlgeschlagen", { error = tostring(loadError) })
	end
	self:_createDebugHook()
end

-- Debug-Schnittstelle für Studio-Werkzeuge und Tests. Liegt in ServerScriptService (wird nie repliziert),
-- daher können Clients sie weder sehen noch aufrufen. Plugins/Befehlsleiste haben einen eigenen
-- require-Cache und erreichen die laufende Instanz nur über diesen Weg.
function Framework:_createDebugHook()
	local hook = root:FindFirstChild("HeadcraftDebug")
	if hook then
		hook:Destroy()
	end
	local bindable = Instance.new("BindableFunction")
	bindable.Name = "HeadcraftDebug"
	bindable.OnInvoke = function(action: any, args: any)
		if action == "status" then
			return { started = self.Started, version = self.Version, services = self:GetStatus() }
		elseif action == "logs" then
			local category = type(args) == "table" and args.category or nil
			local limit = type(args) == "table" and tonumber(args.limit) or 100
			return self.Log:Get(category, limit)
		elseif action == "service" and type(args) == "table" and type(args.name) == "string" and type(args.method) == "string" then
			-- Ruft eine Service-Methode auf (nur für Tests in Studio)
			local RunService = game:GetService("RunService")
			if not RunService:IsStudio() then
				return { ok = false, error = "Nur in Studio verfügbar" }
			end
			local service = self:TryGetService(args.name)
			local method = service and service[args.method]
			if type(method) ~= "function" then
				return { ok = false, error = "Unbekannte Methode" }
			end
			local results = table.pack(pcall(method, service, table.unpack(args.args or {})))
			return { ok = results[1], results = { table.unpack(results, 2, results.n) } }
		end
		return { ok = false, error = "Unbekannte Debug-Aktion" }
	end
	bindable.Parent = root
end

function Framework:Destroy()
	if self._loader then
		local order = self._loader:GetOrder()
		for index = #order, 1, -1 do
			local service = self._services[order[index]]
			if service and type(service.Destroy) == "function" then
				local ok, err = pcall(service.Destroy, service)
				if not ok then
					self.Log:Warn("Framework", "Destroy eines Services ist fehlgeschlagen", { service = order[index], error = tostring(err) })
				end
			end
		end
	end
	table.clear(self._services)
	table.clear(self._status)
	table.clear(self._groups)
	self._loader = nil
	self.Started = false
end

return Framework
