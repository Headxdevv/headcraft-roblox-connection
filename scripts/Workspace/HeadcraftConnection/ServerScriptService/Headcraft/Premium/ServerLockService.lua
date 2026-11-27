--!nonstrict
-- Premium "Server Lock": Ein gesperrter Server lässt nur noch Spieler mit Admin.Panel beitreten.
-- Spieler, die schon da sind, bleiben. Entsperren geht immer, auch ohne Premium.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Headcraft.Shared
local Constants = require(Shared.Constants)
local Util = require(Shared.Utilities.Util)

local ServerLockService = {
	Name = "ServerLockService",
	Dependencies = { "PremiumService", "PermissionService", "RemoteService" },
}

local FEATURE = "ServerLock"
local MAX_REASON = 200

local framework: any
local connection: RBXScriptConnection? = nil
local state = { locked = false, reason = "", by = 0, since = 0 }

local function getService(name: string): any?
	if framework == nil or type(framework.TryGetService) ~= "function" then
		return nil
	end
	return framework:TryGetService(name)
end

local function isStaff(userId: number): boolean
	local permissionService = getService("PermissionService")
	if permissionService == nil then
		return false
	end
	local ok, result = pcall(permissionService.Has, permissionService, userId, Constants.Permissions.AdminPanel)
	return ok and result == true
end

local function writeLog(message: string, data: any)
	if framework ~= nil and type(framework.Log) == "table" then
		pcall(function()
			framework.Log:Write("Admin", "Info", "ServerLock", message, data)
		end)
	end
end

function ServerLockService:Init(currentFramework: any)
	framework = currentFramework
end

function ServerLockService:Start()
	connection = Players.PlayerAdded:Connect(function(player: Player)
		if not state.locked or isStaff(player.UserId) then
			return
		end
		-- Die Sperre greift nur, solange die Premium-Funktion aktiv ist.
		local premium = getService("PremiumService")
		if premium == nil or not premium:Has(FEATURE) then
			return
		end
		local text = state.reason ~= "" and state.reason or "Wartung"
		pcall(function()
			player:Kick("Dieser Server ist gesperrt.\nGrund: " .. text)
		end)
		writeLog("Beitritt auf gesperrtem Server abgewiesen", { userId = player.UserId })
	end)
end

function ServerLockService:Lock(executorId: number, reason: any): (boolean, string)
	local premium = getService("PremiumService")
	if premium == nil or not premium:Has(FEATURE) then
		return false, premium and premium:LockedMessage(FEATURE) or "Premium ist nicht verfügbar."
	end
	if state.locked then
		return false, "Der Server ist bereits gesperrt."
	end
	local text = type(reason) == "string" and Util.truncate(reason, MAX_REASON) or ""
	state.locked = true
	state.reason = text
	state.by = executorId
	state.since = os.time()
	writeLog("Server gesperrt", { userId = executorId, reason = text })
	local remote = getService("RemoteService")
	if remote ~= nil then
		pcall(remote.PushToPermission, remote, Constants.Permissions.AdminPanel, Constants.Channels.Toast, {
			kind = "warning",
			title = "Server Lock",
			message = "Der Server ist gesperrt. Nur Staff kann beitreten.",
		})
	end
	return true, "Server gesperrt. Nur Spieler mit Admin.Panel können noch beitreten."
end

function ServerLockService:Unlock(executorId: number): (boolean, string)
	if not state.locked then
		return false, "Der Server ist nicht gesperrt."
	end
	state.locked = false
	state.reason = ""
	state.by = 0
	state.since = 0
	writeLog("Server entsperrt", { userId = executorId })
	return true, "Server entsperrt. Alle Spieler können wieder beitreten."
end

function ServerLockService:IsLocked(): boolean
	return state.locked
end

function ServerLockService:GetState(): any
	return { locked = state.locked, reason = state.reason, by = state.by, since = state.since }
end

function ServerLockService:Destroy()
	if connection ~= nil then
		connection:Disconnect()
		connection = nil
	end
	framework = nil
end

return ServerLockService
