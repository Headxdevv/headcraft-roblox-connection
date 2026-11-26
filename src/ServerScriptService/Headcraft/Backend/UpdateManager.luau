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
